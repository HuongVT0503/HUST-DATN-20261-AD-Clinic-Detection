#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
calculate_confusion_matrix.py

Tu cac file canh bao da gan nhan (output cua label_alerts_from_ground_truth.py), tinh chi so cho V1-V4.

Precision = TP/(TP+FP) dem theo canh bao; Detection Rate dem theo kich ban; phase_recall_ngoai_v1 dem theo pha ngoai pham vi bat cua V1
(truc X cua bieu do). Dinh nghia va quy uoc: docs/METHODOLOGY.md muc 1, 2, 3, 5.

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


# NGOAI_V1 = cac pha ngoai pham vi bat cua V1: ne chu ky, hoac V1 thieu log SQL. Trong nhom thieu log SQL, P4C tach rieng
# vi dung de thu whitelist cua V4 (docs/METHODOLOGY.md muc 3).
BAN_THUONG = {"SC1-1A", "SC2-2A", "SC3-P3"}
NE_CHU_KY = {"SC1-1B", "SC1-1C", "SC2-2B", "SC2-2D"}      # ne chu ky cua V1. SC2-2C cham rieng (REPLAY_RUNBOOK muc 6c)
THIEU_NGUON_LOG = {"SC3-P2", "SC3-P4", "SC3-P5"}                    # V1 thieu log SQL 33205
NE_WHITELIST_V4 = {"SC3-P4C"}                                       # cung thieu log SQL, nham vao ngoai le single_record_lookup cua SC3-V4
NGOAI_V1 = NE_CHU_KY | THIEU_NGUON_LOG | NE_WHITELIST_V4


