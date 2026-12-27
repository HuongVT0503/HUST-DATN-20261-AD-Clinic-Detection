#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
plot_precision_recall_tradeoff.py

Doc metrics_summary.csv (dau ra cua calculate_confusion_matrix.py) va ve 2 bieu do luu vao figures/:
  1) Precision vs phase-level recall (pha ngoai V1) cua cac phien ban luat - scatter, cac mo hinh do rieng
     (khong noi duong). Truc X = phase_recall_ngoai_v1_rate. Bang duoi bieu do tach so pha bat duoc theo ly do V1 bo lot (METHODOLOGY muc 3).
  2) Cot FP theo phien ban, dat canh nhau muc canh bao (FP) va muc su kien (FP_events, chi V1/V2/V4).
  3) Khi co --by-scenario: hinh phu chi gom 4 pha ne chu ky (1B, 1C, 2B, 2D), precision_signature_evasion.png. Precision tinh rieng tren
     canh bao SC1 va SC2 de hai truc cung noi ve mot tap (METHODOLOGY muc 2).
  V3 va hang to hop co V3 ve diem vuong, diem rong = 0 canh bao: cach gom canh bao khac V1/V2/V4 (docs/METHODOLOGY.md muc 1).

Vi du:
  python3 -I plot_precision_recall_tradeoff.py --metrics metrics_summary.csv --by-scenario metrics_by_scenario.csv --outdir ../figures

