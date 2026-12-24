"""
Chuyen log output cua sqlcmd (cac khoi PRINT '<Nhan>_BatDau' / <timestamp> / '<Nhan>_KetThuc')
thanh CSV 'timestamp,scenario,phase' ma label_alerts_from_ground_truth.py doc duoc.

Tu dong nhan dien encoding qua BOM (UTF-8 BOM, UTF-16LE BOM, UTF-16BE BOM, hoac khong BOM/latin-1)
vi cac log nay duoc Windows/PowerShell/sqlcmd ghi ra o nhieu encoding khac nhau tuy cach redirect
(Tee-Object -Encoding utf8 ra UTF-8+BOM; `> file` mac dinh PowerShell cu ra UTF-16+BOM).

Vi du nhan trong file: "P3_BatDau" / "P2_P4_BatDau" (chay song song nhieu pha) / "VARIANT_BatDau".

Dung:
  python3 convert_sqlcmd_gt_log.py ground_truth_sql.log ground_truth_sql.csv
  python3 convert_sqlcmd_gt_log.py ground_truth_variant.log ground_truth_variant.csv --variant

--variant: dung cho bien the SC3 "tat audit truoc", giu 2 pha con rieng:
  VARIANT_P2 -> SC3-VAR-P2 (them role) ; VARIANT_AUDITOFF -> SC3-VAR-AUDITOFF (tat audit).
  Nhan "VARIANT" tron (ban cu, khong pha con) -> SC3-VAR-AUDITFIRST (tuong thich nguoc).
"""
import re
import csv
import argparse

LABEL_RE = re.compile(r'^([A-Za-z0-9_]+)_(BatDau|KetThuc)\s*$')
TS_RE = re.compile(r'(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2})\.(\d+)')


def load_text(path):
    with open(path, "rb") as f:
        raw = f.read()
    if raw.startswith(b'\xff\xfe'):
        text = raw.decode("utf-16-le", errors="replace")
    elif raw.startswith(b'\xfe\xff'):
        text = raw.decode("utf-16-be", errors="replace")
    elif raw.startswith(b'\xef\xbb\xbf'):
        text = raw.decode("utf-8-sig", errors="replace")
    else:
        # Khong co BOM. PowerShell 5.1 Out-File/Tee-Object -Append vao file 0 byte da ton tai
        # thuong ra UTF-16LE khong BOM -> neu decode latin-1 se de lai byte \x00 xen giua moi ky tu,
        # regex khong khop dong nao va xuat ra 0 dong. Phat hien UTF-16 khong BOM qua ty le byte NUL.
        sample = raw[:4096]
        if sample and sample.count(0) > len(sample) * 0.25:
            nul_odd = sum(1 for i in range(1, len(sample), 2) if sample[i] == 0)   # UTF-16LE: NUL o byte le
            nul_even = sum(1 for i in range(0, len(sample), 2) if sample[i] == 0)  # UTF-16BE: NUL o byte chan
            text = raw.decode("utf-16-le" if nul_odd >= nul_even else "utf-16-be", errors="replace")
        else:
            text = raw.decode("latin-1", errors="replace")  # ASCII/UTF-8 khong BOM
    return text.lstrip("\ufeff")  # decode() khong tu xoa BOM char cho utf-16, phai strip tay


def parse(path, variant):
    lines = load_text(path).splitlines()
    rows = []
    for i, line in enumerate(lines):
        m = LABEL_RE.match(line.strip())
        if not m:
            continue
        base, bk = m.group(1), m.group(2)
        phase = "START" if bk == "BatDau" else "END"
        ts = None
        for j in range(i + 1, min(i + 15, len(lines))):
            tm = TS_RE.search(lines[j])
            if tm:
                frac = tm.group(3)[:6].ljust(6, '0')
                ts = f"{tm.group(1)}T{tm.group(2)}.{frac}+00:00"
                break
        if not ts:
            continue
        if variant:
            # Giu nguyen pha con de phan biet lenh them-role vs tat-audit:
            #   VARIANT_P2 -> SC3-VAR-P2 ; VARIANT_AUDITOFF -> SC3-VAR-AUDITOFF ; VARIANT (cu) -> SC3-VAR-AUDITFIRST.
            ub = base.upper()
            if ub.startswith("VARIANT_"):
                sub = base[len("VARIANT_"):]
            elif ub == "VARIANT":
                sub = "AUDITFIRST"
            else:
                sub = base
            tags = [f"SC3-VAR-{sub or 'AUDITFIRST'}"]
        else:
            nums = re.findall(r'P(\d+[A-Za-z]?)', base)
            tags = [f"SC3-P{n}" for n in nums] if nums else [f"SC3-{base}"]
        for t in tags:
            rows.append((ts, t, phase))
    return rows


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("infile")
    ap.add_argument("outfile")
    ap.add_argument("--variant", action="store_true",
                     help="Bien the SC3 'tat audit truoc': tach 2 pha con VARIANT_P2->SC3-VAR-P2, VARIANT_AUDITOFF->SC3-VAR-AUDITOFF (nhan VARIANT tron cu -> SC3-VAR-AUDITFIRST)")
    args = ap.parse_args()
    rows = parse(args.infile, args.variant)
    with open(args.outfile, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["timestamp", "scenario", "phase"])
        w.writerows(rows)
    print(f"Wrote {len(rows)} rows to {args.outfile}")