def dedup_tp_across_versions(g, quiet=False):
    """Hang to hop (vd V3+V4): pha bi nhieu phien ban bat chi giu TP cua phien ban co IT dong TP nhat o pha do (bao thu),
    FP giu hop (union): mot pha la mot su co, con moi canh bao gia van phai xu ly rieng (docs/METHODOLOGY.md muc 1).
    In ra cac pha ma idxmin khac idxmax de doi chieu. Tra ve (df, so_dong_TP_bi_loai)."""
    tp_mask = g["label"] == "TP"
    tp_rows = g[tp_mask]
    keep_idx = []
    removed = 0
    for key, grp in tp_rows.groupby(["matched_scenario", "matched_phase"], dropna=False):
        if grp["rule_version"].nunique() <= 1:
            keep_idx.extend(grp.index.tolist())
            continue
        sizes = grp.groupby("rule_version").size()
        if sizes.min() != sizes.max() and not quiet:
            print(f"[i] Pha {key}: so TP moi phien ban {sizes.to_dict()} -> giu {sizes.min()} (idxmin), idxmax se giu {sizes.max()}")
        kept = grp[grp["rule_version"] == sizes.idxmin()]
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
                    help="Pha khong chay trong lan thu nay -> loai khoi mau so "
                         "phase_recall de khong bi tinh la 'bo lot'.")
    ap.add_argument("--combine", nargs="*", default=None,
                    help="Danh gia to hop cac phien ban chay song song (vd --combine V3 V4): them 1 hang. "
                         "TP loai trung lap chi giua cac phien ban (pha bi nhieu phien ban bat chi tinh TP cua 1 phien "
                         "ban, giu phien ban it canh bao nhat o pha do (idxmin); khong gop 2 canh bao hop le trong cung "
                         "1 phien ban). Cot TP_overlap_removed = so TP trung giua phien ban bi loai. FP giu hop. "
                         "Event-level (TP_events/FP_events) tinh tren union truoc loai trung lap, chi khi to hop khong co V3; co V3 thi de NaN.")
    ap.add_argument("--known-fp-accounts", nargs="*", default=[],
                    help="Tai khoan hop le da biet nguon goc FP (vd SVC_Monitoring IT_Admin01). Chi them cot "
                         "FP_known/precision_excl_known, khong doi cot precision (docs/METHODOLOGY.md muc 5).")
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
    all_attack = {p for p in (BAN_THUONG | NGOAI_V1)
                  if (not scen_set or fam(p) in scen_set) and p not in skip}
    n_phase = len(all_attack)
    # Pha ngoai pham vi bat cua V1 co chay trong seed (mau so truc X bieu do PR).
    nv1_run = {p for p in NGOAI_V1 if p in all_attack}
    n_nv1 = len(nv1_run)

    rows = []
    unknown_phases = set()

    known = tuple(a.lower() for a in args.known_fp_accounts)
    ACC_COLS = ("winlog.event_data.SubjectUserName", "winlog.event_data.TargetUserName",
                "winlog.event_data.server_principal_name", "winlog.user.name")

    def count_known_fp(g):
        """So FP cua tai khoan trong --known-fp-accounts (bo phan @MIEN cua 4769 va MIEN\\ cua 33205)."""
        hit = pd.Series(False, index=g.index)
        for c in ACC_COLS:
            if c in g.columns:
                hit |= g[c].astype(object).fillna("").astype(str).str.split("\\").str[-1].str.split("@").str[0].str.lower().isin(known)
        return int((hit & (g["label"] == "FP")).sum())

    def metrics_row(ver, g, dedup_tp=False):
        tp_overlap_removed = 0
        # Event-level tinh tren union truoc khi loai trung lap; V3 va to hop co V3 de NaN (METHODOLOGY muc 1).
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
        unk = {p for p in phases if p not in BAN_THUONG and p not in NGOAI_V1}
        detected = {fam(p) for p in phases}
        det_t = {fam(p) for p in phases if p in BAN_THUONG}
        det_nv1 = {fam(p) for p in phases if p in NGOAI_V1}
        # 0 canh bao -> Precision khong xac dinh (0/0): de trong (NaN), khong gan 0 hay 1
        precision = tp / (tp + fp) if (tp + fp) > 0 else float("nan")
        fp_known = count_known_fp(g)
        n_excl = tp + fp - fp_known
        return unk, {
            "rule_version": ver,
            "TP": tp, "FP": fp, "alerts": int(len(g)),
            "precision": round(precision, 4),
            "FP_known": fp_known,
            "precision_excl_known": round(tp / n_excl, 4) if n_excl > 0 else float("nan"),
            "TP_events": tp_ev, "FP_events": fp_ev,
            "precision_event": round(precision_event, 4),
            "TP_overlap_removed": tp_overlap_removed,
            "detection_rate": round(len(detected) / total_scen, 4),
            "DR_T": f"{len(det_t)}/{total_scen}",
            "DR_NGOAI_V1": f"{len(det_nv1)}/{total_scen}",
            "DR_T_rate": round(len(det_t) / total_scen, 4),    # cot so de ve/mo bang Excel, khong bi doc thanh ngay
            "DR_NGOAI_V1_rate": round(len(det_nv1) / total_scen, 4),
            "phase_recall": f"{len(phases & all_attack)}/{n_phase}",
            "phase_recall_rate": round(len(phases & all_attack) / n_phase, 4) if n_phase else float("nan"),
            # Truc X bieu do PR: recall muc pha cua cac pha ngoai V1 (min hon DR_NGOAI_V1 4 muc, khong lan pha thuong).
            "phase_recall_ngoai_v1": f"{len(phases & nv1_run)}/{n_nv1}",
            "phase_recall_ngoai_v1_rate": round(len(phases & nv1_run) / n_nv1, 4) if n_nv1 else float("nan"),
            # Tach phase_recall_ngoai_v1 theo co che (docs/METHODOLOGY.md muc 3)
            "pha_ne_chu_ky": f"{len(phases & nv1_run & NE_CHU_KY)}/{len(nv1_run & NE_CHU_KY)}",
            "pha_thieu_nguon_log": f"{len(phases & nv1_run & THIEU_NGUON_LOG)}/{len(nv1_run & THIEU_NGUON_LOG)}",
            "pha_ne_whitelist_v4": f"{len(phases & nv1_run & NE_WHITELIST_V4)}/{len(nv1_run & NE_WHITELIST_V4)}",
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
        print(f"[!] Pha la (khong co trong BAN_THUONG/NGOAI_V1), khong tinh vao DR_T/DR_NGOAI_V1: "
              f"{', '.join(sorted(unknown_phases))}. Kiem matched_scenario / NGOAI_V1.")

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
            # Loai trung lap nhu bang tong hop de tong cac dong khop nhau.
            if comb and ver == comb_name:
                base, _ = dedup_tp_across_versions(base, quiet=True)   # bang tong hop da in
            for sc in sorted(scen_set) if scen_set else sorted(set(data["scenario"].dropna().map(fam))):
                g = base[base["scenario"].map(fam) == sc]
                tp_g = g[g["label"] == "TP"]
                ph = {str(s).strip().upper() for s in tp_g["matched_scenario"].dropna() if str(s).strip()}
                det.append({"rule_version": ver, "scenario": sc, "alerts": int(len(g)),
                            "TP": int(len(tp_g)), "FP": int((g["label"] == "FP").sum()),
                            "detected_T": "yes" if ph & BAN_THUONG else "no",
                            "detected_NGOAI_V1": "yes" if ph & NGOAI_V1 else "no",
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
    # Ma tran phat hien theo tung pha
    all_phases = sorted(p for p in (BAN_THUONG | NGOAI_V1) if p in all_attack)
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
