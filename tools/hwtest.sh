#!/usr/bin/env bash
# ThinkSmart View hardware test over adb.
# Works on LineageOS 15.1 (Android 8.1) and newer builds, so results are comparable.
#
# Usage: tools/hwtest.sh <label> [--interactive] [--serial SERIAL]
#   label        e.g. los151-baseline, los24-build3
#   --interactive  also run tests that need the user (speaker, mic, touch, keys, camera, slider)
# NOTE: adb shell joins args with spaces; pass compound commands as ONE quoted string, never sh -c.
# Output: tests/reports/<date>-<label>/report.md (+ raw/*.txt) ; diff two reports with tools/hwdiff.sh
set -u
LABEL="${1:?usage: hwtest.sh <label> [--interactive] [--serial S]}"; shift
INTERACTIVE=0; SERIAL=""
while [ $# -gt 0 ]; do case "$1" in
  --interactive) INTERACTIVE=1;; --serial) SERIAL="$2"; shift;; *) echo "unknown arg $1"; exit 2;; esac; shift; done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/tests/reports/$(date +%F_%H%M)-$LABEL"; RAW="$OUT/raw"; mkdir -p "$RAW"
ADB=(adb); [ -n "$SERIAL" ] && ADB=(adb -s "$SERIAL")
S() { "${ADB[@]}" shell "$@" 2>/dev/null | tr -d '\r'; }      # run on device
R() { local n="$1"; shift; S "$@" > "$RAW/$n.txt"; cat "$RAW/$n.txt"; }  # run + save raw
RESULTS=()
res() { RESULTS+=("| $1 | $2 | ${3//|/\/} |"); printf '%-6s %-22s %s\n' "$2" "$1" "$3"; }
ask() { local a; read -r -p "  >> $1 [y/n] " a; [ "$a" = y ]; }

state=$("${ADB[@]}" get-state 2>/dev/null)
[ "$state" = device ] || { echo "No adb device in 'device' state (got: ${state:-none}). Enable USB debugging."; exit 1; }
"${ADB[@]}" root >/dev/null 2>&1; sleep 2; "${ADB[@]}" wait-for-device
ISROOT=$([ "$(S id -u)" = 0 ] && echo yes || echo no)

echo "== automatic tests =="
# --- identity
R props getprop >/dev/null
FP=$(S getprop ro.build.fingerprint); LV=$(S getprop ro.lineage.version); SDK=$(S getprop ro.build.version.sdk)
res build INFO "sdk=$SDK lineage=$LV fp=$FP"
res kernel INFO "$(R uname uname -a)"
res abi INFO "$(S getprop ro.product.cpu.abilist)"
res selinux INFO "$(S getenforce)"
res adb-root INFO "$ISROOT"

# --- memory / storage / cpu / thermal
MEM=$(R meminfo cat /proc/meminfo | awk '/MemTotal/{print int($2/1024)}')
[ "${MEM:-0}" -gt 1500 ] && res ram PASS "${MEM} MiB" || res ram FAIL "${MEM:-?} MiB"
R partitions cat /proc/partitions >/dev/null
R df df -h >/dev/null
DATA=$(S df /data | tail -1); [ -n "$DATA" ] && res storage PASS "$DATA" || res storage FAIL "/data not mounted?"
CORES=$(S cat /sys/devices/system/cpu/online); res cpu-online INFO "$CORES"
NCORE=$(S ls /sys/devices/system/cpu/ | grep -c '^cpu[0-9]')
[ "$NCORE" = 8 ] && res cpu-cores PASS 8 || res cpu-cores WARN "$NCORE"
GOV=$(S cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor; S cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq | tr '\n' ' ')
[ -n "$GOV" ] && res cpufreq PASS "$(echo $GOV)" || res cpufreq FAIL "no cpufreq"
TZ=$(R thermal 'for z in /sys/class/thermal/thermal_zone*; do echo "$(cat $z/type)=$(cat $z/temp)"; done')
NTZ=$(echo "$TZ" | grep -c =); [ "$NTZ" -gt 0 ] && res thermal PASS "$NTZ zones, $(echo "$TZ" | head -3 | tr '\n' ' ')" || res thermal FAIL "no zones"

# --- display / backlight / gpu
res display INFO "$(S wm size | tr '\n' ' ') $(S wm density | tr '\n' ' ')"
BL=$(S 'ls -d /sys/class/backlight/* /sys/class/leds/lcd-backlight 2>/dev/null' | head -1)
if [ -n "$BL" ]; then
  OLD=$(S settings get system screen_brightness); OLDM=$(S settings get system screen_brightness_mode)
  S settings put system screen_brightness_mode 0
  S settings put system screen_brightness 20; sleep 1; B1=$(S cat "$BL/brightness")
  S settings put system screen_brightness 255; sleep 1; B2=$(S cat "$BL/brightness")
  S settings put system screen_brightness "${OLD:-128}"; S settings put system screen_brightness_mode "${OLDM:-0}"
  [ -n "$B1" ] && [ "$B1" != "$B2" ] && res backlight PASS "$BL $B1->$B2" || res backlight FAIL "$BL did not change ($B1/$B2)"
