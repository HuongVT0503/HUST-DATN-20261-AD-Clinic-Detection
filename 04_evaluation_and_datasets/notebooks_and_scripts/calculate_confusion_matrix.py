#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
calculate_confusion_matrix.py

Tu cac file canh bao DA GAN NHAN (output cua label_alerts_from_ground_truth.py), tinh chi so cho V1-V4.

ĐINH NGHIA (2 muc, khong tron lan):
  - Muc canh bao : TP, FP dem theo tung canh bao.  Precision = TP / (TP + FP).
  - Muc kich ban : Detection Rate (DR) = so kich ban co >=1 canh bao TP / tong so kich ban.
      DR_T  = DR tinh rieng ban thuong    (pha SC1-1A, SC2-2A, SC3-P3)
      DR_LT = DR tinh rieng ban lan tranh (pha SC1-1B, SC2-2B, SC2-2C, SC2-2D, SC3-P2, SC3-P4, SC3-P4C, SC3-P5)
  - phase_recall_rate = so PHA tan cong bat duoc / tong so pha tan cong (recall muc pha, dung ve bieu do PR).
  - TN khong dua vao cong thuc (xem docs/academic_references/Base_Rate_Fallacy_Axelsson1999.md).

LUU Y: detection_rate (muc HO kich ban) KHONG dung lam truc recall cua bieu do PR: V1 bat 3 pha thuong
  -> detection_rate = 3/3 = 1.0 du bo lot MOI pha lan tranh. Bieu do PR ve theo DR_LT_rate / phase_recall_rate.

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


