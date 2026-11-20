#!/usr/bin/env bash
# Scan a booted ThinkSmart for hidden problems since this boot: SELinux denials, native crashes,
# app crashes/ANRs, kernel warnings, previous-boot panic records in pstore, crashing init services.
# Usage: ANDROID_SERIAL=... tools/health-scan.sh <outdir>      (needs adb root; userdebug)
# Writes <outdir>/health.txt (details) and appends KEY=VALUE lines to <outdir>/metrics.env
set -u
OUT="${1:?outdir}"; mkdir -p "$OUT/raw"; M="$OUT/metrics.env"; H="$OUT/health.txt"; : > "$H"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
adb root >/dev/null 2>&1; sleep 2; adb wait-for-device
[ "$(S id -u)" = 0 ] || { echo "health-scan: adb root not available"; exit 1; }
put() { echo "$1=$2" >> "$M"; printf '  %-22s %s\n' "$1" "$2"; }
sec() { echo; echo "## $1"; } >> "$H"

S logcat -d -b all > "$OUT/raw/logcat-all.txt"
S dmesg > "$OUT/raw/dmesg-health.txt"
BTIME=$(S "awk '/^btime/{print \$2}' /proc/stat")

# SELinux denials: unique (scontext tcontext tclass perm) signatures
grep -h 'avc:  *denied' "$OUT/raw/logcat-all.txt" "$OUT/raw/dmesg-health.txt" \
 | sed -E 's/.*denied +\{ ([^}]*) \}.*scontext=u:r:([^:]*):.*tcontext=u:(object_r|r):([^:]*):.*tclass=([a-z_0-9]+).*/\2 -> \4 : \5 { \1}/' \
 | grep -- '->' | sort | uniq -c | sort -rn > "$OUT/raw/avc.txt"
# known, accepted findings (tests/health-known.txt) are listed but not counted
KNOWN="$(dirname "$0")/../tests/health-known.txt"
known() { grep -v '^#' "$KNOWN" 2>/dev/null | sed -n "s/^$1: //p"; }
NEWAVC=$(sed -E 's/^ *[0-9]+ //' "$OUT/raw/avc.txt" | grep -vxF -f <(known avc; echo '#none#'))
sec "SELinux denials (count  source -> target : class {perms})"; cat "$OUT/raw/avc.txt" >> "$H"
sec "NEW SELinux denials (not in tests/health-known.txt)"; echo "$NEWAVC" >> "$H"
put avc_unique "$(echo "$NEWAVC" | grep -c .)"
put avc_known "$(( $(wc -l < "$OUT/raw/avc.txt") - $(echo "$NEWAVC" | grep -c .) ))"

# native crashes / app crashes / ANRs during this boot
NT=$(S "for f in /data/tombstones/tombstone_*; do [ -f \"\$f\" ] && [ \$(stat -c %Y \"\$f\") -ge $BTIME ] && echo \$f; done" | grep -c tombstone)
put tombstones "$NT"
FATAL=$(grep -c 'FATAL EXCEPTION' "$OUT/raw/logcat-all.txt"); put app_crashes "$FATAL"
SIG=$(grep -c 'Fatal signal' "$OUT/raw/logcat-all.txt"); put native_crash_signals "$SIG"
ANR=$(grep -cE 'ANR in ' "$OUT/raw/logcat-all.txt"); put anrs "$ANR"
sec "Crashes / ANRs (first lines)"
grep -E -A3 'FATAL EXCEPTION|Fatal signal|ANR in ' "$OUT/raw/logcat-all.txt" | head -60 >> "$H"

# kernel warnings
KW=$(grep -cE 'WARNING: |BUG: |Oops|Unable to handle|Internal error|soft lockup|hung_task|rcu.*stall' "$OUT/raw/dmesg-health.txt")
put kernel_warnings "$KW"
sec "Kernel warnings"; grep -E -A2 'WARNING: |BUG: |Oops|Unable to handle|Internal error|soft lockup|hung_task|rcu.*stall' "$OUT/raw/dmesg-health.txt" | head -40 >> "$H"

# previous boot left a panic record?
PS=$(S ls /sys/fs/pstore); PANIC=$(echo "$PS" | grep -c '^dmesg-ramoops')
put pstore_panic_records "$PANIC"
sec "pstore"; echo "$PS" >> "$H"
[ "$PANIC" -gt 0 ] && S 'cat /sys/fs/pstore/dmesg-ramoops-*' > "$OUT/raw/pstore-dmesg.txt"

# init services that crashed or are restarting
SVC=$(grep -hE "init: (Service|service) '[^']+' .*(killed by signal|exited with status [1-9])" "$OUT/raw/dmesg-health.txt" "$OUT/raw/logcat-all.txt" \
      | sed -E "s/.*[Ss]ervice '([^']+)'.*/\1/" | sort | uniq -c | sort -rn)
NEWSVC=$(echo "$SVC" | sed -E 's/^ *[0-9]+ //' | grep -vxF -f <(known svc; echo '#none#'))
put service_crashes "$(echo "$NEWSVC" | grep -c .)"
sec "init services that exited abnormally (count name)"; echo "$SVC" >> "$H"
REST=$(S getprop | grep -E 'init\.svc\..*\[restarting\]' | tr '\n' ' ')
put services_restarting "$(echo "$REST" | grep -o 'init.svc' | wc -l)"
[ -n "$REST" ] && { sec "restarting now"; echo "$REST" >> "$H"; }

# our own daemon must be running
put tsv_buttons_running "$([ "$(S getprop init.svc.vendor.tsv-buttons)" = running ] && echo 1 || echo 0)"
# CPU power collapse disabled at boot (init.thinksmart.rc): expect 8 of 8 cores
put idle_latency_launch_hint "$(S "grep -A2 '\"PowerHint\": \"LAUNCH\"' /vendor/etc/powerhint.json" | grep -c CPUIdleLatency)"   # LAUNCH holds the CPU idle-latency limit (PR #7)
put cpuidle_collapse_off "$(S 'cat /sys/devices/system/cpu/cpu*/cpuidle/state1/disable' | grep -c '^1$')"   # info only: power collapse stays on now
echo "health details: $H"
