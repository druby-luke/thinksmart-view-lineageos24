#!/usr/bin/env bash
# Does Kiosk Satellite get slower with use? Per mode: fresh restart, settings-scroll measurement, then
# N rounds of dashboard use (two dashboard plays each) followed by another settings-scroll measurement.
# Usage: [KEY=render.legacy_webview] tools/ksdecay.sh <tag> ["off on"] [rounds]
# Output: tests/reports/ksab/<tag>-decay.txt. The original setting is restored at the end.
set -u
. "$(dirname "$0")/lib.sh"
T="${1:?tag}"; ORDER="${2:-off on}"; R="${3:-3}"; KEY="${KEY:-render.legacy_webview}"
LOG="$TSV_P/tests/reports/ksab/$T-decay.txt"; mkdir -p "$(dirname "$LOG")"
adb_ready
ORIG=$(ks_get "$KEY"); [ -n "$ORIG" ] && on_exit "ks_set $KEY $ORIG; say '$KEY restored to '\$(ks_get $KEY)"
measure() {  # settings scroll; Flutter frames are in the VRI layer (normal) or the SurfaceView layer (legacy)
  S dumpsys gfxinfo $KS reset >/dev/null; S dumpsys SurfaceFlinger --timestats -enable -clear >/dev/null
  ks_play_settings
  local ts g; ts=$(S dumpsys SurfaceFlinger --timestats -dump); S dumpsys SurfaceFlinger --timestats -disable >/dev/null
  g=$(S dumpsys gfxinfo $KS)
  echo "$ts" | awk '/^layerName = /{n=$0} /^totalFrames = /{f=$3} /^jankyFrames = /{j=$3}
    /^present2present histogram/{h=1; next}
    h{h=0; s=0; for(i=1;i<=NF;i++){split($i,x,"ms="); if(x[1]>33&&x[1]<150) s+=x[2]} if (n ~ /kiosk/ && f>60) printf "%s frames=%s janky=%s gap>33ms=%d ", (n ~ /SurfaceView/ ? "SV" : "VRI"), f, j, s}'
  echo "$g" | awk '/Janky frames:/{printf "| hwui %s %s ", $3, $4} /50th percentile/{p50=$3} /90th percentile/{p90=$3} /99th percentile/{printf "p50/90/99 %s/%s/%s", p50, p90, $3}'
}
stayon
for m in $ORDER; do
  ks_set "$KEY" "$([ "$m" = on ] && echo true || echo false)"
  say "$KEY=$(ks_get "$KEY") pid=$(S pidof $KS) fresh:   $(measure)"
  for r in $(seq 1 "$R"); do
    ks_play_dashboard; ks_play_dashboard
    say "$KEY=$(ks_get "$KEY") pid=$(S pidof $KS) use $r:   $(measure)"
  done
done
