# seed_1 (20225135)
Ngưỡng V3 chốt từ baseline, seed_2 dùng y nguyên:
- SC1: N = 72 sự kiện / 1 phút / source.ip
- SC2: N = 3 SPN / 10 phút / TargetUserName
- SC3: N = 35 câu / 1 phút / server_principal_name (tính trước: không quá 40)

Cách đọc vài số trong thư mục này (chi tiết: `docs/METHODOLOGY.md` mục 5, 6, 8):
- `fp_v4.txt`, `alerts_v4_sc1_labeled.csv`: cảnh báo lúc 16:15:08 (UTC) tra `MSSQLSvc/SRV02` có tài khoản `UNAVAILABLE` và không có IP. Tài khoản là `SVC_HIS_Database`, xác định qua SID
  trong log gốc (`System/Security/UserID` của Event 1644 trên DC01). CSV không xuất cột SID. Máy SRV02 là suy ra từ Event 4624 ngay trước đó.
- `event_counts.csv` ghi `SVC_Monitoring` xin 6 vé, `fp_v4.txt` ghi n=5: vé thứ 6 tới tài khoản máy `WS01$`, luật SC2 loại vé tới tài khoản máy.
- `overlay_sc1_1b.txt`, 109/168 vị trí: 1B nằm trọn trong lúc HIS chạy thì V3 báo 67/67; cả 59 vị trí không báo đều bắt đầu trước khi HIS chạy.
