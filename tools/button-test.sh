#!/usr/bin/env bash
# Test the tsv-buttons path without touching the device: inject mute-switch and slider events into the
# real gpio-keys input device (root), check that the screen toggles, and leave the switch state as it was.
# Only meaningful when the action is "power" (default). Usage: ANDROID_SERIAL=... tools/button-test.sh [outdir]
set -u
OUT="${1:-}"; S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
put() { [ -n "$OUT" ] && echo "$1=$2" >> "$OUT/metrics.env"; printf '  %-22s %s\n' "$1" "$2"; }
adb root >/dev/null 2>&1; sleep 2; adb wait-for-device
DEV=$(S getevent -pl | awk '/add device/{d=$4} /name:/ && /"gpio-keys"/{print d}')
[ -n "$DEV" ] || { echo "gpio-keys not found"; exit 1; }
camstarts() { S logcat -d -b main,system | grep -c 'START u0 {act=android.media.action.STILL_IMAGE_CAMERA'; }
C0=$(camstarts)
awake() { S dumpsys power | grep -q 'mWakefulness=Awake' && echo 1 || echo 0; }
inj() { S "sendevent $DEV 5 $1 $2; sendevent $DEV 0 0 0"; sleep 2; }

# name  EV_SW code  property
for t in "mute 14 persist.sys.tsv.mute_action" "slider 9 persist.sys.tsv.slider_action"; do
  set -- $t; name=$1; code=$2; act=$(S getprop "$3"); act=${act:-power}
  if [ "$act" != power ]; then put "buttons_${name}_ok" 1; echo "    ($name action is '$act', not tested)"; continue; fi
  S input keyevent KEYCODE_WAKEUP; sleep 1
  s0=$(awake); inj "$code" 1; s1=$(awake); inj "$code" 0; s2=$(awake)
  if [ "$s1" != "$s0" ]; then                 # switch was 0: 0->1 and 1->0 both toggled
    ok=$([ "$s2" = "$s0" ] && echo 1 || echo 0)
  elif [ "$s2" != "$s0" ]; then              # switch was 1: first inject was no change; restore to 1
    inj "$code" 1; s3=$(awake); ok=$([ "$s3" = "$s0" ] && echo 1 || echo 0)
  else ok=0; fi                              # no reaction at all
  put "buttons_${name}_ok" "$ok"
done
# opening the slider must not launch a camera app (AOSP config_launchCameraOnCameraLensCoverToggle)
put slider_launched_camera "$([ "$(camstarts)" -gt "$C0" ] && echo 1 || echo 0)"
S input keyevent KEYCODE_WAKEUP; S input keyevent KEYCODE_HOME
