#!/usr/bin/env bash
# One command per build: build on the build host (tools/remote.sh) -> update image set -> EDL (no buttons) -> flash + readback
# verify -> wait for boot -> hwtest + health scan + metrics -> verdict against limits and the previous run.
#
# Usage: tools/build-test.sh <tag> [--skip-build] [--skip-flash] [--targets "m targets"]
#   --skip-build   image set flash-images-<tag> already exists on the desktop (or locally in flash/)
#   --skip-flash   only test the build that is running on the device now
# Keeps user data (update set: boot/system/vendor only). Needs: device booted with root adb (userdebug),
# build host reachable. Settings: ANDROID_SERIAL, TSV_HOST/TSV_KEY/TSV_RROOT (remote.sh), optional TSV_LOADER/TSV_EDL.
# Report: tests/reports/<date>-<tag>/{report.md,health.txt,metrics.env,verdict.md}
set -uo pipefail
TAG="${1:?usage: build-test.sh <tag> [--skip-build] [--skip-flash]}"; shift
BUILD=1; FLASH=1; TARGETS="bootimage recoveryimage systemimage vendorimage"
while [ $# -gt 0 ]; do case "$1" in
  --skip-build) BUILD=0;; --skip-flash) FLASH=0;; --targets) TARGETS="$2"; shift;;
  *) echo "unknown arg $1"; exit 2;; esac; shift; done
P="$(cd "$(dirname "$0")/.." && pwd)"; T="$P/tools"
[ -f "$T/local.env" ] && . "$T/local.env"     # your own settings (gitignored), see tools/local.env.example
: "${ANDROID_SERIAL:?set ANDROID_SERIAL to the ThinkSmart serial (adb devices)}"; export ANDROID_SERIAL
SET="$P/flash/flash-images-$TAG"
L="${TSV_LOADER:-$HOME/ThinkSmartView/image/prog_emmc_firehose_8953_ddr.mbn}"
EDL=(${TSV_EDL:-$HOME/edl-venv/bin/python $HOME/edl/edl.py} "--loader=$L")
if [ $BUILD = 1 ] || [ ! -f "$SET/SHA256SUMS" ]; then
  HOST=${TSV_HOST:?set TSV_HOST=user@buildhost}; KEY=${TSV_KEY:-$HOME/.ssh/id_ed25519}; RROOT=${TSV_RROOT:?set TSV_RROOT}
  export TSV_HOST TSV_KEY TSV_RROOT
fi
step() { echo; echo "######## $* ($(date +%T))"; }
die() { echo "STOPPED: $*"; exit 1; }
wait_for() { local t=$1; shift; for ((i=0; i<t; i+=2)); do "$@" && return 0; sleep 2; done; return 1; }

if [ $BUILD = 1 ]; then
  step "build $TAG on the build host: $TARGETS"
  "$T/remote.sh" "source build/envsetup.sh >/dev/null && lunch lineage_thinksmart cp2a userdebug >/dev/null && m -j8 $TARGETS > /work/$TAG.log 2>&1; e=\$?; tail -3 /work/$TAG.log; exit \$e" \
    || die "build failed, see $RROOT/work/$TAG.log on the build host"
  "$T/remote.sh" "bash /work/tools/make-flash-images.sh $TAG update" | tail -3 || die "image set failed"
fi

if [ $FLASH = 1 ]; then
  if [ ! -f "$SET/SHA256SUMS" ]; then
    step "fetch image set"
    rsync -a -e "ssh -i $KEY -o BatchMode=yes" "$HOST:$RROOT/work/flash-images-$TAG/" "$SET/" || die "rsync failed"
  fi
  (cd "$SET" && sha256sum -c --quiet SHA256SUMS) || die "image set hash mismatch"
  [ -f "$SET/userdata-wipe.img" ] && die "$SET is a CLEAN set (would erase data); this pipeline only flashes update sets"

  step "into EDL via lk2nd (no buttons)"
  adb get-state >/dev/null 2>&1 || die "device not on adb"
  adb reboot bootloader
  wait_for 90 sh -c 'fastboot devices | grep -q fastboot' || die "lk2nd fastboot did not appear (power cycle, then choose EDL in the lk2nd menu)"
  [ "$(fastboot devices | grep -c fastboot)" = 1 ] || die "more than one fastboot device"
  fastboot oem reboot-edl       # never interrupt this
  wait_for 60 sh -c 'lsusb | grep -q 05c6:9008' || die "no EDL (05c6:9008) after reboot-edl"

  step "flash + readback verify"
  "$T/flash-clean.sh" "$SET" | tee "$SET/flash-summary.txt"
  grep -q '^VERIFY OK' "$SET/flash-summary.txt" || die "verify failed: device stays in EDL, do NOT reboot; reflash or restore"
  "${EDL[@]}" reset >/dev/null 2>&1

  step "waiting for boot"
  wait_for 360 sh -c '[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d "\r")" = 1 ]' \
    || die "no boot_completed after 6 min. Recovery: lk2nd menu -> EDL, then flash-clean.sh the previous set"
  echo "booted; settling 180 s (post-update dexopt, first-boot jobs)"; sleep 180
fi

step "hardware test"
adb root >/dev/null 2>&1; sleep 2; adb wait-for-device
HWLOG=$(mktemp); "$T/hwtest.sh" "$TAG" 2>&1 | tee "$HWLOG"; HW=$(cat "$HWLOG"); rm -f "$HWLOG"
RUN=$(echo "$HW" | sed -n 's/^report: //p' | xargs dirname)
[ -d "$RUN" ] || die "hwtest produced no report"
: > "$RUN/metrics.env"
echo "hwtest_fail=$(echo "$HW" | grep -oE 'FAIL=[0-9]+' | cut -d= -f2)" >> "$RUN/metrics.env"
[ -f "$SET/DEVICE-COMMIT" ] && cp "$SET/DEVICE-COMMIT" "$RUN/"

step "health scan"; "$T/health-scan.sh" "$RUN"
step "buttons (injected)"; "$T/button-test.sh" "$RUN"
step "performance";  "$T/metrics.sh" "$RUN"
step "verdict";      "$T/compare.py" "$RUN"; rc=$?
echo "run dir: $RUN"
exit $rc
