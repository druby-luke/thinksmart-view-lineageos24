#!/usr/bin/env bash
# Controlled MGLRU A/B: for each block a reboot (same start state), Kiosk Satellite running in the
# background (real-world case), then tools/memab.sh with THP madvise and MGLRU off or on.
# Usage: tools/lruab.sh <tag> [rounds per block] [block order, default "off on off on"]
# Output: tests/reports/memab/<tag>-b<N>-madvise-lru<mode>/ + tests/reports/memab/<tag>-lruab.txt
set -u
T="${1:?tag}"; N="${2:-3}"; ORDER="${3:-off on off on}"
P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
export TSVBENCH_RUNNER="${TSVBENCH_RUNNER:-$HOME/Projects/tsvbench-repo/tools/run-tsvbench.sh}"
KS=me.jxl.kiosk_satellite
L="$P/tests/reports/memab/$T-lruab.txt"; mkdir -p "$(dirname "$L")"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
say() { echo "$(date '+%F %T') $*" | tee -a "$L"; }
boot() { adb reboot; sleep 5; adb wait-for-device
  until [ "$(S getprop sys.boot_completed)" = 1 ]; do sleep 3; done
  adb root >/dev/null 2>&1; adb wait-for-device; sleep 90       # let boot-time jobs settle
  [ -n "$(S pidof $KS)" ] || { S am start -n $KS/.MainActivity >/dev/null; sleep 30; }; }
b=0
for mode in $ORDER; do
  b=$((b + 1)); say "block $b: reboot, MGLRU $mode"
  boot
  ks0=$(S pidof $KS); say "block $b: start MemAvailable $(S "awk '/MemAvailable/{print int(\$2/1024)}' /proc/meminfo") MB, Kiosk Satellite pid ${ks0:-none}"
  LRU=$mode "$P/tools/memab.sh" "$T-b$b" madvise "$N" > /dev/null 2>&1
  ks1=$(S pidof $KS)
  say "block $b: done, Kiosk Satellite $([ -n "$ks1" ] && [ "$ks1" = "$ks0" ] && echo survived || echo "killed/restarted (${ks0:-none} -> ${ks1:-none})")"
  grep -hE "^round" "$P/tests/reports/memab/$T-b$b-madvise-lru$mode/summary.txt" | cut -c1-200 | sed 's/^/    /' | tee -a "$L"
done
say "all blocks done"
