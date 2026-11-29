#!/usr/bin/env bash
# Passive adaptive-brightness logger: every N seconds one CSV line with the raw ALS reading, the lux
# Android's automatic brightness works with, its target, the brightness setting and the real backlight.
# Runs until stopped (Ctrl-C / kill) or for the given hours. Changes nothing on the device except that
# it can switch adaptive brightness on (AUTO=1), as the user asked to test it.
# Usage: [AUTO=1] tools/brightlog.sh <tag> [interval_s=10] [hours=6]
# Output: tests/reports/brightness/<tag>.csv
set -u
T="${1:?tag}"; I="${2:-10}"; H="${3:-6}"
P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
O="$P/tests/reports/brightness/$T.csv"; mkdir -p "$(dirname "$O")"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
adb root >/dev/null 2>&1; adb wait-for-device
[ "${AUTO:-0}" = 1 ] && S settings put system screen_brightness_mode 1
ALS=$(S 'for d in /sys/bus/iio/devices/iio:device*; do [ -e $d/in_illuminance_raw ] && echo $d && break; done')
BL=$(S 'ls -d /sys/class/backlight/* | head -1')
echo "time,als_raw,als_scale,lux_dumpsys,auto_target,brightness_setting,mode,backlight,max_backlight,screen_on" | tee "$O"
end=$(( $(date +%s) + H * 3600 ))
while [ "$(date +%s)" -lt "$end" ]; do
  # one adb round trip per sample
  line=$(S "raw=\$(cat $ALS/in_illuminance_raw 2>/dev/null); sc=\$(cat $ALS/in_illuminance_scale 2>/dev/null);
    d=\$(dumpsys display 2>/dev/null);
    lux=\$(echo \"\$d\" | grep -m1 -oE 'mAmbientLux=[0-9.]+' | cut -d= -f2);
    tgt=\$(echo \"\$d\" | grep -m1 -oE 'mScreenAutoBrightness=[0-9.Ee-]+' | cut -d= -f2);
    bs=\$(settings get system screen_brightness); md=\$(settings get system screen_brightness_mode);
    bl=\$(cat $BL/actual_brightness); mx=\$(cat $BL/max_brightness);
    on=\$(dumpsys power | grep -m1 -oE 'mWakefulness=[A-Za-z]+' | cut -d= -f2);
    echo \"\$raw,\$sc,\$lux,\$tgt,\$bs,\$md,\$bl,\$mx,\$on\"")
  echo "$(date +%F_%T),$line" | tee -a "$O" > /dev/null
  sleep "$I"
done
