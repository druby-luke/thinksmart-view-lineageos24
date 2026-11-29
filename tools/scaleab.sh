#!/usr/bin/env bash
# DPU scaler A/B: vendor.hwc.drm.scale_with_gpu 1 (scaled layers composed on the GPU) vs 0 (scaled
# layers on display planes; needs a kernel with QSEED2 support). Per mode: framework + HWC restart
# (resets the drm_hwcomposer counters), home-screen swipes (scaled parallax wallpaper), TsvBench
# layers + video scenes, then drm_hwcomposer counters and DPU kernel messages.
# Restarts the framework (and with it Wi-Fi): do not run during tools/wifisoak.sh.
# Usage: tools/scaleab.sh <tag> ["1 0 1 0"]   Output: tests/reports/scaleab/<tag>.txt
set -u
. "$(dirname "$0")/lib.sh"
T="${1:?tag}"; ORDER="${2:-1 0 1 0}"
O="$TSV_P/tests/reports/scaleab"; LOG="$O/$T.txt"; mkdir -p "$O"; : > "$LOG"
export APK="${APK:-$HOME/Projects/thinksmart-release-staging/pr/tsvbench/TsvBench-v3.1.apk}"
adb_ready
ORIG=$(S getprop vendor.hwc.drm.scale_with_gpu)
on_exit "fw_restart vendor.hwc.drm.scale_with_gpu=${ORIG:-1}; say 'scale_with_gpu restored to '\$(S getprop vendor.hwc.drm.scale_with_gpu)"
say "tag=$T order=$ORDER scale_with_gpu was $ORIG hwc=$HWC_SVC  $(S getprop ro.build.date)"
for m in $ORDER; do
  fw_restart vendor.hwc.drm.scale_with_gpu="$m"; stayon
  MK="scaleab-$T-$m-$(date +%s)"; kmsg_mark "$MK"
  say "== scale_with_gpu=$(S getprop vendor.hwc.drm.scale_with_gpu)"
  S input keyevent KEYCODE_HOME; sleep 2
  for i in 1 2 3; do S input swipe 650 640 150 640 300; sleep 1.5; S input swipe 150 640 650 640 300; sleep 1.5; done
  OUTDIR="$O/runs" "$TSVBENCH_RUNNER" "$T-swg$m-$(date +%H%M%S)" --scenes layers,video --duration 10 --no-install 2>&1 \
    | grep -E '^(layers|video) |video:' | sed 's/^/   /' | tee -a "$LOG"
  hwc_stats boot | sed 's/^/   /' | tee -a "$LOG"
  errs=$(dmesg_since "$MK" | grep -iE 'dpu|mdp|msm_|drm' | grep -iE 'error|fail|underrun|timeout|warn')
  say "   dmesg dpu/mdp errors: $(printf '%s' "$errs" | grep -c .)"
  printf '%s\n' "$errs" | grep . | head -5 | sed 's/^/     /' | tee -a "$LOG"
done
