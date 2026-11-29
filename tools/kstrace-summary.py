#!/usr/bin/env python3
"""Summarise a tools/kstrace.sh trace: CPU time per Kiosk Satellite thread, GPU work, frequencies."""
import sys
from perfetto.trace_processor import TraceProcessor

tp = TraceProcessor(trace=sys.argv[1])
q = lambda s: list(tp.query(s))

span = q("select (max(ts) - min(ts)) / 1e9 as s from sched")[0].s
print(f"trace span {span:.1f} s")

print("\nKS threads by CPU time (ms), with share of time on big/any core:")
for r in q("""
  select t.name as name, count(*) as n, sum(s.dur) / 1e6 as ms
  from sched s join thread t using(utid) join process p using(upid)
  where p.name like 'me.jxl.kiosk_satellite%' and s.dur > 0
  group by t.name order by ms desc limit 12"""):
    print(f"  {r.name or '?':24s} {r.ms:9.1f} ms  {r.n:6d} slices")

tot = q("""select sum(s.dur) / 1e6 as ms from sched s join thread t using(utid) join process p using(upid)
           where p.name like 'me.jxl.kiosk_satellite%'""")[0].ms or 0
sf = q("""select sum(s.dur) / 1e6 as ms from sched s join thread t using(utid) join process p using(upid)
          where p.name like '%surfaceflinger%'""")[0].ms or 0
print(f"\nKS process total CPU {tot:.0f} ms, surfaceflinger {sf:.0f} ms")

# GPU: msm submits per process and busy time from submit -> retire
ev = q("select name, count(*) as n from ftrace_event where name like 'msm_gpu%' or name like 'drm_sched%' group by name")
print("\nGPU ftrace events:", ", ".join(f"{r.name}={r.n}" for r in ev) or "none")
busy = q("""
  with r as (select ts, name, arg_set_id from ftrace_event where name in ('msm_gpu_submit_flush','msm_gpu_submit_retired'))
  select count(*) as n from r""")
for r in q("""
  select a.display_value as v, count(*) as n from ftrace_event e join args a using(arg_set_id)
  where e.name = 'msm_gpu_submit_retired' and a.key like '%elapsed%' group by 1 order by 2 desc limit 1"""):
    pass
# elapsed (GPU ticks) of retired submits, if the event carries it
el = q("""select e.ts as ts, a.int_value as v from ftrace_event e join args a using(arg_set_id)
          where e.name = 'msm_gpu_submit_retired' and a.key = 'args.elapsed'""")
if el:
    vals = sorted(x.v for x in el)
    tot_el = sum(vals)
    print(f"retired submits {len(vals)}, GPU elapsed sum {tot_el / 19.2e3:.0f} ms (19.2 MHz ticks), "
          f"median {vals[len(vals)//2] / 19.2:.0f} us, p90 {vals[int(len(vals)*0.9)] / 19.2:.0f} us, "
          f"max {vals[-1] / 19.2e3:.1f} ms")
    print(f"GPU busy ~{100 * tot_el / 19.2e6 / span:.0f} % of trace span")

print("\nGPU devfreq residency (MHz: s):")
fr = q("""select ts, cast(a.int_value as int) as f from ftrace_event e join args a using(arg_set_id)
          where e.name = 'devfreq_frequency' and a.key = 'args.freq' order by ts""")
if fr:
    end = q("select max(ts) as t from sched")[0].t
    res = {}
    for i, x in enumerate(fr):
        nxt = fr[i + 1].ts if i + 1 < len(fr) else end
        res[x.f] = res.get(x.f, 0) + (nxt - x.ts) / 1e9
    print("  " + "  ".join(f"{k // 1000000}: {v:.1f}" for k, v in sorted(res.items())))
else:
    print("  no devfreq events")
