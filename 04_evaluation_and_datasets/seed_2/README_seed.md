# seed_2 (20260002)
Kiểm tra lặp lại, cùng phân phối với seed_1. Luật giống seed_1 (`RULE_VERSION.txt`), ngưỡng V3 dùng y nguyên của seed_1: 72 / 3 / 35.

Cách đọc vài số trong thư mục này:
- `v3_sc3_labeled.csv`: 1 FP lúc 13:26:31 (UTC), `SVC_HIS_Sync` đọc đúng 35 câu/phút, chạm N. Không đổi N.
- V2, V4 hơn seed_1 một TP vì pha 1B dài 312 giây, vượt cửa sổ gom 5 phút nên tách thành 2 cảnh báo.
- Từ lúc soak xong đến mốc baseline là 97 phút (seed_1 khoảng 6 phút), nên V2 có nhiều FP hơn. Bỏ quãng này ở cả hai seed: V2 là 12/98 (seed_1) và 13/90 (seed_2), các bản khác không đổi.
- `overlay_sc1_1b.txt`, 111/891 vị trí: không so tỉ lệ này với seed_1 vì độ dài baseline khác nhau. 1B nằm trọn trong lúc HIS chạy thì V3 báo 56/56 (seed_1: 67/67).
- `v4_variant_labeled.csv`, `alerts_variant/`: biến thể tắt audit trước (RUNBOOK 6b). `bien_the_6c.csv`, `alerts_drift/`, `drift_*`: RUNBOOK 6c. Không tính vào Precision.
