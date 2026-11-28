#!/usr/bin/env bash
# Long-run GPU stability test (Adreno lockup hunt): TsvBench all scenes in a loop for <hours>,
# Night Light toggled every round (GPU vs plane composition paths). After every round it checks for
# an unexpected reboot, the GPU watchdog file, new msm GPU kernel messages and pstore records,
# and saves logs on any incident. Needs root adb (userdebug) and TsvBench installed.
# Usage: ANDROID_SERIAL=... tools/soak-gpu.sh <label> <hours>   -> tests/reports/soak/<label>/
set -u
L="${1:?label}"; H="${2:?hours}"; P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
O="$P/tests/reports/soak/$L"; mkdir -p "$O/runs" "$O/incidents"; LOG="$O/soak.log"
RUNNER="${TSVBENCH_RUNNER:-$HOME/Projects/thinksmart-release-staging/pr/tsvbench/run-tsvbench.sh}"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
say() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
GPU_RE='hangcheck|gpu fault|lockup|opcode error|recover_worker|hang detected|ring .*stall|a5xx_irq|\*ERROR\*.*(gpu|adreno)'
ensure() { adb wait-for-device; until [ "$(S getprop sys.boot_completed)" = 1 ]; do sleep 5; done
  adb root >/dev/null 2>&1; adb wait-for-device; sleep 2; S svc power stayon true; S input keyevent KEYCODE_WAKEUP; }
incident() { local d="$O/incidents/$(date +%H%M%S)-$1"; mkdir -p "$d"; say "INCIDENT $1 -> $d"
  adb pull /sys/fs/pstore "$d/pstore" >/dev/null 2>&1; S dumpsys dropbox --print SYSTEM_LAST_KMSG > "$d/last-kmsg.txt"
  S dmesg > "$d/dmesg.txt"; S cat /data/vendor/thinksmart_gpu_watchdog/last_reboot > "$d/gpu_watchdog.txt"
  S logcat -d -b crash > "$d/crash.txt"; }
# GPU crash dumps expire after 5 min; rounds take ~2 min, so checking once per round catches them.
devcd() { for c in $(S ls /sys/class/devcoredump 2>/dev/null | grep devcd); do local d="$O/incidents/$(date +%H%M%S)-devcoredump-round$i"; mkdir -p "$d"
  say "devcoredump $c -> $d"; adb exec-out cat /sys/class/devcoredump/$c/data > "$d/$c.txt" 2>/dev/null; S "echo 1 > /sys/class/devcoredump/$c/data"; done; }

ensure
END=$(( $(date +%s) + H * 3600 )); i=0; incidents=0
BOOT0=$(S cat /proc/sys/kernel/random/boot_id); WD0=$(S cat /data/vendor/thinksmart_gpu_watchdog/last_reboot | md5sum)
S dmesg | grep -iE "$GPU_RE" > "$O/gpu-dmesg-start.txt"; NL_ORIG=$(S settings get secure night_display_activated)
say "start: build $(S getprop ro.build.date), boot_id $BOOT0, hours $H, gpu-related dmesg lines at start: $(wc -l < "$O/gpu-dmesg-start.txt")"
while [ "$(date +%s)" -lt "$END" ]; do
  i=$((i + 1)); nl=$(( i % 2 ))
  S settings put secure night_display_activated $nl; sleep 3
  # verify Night Light really is in the requested state (the setting alone is not proof)
  act=$(S dumpsys color_display | grep -m1 Activated | awk '{print $2}')
  [ "$act" = "$([ $nl = 1 ] && echo true || echo false)" ] || { S settings put secure night_display_activated $((1 - nl)); sleep 2; S settings put secure night_display_activated $nl; sleep 3; act=$(S dumpsys color_display | grep -m1 Activated | awk '{print $2}'); }
  OUTDIR="$O/runs" "$RUNNER" "soak-$L-$i" --no-install > "$O/runs/run-$i.txt" 2>&1; rc=$?
  ensure
  boot=$(S cat /proc/sys/kernel/random/boot_id)
  if [ "$boot" != "$BOOT0" ]; then incidents=$((incidents + 1)); incident "reboot-round$i"; BOOT0=$boot; fi
  wd=$(S cat /data/vendor/thinksmart_gpu_watchdog/last_reboot | md5sum)
  if [ "$wd" != "$WD0" ]; then incidents=$((incidents + 1)); incident "gpu-watchdog-round$i"; WD0=$wd; fi
  S dmesg | grep -iE "$GPU_RE" > "$O/gpu-dmesg-now.txt"
  if ! cmp -s "$O/gpu-dmesg-now.txt" "$O/gpu-dmesg-start.txt"; then
    if [ "$(wc -l < "$O/gpu-dmesg-now.txt")" -gt "$(wc -l < "$O/gpu-dmesg-start.txt")" ]; then
      incidents=$((incidents + 1)); incident "gpu-dmesg-round$i"; fi
    cp "$O/gpu-dmesg-now.txt" "$O/gpu-dmesg-start.txt"; fi
  devcd
  temp=$(S cat /sys/class/thermal/thermal_zone8/temp); mem=$(S "awk '/MemAvailable/{print int(\$2/1024)}' /proc/meminfo")
  sum=$(grep -E '^(list|layers|canvas|anim|web|video) ' "$O/runs/run-$i.txt" | awk '{printf "%s=%s ", $1, $2}' | sed 's/video=[^ ]* //')
  sum="$sum video=$(grep -oE 'video: [0-9.]+ fps shown' "$O/runs/run-$i.txt" | awk '{print $2}')"
  say "round $i nl=$nl active=$act rc=$rc gpu_temp=$((temp / 1000)) memavail=${mem}MB incidents=$incidents fps: $sum"
done
S settings put secure night_display_activated 1  # the user keeps Night Light on; S svc power stayon false
say "done: $i rounds, $incidents incidents"
