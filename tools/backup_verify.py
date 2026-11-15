#!/usr/bin/env python3
"""Verify an EDL full-eMMC dump.

usage: python3 -I tools/backup_verify.py <edl-backup-dir> [<compare-dir> ...]
  <edl-backup-dir> must contain gpt.txt (output of `edl printgpt`) and full-emmc.bin (`edl rf`).
  It carves every partition into <edl-backup-dir>/parts/<name>.img, writes parts/SHA256SUMS, and,
  for each <compare-dir> (e.g. the adb copy or an `edl rl` dir), compares files with the same name.
Partitions that are mounted read-write while Android runs (persist, misc, devinfo...) can legitimately
differ from an adb copy taken earlier. They are reported as DIFF-RW, not as an error.
"""
import hashlib, os, re, sys

RW_OK = {"persist", "misc", "devinfo", "modemst1", "modemst2", "keystore", "config", "oem", "fsc", "dip", "logdump", "DDR", "sec", "limits"}
src = sys.argv[1]
full = os.path.join(src, "full-emmc.bin")
parts = []
for line in open(os.path.join(src, "gpt.txt"), errors="replace"):
    m = re.match(r"^(\S+):\s+Offset 0x([0-9a-f]+), Length 0x([0-9a-f]+)", line.strip())
    if m:
        parts.append((m.group(1), int(m.group(2), 16), int(m.group(3), 16)))
size = os.path.getsize(full)
print(f"full image: {size} bytes ({size/2**30:.2f} GiB), {len(parts)} partitions in GPT")
end = max(o + l for _, o, l in parts)
assert size >= end, f"full image too small: {size} < last partition end {end}"
out = os.path.join(src, "parts"); os.makedirs(out, exist_ok=True)
sums = {}
with open(full, "rb") as f:
    for name, off, length in parts:
        f.seek(off); h = hashlib.sha256(); p = os.path.join(out, name + ".img")
        skip_write = name == "userdata"   # 4 GiB, stays inside full-emmc.bin only
        with (open(os.devnull, "wb") if skip_write else open(p, "wb")) as o:
            left = length
            while left:
                b = f.read(min(left, 8 << 20)); assert b, f"short read in {name}"
                h.update(b); o.write(b); left -= len(b)
        sums[name] = h.hexdigest()
with open(os.path.join(out, "SHA256SUMS"), "w") as s:
    for n, d in sums.items():
        s.write(f"{d}  {n}.img\n")
print(f"carved {len(sums)} partitions -> {out} (userdata hashed only)")

bad = 0
for cmpdir in sys.argv[2:]:
    print(f"\ncompare with {cmpdir}:")
    for fn in sorted(os.listdir(cmpdir)):
        name, ext = os.path.splitext(fn)
        if ext not in (".img", ".bin") or name not in sums:
            continue
        p = os.path.join(cmpdir, fn); d = hashlib.sha256(open(p, "rb").read() if os.path.getsize(p) < 1 << 31 else b"").hexdigest()
        if d == sums[name]:
            st = "MATCH"
        elif name in RW_OK:
            st = "DIFF-RW (rw partition, changed while running: expected)"
        else:
            st = "MISMATCH  <-- investigate"; bad += 1
        print(f"  {name:12s} {st}")
# sanity: important partitions must not be all-zero
with open(full, "rb") as f:
    for name, off, length in parts:
        if name in ("persist", "sbl1", "aboot", "tz", "rpm", "modem", "boot", "system", "vendor"):
            f.seek(off); b = f.read(min(length, 1 << 20))
            if not any(b):
                print(f"WARNING: {name} first MiB is all zero"); bad += 1
print("\nRESULT:", "OK" if bad == 0 else f"{bad} PROBLEM(S)")
sys.exit(1 if bad else 0)