else res backlight FAIL "no backlight sysfs node"; fi
GLES=$(R surfaceflinger dumpsys SurfaceFlinger | grep -m1 -i 'GLES:')
echo "$GLES" | grep -qiE 'adreno|freedreno|mesa' && res gpu PASS "$GLES" || res gpu FAIL "${GLES:-no GLES line} (software render?)"

# --- input devices
R getevent-p getevent -pl >/dev/null
grep -q ABS_MT_POSITION_X "$RAW/getevent-p.txt" && res touch-dev PASS "$(grep -B30 ABS_MT_POSITION_X "$RAW/getevent-p.txt" | grep 'name:' | tail -1)" || res touch-dev FAIL "no multitouch device"
grep -q KEY_VOLUMEUP "$RAW/getevent-p.txt" && res volkeys-dev PASS "found" || res volkeys-dev FAIL "KEY_VOLUMEUP missing"

# --- wifi
R wifi dumpsys wifi >/dev/null
IP=$(S ip -4 addr show wlan0 | awk '/inet /{print $2}'); MAC=$(S cat /sys/class/net/wlan0/address)
[ -n "$IP" ] && res wifi-ip PASS "$IP mac=$MAC" || res wifi-ip FAIL "wlan0 has no IPv4 (mac=${MAC:-none})"
case "$MAC" in 00:0a:f5:89:89:ff|00:00:00:00:00:00|"") res wifi-mac WARN "generic/empty MAC '$MAC'";; *) res wifi-mac PASS "$MAC";; esac
PING=$(S ping -c 5 -W 2 1.1.1.1 | tail -2 | tr '\n' ' ')
echo "$PING" | grep -q ' 0% packet loss' && res wifi-ping PASS "$PING" || res wifi-ping FAIL "$PING"
RSSI=$(grep -m1 -oE 'RSSI: ?-?[0-9]+' "$RAW/wifi.txt"); res wifi-rssi INFO "${RSSI:-?}"

# --- bluetooth
R bt dumpsys bluetooth_manager >/dev/null
BTON=$(grep -m1 -E 'enabled: (true|false)|^ *State: +[A-Z_]+' "$RAW/bt.txt"); BTADDR=$(grep -m1 -oiE 'address: [0-9A-F:]{17}' "$RAW/bt.txt")
echo "$BTON" | grep -qE 'true|ON' && res bluetooth PASS "$BTON $BTADDR" || res bluetooth FAIL "${BTON:-no state} (turn BT on and rerun)"

# --- audio
CARDS=$(R asound cat /proc/asound/cards); R audio dumpsys audio >/dev/null
[ -n "$CARDS" ] && res sound-card PASS "$(echo "$CARDS" | head -1)" || res sound-card FAIL "no ALSA cards"
res audio-pcms INFO "$(S cat /proc/asound/pcm | tr '\n' ';')"

# --- camera
R camera dumpsys media.camera >/dev/null
NC=$(grep -m1 -oE 'Number of camera devices: [0-9]+' "$RAW/camera.txt")
echo "$NC" | grep -qE '[1-9]$' && res camera-dev PASS "$NC" || res camera-dev FAIL "${NC:-no camera service info}"

# --- sensors
R sensors dumpsys sensorservice >/dev/null
for s in proximity light accel; do
  L=$(grep -i -m1 "$s" "$RAW/sensors.txt"); [ -n "$L" ] && res "sensor-$s" PASS "$(echo "$L" | cut -c1-80)" || res "sensor-$s" FAIL "not listed"
done

# --- media codecs (hw decode)
CODECS=$(S 'cat /vendor/etc/media_codecs*.xml /odm/etc/media_codecs*.xml 2>/dev/null' | grep -oE 'name="(OMX\.qcom|c2\.(qti|v4l2|venus)|OMX\.v4l2)[^"]*"' | sort -u)
echo "$CODECS" > "$RAW/codecs.txt"
echo "$CODECS" | grep -qi 'avc.*dec\|dec.*avc\|h264' && res hw-avc-dec PASS "$(echo "$CODECS" | grep -i avc | head -1)" || res hw-avc-dec FAIL "no HW AVC decoder listed"
echo "$CODECS" | grep -qi 'hevc' && res hw-hevc-dec PASS "$(echo "$CODECS" | grep -i hevc | head -1)" || res hw-hevc-dec WARN "no HW HEVC decoder listed"

