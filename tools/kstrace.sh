#!/usr/bin/env bash
# Perfetto trace of Kiosk Satellite while scrolling its settings list, in the renderer that is active now.
# Records scheduling (which thread runs where, how long), CPU/GPU frequency, msm GPU submits/retires and
# SurfaceFlinger/HWUI atrace, then summarises per-thread CPU time of the KS process and GPU busy time.
# Usage: tools/kstrace.sh <tag>   Output: tests/reports/ksab/trace-<tag>.pftrace + trace-<tag>.txt
# Needs the perfetto python package in ~/.cache/tsv-perfetto (python3 -m venv ...; pip install perfetto).
set -u
. "$(dirname "$0")/lib.sh"
T="${1:?tag}"; O="$TSV_P/tests/reports/ksab"; mkdir -p "$O"
adb_ready
# perfetto cannot read configs from /data/local/tmp itself: the config is piped in on stdin
cat > "$O/.kstrace.cfg" <<CFG
buffers { size_kb: 65536 fill_policy: RING_BUFFER }
data_sources { config { name: "linux.ftrace" ftrace_config {
  ftrace_events: "sched/sched_switch" ftrace_events: "sched/sched_wakeup" ftrace_events: "sched/sched_waking"
  ftrace_events: "power/cpu_frequency" ftrace_events: "power/cpu_idle" ftrace_events: "devfreq/devfreq_frequency"
  ftrace_events: "drm_msm_gpu/*" ftrace_events: "gpu_scheduler/*" ftrace_events: "dma_fence/dma_fence_signaled"
  atrace_categories: "gfx" atrace_categories: "view" atrace_categories: "input"
  atrace_apps: "$KS" buffer_size_kb: 16384 } } }
data_sources { config { name: "linux.process_stats" process_stats_config { scan_all_processes_on_start: true } } }
duration_ms: 30000
CFG
adb push "$O/.kstrace.cfg" /data/local/tmp/kstrace.cfg >/dev/null; rm -f "$O/.kstrace.cfg"
on_exit "S rm -f /data/misc/perfetto-traces/kstrace.pftrace /data/local/tmp/kstrace.cfg"
stayon; sleep 1
S "cat /data/local/tmp/kstrace.cfg | perfetto --txt -c - -o /data/misc/perfetto-traces/kstrace.pftrace --background" >/dev/null
sleep 2; ks_play_settings; sleep 10
adb pull /data/misc/perfetto-traces/kstrace.pftrace "$O/trace-$T.pftrace" >/dev/null
"$HOME/.cache/tsv-perfetto/bin/python" "$TSV_P/tools/kstrace-summary.py" "$O/trace-$T.pftrace" | tee "$O/trace-$T.txt"
