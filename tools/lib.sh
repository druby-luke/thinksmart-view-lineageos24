# shellcheck shell=bash
# tools/lib.sh - shared helpers for the test and A/B scripts. Source it from a script in tools/:
#   . "$(dirname "$0")/lib.sh"
# Provides: TSV_P (project root), device access (S, adb_ready, wait_boot), logging (say),
# restore-on-exit (on_exit), kernel-log markers, screen stay-on, framework/HWC restart,
# drm_hwcomposer statistics and Kiosk Satellite helpers. Every helper that changes device state
# registers its own restore, so a script that is interrupted still leaves the device as it was.
# Nothing here reboots or flashes the device.

TSV_P="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
[ -f "$TSV_P/tools/local.env" ] && . "$TSV_P/tools/local.env"
export ANDROID_SERIAL
TSVBENCH_RUNNER="${TSVBENCH_RUNNER:-$HOME/Projects/tsvbench-repo/tools/run-tsvbench.sh}"

# ---- device access -------------------------------------------------------------------------------
# S <cmd...>: adb shell without stderr and carriage returns
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }

# adb_ready: root adb, wait for the device (restarts the local adb server once if the device vanished)
adb_ready() {
  if ! adb get-state >/dev/null 2>&1; then
    adb kill-server >/dev/null 2>&1; sleep 1; adb start-server >/dev/null 2>&1; sleep 2
  fi
  adb root >/dev/null 2>&1; adb wait-for-device
}

# wait_boot: until Android reports boot completed
wait_boot() { until [ "$(S getprop sys.boot_completed)" = 1 ]; do sleep 3; done; }

# ---- logging -------------------------------------------------------------------------------------
# say <text>: timestamped line to stdout and, if LOG is set, appended to $LOG
say() { local l; l="$(date '+%F %T') $*"; echo "$l"; [ -n "${LOG:-}" ] && echo "$l" >> "$LOG"; return 0; }