# --- rtc / power / webview / kernel log
RTC=$(S cat /sys/class/rtc/rtc0/since_epoch); NOW=$(date +%s)
if [ -z "$RTC" ]; then res rtc FAIL "no rtc0"; elif [ $(( RTC>NOW ? RTC-NOW : NOW-RTC )) -lt 300 ]; then res rtc PASS "hw rtc in sync"; else res rtc INFO "hw rtc=$RTC (not set; normal on qcom PMIC, Android keeps an offset). Check that time survives a reboot without network."; fi
res suspend-states INFO "$(S cat /sys/power/state) mem_sleep=$(S cat /sys/power/mem_sleep)"
res webview INFO "$(S dumpsys webviewupdate | grep -m1 'Current WebView package')"
if [ "$ISROOT" = yes ]; then
  R dmesg dmesg >/dev/null; NE=$(grep -ciE 'error|fail|timeout' "$RAW/dmesg.txt")
  res dmesg-errors INFO "$NE lines matching error/fail/timeout (see raw/dmesg.txt)"
fi
R logcat-crash logcat -d -b crash >/dev/null
NCR=$(grep -c 'FATAL' "$RAW/logcat-crash.txt"); [ "$NCR" = 0 ] && res crashes PASS "no FATAL in crash buffer" || res crashes WARN "$NCR FATAL entries"

# --- interactive
if [ $INTERACTIVE = 1 ]; then
  echo; echo "== interactive tests (watch the device) =="
  S input keyevent KEYCODE_WAKEUP

  # mic: tinycap 4 s, measure RMS on host
  if S which tinycap >/dev/null && [ "$ISROOT" = yes ]; then
    echo "  recording 4 s: talk or clap near the device NOW"
    S 'tinycap /data/local/tmp/mic.wav -c 2 -r 48000 -b 16 -T 4' >/dev/null 2>&1 || S 'timeout 4 tinycap /data/local/tmp/mic.wav -c 2 -r 48000 -b 16' >/dev/null 2>&1
    "${ADB[@]}" pull /data/local/tmp/mic.wav "$RAW/mic.wav" >/dev/null 2>&1
    RMS=$(python3 -I -c 'import wave,struct,sys,math
w=wave.open(sys.argv[1]);d=w.readframes(w.getnframes());s=struct.unpack("<%dh"%(len(d)//2),d)
print(int(math.sqrt(sum(x*x for x in s)/max(len(s),1))))' "$RAW/mic.wav" 2>/dev/null)
    [ "${RMS:-0}" -gt 100 ] && res mic PASS "rms=$RMS" || res mic FAIL "rms=${RMS:-no file} (silent?)"
  else res mic SKIP "tinycap or root not available; test with a recorder app"; fi

  echo "  touch: tap the screen a few times within 5 s"
  T=$(S timeout 5 getevent -l 2>/dev/null | grep -c ABS_MT_POSITION_X)
  [ "${T:-0}" -gt 0 ] && res touch-events PASS "$T events" || res touch-events FAIL "no touch events"

  echo "  keys/slider: press Vol+, Vol- and move the camera privacy slider within 8 s"
  K=$(S timeout 8 getevent -l 2>/dev/null | grep -E 'EV_KEY|EV_SW' | grep -E 'DOWN|0001' | awk '{print $3}' | sort -u | tr '\n' ' ')
  echo "$K" | grep -q VOLUMEUP && res key-volup PASS "" || res key-volup FAIL ""
  echo "$K" | grep -q VOLUMEDOWN && res key-voldown PASS "" || res key-voldown FAIL ""
  res slider-events INFO "other keys/switches seen: $(echo "$K" | sed 's/KEY_VOLUME\(UP\|DOWN\)//g')"

  echo "  tap-to-wake: screen goes off in 2 s, then tap the screen once"
  S input keyevent KEYCODE_SLEEP; sleep 4
  ask "Did a single tap wake the screen?" && res tap-to-wake PASS "" || res tap-to-wake FAIL ""
  S input keyevent KEYCODE_WAKEUP

  S am start -a android.media.action.STILL_IMAGE_CAMERA >/dev/null; sleep 4
  "${ADB[@]}" exec-out screencap -p > "$RAW/camera-screen.png" 2>/dev/null
  ask "Does the camera app show a live image?" && res camera-live PASS "screenshot raw/camera-screen.png" || res camera-live FAIL ""
  S input keyevent KEYCODE_HOME
fi

# --- report
{
  echo "# hwtest: $LABEL"; echo; echo "- date: $(date -Is)"; echo "- fingerprint: $FP"; echo
  echo "| test | result | detail |"; echo "|---|---|---|"; printf '%s\n' "${RESULTS[@]}"
} > "$OUT/report.md"
echo; echo "PASS=$(printf '%s\n' "${RESULTS[@]}" | grep -c '| PASS |') FAIL=$(printf '%s\n' "${RESULTS[@]}" | grep -c '| FAIL |') WARN=$(printf '%s\n' "${RESULTS[@]}" | grep -c '| WARN |')"
echo "report: $OUT/report.md"
