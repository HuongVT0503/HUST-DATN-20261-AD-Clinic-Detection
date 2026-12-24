#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
plot_precision_recall_tradeoff.py

Doc metrics_summary.csv (dau ra cua calculate_confusion_matrix.py) va ve 2 bieu do luu vao figures/:
  1) Precision vs phase-level recall (ban lan tranh) cua cac phien ban luat - scatter, cac mo hinh do RIENG
     (khong noi duong). Truc X = phase_recall_lt_rate.
  2) Cot so False Positive theo phien ban (truc quan "giam nhieu").

Vi du:
  python3 -I plot_precision_recall_tradeoff.py --metrics metrics_summary.csv --outdir ../figures

"""
import argparse
import os
import sys
import pandas as pd
import matplotlib
matplotlib.use("Agg")  # khong can GUI
import matplotlib.pyplot as plt

plt.rcParams["font.family"] = "DejaVu Sans"  # co san trong matplotlib, du dau tieng Viet


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--metrics", default="metrics_summary.csv")
    ap.add_argument("--outdir", default="../figures")
    args = ap.parse_args()

    if not os.path.exists(args.metrics):
        sys.exit(f"[!] Khong thay {args.metrics}. Chay calculate_confusion_matrix.py truoc.")
    df = pd.read_csv(args.metrics)
    # Truc recall cua bieu do PR = phase_recall_lt_rate (so PHA V1-evasive bat duoc / tong pha V1-evasive).
    # KHONG dung detection_rate muc ho kich ban (V1 bat 3 pha thuong -> 1.0 du bo lot moi pha evasive) va cung
    # KHONG dung DR_LT_rate (chi 4 muc 0/3..3/3 -> cac phien ban de chong len x=1.0, che mat khac biet that).
    for c in ("rule_version", "precision", "phase_recall_lt_rate", "FP"):
        if c not in df.columns:
            sys.exit(f"[!] {args.metrics} thieu cot '{c}'. Chay lai calculate_confusion_matrix.py ban moi.")
    # Sap theo thu tu LOGIC (V1<V2<V3<V4<...), KHONG theo ASCII: neu khong "V3+V4" ('+'=0x2B) se dung TRUOC "V4"
    # ('4'=0x34) -> bang/bieu do ra V1,V2,V3,V3+V4,V4. Khoa: so cua phien ban don; hang to hop xep sau, canh phien ban cuoi.
    def _vkey(v):
        s = str(v)
        if "+" in s:                                   # hang to hop (vd V3+V4) -> dung sau phien ban cuoi cua no
            nums = [int(x[1:]) for x in s.split("+") if x[1:].isdigit()]
            return (max(nums) if nums else 99, 1, s)   # (so lon nhat, sau phien ban don cung so, giu nhan)
        return (int(s[1:]) if s[1:].isdigit() else 99, 0, s)
    df = df.sort_values("rule_version", key=lambda col: col.map(_vkey)).reset_index(drop=True)
    os.makedirs(args.outdir, exist_ok=True)

    # --- Bieu do 1: Precision - phase-level recall (ban lan tranh) ---
    # 4 phien ban (+ hang to hop neu co) la cac MO HINH DO RIENG -> scatter, KHONG noi duong:
    # duong noi tren do thi khoa hoc ham y thu tu tuyen tinh / quy dao toi uu, sai ban chat "do rieng".
    df["y"] = df["precision"].fillna(0)   # 0 canh bao: Precision khong xac dinh -> diem rong o y=0
    fig, ax = plt.subplots(figsize=(7, 5.5))
    for (x, y), g in df.groupby(["phase_recall_lt_rate", "y"]):
        empty = g["precision"].isna().all()
        ax.plot(x, y, "o", ms=9, mec="#2563eb", mfc="white" if empty else "#2563eb", zorder=3)
        name = ", ".join(g["rule_version"].astype(str))   # cac phien ban trung toa do -> gop nhan
        label = f"{name} (0 cảnh báo)" if empty else f"{name} ({x:.2f}; {y:.4g})"
        ax.annotate(label, (x, y), textcoords="offset points",
                    xytext=(10, -14) if empty else (10, -4) if x > 0.8 else (10, 8), color="#111827", zorder=4)
    ax.set_xlabel("Tỉ lệ phát hiện pha lẩn tránh (số pha lẩn tránh bắt được / tổng pha lẩn tránh)")
    ax.set_ylabel("Precision")
    ax.set_title("Precision và tỉ lệ phát hiện pha lẩn tránh của các phiên bản luật (các mô hình đo riêng)")
    ax.set_xlim(-0.04, 1.18); ax.set_ylim(-0.08, 1.12)
    ax.set_xticks([0, 0.2, 0.4, 0.6, 0.8, 1.0])   # chua le phai cho nhan trung toa do
    ax.grid(True, alpha=0.3)
    p1 = os.path.join(args.outdir, "precision_recall_tradeoff.png")
    fig.tight_layout(); fig.savefig(p1, dpi=300); plt.close(fig)

    # --- Bieu do 2: FP theo phien ban ---
    fig, ax = plt.subplots(figsize=(6, 4))
    ax.bar(df["rule_version"].astype(str), df["FP"], color="#dc2626")
    for i, v in enumerate(df["FP"]):
        ax.text(i, v, str(v), ha="center", va="bottom")
    ax.set_xlabel("Phiên bản luật")
    ax.set_ylabel("Số cảnh báo giả (FP, thang symlog)")
    ax.set_yscale("symlog", linthresh=10)  # V2 FP lon hon han -> thang log de cot nho van thay
    ax.set_title("Số cảnh báo giả theo phiên bản")
    p2 = os.path.join(args.outdir, "false_positive_by_version.png")
    fig.tight_layout(); fig.savefig(p2, dpi=300); plt.close(fig)

    print(f"[+] Da luu:\n    {p1}\n    {p2}")


if __name__ == "__main__":
    main()
