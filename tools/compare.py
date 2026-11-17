#!/usr/bin/env python3
"""Judge a test run: metrics.env against tests/thresholds.conf and against the previous run.

Usage: tools/compare.py <run-dir> [--prev <run-dir>]
  Without --prev, the newest other directory in tests/reports/ that has a metrics.env is used.
Writes <run-dir>/verdict.md, prints it, exit code 1 if any FAIL.
"""
import sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
NOISE = {"_pct": 4.0, "_p90_ms": 10.0, "_ms": 3.0, "boot_s": 5.0, "_mb": 30.0, "_per_s": 50.0}  # absolute change ignored below this


def load_env(p):
    d = {}
    for line in pathlib.Path(p).read_text().splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            try:
                d[k.strip()] = float(v)
            except ValueError:
                pass
    return d


def load_thresholds():
    t = {}
    for line in (ROOT / "tests/thresholds.conf").read_text().splitlines():
        f = line.split()
        if len(f) == 4 and not line.startswith("#"):
            t[f[0]] = (f[1], None if f[2] == "-" else float(f[2]), None if f[3] == "-" else float(f[3]))
    return t


def noise(k):
    return next((v for s, v in NOISE.items() if k.endswith(s) or k == s), 0.5)


def fmt(v):
    return "" if v is None else (str(int(v)) if float(v).is_integer() else f"{v:g}")


def main():
    args = sys.argv[1:]
    run = pathlib.Path(args[0]).resolve()
    prev = pathlib.Path(args[args.index("--prev") + 1]).resolve() if "--prev" in args else None
    if prev is None:
        cands = sorted((p.parent for p in (ROOT / "tests/reports").glob("*/metrics.env") if p.parent != run),
                       key=lambda p: p.stat().st_mtime)
        prev = cands[-1] if cands else None
    cur, old, th = load_env(run / "metrics.env"), (load_env(prev / "metrics.env") if prev else {}), load_thresholds()

    rows, worst = [], 0
    rank = {"PASS": 0, "WARN": 1, "FAIL": 2}
    for k in sorted(set(cur) | set(th), key=lambda k: list(th).index(k) if k in th else 999):
        if k not in cur:
            if k in th:
                rows.append((k, "missing", fmt(old.get(k)), "", "INFO", "not measured (e.g. boot_s needs a fresh boot)"))
            continue
        v = cur[k]
        d, w, f = th.get(k, ("max", None, None))
        bad = (lambda lim: lim is not None and (v > lim if d == "max" else v < lim))
        verdict, why = "PASS", ""
        if bad(f):
            verdict, why = "FAIL", f"limit {fmt(f)}"
        elif bad(w):
            verdict, why = "WARN", f"above {fmt(w)}" if d == "max" else f"below {fmt(w)}"
        p = old.get(k)
        if p is not None and verdict == "PASS" and not k.endswith("_known"):
            worse = (v - p) if d == "max" else (p - v)
            if worse > noise(k) and (p == 0 or worse / abs(p) > 0.20):
                verdict, why = "WARN", "regression vs previous"
        worst = max(worst, rank[verdict])
        lim = "/".join(x for x in (fmt(w), fmt(f)) if x) or ""
        rows.append((k, fmt(v), fmt(p), lim, verdict, why))

    overall = ["PASS", "WARN", "FAIL"][worst]
    out = [f"# Verdict: **{overall}**", "",
           f"- run: `{run.name}`", f"- compared with: `{prev.name if prev else 'none'}`", "",
           "| metric | now | previous | warn/fail | verdict | note |", "|---|---|---|---|---|---|"]
    out += [f"| {r[0]} | {r[1]} | {r[2]} | {r[3]} | {r[4]} | {r[5]} |" for r in rows]
    text = "\n".join(out) + "\n"
    (run / "verdict.md").write_text(text)
    print(text)
    sys.exit(1 if overall == "FAIL" else 0)


if __name__ == "__main__":
    main()
