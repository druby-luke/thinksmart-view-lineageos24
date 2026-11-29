#!/usr/bin/env bash
# Kiosk Satellite WebView compositing A/B on the real dashboard.
# Switches KS "Legacy WebView renderer" (render.legacy_webview: texture path) on/off with the app stopped,
# restarts KS, plays the same interaction script and records SurfaceFlinger timestats for every KS layer
# (frames, drops, present-to-present histogram) plus HWUI gfxinfo of the KS window.
# Usage: [PLAY=dashboard|settings] tools/ksab.sh <tag> ["off on off on"] ; leaves legacy_webview at its original value.
# Output: tests/reports/ksab/<tag>/{<n>-<mode>.ts.txt,<n>-<mode>.gfx.txt,summary.txt}
set -u
T="${1:?tag}"; ORDER="${2:-off on off on}"
P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
KS=me.jxl.kiosk_satellite; PF=/data/data/$KS/shared_prefs/FlutterSharedPreferences.xml
O="$P/tests/reports/ksab/$T"; mkdir -p "$O"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
adb root >/dev/null 2>&1; adb wait-for-device
# KEY=render.disable_impeller tools/ksab.sh ... switches the renderer instead (on = Skia, off = Impeller)
KEY="${KEY:-render.legacy_webview}"
legacy() { S "grep -oE 'ks.$KEY\" value=\"[a-z]+' $PF" | sed 's/.*value="//'; }
ORIG=$(legacy)
set_legacy() {  # KS's own adb provisioning intent (a file edit is overwritten), then a real restart:
  # am force-stop is ignored for KS (device owner + accessibility service), so kill -9 as root and let the
  # crash self-heal bring it back (~10 s); the new setting applies at that start.
  # KEY2 (optional): a second setting switched together with KEY, to the same value
  S am start -n $KS/.ProvisionActivity --es ks.provision "'{\"$KEY\":$1${KEY2:+,\"$KEY2\":$1}}'" >/dev/null; sleep 5
  local old; old=$(S pidof $KS); S "kill -9 $old"
  for i in $(seq 1 15); do sleep 2; p=$(S pidof $KS); [ -n "$p" ] && [ "$p" != "$old" ] && break; done
  [ -n "$(S pidof $KS)" ] || S am start -n $KS/.MainActivity >/dev/null
  sleep 20                                              # dashboard load + settle
}
# interaction script (portrait 800x1280): idle, open Weekagenda, scroll it, back, pull-down
play() {
  [ "${PLAY:-dashboard}" = settings ] && { play_settings; return; }
  sleep 8
  S input tap 641 452; sleep 3
  for i in 1 2 3; do S input swipe 400 1000 400 300 250; sleep 1; S input swipe 400 300 400 1000 250; sleep 1; done
  S input keyevent KEYCODE_BACK; sleep 3
  for i in 1 2; do S input swipe 400 200 400 900 300; sleep 2; done
  sleep 3
}
# PLAY=settings: Kiosk Satellite's own (Flutter) settings screen: edge swipe opens it, fling the left list
play_settings() {
  S input swipe 2 640 500 640 300; sleep 3
  for i in 1 2 3 4 5; do S input swipe 160 1100 160 250 200; sleep 1.5; S input swipe 160 250 160 1100 200; sleep 1.5; done
  S input keyevent KEYCODE_BACK; sleep 2
}
summ() {  # per KS layer: frames, dropped, SF frame-timeline janky frames, present-to-present gaps 20-150 ms
  # (gaps above 150 ms are idle time on a static dashboard, not stutter)
  awk '/^layerName = /{n=$0; sub(/^layerName = /,"",n)} /^totalFrames = /{f=$3} /^droppedFrames = /{d=$3}
       /^jankyFrames = /{j=$3} /^averageFPS = /{a=$3}
       /^present2present histogram/{h=1; next}
       h{h=0; s20=0; s33=0; for(i=1;i<=NF;i++){split($i,x,"ms="); if(x[1]>20&&x[1]<150) s20+=x[2]; if(x[1]>33&&x[1]<150) s33+=x[2]}
         if (n ~ /kiosk/) printf "  %-50.50s frames=%s dropped=%s janky=%s fps=%s gap20-150ms=%d gap33-150ms=%d\n", n, f, d, j, a, s20, s33}' "$1"
}
echo "tag=$T key=$KEY order=$ORDER was ${ORIG:-unset}  $(S getprop ro.build.date)" | tee "$O/summary.txt"
S svc power stayon true; S input keyevent KEYCODE_WAKEUP
n=0
for m in $ORDER; do
  n=$((n + 1)); v=$([ "$m" = on ] && echo true || echo false)
  set_legacy $v; now=$(legacy)
  S dumpsys gfxinfo $KS reset >/dev/null
  S dumpsys SurfaceFlinger --timestats -enable -clear >/dev/null
  play
  S dumpsys SurfaceFlinger --timestats -dump > "$O/$n-$m.ts.txt"
  S dumpsys SurfaceFlinger --list | grep -i kiosk > "$O/$n-$m.layers.txt"
  S dumpsys SurfaceFlinger --timestats -disable >/dev/null
  S dumpsys gfxinfo $KS > "$O/$n-$m.gfx.txt"
  echo "run $n $KEY=$now pid=$(S pidof $KS) layers: $(grep -oE '(SurfaceView|ImageReader|VRI|Texture)[^ #]*' "$O/$n-$m.layers.txt" | sort -u | tr '\n' ' ')" | tee -a "$O/summary.txt"
  summ "$O/$n-$m.ts.txt" | tee -a "$O/summary.txt"
  grep -E "Total frames rendered|Janky frames:|50th percentile|90th percentile|99th percentile" "$O/$n-$m.gfx.txt" | head -5 | sed 's/^/  gfx /' | tee -a "$O/summary.txt"
done
[ -n "$ORIG" ] && set_legacy "$ORIG"
S svc power stayon false
echo "$KEY restored to $(legacy)" | tee -a "$O/summary.txt"
