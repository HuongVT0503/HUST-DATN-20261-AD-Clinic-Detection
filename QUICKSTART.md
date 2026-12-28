# QUICKSTART — 10 bước từ AWS đến số liệu

> Bản điều hướng ngắn. Chi tiết từng bước xem file được nhắc.
> Toàn bộ là lab cô lập, dữ liệu giả lập. Đọc cảnh báo an toàn trong guide trước khi làm.

| # | Bước | Làm ở đâu | Tài liệu chi tiết |
|---|------|-----------|-------------------|
| 1 | Tạo Security Group + ghim Private IP tĩnh cho 3 máy (WS01 = 172.31.10.30 nằm trong whitelist V4) | AWS Console | `AWS_EC2_3VM_DEPLOYMENT_GUIDE.md` §1 |
| 2 | Launch 3 EC2 Windows Server 2022 (DC01, SRV02, WS01), đưa repo lên `C:\` | AWS / RDP | guide §1–2 |
| 3 | DC01: dựng forest + 205 user + telemetry + Sysmon | DC01 | guide §3 |
| 4 | SRV02: SQL + SMB + Audit + Sysmon -> chạy khối kiểm tra §4.1 | SRV02 | guide §4 |
| 5 | WS01: join + quyền + Sysmon | WS01 | guide §5 |
| 6 | Bật sinh nhiễu: driver `Invoke-ClinicNoiseSoak.ps1` (giao ca + đồng bộ HIS + IT admin trên WS01, backup trên SRV02) khoảng 20 phút; xong cả hai máy thì chạy `Invoke-ReportBurstCluster.ps1` trên WS01 để ghi mốc baseline | WS01 + SRV02 | guide §6, §6.1 |
| 7 | Chạy 3 kịch bản tấn công (ghi ground truth) | WS01 (Kịch bản 1, 2), SRV02 (Kịch bản 3) | guide §7 |
| 8 | Xuất đủ `.evtx` (Sysmon, Security, Application, Directory Service, PowerShell/Operational) + 2 file ground truth + `sid_samaccountname_map.csv`. Riêng seed_2 chạy thêm hai đợt biến thể, xuất log riêng (guide §8.6): 8.6a gồm cụm báo cáo 40 câu, pha 2C, ba ca tài khoản dịch vụ bị chiếm; 8.6b đổi thứ tự tắt audit | 3 máy | guide §8 + bảng §11 |
| 9 | Terminate EC2 -> bật ELK trên WSL2, nạp `.evtx`, chạy luật V1->V4, xuất CSV | WSL2/Docker | `04_.../REPLAY_RUNBOOK.md` |
| 10 | Gán nhãn + tính Precision, tỉ lệ pha bắt được + vẽ biểu đồ | `notebooks_and_scripts/` | `REPLAY_RUNBOOK.md` §6 |

**Kết quả cuối:** `metrics_summary.csv` + `figures/precision_recall_tradeoff.png` + `figures/precision_signature_evasion.png` + `figures/false_positive_by_version.png`.

**4 điểm dễ lỗi:**
1. WS01 không đúng IP 172.31.10.30 -> whitelist V4 sai (guide §1.2). Đồng bộ HIS chạy trên SRV02 (loopback) -> không có 4769 hợp lệ (guide §6, §8.2).
2. SQL Audit không bật/sai edition -> mất toàn bộ 33205 của Kịch bản 3 (guide §4.1).
3. Xuất thiếu Sysmon/Security log -> Kịch bản 1 & 3 bị bỏ lọt tấn công oan (guide §8 + §11).
4. Terminate DC01 khi chưa xuất bảng SID -> Event 4104 không có tên tài khoản (guide §8).
