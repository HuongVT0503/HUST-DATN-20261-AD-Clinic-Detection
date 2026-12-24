#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
calculate_confusion_matrix.py

Tu cac file canh bao da gan nhan (output cua label_alerts_from_ground_truth.py), tinh chi so cho V1-V4.

Dinh nghia (2 muc, khong tron lan):
  - Muc canh bao (alert-level): TP, FP dem theo tung canh bao (sau gom 5min).  Precision = TP / (TP + FP).
  - Muc su kien (event-level): TP_events, FP_events = tong cot n_events; precision_event = TP_ev/(TP_ev+FP_ev).
      Bao song song de khong che bung no FP cua V2 (gom 5min nen nhieu HIS). Lap luan "FP V2 tang gap doi"
      chi dung o event-level. V3 la correlation (khong co n_events thuc) -> event-level = NaN, va hang to hop
      lan V3 cung = NaN (khong ep V3 thanh 1 su kien roi cong tron don vi voi so su kien tho cua V4).
  - Muc kich ban : Detection Rate (DR) = so kich ban co >=1 canh bao TP / tong so kich ban.
      DR_T  = DR tinh rieng ban thuong        (pha SC1-1A, SC2-2A, SC3-P3)
      DR_LT = DR tinh rieng cac pha lan tranh (vuot luat mac dinh V1; xem ghi chu BAN_LAN_TRANH ben duoi)
  - phase_recall_lt_rate = so pha lan tranh bat duoc / tong pha lan tranh co chay -> truc X bieu do PR
      (min hon DR_LT chi 4 muc 0/3..3/3, va khong lan 3 pha thuong nhu phase_recall tong).
  - phase_recall_rate = so pha tan cong (ca thuong + evasive) bat duoc / tong pha -> chi tham khao.
  - TN khong dua vao cong thuc (xem docs/academic_references/Base_Rate_Fallacy_Axelsson2000.md).

Luu y: detection_rate (muc ho kich ban) khong dung lam truc recall cua bieu do PR: V1 bat 3 pha thuong
  -> detection_rate = 3/3 = 1.0 du bo lot moi pha evasive. Bieu do PR ve theo phase_recall_lt_rate.
  --skip-phases: pha khong chay lan nay (vd seed_1 khong chay SC2-2C) -> loai khoi mau so, khong tinh "bo lot".
  --combine V3 V4: them 1 hang danh gia to hop chay song song; TP khu trung theo pha, FP giu hop (xem --combine).

Dau vao:  --labeled  cac CSV co cot rule_version, label, matched_scenario.
Dau ra:   --out      metrics_summary.csv (plot_precision_recall_tradeoff.py doc file nay).