"""
import argparse
import os
import sys
import pandas as pd
import matplotlib
matplotlib.use("Agg")  # khong can gui
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D

plt.rcParams["font.family"] = "DejaVu Sans"  # co san trong matplotlib, du dau tieng Viet


def frac(g, x, col):
    """Nhan truc X dang phan so k/n (mau so khac nhau giua 2 seed); file cu khong co cot nay thi ghi so thap phan."""
    return str(g[col].iloc[0]) if col in g.columns else f"{x:.2f}"


def scatter(ax, d, xcol, fraccol):
    """Ve diem (xcol, y) cua tung phien ban, khong noi duong. Can cot y va empty (empty = 0 canh bao, Precision khong xac dinh)."""
    for (x, y, empty), g in d.groupby([xcol, "y", "empty"]):
        has_v3 = g["rule_version"].astype(str).str.contains("V3").any()
        ax.plot(x, y, "s" if has_v3 else "o", ms=9, mec="#2563eb", mfc="white" if empty else "#2563eb", zorder=3)
        name = ", ".join(g["rule_version"].astype(str))   # cac phien ban trung toa do -> gop nhan
        label = f"{name} (0 cảnh báo)" if empty else f"{name} ({frac(g, x, fraccol)}; {y:.4g})"
        left = x > 0.6   # nua phai: nhan ve ben trai diem; x = 1 dat cao hon, con lai dat thap hon de hai nhan canh nhau khong de len nhau
        ax.annotate(label, (x, y), textcoords="offset points", ha="right" if left else "left",
                    xytext=(10, -14) if empty else (-8, 8 if x >= 1 else -16) if left else (10, 8),
                    color="#111827", zorder=4)

    def mk(marker, face, text):
        return Line2D([], [], ls="", marker=marker, ms=8, mec="#2563eb", mfc=face, label=text)
    ax.legend(handles=[mk("o", "#2563eb", "V1, V2, V4 (gom cảnh báo 5 phút)"),
                       mk("s", "#2563eb", "V3 hoặc tổ hợp có V3 (cửa sổ trượt)"),
                       mk("o", "white", "Ký hiệu rỗng: 0 cảnh báo, Precision không xác định")],
              fontsize=8, loc="upper center", bbox_to_anchor=(0.5, -0.13), ncol=1, frameon=False)
    ax.set_xlim(-0.05, 1.08); ax.set_ylim(-0.08, 1.12)
    ax.set_xticks([0, 0.2, 0.4, 0.6, 0.8, 1.0])
    ax.grid(True, alpha=0.3)


def plot_signature_evasion(df, by_scenario, outdir):
    """Hinh phu: truc X = ti le bat 4 pha ne chu ky, truc Y = Precision chi tren canh bao SC1 va SC2."""
    if "pha_ne_chu_ky" not in df.columns:
        sys.exit("[!] metrics_summary thieu cot 'pha_ne_chu_ky'. Chay lai calculate_confusion_matrix.py ban moi.")
    bs = pd.read_csv(by_scenario)
    for c in ("rule_version", "scenario", "TP", "FP"):
        if c not in bs.columns:
            sys.exit(f"[!] {by_scenario} thieu cot '{c}'.")
    s = bs[bs["scenario"].isin(["SC1", "SC2"])].groupby("rule_version")[["TP", "FP"]].sum()
    d = df[["rule_version", "pha_ne_chu_ky"]].copy()
    k = d["pha_ne_chu_ky"].astype(str).str.extract(r"^(\d+)/(\d+)$").astype(float)
    d["x"] = k[0] / k[1]
    if d["x"].isna().any():
        sys.exit("[!] Cot 'pha_ne_chu_ky' khong dung dang k/n.")
    tp = d["rule_version"].map(s["TP"]).fillna(0)
    total = tp + d["rule_version"].map(s["FP"]).fillna(0)
    d["empty"] = total == 0
    d["y"] = (tp / total.where(total > 0)).fillna(0)
    fig, ax = plt.subplots(figsize=(7, 5.5))
    scatter(ax, d, "x", "pha_ne_chu_ky")
    ax.set_xlabel("Tỉ lệ phát hiện pha né chữ ký của V1 (1B, 1C, 2B, 2D)")
    ax.set_ylabel("Precision (chỉ cảnh báo của SC1 và SC2)")
    ax.set_title("Precision và tỉ lệ phát hiện pha né chữ ký của V1")
    p = os.path.join(outdir, "precision_signature_evasion.png")
    fig.tight_layout(); fig.savefig(p, dpi=300, bbox_inches="tight"); plt.close(fig)
    return p


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--metrics", default="metrics_summary.csv")
    ap.add_argument("--by-scenario", default=None, help="metrics_by_scenario.csv: ve them hinh phu 4 pha ne chu ky")
    ap.add_argument("--outdir", default="../figures")
    args = ap.parse_args()

    if not os.path.exists(args.metrics):
        sys.exit(f"[!] Khong thay {args.metrics}. Chay calculate_confusion_matrix.py truoc.")
    df = pd.read_csv(args.metrics)
    # Truc recall = phase_recall_ngoai_v1_rate (so pha ngoai V1 bat duoc / tong pha ngoai V1). Ly do chon: docs/METHODOLOGY.md muc 2.
    for c in ("rule_version", "precision", "phase_recall_ngoai_v1_rate", "FP"):
        if c not in df.columns:
            sys.exit(f"[!] {args.metrics} thieu cot '{c}'. Chay lai calculate_confusion_matrix.py ban moi.")
    # Sap theo thu tu logic (V1<V2<V3<V4<...), khong theo ASCII: neu khong "V3+V4" ('+'=0x2B) se dung truoc "V4"
    # ('4'=0x34) -> bang/bieu do ra V1,V2,V3,V3+V4,V4. Khoa: so cua phien ban don; hang to hop xep sau, canh phien ban cuoi.
    def _vkey(v):
        s = str(v)
        if "+" in s:                                   # hang to hop (vd V3+V4) -> dung sau phien ban cuoi cua no
            nums = [int(x[1:]) for x in s.split("+") if x[1:].isdigit()]
            return (max(nums) if nums else 99, 1, s)   # (so lon nhat, sau phien ban don cung so, giu nhan)
        return (int(s[1:]) if s[1:].isdigit() else 99, 0, s)
    df = df.sort_values("rule_version", key=lambda col: col.map(_vkey)).reset_index(drop=True)
    os.makedirs(args.outdir, exist_ok=True)

    # --- Bieu do 1: Precision - phase-level recall (pha ngoai V1) ---
    # Scatter, khong noi duong (ly do: docs/METHODOLOGY.md muc 2).
    df["y"] = df["precision"].fillna(0)   # 0 canh bao: Precision khong xac dinh -> diem rong o y=0
    fig, ax = plt.subplots(figsize=(7, 5.5))
    df["empty"] = df["precision"].isna()   # tach khoi Precision = 0 (co canh bao nhung khong co TP) khi trung toa do
    scatter(ax, df, "phase_recall_ngoai_v1_rate", "phase_recall_ngoai_v1")
    ax.set_xlabel("Tỉ lệ phát hiện pha ngoài phạm vi bắt của V1 (số pha bắt được / tổng số pha)")
    ax.set_ylabel("Precision")
    ax.set_title("Precision và tỉ lệ phát hiện pha ngoài phạm vi bắt của V1")
    p1 = os.path.join(args.outdir, "precision_recall_tradeoff.png")
    fig.tight_layout()
    # Mot phan truc X den tu viec bat them SQL Audit, nen bang tach nhom pha di lien voi bieu do.
    mech = [("pha_ne_chu_ky", "Né chữ ký V1"), ("pha_thieu_nguon_log", "Thiếu log SQL\n(P2, P4, P5)"), ("pha_ne_whitelist_v4", "Thiếu log SQL,\nthử V4 (P4C)"),
            ("phase_recall_ngoai_v1", "Tổng (trục X)")]
    if all(c in df.columns for c, _ in mech):
        h = 0.28 * (len(df) + 1.8) / 5.5
        tab = ax.table(cellText=[[str(r[c]) for c, _ in mech] for _, r in df.iterrows()], rowLabels=list(df["rule_version"].astype(str)),
                       colLabels=[n for _, n in mech], cellLoc="center", bbox=[0.02, -0.36 - h * 1.3, 0.98, h * 1.3])
        tab.auto_set_font_size(False); tab.set_fontsize(8)
        for c in range(len(mech)):
            tab[0, c].set_height(tab[0, c].get_height() * 1.8)   # dong tieu de co 2 dong chu
    else:
        print("[!] metrics thieu cot tach nhom pha, bieu do khong co bang di kem. Chay lai calculate_confusion_matrix.py ban moi.")
    fig.savefig(p1, dpi=300, bbox_inches="tight"); plt.close(fig)

    # --- Bieu do 2: FP theo phien ban, muc canh bao va muc su kien ---
    fig, ax = plt.subplots(figsize=(7, 4))
    xs = range(len(df)); w = 0.4
    ax.bar([i - w / 2 for i in xs], df["FP"], w, color="#dc2626", label="FP (cảnh báo)")
    for i, v in enumerate(df["FP"]):
        ax.text(i - w / 2, v, str(v), ha="center", va="bottom", fontsize=8)
    if "FP_events" in df.columns:
        fe = df["FP_events"]
        ax.bar([i + w / 2 for i in xs], fe.fillna(0), w, color="#f59e0b", label="FP_events (sự kiện, không có ở V3 và V3+V4)")
        for i, v in enumerate(fe):
            if pd.notna(v):
                ax.text(i + w / 2, v, str(int(v)), ha="center", va="bottom", fontsize=8)
    ax.set_xticks(list(xs)); ax.set_xticklabels(df["rule_version"].astype(str))
    ax.legend(fontsize=8)
    ax.set_xlabel("Phiên bản luật")
    ax.set_ylabel("Số FP (thang symlog)")
    ax.set_yscale("symlog", linthresh=10)
    ax.set_ylim(0, max(1, max(df["FP"].max(), df["FP_events"].max() if "FP_events" in df.columns else 0)) * 3)   # chua cho nhan so tren cot cao nhat  # V2 FP lon hon han -> thang log de cot nho van thay
    ax.set_title("Số cảnh báo giả theo phiên bản")
    p2 = os.path.join(args.outdir, "false_positive_by_version.png")
    fig.tight_layout(); fig.savefig(p2, dpi=300); plt.close(fig)

    print(f"[+] Da luu:\n    {p1}\n    {p2}")

    # --- Bieu do 3 (tuy chon): chi 4 pha ne chu ky ---
    if args.by_scenario:
        if not os.path.exists(args.by_scenario):
            sys.exit(f"[!] Khong thay {args.by_scenario}. Chay calculate_confusion_matrix.py voi --by-scenario-out truoc.")
        print(f"    {plot_signature_evasion(df, args.by_scenario, args.outdir)}")


if __name__ == "__main__":
    main()
