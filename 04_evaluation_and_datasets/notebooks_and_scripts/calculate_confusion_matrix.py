#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
calculate_confusion_matrix.py

Tu cac file canh bao DA GAN NHAN (output cua label_alerts_from_ground_truth.py), tinh chi so cho V1-V4.

ĐINH NGHIA (2 muc, khong tron lan):
  - Muc canh bao : TP, FP dem theo tung canh bao.  Precision = TP / (TP + FP).
  - Muc kich ban : Detection Rate (DR) = so kich ban co >=1 canh bao TP / tong so kich ban.
      DR_T  = DR tinh rieng ban thuong    (pha SC1-1A, SC2-2A, SC3-P3)
      DR_LT = DR tinh rieng ban lan tranh (moi pha con lai)
  - TN khong dua vao cong thuc (xem docs/academic_references/Base_Rate_Fallacy_Axelsson1999.md).

ĐAU VAO:  --labeled  cac CSV co cot rule_version, label, matched_scenario.
ĐAU RA:   --out      metrics_summary.csv (plot_precision_recall_tradeoff.py doc file nay).

Vi du:
  python3 -I calculate_confusion_matrix.py --labeled ../alerts_exported_csv/v*_sc*_labeled.csv \
      --scenario-list SC1 SC2 SC3 --out metrics_summary.csv
"""
import argparse
import sys
import pandas as pd


def fam(x):
    return str(x).split("-")[0].strip().upper()


# Pha thuoc ban thuong cua moi kich ban; pha khac = ban lan tranh
BAN_THUONG = {"SC1-1A", "SC2-2A", "SC3-P3"}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--labeled", nargs="+", required=True)
    ap.add_argument("--scenarios", type=int, default=3)
    ap.add_argument("--scenario-list", nargs="*", default=None,
                    help="Danh sach kich ban (vd SC1 SC2 SC3). Neu co, mau so Detection Rate = do dai list.")
    ap.add_argument("--out", default="metrics_summary.csv")
    ap.add_argument("--versions", nargs="*", default=["V1", "V2", "V3", "V4"],
                    help="Phien ban luon co mat trong bang, ke ca khi 0 canh bao (vd V3 nguong cao).")
    ap.add_argument("--by-scenario-out", default="metrics_by_scenario.csv",
                    help="Bang chi tiet theo (phien ban, kich ban): so canh bao, TP, FP, phat hien?")
    args = ap.parse_args()

    frames = []
    for f in args.labeled:
        df = pd.read_csv(f)
        for c in ("rule_version", "label"):
            if c not in df.columns:
                sys.exit(f"[!] {f} thieu cot '{c}' (chay label_alerts_from_ground_truth.py truoc).")
        if "matched_scenario" not in df.columns:
            df["matched_scenario"] = ""
        frames.append(df)
    data = pd.concat(frames, ignore_index=True)

    scen_set = set(s.upper() for s in args.scenario_list) if args.scenario_list else None
    total_scen = len(scen_set) if scen_set else args.scenarios

    rows = []
    versions = sorted(set(data["rule_version"].dropna().astype(str)) | set(args.versions))
    for ver in versions:
        g = data[data["rule_version"].astype(str) == ver]
        tp = int((g["label"] == "TP").sum())
        fp = int((g["label"] == "FP").sum())
        phases = set(str(s).strip().upper() for s in g.loc[g["label"] == "TP", "matched_scenario"] if str(s).strip())
        if scen_set:
            phases = {p for p in phases if fam(p) in scen_set}
        detected = {fam(p) for p in phases}
        det_t = {fam(p) for p in phases if p in BAN_THUONG}
        det_lt = {fam(p) for p in phases if p not in BAN_THUONG}
        # 0 canh bao -> Precision khong xac dinh (0/0): de trong (NaN), khong gan 0 hay 1
        precision = tp / (tp + fp) if (tp + fp) > 0 else float("nan")
        rows.append({
            "rule_version": ver,
            "TP": tp, "FP": fp, "alerts": int(len(g)),
            "precision": round(precision, 4),
            "detection_rate": round(len(detected) / total_scen, 4),
            "DR_T": f"{len(det_t)}/{total_scen}",
            "DR_LT": f"{len(det_lt)}/{total_scen}",
            "phases_detected": ",".join(sorted(phases)),
        })

    out = pd.DataFrame(rows).sort_values("rule_version").reset_index(drop=True)
    out.to_csv(args.out, index=False)
    pd.set_option("display.width", 140)
    print("[+] Bang Trade-off:")
    print(out.to_string(index=False))
    print(f"\n[+] Da ghi {args.out}")

    # Bang chi tiet theo kich ban (can cot 'scenario', do --scenario cua buoc gan nhan ghi vao)
    if "scenario" in data.columns:
        det = []
        for ver in versions:
            for sc in sorted(scen_set) if scen_set else sorted(set(data["scenario"].dropna().map(fam))):
                g = data[(data["rule_version"].astype(str) == ver) & (data["scenario"].map(fam) == sc)]
                tp_raw = int((g["label"] == "TP").sum())
                det.append({"rule_version": ver, "scenario": sc, "alerts": int(len(g)),
                            "TP": tp_raw, "FP": int((g["label"] == "FP").sum()),
                            "detected": "yes" if tp_raw > 0 else "no"})
        det = pd.DataFrame(det)
        det.to_csv(args.by_scenario_out, index=False)
        print("\n[+] Chi tiet theo kich ban:")
        print(det.to_string(index=False))
        print(f"[+] Da ghi {args.by_scenario_out}")
    print(f"    (Precision dem theo canh bao; Detection Rate dem theo kich ban, mau so = {total_scen}.)")


if __name__ == "__main__":
    main()