Vi du:
  python3 -I calculate_confusion_matrix.py --labeled ../seed_1/*_sc*_labeled.csv \
      --scenario-list SC1 SC2 SC3 --out metrics_summary.csv
"""
import argparse
import sys
import pandas as pd


def fam(x):
    return str(x).split("-")[0].strip().upper()


# BAN_LAN_TRANH = "pha lan tranh" = vuot qua luat mac dinh V1 (khong nhat thiet stealth). Dinh nghia: docs/METHODOLOGY.md muc 3.
BAN_THUONG = {"SC1-1A", "SC2-2A", "SC3-P3"}
BAN_LAN_TRANH = {"SC1-1B", "SC1-1C", "SC2-2B", "SC2-2C", "SC2-2D", "SC3-P2", "SC3-P4", "SC3-P4C", "SC3-P5"}


def dedup_tp_across_versions(g):
    """Hang to hop (vd V3+V4 song song): mot pha bi nhieu phien ban bat se co TP o moi phien ban -> dem nhieu lan
    lam phong TP alert-level. Khu trung chi giua cac phien ban: voi moi pha, neu nhieu phien ban cung co TP thi giu
    TP cua mot phien ban (phien ban nhieu dong TP nhat o pha do, de khong mat vi du pha dai sinh 2 canh bao hop le),
    bo TP cua phien ban khac. Khong dung drop_duplicates (se gop ca 2 canh bao hop le trong cung mot phien ban).
    FP giu hop (union). Giu idxmax co loi cho Precision hang to hop, xem docs/METHODOLOGY.md muc 1. Tra ve (df_da_khu_trung, so_dong_TP_bi_loai). Dung chung cho bang tong hop va bang chi tiet."""
    tp_mask = g["label"] == "TP"
    tp_rows = g[tp_mask]
    keep_idx = []
    removed = 0
    for _, grp in tp_rows.groupby(["matched_scenario", "matched_phase"], dropna=False):
        if grp["rule_version"].nunique() <= 1:
            keep_idx.extend(grp.index.tolist())          # 1 phien ban -> giu het (khong co trung phien ban)
        else:
            keep_ver = grp.groupby("rule_version").size().idxmax()
            kept = grp[grp["rule_version"] == keep_ver]
            keep_idx.extend(kept.index.tolist())
            removed += len(grp) - len(kept)
    return pd.concat([tp_rows.loc[keep_idx], g[~tp_mask]], ignore_index=True), removed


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
                    help="Ma tran phat hien theo tung pha: version x pha -> yes/no (bo sung canh bang tong hop).")
    ap.add_argument("--skip-phases", nargs="*", default=None,
                    help="Pha khong chay trong lan thu nay (vd seed_1 khong chay SC2-2C) -> loai khoi mau so "
                         "phase_recall de khong bi tinh la 'bo lot'.")
    ap.add_argument("--combine", nargs="*", default=None,
                    help="Danh gia to hop cac phien ban chay song song (vd --combine V3 V4): them 1 hang. "
                         "TP khu trung chi giua cac phien ban (pha bi nhieu phien ban bat chi tinh TP cua 1 phien "
                         "ban, giu phien ban nhieu canh bao nhat o pha do; khong gop 2 canh bao hop le trong cung "
                         "1 phien ban). Cot TP_overlap_removed = so TP trung giua phien ban bi loai. FP giu hop. "
                         "Event-level (TP_events/FP_events) tinh tren union truoc khu trung, chi khi to hop khong co V3; co V3 thi de NaN.")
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
    skip = {s.strip().upper() for s in (args.skip_phases or [])}
    # Tap pha tan cong (mau so cho phase_recall); loc theo scenario_list + loai pha khong chay (skip).
    all_attack = {p for p in (BAN_THUONG | BAN_LAN_TRANH)
                  if (not scen_set or fam(p) in scen_set) and p not in skip}
    n_phase = len(all_attack)
    # Tap pha lan tranh thuc su co chay (mau so cho phase_recall muc pha ban lan tranh - truc X bieu do PR).
    lt_run = {p for p in BAN_LAN_TRANH if p in all_attack}
    n_lt = len(lt_run)

    rows = []
    unknown_phases = set()

    def metrics_row(ver, g, dedup_tp=False):
        tp_overlap_removed = 0
        # Do song song event-level: tinh truoc khi khu trung, tren toan bo g (union). alert-level (tp/fp ben duoi)
        #   gom 5min co the che bung no FP cua V2 (nen HIS day su kien nhung gom lai con it canh bao). Muc su kien
        #   la tong volume that su (analyst thay het su kien ca hai luat khop) nen khong khu trung.
        # V3 la luat correlation (alert-level san), khong co so su kien thuc (n_events): moi "canh bao" tom tat N su
        #   kien nen khong the ep thanh 1 roi cong tron voi so su kien tho cua V4 (tron don vi -> vo nghia toan hoc,
        #   trai nguyen tac Precision_Recall_Alert_Level_Granularity.md). -> alert-only version & to hop lan V3: event-level = NaN.
        ne_raw = pd.to_numeric(g["n_events"], errors="coerce") if "n_events" in g.columns else None
        if ne_raw is not None and not ne_raw.isna().any():
            tp_ev = int(ne_raw[g["label"] == "TP"].sum())
            fp_ev = int(ne_raw[g["label"] == "FP"].sum())
            precision_event = tp_ev / (tp_ev + fp_ev) if (tp_ev + fp_ev) > 0 else float("nan")
        else:
            tp_ev = fp_ev = precision_event = float("nan")   # alert-only (V3) hoac to hop lan V3 -> khong dinh nghia
        if dedup_tp:
            g, tp_overlap_removed = dedup_tp_across_versions(g)   # dung chung ham voi bang chi tiet theo kich ban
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
        unk = {p for p in phases if p not in BAN_THUONG and p not in BAN_LAN_TRANH}
        detected = {fam(p) for p in phases}
        det_t = {fam(p) for p in phases if p in BAN_THUONG}
        det_lt = {fam(p) for p in phases if p in BAN_LAN_TRANH}
        # 0 canh bao -> Precision khong xac dinh (0/0): de trong (NaN), khong gan 0 hay 1
        precision = tp / (tp + fp) if (tp + fp) > 0 else float("nan")
        return unk, {
            "rule_version": ver,
            "TP": tp, "FP": fp, "alerts": int(len(g)),
            "precision": round(precision, 4),
            "TP_events": tp_ev, "FP_events": fp_ev,
            "precision_event": round(precision_event, 4),
            "TP_overlap_removed": tp_overlap_removed,
            "detection_rate": round(len(detected) / total_scen, 4),
            "DR_T": f"{len(det_t)}/{total_scen}",
            "DR_LT": f"{len(det_lt)}/{total_scen}",
            "DR_T_rate": round(len(det_t) / total_scen, 4),    # cot so de ve/mo bang Excel, khong bi doc thanh ngay
            "DR_LT_rate": round(len(det_lt) / total_scen, 4),
            "phase_recall": f"{len(phases & all_attack)}/{n_phase}",
            "phase_recall_rate": round(len(phases & all_attack) / n_phase, 4) if n_phase else float("nan"),
            # Truc X bieu do PR: recall muc pha cua rieng ban lan tranh (min hon DR_LT 4 muc, khong lan pha thuong).
            "phase_recall_lt": f"{len(phases & lt_run)}/{n_lt}",
            "phase_recall_lt_rate": round(len(phases & lt_run) / n_lt, 4) if n_lt else float("nan"),
            "phases_detected": ",".join(sorted(phases)),
        }

    versions = sorted(set(data["rule_version"].dropna()) | set(v.upper() for v in args.versions))
    for ver in versions:
        g = data[data["rule_version"] == ver]
        unk, row = metrics_row(ver, g)
        unknown_phases |= unk
        rows.append(row)

    # Hang to hop (vd V3+V4 chay song song): hop canh bao cua cac phien ban duoc chon.
    comb = [v.strip().upper() for v in args.combine] if args.combine else None
    comb_name = "+".join(comb) if comb else None

    def sel(ver):
        """Chon nhom dong theo phien ban; neu la hang to hop thi hop nhieu phien ban."""
        if comb and ver == comb_name:
            return data[data["rule_version"].isin(comb)]
        return data[data["rule_version"] == ver]

    if comb:
        _, rowc = metrics_row(comb_name, sel(comb_name), dedup_tp=True)
        rows.append(rowc)
        versions = versions + [comb_name]

    if unknown_phases:
        print(f"[!] Pha la (khong thuoc ban thuong lan lan tranh), khong tinh vao DR_T/DR_LT: "
              f"{', '.join(sorted(unknown_phases))}. Kiem matched_scenario / BAN_LAN_TRANH.")

    # Sap theo thu tu logic (V1<V2<V3<V4<...), khong theo ASCII: "V3+V4" ('+'=0x2B) khong duoc dung truoc "V4".
    def _vkey(s):
        s = str(s)
        if "+" in s:
            nums = [int(x[1:]) for x in s.split("+") if x[1:].isdigit()]
            return (max(nums) if nums else 99, 1, s)   # hang to hop xep ngay sau phien ban don cung so
        return (int(s[1:]) if s[1:].isdigit() else 99, 0, s)
    out = pd.DataFrame(rows).sort_values("rule_version", key=lambda col: col.map(_vkey)).reset_index(drop=True)
    out.to_csv(args.out, index=False)
    pd.set_option("display.width", 160)
    print("[+] Bang Trade-off:")
    print(out.to_string(index=False))
    print(f"\n[+] Da ghi {args.out}")

    # Bang chi tiet theo kich ban (can cot 'scenario', do --scenario cua buoc gan nhan ghi vao)
    if "scenario" in data.columns:
        det = []
        for ver in versions:
            base = sel(ver)
            # Hang to hop: khu trung TP y het bang tong hop, de tong 3 dong SC1+SC2+SC3 cua V3+V4 o bang chi tiet
            # khop voi TP cua V3+V4 o bang tong hop.
            if comb and ver == comb_name:
                base, _ = dedup_tp_across_versions(base)
            for sc in sorted(scen_set) if scen_set else sorted(set(data["scenario"].dropna().map(fam))):
                g = base[base["scenario"].map(fam) == sc]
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
    elif args.by_scenario_out:
        # Khong co cot 'scenario' (vd lop EP-PS-4104 gan nhan khong ghi scenario) -> khong tao file am tham.
        print(f"[!] Bo qua --by-scenario-out {args.by_scenario_out}: input khong co cot 'scenario' "
              f"(lop endpoint bao cao nhu mot lop, khong tach theo kich ban). Khong ghi file.")
    # Ma tran phat hien theo tung pha (phase-level): DR theo ho kich ban che mat dong gop tung phien ban
    # (vd V3 bat SC3-P4C ma V4 bo lot, nhung ca hai van 3/3 o muc kich ban).
    all_phases = sorted(p for p in (BAN_THUONG | BAN_LAN_TRANH) if p in all_attack)
    pm = []
    for ver in versions:
        g = sel(ver)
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
