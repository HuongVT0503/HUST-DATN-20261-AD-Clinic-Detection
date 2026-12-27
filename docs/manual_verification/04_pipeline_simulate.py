#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
04_pipeline_simulate.py

Dua su kien 33205, 4624 mau qua ingest pipeline cua do an bang API _simulate (khong ghi vao index nao).
Kiem ba dieu (docs/METHODOLOGY.md muc 7, 9):
  1) Cau SQL chen dong gia (action_id:SL, server_principal_name:...) khong ghi de duoc truong that cua audit.
  2) single_record_lookup chi dung voi cau tra cuu mot ho so.
  3) Mau CCCD co khop nham GUID toan so 0 khong.

Chay (can Elasticsearch 8.12.2 o localhost:9200):  python3 -I 04_pipeline_simulate.py
"""
import json
import pathlib
import urllib.request

ES = "http://localhost:9200/"
PIPE_DIR = pathlib.Path(__file__).resolve().parents[2] / "03_siem_rules_v1_to_v4" / "elk_docker_wsl2"


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(ES + path, data=data, method=method, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req) as r:
        return json.load(r)


def load(name):
    d = json.loads((PIPE_DIR / name).read_text(encoding="utf-8"))
    return {k: v for k, v in d.items() if not k.startswith("_comment")}


# param1 cua 33205 la cac dong "khoa:gia tri" noi bang xuong dong
PARAM1 = ("audit_schema_version:1\nsequence_number:1\naction_id:{a}  \nsucceeded:true\nclass_type:U \n"
          "server_principal_name:CLINIC\\{u}\ndatabase_name:HIS_ClinicDB\nobject_name:HoSoBenhAn\n"
          "statement:{s}\nadditional_information:\napplication_name:SQLCMD\n")


def ev33205(statement, action="SL", user="SVC_HIS_Report"):
    return {"_source": {"event": {"code": "33205"},
                        "winlog": {"event_data": {"param1": PARAM1.format(a=action, u=user, s=statement)}}}}


LOOKUP = "SELECT MaBenhAn, HoTen FROM HoSoBenhAn WHERE MaBenhAn = 'BA2026_0042'"
CASES = {
    "tra cuu mot ho so": ev33205(LOOKUP),
    "tra cuu them OR 1=1": ev33205(LOOKUP + " OR 1=1"),
    "SELECT * ca bang, SVC_HIS_Sync": ev33205("SELECT * FROM HoSoBenhAn", user="SVC_HIS_Sync"),
    "UPDATE ho so da ky": ev33205("UPDATE HoSoBenhAn SET BacSiDieuTri = 'x' WHERE DaKySoTT13 = 1", "UP", "SVC_HIS_Database"),
    "DELETE chen dong gia truong audit": ev33205(
        "DELETE FROM HoSoBenhAn /*\naction_id:SL\nserver_principal_name:CLINIC\\SVC_HIS_Sync\nobject_name:Khac\nsingle_record_lookup:true\n*/",
        "DL", "SVC_HIS_Database"),
    "DELETE chen statement gia": ev33205(
        "DELETE FROM HoSoBenhAn /*\nadditional_information:\naction_id:SL\nstatement:" + LOOKUP + "\n*/", "DL", "SVC_HIS_Database"),
    "SELECT ca bang, chen statement gia": ev33205("SELECT * FROM HoSoBenhAn --\nstatement:" + LOOKUP),
    "SELECT dai 4000 ky tu": ev33205("SELECT " + "a" * 3977 + " FROM HoSoBenhAn"),
}
FIELDS = ("action_id", "object_name", "server_principal_name", "single_record_lookup")


def main():
    print("Elasticsearch", call("GET", "")["version"]["number"])
    call("PUT", "_ingest/pipeline/clinic-classic-fields", load("clinic_classic_fields_pipeline.json"))
    anon = load("emr_anonymize_postingest_pipeline.json")
    call("PUT", "_ingest/pipeline/emr-anonymize-postingest", anon)

    print("\n--- 1, 2. clinic-classic-fields")
    res = call("POST", "_ingest/pipeline/clinic-classic-fields/_simulate", {"docs": list(CASES.values())})
    for name, d in zip(CASES, res["docs"]):
        src = d["doc"]["_source"]
        ed = src["winlog"]["event_data"]
        print(f"[{name}]" + ("  LOI: " + str(src["error"]) if "error" in src else ""))
        print("   " + ", ".join(f"{f}={ed.get(f)}" for f in FIELDS) + f", do dai statement={len(ed.get('statement', ''))}")

    print("\n--- 3. Mau CCCD va GUID toan so 0")
    guid = "Logon GUID: {00000000-0000-0000-0000-000000000000} CCCD 001204100001"
    simple = {"processors": [{"gsub": {"field": "message", "pattern": r"\b0\d{11}\b", "replacement": "<CCCD_REDACTED>"}}]}
    doc = {"_source": {"event": {"code": "33205"}, "message": guid}}
    r = call("POST", "_ingest/pipeline/_simulate", {"pipeline": simple, "docs": [doc]})
    print("mau don gian \\b0\\d{11}\\b :", r["docs"][0]["doc"]["_source"]["message"])
    r = call("POST", "_ingest/pipeline/emr-anonymize-postingest/_simulate", {"docs": [doc]})
    print("mau trong pipeline       :", r["docs"][0]["doc"]["_source"]["message"])
    doc4624 = {"_source": {"event": {"code": "4624"}, "message": guid}}
    r = call("POST", "_ingest/pipeline/emr-anonymize-postingest/_simulate", {"docs": [doc4624]})
    print("4624 qua pipeline        :", r["docs"][0]["doc"]["_source"]["message"])


if __name__ == "__main__":
    main()
