#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
05_khu_nhan_dang_live.py

Kiem duong nap log truc tiep: su kien 33205, Sysmon 1 va PowerShell 4104 co du lieu benh nhan GIA di qua pipeline emr-anonymize roi moi luu vao index.
Kiem hai dieu tren ban da luu:
  1) Khong con CCCD, ma the BHYT, ho ten, chan doan (tim trong toan bo document).
  2) Cac truong ma SC3-V4 va EP-PS-4104 can van con, nen luat van bao dung va bo qua cau tra cuu hop le.
Ghi vao index rieng clinic-live-demo roi xoa; khong dung toi index replay.

Chay (can Elasticsearch o localhost:9200, da nap .evtx it nhat mot lan):  python3 -I 05_khu_nhan_dang_live.py
"""
import json
import pathlib
import sys
import urllib.error
import urllib.request

ES = "http://localhost:9200/"
PIPE_DIR = pathlib.Path(__file__).resolve().parents[2] / "03_siem_rules_v1_to_v4" / "elk_docker_wsl2"
INDEX = "clinic-live-demo"
PARAM1 = ("audit_schema_version:1\nsequence_number:{n}\naction_id:{a}\nsucceeded:true\nclass_type:U \n"
          "server_principal_name:CLINIC\\{u}\ndatabase_name:HIS_ClinicDB\nobject_name:HoSoBenhAn\n"
          "statement:{s}\nadditional_information:\napplication_name:SQLCMD\n")
# (ten, tai khoan, action_id, cau lenh, SC3-V4 phai bao?)
CASES = [
    ("Tra cuu mot ho so (hop le)", "SVC_HIS_Report", "SL",
     "SELECT MaBenhAn, HoTen FROM HoSoBenhAn WHERE MaBenhAn = 'BA2026_0042'", False),
    ("Tim theo CCCD va the BHYT", "BS_BacSi001", "SL",
     "SELECT * FROM HoSoBenhAn WHERE SoCCCD = '001204100001' OR MaTheBHYT = 'DN4010120000001'", True),
    ("Tim theo ten khong co trong danh sach mau", "BS_BacSi001", "SL",
     "SELECT * FROM HoSoBenhAn WHERE HoTen = N'Đỗ Thị Mai'", True),
    ("Sua chan doan", "SVC_HIS_Database", "UP",
     "UPDATE HoSoBenhAn SET ChanDoanICD10 = N'I10 Tang huyet ap' WHERE MaBenhAn = 'BA2026_0042'", True),
]
# Cau lenh dai bi SQL Audit cat thanh nhieu su kien: manh thu 2 khong con ten bang, bat dau giua mot chuoi
FRAGMENT = ("Manh thu 2 cua cau lenh dai", "BS_BacSi001", "SL",
            "thi Mai', ChanDoanICD10 = N'I10 Tang huyet ap' WHERE HoTen = N'Đỗ Thị Mai'", True)
SQLCMD = """sqlcmd -S SRV02 -Q "SELECT * FROM HoSoBenhAn WHERE HoTen = N'Đỗ Thị Mai' OR SoCCCD = 001204100001" """.strip()
# Script vua chua ten benh nhan vua do SPN: phai che ten ma EP-PS-4104 van bao
PS = SQLCMD + "; ([adsisearcher]'(servicePrincipalName=*)').FindAll()"
SECRETS = ["001204100001", "DN4010120000001", "Đỗ Thị Mai", "đỗ thị mai", "Tang huyet ap"]
# Phan SC3-V4 lien quan toi bang HoSoBenhAn (doc, sua, xoa)
SC3_V4 = ('event.code:33205 AND winlog.event_data.object_name:HoSoBenhAn AND (winlog.event_data.action_id:(UP OR DL) OR '
          '(winlog.event_data.action_id:SL AND NOT winlog.event_data.server_principal_name:*SVC_HIS_Sync AND NOT '
          '(winlog.event_data.server_principal_name:*SVC_HIS_Report AND winlog.event_data.single_record_lookup:true)))')


EP = 'winlog.event_data.ScriptBlockText_lc:(*adsisearcher* OR *serviceprincipalname*)'


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(ES + path, data=data, method=method, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req) as r:
        return json.load(r)


def delete_index():
    try:
        call("DELETE", INDEX)
    except urllib.error.HTTPError as e:
        if e.code != 404:
            raise


def main():
    try:
        call("GET", "_ingest/pipeline/winlogbeat-8.12.2-routing")
    except urllib.error.HTTPError:
        sys.exit("[!] Chua co pipeline winlogbeat-8.12.2-routing. Nap mot tep .evtx bang Winlogbeat truoc.")
    for name, f in (("clinic-classic-fields", "clinic_classic_fields_pipeline.json"),
                    ("emr-anonymize", "emr_anonymize_ingest_pipeline.json")):
        d = json.loads((PIPE_DIR / f).read_text(encoding="utf-8"))
        call("PUT", f"_ingest/pipeline/{name}", {k: v for k, v in d.items() if not k.startswith("_comment")})

    delete_index()
    kw = {"type": "keyword"}
    call("PUT", INDEX, {"mappings": {"properties": {"event": {"properties": {"code": kw}}, "winlog": {"properties": {
        "event_data": {"properties": {k: kw for k in ("action_id", "object_name", "server_principal_name", "single_record_lookup")}
        | {"ScriptBlockText_lc": {"type": "wildcard"}}}}}}}})
    docs = []
    for name, user, action, sql, expect in CASES + [FRAGMENT]:
        p = PARAM1.format(a=action, u=user, s=sql, n=2 if name == FRAGMENT[0] else 1)
        docs.append((name, sql, "statement", SC3_V4, expect, {
            "event": {"code": "33205"}, "message": "Audit event: " + p,
            "winlog": {"channel": "Application", "provider_name": "MSSQLSERVER", "event_data": {"param1": p}}}))
    docs.append(("Sysmon 1: go sqlcmd", SQLCMD, "CommandLine", None, None, {
        "event": {"code": "1"}, "message": "Process Create:\nCommandLine: " + SQLCMD,
        "winlog": {"channel": "Microsoft-Windows-Sysmon/Operational", "provider_name": "Microsoft-Windows-Sysmon",
                   "event_id": "1", "event_data": {"Image": "C:\\sqlcmd.exe", "CommandLine": SQLCMD, "ParentCommandLine": "cmd /c " + SQLCMD}}}))
    docs.append(("PowerShell 4104: sqlcmd kem do SPN", PS, "ScriptBlockText_lc", EP, True, {
        "event": {"code": "4104"}, "message": "Creating Scriptblock text (1 of 1):\n" + PS,
        "winlog": {"channel": "Microsoft-Windows-PowerShell/Operational", "provider_name": "Microsoft-Windows-PowerShell",
                   "event_id": "4104", "event_data": {"ScriptBlockText": PS}}}))
    for i, d in enumerate(docs):
        call("PUT", f"{INDEX}/_doc/{i}?pipeline=emr-anonymize&refresh=true", {"@timestamp": "2026-01-01T00:00:00Z", **d[5]})

    def search(q):
        return {h["_id"]: h["_source"] for h in call("POST", f"{INDEX}/_search", {
            "size": 50, "query": {"query_string": {"query": q, "analyze_wildcard": True}}})["hits"]["hits"]}
    hits = search("*")
    ok = len(hits) == len(docs)
    for i, (name, sql, field, rule, expect, _) in enumerate(docs):
        src = hits.get(str(i), {})
        text = json.dumps(src, ensure_ascii=False)
        leak = [s for s in SECRETS if s in text]
        got = str(i) in search(rule) if rule else None
        ok = ok and not leak and got == expect and "error" not in src
        saved = src.get("winlog", {}).get("event_data", {}).get(field) or src.get("process", {}).get("command_line")
        print(f"[{i + 1}] {name}")
        print("    Goc    :", sql)
        print("    Da luu :", saved)
        line = f"    Con lo : {leak or 'khong'}"
        if rule:
            line += (f" | {'SC3-V4' if rule == SC3_V4 else 'EP-PS-4104'}: {'bao' if got else 'khong bao'}"
                     f" (dung phai: {'bao' if expect else 'khong bao'})")
        print(line)
        if "error" in src:
            print("    LOI    :", src["error"])
    delete_index()
    print("\nKET QUA:", "DAT" if ok else "KHONG DAT")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