# Pha thuoc ban thuong; pha lan tranh liet ke TUONG MINH de pha la/sai chinh ta khong bi tinh nham vao DR_LT.
BAN_THUONG = {"SC1-1A", "SC2-2A", "SC3-P3"}
BAN_LAN_TRANH = {"SC1-1B", "SC2-2B", "SC2-2C", "SC2-2D", "SC3-P2", "SC3-P4", "SC3-P4C", "SC3-P5"}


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
                    help="Bang chi tiet theo (phien ban, kich ban): so canh bao, TP, FP, phat hien T/LT?")
    ap.add_argument("--by-phase-out", default="metrics_by_phase.csv",
                    help="Ma tran phat hien theo tung PHA: version x pha -> yes/no (bo sung canh bang tong hop).")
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
    # Chuan hoa de chu hoa/thuong hay khoang trang thua khong lam lech dem.
    data["rule_version"] = data["rule_version"].astype(str).str.strip().str.upper()
    data["label"] = data["label"].astype(str).str.strip().str.upper()

    scen_set = set(s.upper() for s in args.scenario_list) if args.scenario_list else None
    total_scen = len(scen_set) if scen_set else args.scenarios
    # Tap PHA tan cong (mau so cho phase_recall); loc theo scenario_list neu co.
    all_attack = {p for p in (BAN_THUONG | BAN_LAN_TRANH) if not scen_set or fam(p) in scen_set}
    n_phase = len(all_attack)

    rows = []
    unknown_phases = set()
    versions = sorted(set(data["rule_version"].dropna()) | set(v.upper() for v in args.versions))
    for ver in versions:
        g = data[data["rule_version"] == ver]
        tp = int((g["label"] == "TP").sum())
        fp = int((g["label"] == "FP").sum())
        if tp + fp != len(g):
            other = len(g) - tp - fp
            print(f"[!] {ver}: {other} dong khong phai TP/FP (label la). Kiem lai file da gan nhan.")
        # matched_scenario rong trong CSV -> pandas doc thanh NaN; phai dropna truoc, khong str(NaN) = 'nan'.
        tp_matched = g.loc[g["label"] == "TP", "matched_scenario"].dropna()
        phases = {str(s).strip().upper() for s in tp_matched if str(s).strip()}
        if scen_set:
            phases = {p for p in phases if fam(p) in scen_set}
        unknown_phases |= {p for p in phases if p not in BAN_THUONG and p not in BAN_LAN_TRANH}
        detected = {fam(p) for p in phases}
        det_t = {fam(p) for p in phases if p in BAN_THUONG}
        det_lt = {fam(p) for p in phases if p in BAN_LAN_TRANH}
        # 0 canh bao -> Precision khong xac dinh (0/0): de trong (NaN), khong gan 0 hay 1
        precision = tp / (tp + fp) if (tp + fp) > 0 else float("nan")
        rows.append({
            "rule_version": ver,
            "TP": tp, "FP": fp, "alerts": int(len(g)),
            "precision": round(precision, 4),
            "detection_rate": round(len(detected) / total_scen, 4),
            "DR_T": f"{len(det_t)}/{total_scen}",
            "DR_LT": f"{len(det_lt)}/{total_scen}",
            "DR_T_rate": round(len(det_t) / total_scen, 4),    # cot so de ve/mo bang Excel, khong bi doc thanh ngay
            "DR_LT_rate": round(len(det_lt) / total_scen, 4),
            "phase_recall": f"{len(phases & all_attack)}/{n_phase}",
            "phase_recall_rate": round(len(phases & all_attack) / n_phase, 4) if n_phase else float("nan"),
            "phases_detected": ",".join(sorted(phases)),
        })

    if unknown_phases:
        print(f"[!] Pha la (khong thuoc ban thuong lan lan tranh), khong tinh vao DR_T/DR_LT: "
              f"{', '.join(sorted(unknown_phases))}. Kiem matched_scenario / BAN_LAN_TRANH.")

    out = pd.DataFrame(rows).sort_values("rule_version").reset_index(drop=True)
    out.to_csv(args.out, index=False)
    pd.set_option("display.width", 160)
    print("[+] Bang Trade-off:")
    print(out.to_string(index=False))
    print(f"\n[+] Da ghi {args.out}")

    # Bang chi tiet theo kich ban (can cot 'scenario', do --scenario cua buoc gan nhan ghi vao)
    if "scenario" in data.columns:
        det = []
        for ver in versions:
            for sc in sorted(scen_set) if scen_set else sorted(set(data["scenario"].dropna().map(fam))):
                g = data[(data["rule_version"] == ver) & (data["scenario"].map(fam) == sc)]
                tp_g = g[g["label"] == "TP"]
                ph = {str(s).strip().upper() for s in tp_g["matched_scenario"].dropna() if str(s).strip()}
                det.append({"rule_version": ver, "scenario": sc, "alerts": int(len(g)),
                            "TP": int(len(tp_g)), "FP": int((g["label"] == "FP").sum()),
                            "detected_T": "yes" if ph & BAN_THUONG else "no",
                            "detected_LT": "yes" if ph & BAN_LAN_TRANH else "no",
                            "phases_detected": ",".join(sorted(ph))})
        det = pd.DataFrame(det)
        det.to_csv(args.by_scenario_out, index=False)
        print("\n[+] Chi tiet theo kich ban:")
        print(det.to_string(index=False))
        print(f"[+] Da ghi {args.by_scenario_out}")
    # Ma tran phat hien theo tung PHA (phase-level): DR theo ho kich ban che mat dong gop tung phien ban
    # (vd V3 bat SC3-P4C ma V4 bo lot, nhung ca hai van 3/3 o muc kich ban) -> can bang nay trong quyen.
    all_phases = sorted(BAN_THUONG | BAN_LAN_TRANH)
    if scen_set:
        all_phases = [p for p in all_phases if fam(p) in scen_set]
    pm = []
    for ver in versions:
        g = data[data["rule_version"] == ver]
        ph = {str(s).strip().upper() for s in g.loc[g["label"] == "TP", "matched_scenario"].dropna() if str(s).strip()}
        row = {"rule_version": ver}
        for p in all_phases:
            row[p] = "yes" if p in ph else "no"
        pm.append(row)
    pm = pd.DataFrame(pm)
    pm.to_csv(args.by_phase_out, index=False)
    print("\n[+] Ma tran phat hien theo tung pha (phase-level):")
    print(pm.to_string(index=False))
    print(f"[+] Da ghi {args.by_phase_out}")
    print(f"    (Precision dem theo canh bao; Detection Rate dem theo kich ban, mau so = {total_scen}.)")


if __name__ == "__main__":
    main()
