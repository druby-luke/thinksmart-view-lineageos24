#!/usr/bin/env bash
# DPU scaler A/B: vendor.hwc.drm.scale_with_gpu 1 (scaled layers composed on the GPU) vs 0 (scaled
# layers on display planes; needs a kernel with QSEED2 support). Per mode: framework + HWC restart
# (resets the drm_hwcomposer counters), home-screen swipes (scaled parallax wallpaper), TsvBench
# layers + video scenes, then drm_hwcomposer counters and DPU kernel messages.
# Usage: tools/scaleab.sh <tag> ["1 0 1 0"]   Output: tests/reports/scaleab/<tag>.txt
set -u
T="${1:?tag}"; ORDER="${2:-1 0 1 0}"
P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
O="$P/tests/reports/scaleab"; L="$O/$T.txt"; mkdir -p "$O"
R="${TSVBENCH_RUNNER:-$HOME/Projects/tsvbench-repo/tools/run-tsvbench.sh}"
export APK="${APK:-$HOME/Projects/thinksmart-release-staging/pr/tsvbench/TsvBench-v3.1.apk}"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
adb root >/dev/null 2>&1; adb wait-for-device
ORIG=$(S getprop vendor.hwc.drm.scale_with_gpu)
HWC=$(S getprop | grep -oE 'init.svc.vendor.hwcomposer[^]]*' | head -1 | sed 's/init.svc.//')
echo "tag=$T order=$ORDER scale_with_gpu was $ORIG hwc=$HWC  $(S getprop ro.build.date)" | tee "$L"
restart() {
  S "stop; stop $HWC; setprop vendor.hwc.drm.scale_with_gpu $1; start $HWC; start"
  sleep 5; until [ "$(S getprop init.svc.bootanim)" = stopped ] && S dumpsys window | grep -q mCurrentFocus; do sleep 3; done
  sleep 25; S input keyevent KEYCODE_WAKEUP; S wm dismiss-keyguard; S svc power stayon true
}
for m in $ORDER; do
  restart "$m"
  MK="scaleab-$T-$m-$(date +%s)"; S "echo $MK > /dev/kmsg"
  echo "== scale_with_gpu=$(S getprop vendor.hwc.drm.scale_with_gpu)" | tee -a "$L"
  S input keyevent KEYCODE_HOME; sleep 2
  for i in 1 2 3; do S input swipe 650 640 150 640 300; sleep 1.5; S input swipe 150 640 650 640 300; sleep 1.5; done
  OUTDIR="$O/runs" "$R" "$T-swg$m-$(date +%H%M%S)" --scenes layers,video --duration 10 --no-install 2>&1 \
    | grep -E '^(layers|video) |video:' | sed 's/^/   /' | tee -a "$L"
  S dumpsys SurfaceFlinger | grep -m1 -A9 'Statistics since system boot' \
    | grep -E 'Total frames|Failed to test commit|Failed to commit|Flattened|Pixel operations|efficiency' | sed 's/^ */   /' | tee -a "$L"
  since() { S dmesg | sed -n "/$MK/,\$p"; }
  echo "   dmesg dpu/mdp errors: $(since | grep -iE 'dpu|mdp|msm_|drm' | grep -ciE 'error|fail|underrun|timeout|-19|warn')" | tee -a "$L"
  since | grep -iE 'dpu|mdp|msm_|drm' | grep -iE 'error|fail|underrun|timeout|warn' | head -5 | sed 's/^/     /' | tee -a "$L"
done
[ -n "$ORIG" ] && restart "$ORIG"
S svc power stayon false
echo "scale_with_gpu restored to $(S getprop vendor.hwc.drm.scale_with_gpu)" | tee -a "$L"
