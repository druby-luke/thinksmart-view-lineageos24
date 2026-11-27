#!/usr/bin/env bash
# A/B run for hardware composition (docs/07-hwc-composition.md): 3x jank-test + launch-test on the booted build,
# with GPU time-in-state (devfreq trans_stat), drm_hwcomposer composition stats and temperatures.
# Night Light must be OFF (with vendor.hwc.drm.ctm=GPU it forces GPU composition). Needs root adb.
# Usage: ANDROID_SERIAL=... tools/ab-hwc.sh <label>   -> tests/reports/ab-hwc/<label>/{run.txt,summary.env}
set -u
L="${1:?label}"; P="$(cd "$(dirname "$0")/.." && pwd)"; T="$P/tools"
[ -f "$T/local.env" ] && . "$T/local.env"; export ANDROID_SERIAL
O="$P/tests/reports/ab-hwc/$L"; mkdir -p "$O"; R="$O/run.txt"; E="$O/summary.env"; : > "$R"; : > "$E"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
put() { echo "$1=$2" >> "$E"; printf '  %-24s %s\n' "$1" "$2"; }
gpu_ms() { S cat /sys/class/devfreq/1c00000.gpu/trans_stat | awk '/^[ *]+[0-9]+:/{gsub(/[*:]/,"",$1); print $1, $NF}'; }
temps() { S 'for z in /sys/class/thermal/thermal_zone*; do echo "$(cat $z/type) $(cat $z/temp)"; done'; }

adb root >/dev/null 2>&1; adb wait-for-device
[ "$(S settings get secure night_display_activated)" = 1 ] && { echo "Night Light is ON: switch it off first"; exit 1; }
{ echo "label=$L date=$(date -Is)"; echo "build=$(S getprop ro.build.date)"; echo "ctm=$(S getprop vendor.hwc.drm.ctm) scale_with_gpu=$(S getprop vendor.hwc.drm.scale_with_gpu)"; } | tee -a "$R"
SSP0=$(S pidof system_server)

S input keyevent KEYCODE_WAKEUP; S input keyevent KEYCODE_HOME; sleep 3
S dumpsys SurfaceFlinger >/dev/null               # reset the HWC "since last dumpsys request" counters
gpu_ms > "$O/gpu0.txt"; temps > "$O/temp0.txt"; t0=$(date +%s)
for i in 1 2 3; do "$T/jank-test.sh" "$L-$i" | tee -a "$R"; done
gpu_ms > "$O/gpu1.txt"; temps > "$O/temp1.txt"; t1=$(date +%s)
S dumpsys SurfaceFlinger | sed -n '/Statistics since last dumpsys request/,/Composition efficiency/p' | tee -a "$R" > "$O/hwc.txt"
"$T/launch-test.sh" | tee -a "$R" > "$O/launch.txt"
SSP1=$(S pidof system_server)

# jank: median of 3 runs per package
for p in settings launcher3; do
  n=${p%3}
  for k in "Janky frames" "50th percentile" "90th percentile"; do
    v=$(grep "android.$p: $k" "$R" | grep -oE '\(([0-9.]+)%|[0-9]+ms' | tr -d '(%ms' | sort -n | sed -n 2p)
    case "$k" in "Janky frames") put "jank_${n}_pct" "$v";; "50th percentile") put "${n}_p50_ms" "$v";; *) put "${n}_p90_ms" "$v";; esac
  done
done
# GPU: share of time and average clock over the jank runs
join <(sort -k1,1 "$O/gpu0.txt") <(sort -k1,1 "$O/gpu1.txt") | awk '{d=$3-$2; tot+=d; w+=d*$1/1e6; if($1>=400000000) hi+=d; if($1<=133300000) lo+=d}
  END{printf "gpu_avg_mhz=%.0f\ngpu_hi_pct=%.1f\ngpu_lo_pct=%.1f\n", w/tot, 100*hi/tot, 100*lo/tot}' | while IFS== read -r k v; do put "$k" "$v"; done
put hwc_efficiency "$(awk '/Composition efficiency/{print $3}' "$O/hwc.txt")"
put hwc_flattened "$(awk '/Flattened frames/{print $3}' "$O/hwc.txt")"
put hwc_failed_test "$(awk '/Failed to test commit/{print $NF}' "$O/hwc.txt")"
put hwc_frames "$(awk '/Total frames count/{print $NF}' "$O/hwc.txt")"
put gpu_temp_end "$(awk '/gpu-thermal/{print $2/1000}' "$O/temp1.txt")"
put cpu_temp_max_end "$(awk '/cpu/{if($2>m)m=$2} END{print m/1000}' "$O/temp1.txt")"
put launch_settings_ms "$(awk '/^com.android.settings/{print $2}' "$O/launch.txt")"
put launch_glimpse_ms "$(awk '/^org.lineageos.glimpse/{print $2}' "$O/launch.txt")"
put duration_s $((t1 - t0))
[ "$SSP0" = "$SSP1" ] && put system_server_stable 1 || put system_server_stable 0
echo "summary: $E"