# ---- restore on exit -----------------------------------------------------------------------------
# on_exit <cmd>: run <cmd> when the script exits (also on Ctrl-C), most recent first
_LIB_EXIT=()
_lib_run_exit() { local i; for ((i = ${#_LIB_EXIT[@]} - 1; i >= 0; i--)); do eval "${_LIB_EXIT[$i]}"; done; _LIB_EXIT=(); }
trap _lib_run_exit EXIT
trap 'exit 130' INT TERM
on_exit() { _LIB_EXIT+=("$1"); }

# ---- kernel log ----------------------------------------------------------------------------------
# kmsg_mark <name>: write a marker line into the kernel log (instead of dmesg -c, which would
# erase what the health scans read later); dmesg_since <name>: kernel log lines after it
kmsg_mark() { S "echo $1 > /dev/kmsg"; }
dmesg_since() { S dmesg | sed -n "/$1/,\$p"; }

# ---- screen --------------------------------------------------------------------------------------
# stayon: keep the screen on for the script and restore the previous setting afterwards
stayon() {
  local was; was=$(S settings get global stay_on_while_plugged_in)
  S svc power stayon true; S input keyevent KEYCODE_WAKEUP
  on_exit "S settings put global stay_on_while_plugged_in ${was:-0}"
}

# prop_set_restore <prop> <value>: setprop now, put the old value back on exit
prop_set_restore() {
  local old; old=$(S getprop "$1")
  S setprop "$1" "$2"
  on_exit "S setprop $1 '${old:-}'"
}

# ---- framework / HWC -----------------------------------------------------------------------------
HWC_SVC="${HWC_SVC:-vendor.hwcomposer-3.drm_upstream}"
# fw_restart [prop=value ...]: stop the framework and the HWC service, set the given properties,
# start both again and wait until the screen is usable (resets drm_hwcomposer statistics).
# Note: this briefly restarts Wi-Fi too; do not run it during tools/wifisoak.sh.
fw_restart() {
  local kv set=""
  for kv in "$@"; do set="$set setprop ${kv%%=*} '${kv#*=}';"; done
  S "stop; stop $HWC_SVC; $set start $HWC_SVC; start"
  sleep 5
  until [ "$(S getprop init.svc.bootanim)" = stopped ] && S dumpsys window | grep -q mCurrentFocus; do sleep 3; done
  sleep 25; S input keyevent KEYCODE_WAKEUP; S wm dismiss-keyguard
}

# hwc_stats [boot|request]: drm_hwcomposer counters as key=value lines ("request" = since the
# previous dumpsys, which the dump itself resets)
hwc_stats() {
  local which="Statistics since system boot"; [ "${1:-boot}" = request ] && which="Statistics since last dumpsys request"
  S dumpsys SurfaceFlinger | sed -n '/-- drm_hwcomposer --/,$p' | grep -m1 -A9 "$which" | awk -F': ' '
    /Total frames count/ {print "frames=" $2} /Failed to test commit/ {print "failed_test_commits=" $2}
    /Failed to commit/ {print "failed_commits=" $2} /Flattened frames/ {print "flattened=" $2}
    /Composition efficiency/ {print "efficiency=" $2}
    /Pixel operations/ {if (match($0, /TOTAL: [0-9]+ \/ GPU: [0-9]+/)) {split(substr($0, RSTART, RLENGTH), a, /[^0-9]+/); if (a[2]) printf "gpu_pixel_share=%.3f\n", a[3] / a[2]}}'
}

# ---- Kiosk Satellite -----------------------------------------------------------------------------
KS=me.jxl.kiosk_satellite
KS_PREFS=/data/data/$KS/shared_prefs/FlutterSharedPreferences.xml
# ks_get <setting>: current value of a Kiosk Satellite setting, e.g. ks_get render.legacy_webview
ks_get() { S "grep -oE 'ks.$1\" value=\"[^\"]*' $KS_PREFS" | sed 's/.*value="//'; }
# ks_front: bring Kiosk Satellite to the front
ks_front() { S am start -n $KS/.MainActivity >/dev/null; }
# ks_restart: am force-stop is ignored for Kiosk Satellite (device owner + accessibility service);
# kill -9 and let its crash self-heal restart it (~10 s), then make sure it is in front
ks_restart() {
  local old p i; old=$(S pidof $KS); [ -n "$old" ] && S "kill -9 $old"
  for i in $(seq 1 15); do sleep 2; p=$(S pidof $KS); [ -n "$p" ] && [ "$p" != "$old" ] && break; done
  ks_front; sleep 20
  S dumpsys activity activities | grep -q "topResumedActivity=.*$KS" || { ks_front; sleep 5; }
}
# ks_set <setting> <value> [<setting> <value> ...]: change settings through its adb provisioning
# intent (editing the prefs file does not work: the app rewrites the whole file), then restart it
ks_set() {
  local json="" sep=""
  while [ $# -ge 2 ]; do json="$json$sep\"$1\":$2"; sep=","; shift 2; done
  S am start -n $KS/.ProvisionActivity --es ks.provision "'{$json}'" >/dev/null; sleep 5
  ks_restart
}
# ks_set_restore <setting> <value>: like ks_set, and put the current value back on exit
ks_set_restore() {
  local old; old=$(ks_get "$1")
  ks_set "$1" "$2"
  [ -n "$old" ] && on_exit "ks_set $1 $old"
  return 0
}
# ks_play_settings: open Kiosk Satellite's settings with an edge swipe and fling the list 5 times
ks_play_settings() {
  local i
  S input swipe 2 640 500 640 300; sleep 3
  for i in 1 2 3 4 5; do S input swipe 160 1100 160 250 200; sleep 1.5; S input swipe 160 250 160 1100 200; sleep 1.5; done
  S input keyevent KEYCODE_BACK; sleep 2
}
# ks_play_dashboard: idle, open the second dashboard view, scroll it, back, pull-down (800x1280 portrait)
ks_play_dashboard() {
  local i
  sleep 8
  S input tap 641 452; sleep 3
  for i in 1 2 3; do S input swipe 400 1000 400 300 250; sleep 1; S input swipe 400 300 400 1000 250; sleep 1; done
  S input keyevent KEYCODE_BACK; sleep 3
  for i in 1 2; do S input swipe 400 200 400 900 300; sleep 2; done
  sleep 3
}
