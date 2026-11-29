#!/usr/bin/env bash
# Kiosk Satellite renderer / WebView-mode A/B on the real app.
# Switches a Kiosk Satellite setting (default render.legacy_webview; KEY2 optionally switched along)
# through its provisioning intent, restarts the app for real, plays the same interaction script and
# records SurfaceFlinger timestats for every Kiosk Satellite layer plus HWUI gfxinfo.
# Usage: [KEY=render.disable_impeller] [KEY2=...] [PLAY=dashboard|settings] tools/ksab.sh <tag> ["off on off on"]
#   on = setting true, off = false. The original values are restored at the end (also on Ctrl-C).
# Output: tests/reports/ksab/<tag>/{<n>-<mode>.ts.txt,<n>-<mode>.gfx.txt,<n>-<mode>.layers.txt,summary.txt}
set -u
. "$(dirname "$0")/lib.sh"
T="${1:?tag}"; ORDER="${2:-off on off on}"
KEY="${KEY:-render.legacy_webview}"; KEY2="${KEY2:-}"
O="$TSV_P/tests/reports/ksab/$T"; mkdir -p "$O"; LOG="$O/summary.txt"; : > "$LOG"
adb_ready
ORIG=$(ks_get "$KEY"); ORIG2=""; [ -n "$KEY2" ] && ORIG2=$(ks_get "$KEY2")
restore_ks() {
  [ -n "$ORIG" ] || return 0
  if [ -n "$KEY2" ] && [ -n "$ORIG2" ]; then ks_set "$KEY" "$ORIG" "$KEY2" "$ORIG2"; else ks_set "$KEY" "$ORIG"; fi
  say "$KEY restored to $(ks_get "$KEY")${KEY2:+, $KEY2 to $(ks_get "$KEY2")}"
}
on_exit restore_ks
summ() {  # per KS layer: frames, dropped, SF frame-timeline janky frames, present-to-present gaps 20-150 ms
  # (gaps above 150 ms are idle time on a static dashboard, not stutter)
  awk '/^layerName = /{n=$0; sub(/^layerName = /,"",n)} /^totalFrames = /{f=$3} /^droppedFrames = /{d=$3}
       /^jankyFrames = /{j=$3} /^averageFPS = /{a=$3}
       /^present2present histogram/{h=1; next}
       h{h=0; s20=0; s33=0; for(i=1;i<=NF;i++){split($i,x,"ms="); if(x[1]>20&&x[1]<150) s20+=x[2]; if(x[1]>33&&x[1]<150) s33+=x[2]}
         if (n ~ /kiosk/) printf "  %-50.50s frames=%s dropped=%s janky=%s fps=%s gap20-150ms=%d gap33-150ms=%d\n", n, f, d, j, a, s20, s33}' "$1"
}
say "tag=$T key=$KEY${KEY2:+ key2=$KEY2} order=$ORDER was ${ORIG:-unset}${KEY2:+/${ORIG2:-unset}}  $(S getprop ro.build.date)"
stayon
n=0
for m in $ORDER; do
  n=$((n + 1)); v=$([ "$m" = on ] && echo true || echo false)
  if [ -n "$KEY2" ]; then ks_set "$KEY" "$v" "$KEY2" "$v"; else ks_set "$KEY" "$v"; fi
  S dumpsys gfxinfo $KS reset >/dev/null
  S dumpsys SurfaceFlinger --timestats -enable -clear >/dev/null
  if [ "${PLAY:-dashboard}" = settings ]; then ks_play_settings; else ks_play_dashboard; fi
  S dumpsys SurfaceFlinger --timestats -dump > "$O/$n-$m.ts.txt"
  S dumpsys SurfaceFlinger --list | grep -i kiosk > "$O/$n-$m.layers.txt"
  S dumpsys SurfaceFlinger --timestats -disable >/dev/null
  S dumpsys gfxinfo $KS > "$O/$n-$m.gfx.txt"
  say "run $n $KEY=$(ks_get "$KEY") pid=$(S pidof $KS) layers: $(grep -oE '(SurfaceView|ImageReader|VRI|Texture)[^ #]*' "$O/$n-$m.layers.txt" | sort -u | tr '\n' ' ')"
  summ "$O/$n-$m.ts.txt" | tee -a "$LOG"
  grep -E "Total frames rendered|Janky frames:|50th percentile|90th percentile|99th percentile" "$O/$n-$m.gfx.txt" | head -5 | sed 's/^/  gfx /' | tee -a "$LOG"
done
