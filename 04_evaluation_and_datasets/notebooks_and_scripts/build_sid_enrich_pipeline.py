#!/usr/bin/env python3
"""Tao ingest pipeline 'clinic-sid-enrich' tu bang anh xa SID -> SamAccountName.

Event 4104 (PowerShell Script Block Logging) KHONG ghi ten tai khoan trong EventData;
danh tinh chi nam o SID (Security.UserID, header .evtx). Khi replay offline NGOAI mien
clinic.local (DC01 da Terminate) thi SID khong tu phan giai -> winlog.user.name TRONG ->
filter SVC_HIS_Sync/SVC_Monitoring cua EP-PS-4104 vo tac dung va --collapse-group
winlog.user.name khong tach duoc nguoi dung.

Script nay doc sid_samaccountname_map.csv (cot: SID,SamAccountName) - bang nay PHAI xuat
tu Get-ADUser TRUOC khi Terminate DC01 (xem AWS_EC2_3VM_DEPLOYMENT_GUIDE muc 8) - va in ra
JSON pipeline dat winlog.user.name tu winlog.user.identifier cho rieng event 4104.
KHONG hard-code SID nao vao repo (SID sinh moi moi lan dung lab).

Dung:
  python3 -I build_sid_enrich_pipeline.py sid_samaccountname_map.csv \
    | curl -s -X PUT "localhost:9200/_ingest/pipeline/clinic-sid-enrich" \
           -H 'Content-Type: application/json' --data-binary @-
  curl -s -X POST "localhost:9200/winlogbeat-clinic-replay-*/_update_by_query?pipeline=clinic-sid-enrich&conflicts=proceed&q=event.code:4104"
"""
import csv
import json
import sys


def build(map_path):
    m = {}
    with open(map_path, encoding="utf-8-sig", newline="") as f:
        for row in csv.DictReader(f):
            sid = (row.get("SID") or "").strip()
            sam = (row.get("SamAccountName") or "").strip()
            if sid and sam:
                m[sid] = sam
    if not m:
        sys.exit("[!] Bang anh xa rong - kiem cot SID,SamAccountName trong CSV.")
    return {
        "description": "clinic-sid-enrich: dat winlog.user.name tu SID cho Event 4104 replay offline ngoai mien.",
        "processors": [
            {
                "script": {
                    "if": "ctx.event?.code == '4104' && ctx.winlog?.user?.identifier != null "
                          "&& (ctx.winlog.user.name == null || ctx.winlog.user.name == '')",
                    "lang": "painless",
                    "source": "def n = params.m.get(ctx.winlog.user.identifier); "
                              "if (n != null) { ctx.winlog.user.name = n; }",
                    "params": {"m": m},
                }
            }
        ],
    }


def main():
    if len(sys.argv) != 2:
        sys.exit("Dung: build_sid_enrich_pipeline.py <sid_samaccountname_map.csv>")
    print(json.dumps(build(sys.argv[1]), ensure_ascii=False))


if __name__ == "__main__":
    main()
