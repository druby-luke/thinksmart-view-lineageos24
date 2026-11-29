#!/usr/bin/env bash
# Memory A/B: runs the TsvBench "memory" scene under a given transparent-huge-page mode and records the
# SYSTEM side over adb: MemAvailable (sampled every second), /proc/vmstat deltas (reclaim, compaction, THP,
# swap), PSI memory pressure, kswapd CPU time, zram use and low-memory-killer kills.
# Usage: tools/memab.sh <tag> [always|madvise|never] [rounds] [extra runner args...]
#   e.g. tools/memab.sh build26 always 3 ; tools/memab.sh build26 madvise 3
#   MGLRU A/B (CONFIG_LRU_GEN kernels): LRU=on tools/memab.sh build27 madvise 2 ; LRU=off ...
# The THP mode is set at runtime only (back to the original mode at the end; a reboot also restores it).
# Output: tests/reports/memab/<tag>-<mode>/{round-N.txt,samples-N.csv,summary.txt}
set -u
T="${1:?tag}"; MODE="${2:-}"; N="${3:-3}"; shift $(( $# < 3 ? $# : 3 ))
P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
R="${TSVBENCH_RUNNER:-$HOME/Projects/thinksmart-release-staging/pr/tsvbench/run-tsvbench.sh}"
THP=/sys/kernel/mm/transparent_hugepage/enabled
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
adb root >/dev/null 2>&1; adb wait-for-device
ORIG=$(S cat $THP | grep -oE '\[[a-z]+\]' | tr -d '[]')
[ -n "$MODE" ] || MODE="$ORIG"
O="$P/tests/reports/memab/$T-$MODE${LRU:+-lru$LRU}"; mkdir -p "$O"
S "echo $MODE > $THP"; now=$(S cat $THP | grep -oE '\[[a-z]+\]' | tr -d '[]')
[ "$now" = "$MODE" ] || { echo "could not set THP mode $MODE (got $now)"; exit 1; }
# optional MGLRU switch (kernel needs CONFIG_LRU_GEN): LRU=on|off
LG=/sys/kernel/mm/lru_gen/enabled; LRU_ORIG=$(S cat $LG)
if [ -n "${LRU:-}" ]; then
  S "echo $([ "$LRU" = on ] && echo y || echo n) > $LG"
  echo "MGLRU $LRU: $LG = $(S cat $LG) (was $LRU_ORIG)"; fi
S svc power stayon true; S input keyevent KEYCODE_WAKEUP
VM='pgscan_kswapd|pgscan_direct|pgsteal_kswapd|pgsteal_direct|pswpin|pswpout|compact_stall|compact_fail|compact_success|thp_fault_alloc|thp_fault_fallback|thp_collapse_alloc|thp_split_page|allocstall_normal|allocstall_movable|workingset_refault_anon|workingset_refault_file'
vmstat() { S cat /proc/vmstat | grep -E "^($VM) "; }
# kernel threads are not found by pidof on Android: match /proc/*/comm instead
kswapd_ticks() { S 'for d in /proc/[0-9]*; do case "$(cat $d/comm 2>/dev/null)" in kswapd*) awk "{print \$14+\$15}" $d/stat;; esac; done' | awk '{s+=$1} END{print s+0}'; }
kills() { S logcat -b events -d | grep -cE 'am_kill|killinfo'; }
echo "tag=$T thp=$MODE (was $ORIG) rounds=$N  $(S getprop ro.build.date)" | tee "$O/summary.txt"
for i in $(seq 1 "$N"); do
  S 'echo 3 > /proc/sys/vm/drop_caches'; sleep 5          # same start state every round
  S logcat -b events -c
  v0=$(vmstat); k0=$(kswapd_ticks); p0=$(S cat /proc/pressure/memory)
  ( while :; do echo "$(date +%s),$(S "awk '/MemAvailable|SwapFree|SwapTotal/{printf \"%d,\", \$2/1024}' /proc/meminfo")"; sleep 1; done ) > "$O/samples-$i.csv" &
  SP=$!
  OUTDIR="$O" "$R" "memab-$T-$MODE-$i" --no-install --scenes memory "$@" > "$O/round-$i.txt" 2>&1
  kill $SP 2>/dev/null; wait $SP 2>/dev/null
  v1=$(vmstat); k1=$(kswapd_ticks); p1=$(S cat /proc/pressure/memory); kl=$(kills)
  memmin=$(cut -d, -f2 "$O/samples-$i.csv" | grep -E '^[0-9]+$' | sort -n | head -1)
  deltas=$(join <(echo "$v0" | sort) <(echo "$v1" | sort) | awk '{d=$3-$2; if (d) printf "%s=%d ", $1, d}')
  # PSI: microseconds in which some / all tasks stalled on memory during this round
  psi=$(printf '%s\n%s\n' "$p0" "$p1" | awk '{split($5,a,"="); t[$1]=(t[$1]=="" ? -a[2] : t[$1]+a[2])} END{printf "psi_some_ms=%d psi_full_ms=%d", t["some"]/1000, t["full"]/1000}')
  line="round $i: memavail_min=${memmin:-?}MB kswapd_cpu=$(( (k1 - k0) * 10 ))ms lmk_kills=$kl $psi $deltas"
  echo "$line" | tee -a "$O/summary.txt"
  grep -E '^memory|memory:' "$O/round-$i.txt" | head -3 | sed 's/^/    /' | tee -a "$O/summary.txt"
done
S "echo $ORIG > $THP"; S svc power stayon false
[ -n "${LRU:-}" ] && [ -n "$LRU_ORIG" ] && S "echo $LRU_ORIG > $LG"
echo "THP restored to $ORIG${LRU:+, MGLRU restored to $LRU_ORIG}" | tee -a "$O/summary.txt"
