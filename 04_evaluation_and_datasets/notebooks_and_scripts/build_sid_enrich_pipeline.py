#!/usr/bin/env python3
"""Tao ingest pipeline 'clinic-sid-enrich' tu bang anh xa SID -> SamAccountName.

Event 4104 chi ghi SID. May phan tich ngoai mien khong doi duoc SID ra ten, nen winlog.user.name trong va bo loc
tai khoan dich vu cua EP-PS-4104 mat tac dung. Script doc bang SID,SamAccountName (xuat tu DC01, guide muc 8) va in
ra pipeline dien winlog.user.name cho event 4104. Dung o REPLAY_RUNBOOK muc 4.3.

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
