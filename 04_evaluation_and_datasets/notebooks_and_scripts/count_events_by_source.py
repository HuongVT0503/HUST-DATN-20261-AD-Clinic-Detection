#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
count_events_by_source.py

Dem document trong Elasticsearch bang _count API, thay cho viec chep so tu Kibana. Chi doc, khong sua index.
Danh sach cau dem nam o event_count_queries.csv (bang;muc;giai_thich;query), query viet theo cu phap Lucene, khong phai KQL.

Truong go sai ten thi Elasticsearch van tra ve 0. Script hoi _field_caps truoc, truong khong co trong index
-> ghi THIEU_TRUONG thay vi 0.

Vi du:
  python3 count_events_by_source.py --out ../seed_1/event_counts.csv
"""
import argparse
import csv
import json
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


def call(url, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"[!] Elasticsearch bao loi {e.code}: {e.read().decode(errors='replace')[:500]}")
    except OSError as e:
        sys.exit(f"[!] Khong noi duoc {url}: {e}. ELK da bat chua?")


def fields_in(query):
    """Ten truong trong cau Lucene (bo phan nam trong ngoac kep)."""
    return set(re.findall(r"([A-Za-z_][\w.]*):", re.sub(r'"[^"]*"', '""', query)))


def main():
    ap = argparse.ArgumentParser(description="Dem document theo nguon log bang _count API.")
    ap.add_argument("--es", default="http://localhost:9200")
    ap.add_argument("--index", default="winlogbeat-clinic-replay-*")
    ap.add_argument("--config", default=str(Path(__file__).with_name("event_count_queries.csv")))
    ap.add_argument("--out", default="event_counts.csv")
    args = ap.parse_args()

    base = f"{args.es.rstrip('/')}/{urllib.parse.quote(args.index, safe='*,-')}"
    with open(args.config, encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f, delimiter=";", quoting=csv.QUOTE_NONE)
        rows = []
        for r in reader:
            if None in r or None in r.values():   # thua hoac thieu dau ';' -> cot query bi lech
                sys.exit(f"[!] {args.config} dong {reader.line_num}: phai co dung {len(reader.fieldnames)} cot, khong dung ';' trong giai_thich.")
            rows.append(r)

    total = call(f"{base}/_count")["count"]
    if total == 0:
        sys.exit(f"[!] Index {args.index} rong hoac khong ton tai.")
    wanted = sorted(set().union(*(fields_in(r["query"]) for r in rows)))
    have = call(f"{base}/_field_caps?fields={','.join(wanted)}")["fields"]

    out, problems = [], 0
    for r in rows:
        missing = sorted(f for f in fields_in(r["query"]) if f not in have)
        if missing:
            count, note = "THIEU_TRUONG", "index khong co truong: " + " ".join(missing)
            problems += 1
        else:
            res = call(f"{base}/_count", {"query": {"query_string": {"query": r["query"], "analyze_wildcard": True}}})
            if res["_shards"]["failed"]:
                sys.exit(f"[!] Co shard loi khi dem '{r['muc']}', so khong dang tin. Kiem ES roi chay lai.")
            count, note = res["count"], "" if res["count"] else "0 su kien, kiem lai"
        out.append({"bang": r["bang"], "muc": r["muc"], "so_su_kien": count, "ghi_chu": note, "giai_thich": r["giai_thich"], "query": r["query"]})
        print(f"{str(count):>13}  {r['muc']}" + (f"   <- {note}" if note else ""))

    src = [r["so_su_kien"] for r in out if r["bang"] == "nguon_log"]
    if all(isinstance(c, int) for c in src):
        print(f"\n[+] Tong {len(src)} nguon log = {sum(src)}, tong index = {total}")
        if sum(src) != total:
            print("[!] Hai so lech nhau: co document khong thuoc nguon nao trong danh sach.")
            problems += 1

    # N = mau so base-rate, chi gom cac su kien co luat doc (docs/METHODOLOGY.md muc 1)
    read = [r["so_su_kien"] for r in out if r["bang"] == "co_luat_doc"]
    if read and all(isinstance(c, int) for c in read):
        print(f"[+] N (su kien co luat doc) = {sum(read)}")
        out.append({"bang": "tong", "muc": "N", "so_su_kien": sum(read), "ghi_chu": "", "giai_thich": "tổng các dòng co_luat_doc", "query": ""})

    with open(args.out, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(out[0]))
        w.writeheader()
        w.writerows(out)
    print(f"[+] Da ghi {args.out}")
    if problems:
        sys.exit(1)


if __name__ == "__main__":
    main()
