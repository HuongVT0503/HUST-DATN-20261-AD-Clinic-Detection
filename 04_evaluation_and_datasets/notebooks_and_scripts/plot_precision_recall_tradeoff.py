#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
plot_precision_recall_tradeoff.py

Doc metrics_summary.csv (dau ra cua calculate_confusion_matrix.py) va ve 2 bieu do luu vao figures/:
  1) Precision vs Detection Rate (ban lan tranh) cua 4 phien ban luat (4 mo hinh do rieng).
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
    # Truc recall cua bieu do PR la DR_LT_rate (bat tan cong LAN TRANH) - KHONG dung detection_rate muc ho
    # kich ban (V1 bat 3 pha thuong -> 1.0 du bo lot moi pha lan tranh, se lat nguoc ket luan do an).
    for c in ("rule_version", "precision", "DR_LT_rate", "DR_T_rate", "FP"):
        if c not in df.columns:
            sys.exit(f"[!] {args.metrics} thieu cot '{c}'. Chay lai calculate_confusion_matrix.py ban moi.")
    df = df.sort_values("rule_version").reset_index(drop=True)
    os.makedirs(args.outdir, exist_ok=True)

    # --- Bieu do 1: Precision - Detection Rate (lan tranh) ---
    df["y"] = df["precision"].fillna(0)   # 0 canh bao: Precision khong xac dinh -> diem rong o y=0
    fig, ax = plt.subplots(figsize=(7, 5.5))
    # Quy dao V1->V4 theo DR_LT (recall lan tranh) - duong chinh.
    ax.plot(df["DR_LT_rate"], df["y"], linestyle="--", linewidth=1.5, color="#2563eb", zorder=2,
            label="Đường nối (chỉ để dễ theo dõi, không phải tiến hóa)")
    for (x, y), g in df.groupby(["DR_LT_rate", "y"]):
        empty = g["precision"].isna().all()
        ax.plot(x, y, "o", ms=9, mec="#2563eb", mfc="white" if empty else "#2563eb", zorder=3)
        name = ", ".join(g["rule_version"].astype(str))   # cac phien ban trung toa do -> gop nhan
        label = f"{name} (0 cảnh báo)" if empty else f"{name} ({x:.2f}; {y:.4g})"
        ax.annotate(label, (x, y), textcoords="offset points",
                    xytext=(10, -14) if empty else (10, -4) if x > 0.8 else (10, 8), color="#111827", zorder=4)
    # Tham chieu: recall ban THUONG (DR_T) - diem xam, khong noi duong (cho thay V1 bat het ban thuong
    # nhung 0 ban lan tranh -> tach bach dong gop that cua tung phien ban).
    ax.plot(df["DR_T_rate"], df["y"], "s", ms=7, mec="#9ca3af", mfc="none", zorder=2,
            label="Recall bản thường (DR_T) — tham chiếu")
    ax.set_xlabel("Detection Rate bản lẩn tránh (DR_LT)")
    ax.set_ylabel("Precision")
    ax.set_title("Precision và Detection Rate bản lẩn tránh của 4 phiên bản luật")
    ax.set_xlim(-0.04, 1.34); ax.set_ylim(-0.08, 1.12)
    ax.set_xticks([0, 0.2, 0.4, 0.6, 0.8, 1.0])   # chua le phai cho nhan V2, V4
    ax.legend(loc="lower right", fontsize=8)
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
