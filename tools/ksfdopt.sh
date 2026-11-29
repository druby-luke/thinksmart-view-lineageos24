#!/usr/bin/env bash
# Kiosk Satellite settings-scroll smoothness per freedreno debug option (debug.mesa.fd.mesa.debug), current
# KS renderer. Each option: set the property, kill -9 KS (self-heal restart picks it up), scroll, SF timestats.
# Usage: tools/ksfdopt.sh <tag> "none nogmem nobin ..."   Output: tests/reports/ksab/<tag>-fdopt.txt
set -u
T="${1:?tag}"; OPTS="${2:-none nogmem}"; P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
eval "$(sed -n '/^KS=/p;/^S()/p;/^play_settings()/,/^}/p' "$P/tools/ksab.sh")"
L="$P/tests/reports/ksab/$T-fdopt.txt"
restart() { local old; old=$(S pidof $KS); S "kill -9 $old"
  for i in $(seq 1 30); do sleep 2; p=$(S pidof $KS); [ -n "$p" ] && [ "$p" != "$old" ] && break; done
  [ -n "$(S pidof $KS)" ] || S am start -n $KS/.MainActivity >/dev/null; sleep 20
  S dumpsys activity activities | grep -q "topResumedActivity=.*$KS" || { S am start -n $KS/.MainActivity >/dev/null; sleep 5; }; }
S svc power stayon true; S input keyevent KEYCODE_WAKEUP
for o in $OPTS; do
  S setprop debug.mesa.fd.mesa.debug "$([ "$o" = none ] && echo "''" || echo "$o")"; restart
  S dumpsys SurfaceFlinger --timestats -enable -clear >/dev/null; play_settings
  ts=$(S dumpsys SurfaceFlinger --timestats -dump); S dumpsys SurfaceFlinger --timestats -disable >/dev/null
  r=$(echo "$ts" | awk '/^layerName = /{n=$0} /^totalFrames = /{f=$3} /^present2present histogram/{h=1; next}
    h{h=0; s=0; for(i=1;i<=NF;i++){split($i,x,"ms="); if(x[1]>20&&x[1]<150) s+=x[2]} if (n ~ /kiosk/ && f>60) printf "%s frames=%s late=%d  ", (n ~ /SurfaceView/ ? "SV" : "VRI"), f, s}')
  echo "$(date +%T) fd_mesa_debug=$o pid=$(S pidof $KS): $r" | tee -a "$L"
done
S setprop debug.mesa.fd.mesa.debug "''"; restart; S svc power stayon false
echo "property cleared, KS restarted (pid $(S pidof $KS))" | tee -a "$L"
