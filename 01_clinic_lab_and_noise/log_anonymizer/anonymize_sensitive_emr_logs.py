#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
anonymize_sensitive_emr_logs.py

Gia danh hoa (PSEUDONYMIZATION, KHONG phai an danh hoa) CCCD / ma the BHYT / ho ten / chan doan trong file TEXT/CSV/JSON (Luat BVDLCN
91/2025/QH15, ND 356/2025/ND-CP). Dung cho cac artifact DANG VAN BAN cua do an:
  - CSV canh bao xuat tu Kibana truoc khi cong khai,
  - log mau dua vao phu luc quyen,
  - bo dataset .evtx DA CONVERT ra text/JSON de phat hanh.

KHONG DUNG cho ground_truth_sql.log: REGEX_CLINICAL che gia tri lam sang dang Cot='...' trong CAU LENH, nhung KHONG che
duoc dau ra DANG BANG cua SELECT (sqlcmd/Tee-Object in ket qua thanh cot) trong .log do. Vi vay dataset phat hanh CHI
gom ground_truth_sql.csv (da tach ket qua), KHONG phat hanh .log. Xem METHODOLOGY.md §7 va README_DATASET_MANIFEST §4.2.

LUU Y QUAN TRONG: day la GIA DANH HOA (pseudonymization), KHONG phai an danh hoa (anonymization) that su -
hash SHA-256 co salt co the bi suy nguoc neu lo salt hoac khong gian gia tri hep (vd CCCD 12 so). Phai giu salt bi mat.
Cung chua che het du lieu phi-cau-truc tu do (vd ghi chu dieu tri dai dong) -> ghi ro gioi han nay trong quyen.

KHONG xu ly .evtx truc tiep. Ly do: luong nap log song (live) la .evtx -> Winlogbeat -> Elasticsearch,
va viec an danh o luong do do ES INGEST PIPELINE 'emr-anonymize' lam (giu nguyen truong ECS cho luat
KQL chay). Chi tiet kien truc 2 lan: xem README.md cung thu muc.
"""
import argparse
import hashlib
import re
import sys
from pathlib import Path

import os
# Salt doc tu bien moi truong EMR_ANON_SALT (KHONG hardcode: salt cong khai + CCCD khong gian hep -> de brute-force).
# Dung CUNG 1 salt moi lan chay de con doi sanh tuong quan giua cac file. Dat truoc khi chay:
#   Linux/macOS: export EMR_ANON_SALT="chuoi-bi-mat"   |   Windows: $env:EMR_ANON_SALT="chuoi-bi-mat"
SALT_SECRET = os.environ.get("EMR_ANON_SALT", "")
if not SALT_SECRET:
    sys.exit("[!] Chua dat bien moi truong EMR_ANON_SALT. Dat 1 chuoi bi mat roi chay lai (xem README).")

REGEX_CCCD = re.compile(r"\b(0\d{11})\b")                 # CCCD 12 so, bat dau 0
REGEX_BHYT = re.compile(r"\b([A-Z]{2}\d{13})\b")          # BHYT 2 chu + 13 so
REGEX_PATIENT_NAME = re.compile(
    r"(Nguyễn Văn An|Trần Thị Bình|Lê Hoàng Cường|Phạm Minh Dũng|Hoàng Thu Hà|"
    r"Vũ Quốc Khánh|Đặng Ngọc Lan|Bùi Xuân Mạnh)\s*\(\d+\)|"
    r"(?:NGUYEN VAN BENH NHAN|NGUOI BENH)\s*\d+",   # du lieu XML cua lab khong co ngoac don
    re.IGNORECASE,
)
# Gia danh hoa gia tri chan doan tu do / phac do dieu tri (PHI nhay cam) -> giu ten cot, chi che gia tri trong dau nhay.
REGEX_CLINICAL = re.compile(r"(ChanDoanICD10|PhacDoDieuTri)\s*=\s*N?'([^']*)'", re.IGNORECASE)


def pseudonymize(raw: str, prefix: str) -> str:
    # Hash co salt, giu 10 ky tu dau de con doi sanh tuong quan giua cac ban ghi.
    digest = hashlib.sha256(f"{SALT_SECRET}:{raw}".encode("utf-8")).hexdigest()[:10]
    return f"<{prefix}_ANON_{digest.upper()}>"


def pseudonymize_content(content: str) -> str:
    content = REGEX_CCCD.sub(lambda m: pseudonymize(m.group(1), "CCCD"), content)
    content = REGEX_BHYT.sub(lambda m: pseudonymize(m.group(1), "BHYT"), content)
    content = REGEX_PATIENT_NAME.sub(lambda m: pseudonymize(m.group(0), "PATIENT"), content)
    content = REGEX_CLINICAL.sub(lambda m: f"{m.group(1)}=N'{pseudonymize(m.group(2), 'CLINICAL')}'", content)
    return content


def main():
    ap = argparse.ArgumentParser(description="An danh hoa file text/CSV/JSON truoc khi cong khai.")
    ap.add_argument("-i", "--input", help="File dau vao (text/CSV/JSON)")
    ap.add_argument("-o", "--output", help="File dau ra")
    args = ap.parse_args()

    if args.input and args.output:
        Path(args.output).write_text(
            pseudonymize_content(Path(args.input).read_text(encoding="utf-8", errors="ignore")),
            encoding="utf-8",
        )
        print(f"[+] Da gia danh hoa (pseudonymize) -> {args.output}")
    elif args.input or args.output:
        sys.exit("[!] Can ca -i va -o.")
    else:
        sample = ("statement=SELECT SoCCCD='001204100001', MaTheBHYT='DN4010120000001', "
                  "HoTen=N'Nguyễn Văn An (1)', ChanDoanICD10=N'I10 Tang huyet ap vo can' FROM dbo.HoSoBenhAn;")
        print("[*] Goc:   ", sample)
        print("[*] Gia danh hoa:", pseudonymize_content(sample))


if __name__ == "__main__":
    main()
