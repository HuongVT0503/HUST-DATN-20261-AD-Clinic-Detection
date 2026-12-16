import re, csv, argparse
ap = argparse.ArgumentParser()
ap.add_argument("infile"); ap.add_argument("outfile")
ap.add_argument("--variant", action="store_true")
args = ap.parse_args()
with open(args.infile, "rb") as f:
    raw = f.read()
if raw.startswith(b'\xff\xfe'):
    text = raw.decode("utf-16-le", errors="replace")
elif raw.startswith(b'\xfe\xff'):
    text = raw.decode("utf-16-be", errors="replace")
elif raw.startswith(b'\xef\xbb\xbf'):
    text = raw.decode("utf-8-sig", errors="replace")
else:
    text = raw.decode("latin-1", errors="replace")
lines = text.splitlines()
label_re = re.compile(r'^([A-Za-z0-9_]+)_(BatDau|KetThuc)\s*$')
ts_re = re.compile(r'(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2})\.(\d+)')
rows = []
for i, line in enumerate(lines):
    m = label_re.match(line.strip())
    if not m:
        continue
    base, bk = m.group(1), m.group(2)
    phase = "START" if bk == "BatDau" else "END"
    ts = None
    for j in range(i+1, min(i+15, len(lines))):
        tm = ts_re.search(lines[j])
        if tm:
            frac = tm.group(3)[:6].ljust(6, '0')
            ts = f"{tm.group(1)}T{tm.group(2)}.{frac}+00:00"
            break
    if not ts:
        continue
    if args.variant:
        tags = ["SC3-VAR-AUDITFIRST"]
    else:
        nums = re.findall(r'P(\d+)', base)
        tags = [f"SC3-P{n}" for n in nums] if nums else [f"SC3-{base}"]
    for t in tags:
        rows.append((ts, t, phase))
with open(args.outfile, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["timestamp", "scenario", "phase"])
    w.writerows(rows)
print(f"Wrote {len(rows)} rows to {args.outfile}")
