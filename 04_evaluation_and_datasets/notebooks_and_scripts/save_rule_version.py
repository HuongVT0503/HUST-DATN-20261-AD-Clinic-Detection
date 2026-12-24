#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
save_rule_version.py

Ghi phien ban luat da dung cho 1 seed vao <seed_dir>/RULE_VERSION.txt, chay ngay truoc khi xuat canh bao.
Moi muc duoc ghi bang hash noi dung cua git, nen 2 seed trung hash = dung dung cung 1 bo luat,
ke ca khi commit cua repo khac nhau (vd co commit so lieu o giua).

Vi du:
  python3 save_rule_version.py ../seed_1
  python3 save_rule_version.py ../seed_2 --compare ../seed_1
"""
import argparse
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

SIEM = "03_siem_rules_v1_to_v4"
PY = "04_evaluation_and_datasets/notebooks_and_scripts"
# Moi thu anh huong toi canh bao va chi so
TRACKED = [
    f"{SIEM}/v1_default_ootb",
    f"{SIEM}/v2_widened_evasion",
    f"{SIEM}/v3_threshold_sliding_window",
    f"{SIEM}/v4_contextual_clinic_tuned",
    f"{SIEM}/kql_queries/elastic_kibana_saved_queries.ndjson",
    f"{SIEM}/elk_docker_wsl2/clinic_classic_fields_pipeline.json",
    f"{SIEM}/elk_docker_wsl2/emr_anonymize_postingest_pipeline.json",
    f"{PY}/label_alerts_from_ground_truth.py",
    f"{PY}/calculate_confusion_matrix.py",
    f"{SIEM}/endpoint_powershell_4104",                 # lop EP-PS-4104 cung sinh canh bao -> doi giua 2 seed lam lech so
    f"{PY}/convert_sqlcmd_gt_log.py",                   # chuyen ground_truth_sql.log -> .csv (ten pha SC3-VAR-*): doi -> lech cham SC3
    f"{PY}/event_count_queries.csv",                    # truy van dem telemetry: doi -> bang so lieu mo ta khac nhau giua 2 seed
    f"{PY}/build_sid_enrich_pipeline.py",               # tao pipeline enrich SID->ten cho 4104: doi -> danh tinh 4104 lech -> lech cham EP
]


def git(*a):
    r = subprocess.run(["git", *a], cwd=Path(__file__).parent, capture_output=True, text=True)
    if r.returncode:
        sys.exit(f"[!] git {' '.join(a)}: {r.stderr.strip()}")
    return r.stdout.strip()


def read_hashes(seed_dir):
    f = Path(seed_dir) / "RULE_VERSION.txt"
    if not f.is_file():
        sys.exit(f"[!] Khong co {f}.")
    pairs = (l.split("  ", 1) for l in f.read_text(encoding="utf-8").splitlines() if "  " in l)
    return {path: h for h, path in pairs}


def main():
    ap = argparse.ArgumentParser(description="Luu commit hash cua bo luat cho 1 seed.")
    ap.add_argument("seed_dir")
    ap.add_argument("--compare", help="Thu muc seed khac de doi chieu")
    args = ap.parse_args()

    dirty = git("status", "--porcelain", "--", *(f":/{p}" for p in TRACKED))
    if dirty:
        sys.exit(f"[!] Luat/script co thay doi chua commit, hash se khong dung:\n{dirty}\nCommit truoc roi chay lai.")

    hashes = {p: git("rev-parse", f"HEAD:{p}") for p in TRACKED}
    if args.compare:
        old = read_hashes(args.compare)
        diff = [p for p in TRACKED if old.get(p) != hashes[p]]
        if diff:
            sys.exit(f"[!] khac voi {args.compare}, khong ghi file:\n  " + "\n  ".join(diff))
        print(f"[+] Trung toan bo {len(TRACKED)} muc voi {args.compare}.")

    out = Path(args.seed_dir) / "RULE_VERSION.txt"
    out.parent.mkdir(parents=True, exist_ok=True)
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    out.write_text(f"commit: {git('rev-parse', 'HEAD')}\ntime_utc: {now}\n\n"
                   + "".join(f"{h}  {p}\n" for p, h in hashes.items()), encoding="utf-8")
    print(f"[+] Da ghi {out}")


if __name__ == "__main__":
    main()
