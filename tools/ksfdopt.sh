#!/usr/bin/env bash
# Kiosk Satellite settings-scroll smoothness per freedreno debug option (debug.mesa.fd.mesa.debug), current
# KS renderer. Each option: set the property, restart KS (picks it up), scroll, SurfaceFlinger timestats.
# Valid options include sysmem, nobin, gmem, lrz, ttile (see freedreno_screen.c); unknown names are ignored
# silently by Mesa, so check the spelling. "none" = property empty.
# Usage: tools/ksfdopt.sh <tag> "none sysmem nobin ..."   Output: tests/reports/ksab/<tag>-fdopt.txt
set -u
. "$(dirname "$0")/lib.sh"
T="${1:?tag}"; OPTS="${2:-none sysmem}"
LOG="$TSV_P/tests/reports/ksab/$T-fdopt.txt"; mkdir -p "$(dirname "$LOG")"
adb_ready
on_exit "S setprop debug.mesa.fd.mesa.debug ''; ks_restart; say 'property cleared, KS restarted'"
stayon
for o in $OPTS; do
  S setprop debug.mesa.fd.mesa.debug "$([ "$o" = none ] && echo "''" || echo "$o")"; ks_restart
  S dumpsys SurfaceFlinger --timestats -enable -clear >/dev/null; ks_play_settings
  ts=$(S dumpsys SurfaceFlinger --timestats -dump); S dumpsys SurfaceFlinger --timestats -disable >/dev/null
  r=$(echo "$ts" | awk '/^layerName = /{n=$0} /^totalFrames = /{f=$3} /^present2present histogram/{h=1; next}
    h{h=0; s=0; for(i=1;i<=NF;i++){split($i,x,"ms="); if(x[1]>20&&x[1]<150) s+=x[2]} if (n ~ /kiosk/ && f>60) printf "%s frames=%s late=%d  ", (n ~ /SurfaceView/ ? "SV" : "VRI"), f, s}')
  say "fd_mesa_debug=$o pid=$(S pidof $KS): $r"
done
