#!/usr/bin/env bash
# Perfetto trace of Kiosk Satellite while scrolling its settings list, in the renderer that is active now.
# Records scheduling (which thread runs where, how long), CPU/GPU frequency, msm GPU submits/retires and
# SurfaceFlinger/HWUI atrace, then summarises per-thread CPU time of the KS process and GPU busy time.
# Usage: tools/kstrace.sh <tag>   Output: tests/reports/ksab/trace-<tag>.pftrace + trace-<tag>.txt
set -u
T="${1:?tag}"; P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
KS=me.jxl.kiosk_satellite; O="$P/tests/reports/ksab"; mkdir -p "$O"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
eval "$(sed -n '/^play_settings()/,/^}/p' "$P/tools/ksab.sh")"
cat > "$O/.kstrace.cfg" <<EOF
buffers { size_kb: 65536 fill_policy: RING_BUFFER }
data_sources { config { name: "linux.ftrace" ftrace_config {
  ftrace_events: "sched/sched_switch" ftrace_events: "sched/sched_wakeup" ftrace_events: "sched/sched_waking"
  ftrace_events: "power/cpu_frequency" ftrace_events: "power/cpu_idle" ftrace_events: "devfreq/devfreq_frequency"
  ftrace_events: "drm_msm_gpu/*" ftrace_events: "gpu_scheduler/*" ftrace_events: "dma_fence/dma_fence_signaled"
  atrace_categories: "gfx" atrace_categories: "view" atrace_categories: "input"
  atrace_apps: "$KS" buffer_size_kb: 16384 } } }
data_sources { config { name: "linux.process_stats" process_stats_config { scan_all_processes_on_start: true } } }
duration_ms: 30000
EOF
adb push "$O/.kstrace.cfg" /data/local/tmp/kstrace.cfg >/dev/null; rm -f "$O/.kstrace.cfg"
S svc power stayon true; S input keyevent KEYCODE_WAKEUP; sleep 1
S "cat /data/local/tmp/kstrace.cfg | perfetto --txt -c - -o /data/misc/perfetto-traces/kstrace.pftrace --background" >/dev/null
sleep 2; play_settings; sleep 10
adb pull /data/misc/perfetto-traces/kstrace.pftrace "$O/trace-$T.pftrace" >/dev/null
S rm -f /data/misc/perfetto-traces/kstrace.pftrace /data/local/tmp/kstrace.cfg; S svc power stayon false
"$HOME/.cache/tsv-perfetto/bin/python" "$P/tools/kstrace-summary.py" "$O/trace-$T.pftrace" | tee "$O/trace-$T.txt"
