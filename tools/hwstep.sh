#!/usr/bin/env bash
# Single interactive hardware test steps (run while someone operates the device and answers prompts).
# Usage: tools/hwstep.sh <report-dir> <step> [args]
#   keys <secs>          capture key/switch events (ask user to press buttons / move slider during it)
#   touch <secs>         count touch events (ask user to tap/swipe during it)
#   sleep                screen off (ask user to tap once -> tap-to-wake), then: hwstep wake-check
#   wake-check           prints wakefulness
#   camera               open camera app + screenshot -> look at raw/camera.png, ask user
# Lessons (LOS 15.1 baseline, 2026-11-15):
#   - mic-mute button cuts the mic in HARDWARE (all-zero samples, Android shows Muted:false, no LED).
#     An all-zero loopback means: ask the user to toggle the mute button and rerun, before suspecting a bug.
#   - getevent must run with a pty (adb shell -t -t) or its buffered output is lost on timeout.
#   - mainline (LOS24): mixer routes must be set by hand (see audio.thinksmart.xml); tinycap only works with -p 480 -n 4.
#   - adb shell joins argv: pass compound commands as ONE string.
set -u
D="${1:?report dir}"; STEP="${2:?step}"; shift 2; RAW="$D/raw"; mkdir -p "$RAW"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }

case "$STEP" in
keys) N="${1:-30}"; adb shell -t -t "timeout $N getevent -lt" 2>/dev/null | tr -d '\r' > "$RAW/keys.txt"
  grep -E 'EV_KEY|EV_SW' "$RAW/keys.txt" | grep -vE 'BTN_TOUCH|BTN_TOOL' | awk '{print $3,$5,$6}' | sort | uniq -c;;
touch) N="${1:-10}"; adb shell -t -t "timeout $N getevent -lt /dev/input/event5" 2>/dev/null | tr -d '\r' > "$RAW/touch.txt"
  X=$(grep ABS_MT_POSITION_X "$RAW/touch.txt" | awk '{print strtonum("0x"$NF)}' | sort -n); Y=$(grep ABS_MT_POSITION_Y "$RAW/touch.txt" | awk '{print strtonum("0x"$NF)}' | sort -n)
  echo "touch events: $(echo "$X" | grep -c .)  x-range: $(echo "$X" | head -1)-$(echo "$X" | tail -1)  y-range: $(echo "$Y" | head -1)-$(echo "$Y" | tail -1)";;
sleep) S input keyevent KEYCODE_SLEEP; sleep 1; S 'dumpsys power' | grep -m1 mWakefulness=;;
wake-check) S 'dumpsys power' | grep -m1 mWakefulness=;;
camera) S input keyevent KEYCODE_WAKEUP; S 'am start -a android.media.action.STILL_IMAGE_CAMERA' >/dev/null; sleep 5
  S 'dumpsys window' | grep -m1 mCurrentFocus; adb exec-out screencap -p > "$RAW/camera.png"; echo "screenshot: $RAW/camera.png";;
*) echo "unknown step $STEP"; exit 2;;
esac
