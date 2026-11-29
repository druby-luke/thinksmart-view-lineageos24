#!/usr/bin/env bash
# Does Kiosk Satellite get slower with use? Per mode: fresh restart, settings-scroll measurement, then
# N rounds of dashboard use (tools/ksab.sh play script) each followed by another settings-scroll measurement.
# Usage: tools/ksdecay.sh <tag> ["off on"] [rounds]   Output: tests/reports/ksab/<tag>-decay.txt
set -u
T="${1:?tag}"; ORDER="${2:-off on}"; R="${3:-3}"
P="$(cd "$(dirname "$0")/.." && pwd)"
eval "$(sed -n '/^\[ -f "\$P\/tools\/local.env" \]/p;/^KS=/p;/^S()/p;/^legacy()/p;/^set_legacy()/,/^}/p;/^play()/,/^}/p;/^play_settings()/,/^}/p' "$P/tools/ksab.sh")"
export ANDROID_SERIAL
L="$P/tests/reports/ksab/$T-decay.txt"; mkdir -p "$(dirname "$L")"
adb root >/dev/null 2>&1; adb wait-for-device; ORIG=$(legacy)
measure() {  # settings scroll; Flutter frames are in the VRI layer (normal) or the SurfaceView layer (legacy)
  S dumpsys gfxinfo $KS reset >/dev/null; S dumpsys SurfaceFlinger --timestats -enable -clear >/dev/null
  play_settings
  local ts; ts=$(S dumpsys SurfaceFlinger --timestats -dump); S dumpsys SurfaceFlinger --timestats -disable >/dev/null
  local g; g=$(S dumpsys gfxinfo $KS)
  echo "$ts" | awk '/^layerName = /{n=$0} /^totalFrames = /{f=$3} /^jankyFrames = /{j=$3}
    /^present2present histogram/{h=1; next}
    h{h=0; s=0; for(i=1;i<=NF;i++){split($i,x,"ms="); if(x[1]>33&&x[1]<150) s+=x[2]} if (n ~ /kiosk/ && f>60) printf "%s frames=%s janky=%s gap>33ms=%d ", (n ~ /SurfaceView/ ? "SV" : "VRI"), f, j, s}'
  echo "$g" | awk '/Janky frames:/{printf "| hwui %s %s ", $3, $4} /50th percentile/{p50=$3} /90th percentile/{p90=$3} /99th percentile/{printf "p50/90/99 %s/%s/%s", p50, p90, $3}'
}
S svc power stayon true; S input keyevent KEYCODE_WAKEUP
for m in $ORDER; do
  set_legacy $([ "$m" = on ] && echo true || echo false)
  echo "$(date +%T) legacy=$(legacy) pid=$(S pidof $KS) fresh:   $(measure)" | tee -a "$L"
  for r in $(seq 1 "$R"); do
    play; play
    echo "$(date +%T) legacy=$(legacy) pid=$(S pidof $KS) use $r:   $(measure)" | tee -a "$L"
  done
done
[ -n "$ORIG" ] && set_legacy "$ORIG"; S svc power stayon false
echo "legacy_webview restored to $(legacy)" | tee -a "$L"
