#!/usr/bin/env bash
# Collect comparable performance numbers from a booted ThinkSmart into <outdir>/metrics.env (KEY=VALUE).
# Uses jank-test.sh and launch-test.sh; adds boot time, memory and idle interrupt rate.
# Usage: ANDROID_SERIAL=... tools/metrics.sh <outdir>
set -u
OUT="${1:?outdir}"; mkdir -p "$OUT/raw"; M="$OUT/metrics.env"; T="$(dirname "$0")"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
put() { echo "$1=$2" >> "$M"; printf '  %-22s %s\n' "$1" "$2"; }

# boot: uptime (ms) when the boot animation ended / screen enabled, from the events log
BOOT=$(S logcat -d -b events | grep boot_progress_enable_screen | tail -1 | grep -oE '[0-9]+\]?$' | tr -d ']')
[ -n "$BOOT" ] && put boot_s "$(awk -v b="$BOOT" 'BEGIN{printf "%.1f", b/1000}')"

# idle: screen on, untouched, 20 s: interrupts/s and CPU busy %
S input keyevent KEYCODE_WAKEUP; S input keyevent KEYCODE_HOME; sleep 5
read -r i1 c1 < <(S "awk 'NR>1{for(i=2;i<=NF;i++) if(\$i~/^[0-9]+\$/) s+=\$i} END{printf \"%d \", s}' /proc/interrupts; awk '/^cpu /{print \$2+\$3+\$4+\$7+\$8, \$5}' /proc/stat")
read -r b1 id1 <<< "$c1"
sleep 20
read -r i2 c2 < <(S "awk 'NR>1{for(i=2;i<=NF;i++) if(\$i~/^[0-9]+\$/) s+=\$i} END{printf \"%d \", s}' /proc/interrupts; awk '/^cpu /{print \$2+\$3+\$4+\$7+\$8, \$5}' /proc/stat")
read -r b2 id2 <<< "$c2"
put idle_irq_per_s $(( (i2 - i1) / 20 ))
put idle_cpu_pct "$(awk -v b=$((b2-b1)) -v i=$((id2-id1)) 'BEGIN{printf "%.1f", ((b+i)>0 ? 100*b/(b+i) : 0)}')"

# memory
put mem_available_mb "$(S "awk '/MemAvailable/{print int(\$2/1024)}' /proc/meminfo")"
SS=$(S dumpsys meminfo -s system_server 2>/dev/null | awk '/TOTAL PSS:|TOTAL:/{print int($3/1024); exit}')
[ -n "$SS" ] && put system_server_pss_mb "$SS"

# smoothness (jank-test) and cold app start (launch-test)
"$T/jank-test.sh" "$(basename "$OUT")" | tee "$OUT/raw/jank.txt"
for p in settings launcher3; do
  J=$(grep "android.$p: Janky frames" "$OUT/raw/jank.txt" | grep -oE '\(([0-9.]+)%' | tr -d '(%')
  P=$(grep "android.$p: 50th percentile" "$OUT/raw/jank.txt" | grep -oE '[0-9]+ms' | tr -d ms)
  P9=$(grep "android.$p: 90th percentile" "$OUT/raw/jank.txt" | grep -oE '[0-9]+ms' | tr -d ms)
  F=$(grep "android.$p: Total frames rendered" "$OUT/raw/jank.txt" | grep -oE '[0-9]+$')
  [ "${F:-0}" -lt 20 ] && { echo "  ($p: only ${F:-0} frames rendered, not measured)"; continue; }
  n=${p%3}; [ -n "$J" ] && put "jank_${n}_pct" "$J"; [ -n "$P" ] && put "${n}_p50_ms" "$P"; [ -n "$P9" ] && put "${n}_p90_ms" "$P9"
done
"$T/launch-test.sh" | tee "$OUT/raw/launch.txt"
put launch_settings_ms "$(awk '/^com.android.settings/{print $2}' "$OUT/raw/launch.txt")"
put launch_glimpse_ms "$(awk '/^org.lineageos.glimpse/{print $2}' "$OUT/raw/launch.txt")"
