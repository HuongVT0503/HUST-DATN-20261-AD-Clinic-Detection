# Thông tư 13/2025/TT-BYT: Hồ sơ bệnh án điện tử và bảo toàn tính toàn vẹn CSDL

Căn cứ pháp lý và đặc tả kỹ thuật cho nhánh bảo vệ toàn vẹn bệnh án điện tử.
Áp dụng cho: `01_clinic_lab_and_noise/his_mssql_database/`, `02_telemetry_and_scenarios/scenario_03_his_db_tampering/`, `03_siem_rules_v1_to_v4/v4_contextual_clinic_tuned/sc3_v4_his_emr_tampering_critical_tt13.yml`.

## 1. Thông tin văn bản

| Thuộc tính | Thông tư 13/2025/TT-BYT |
| --- | --- |
| Cơ quan ban hành | Bộ Y tế |
| Số hiệu | 13/2025/TT-BYT |
| Ngày ban hành | 06/06/2025 |
| Người ký | Thứ trưởng Nguyễn Tri Thức |
| Hiệu lực | 21/07/2025 |
| Căn cứ | Luật Khám bệnh, chữa bệnh năm 2023 |
| Thay thế | Thông tư 46/2018/TT-BYT (và một số quy định liên quan về bệnh án điện tử tại Thông tư 54/2017/TT-BYT) |

Lộ trình triển khai (Điều 4 khoản 2) chia làm hai nhóm:

- Các bệnh viện: hoàn thành triển khai hồ sơ bệnh án điện tử chậm nhất 30/09/2025.
- Các cơ sở khám chữa bệnh khác có điều trị nội trú, điều trị ban ngày hoặc ngoại trú (gồm phòng khám đa khoa): hoàn thành chậm nhất 31/12/2026.

Phòng khám trong đồ án thuộc nhóm thứ hai nên mốc bắt buộc là 31/12/2026.

## 2. Những thay đổi cốt lõi của Thông tư 13/2025 với phòng khám vừa và nhỏ

Trước 21/07/2025, Thông tư 46/2018/TT-BYT yêu cầu cơ sở phải đạt mức cao theo Thông tư 54/2017/TT-BYT mới được triển khai bệnh án điện tử, nên hầu hết phòng khám nhỏ chưa làm được.

Thông tư 13/2025 gỡ rào cản đó nhưng kèm áp lực bảo mật:
1. Gỡ yêu cầu mức cao, chỉ cần bảo đảm hạ tầng nền tảng (máy chủ CSDL, mạng LAN, lưu trữ sao lưu, phần mềm an toàn thông tin) và đạt an toàn hệ thống thông tin Cấp độ 2 hoặc Cấp độ 3 theo Nghị định 85/2016/NĐ-CP và Thông tư 12/2022/TT-BTTTT. Hệ quả là nhiều phòng khám chuyển sang CSDL bệnh án điện tử (`SRV02`) xác thực tập trung qua Active Directory (`DC01`) trong 2025 đến 2026, trong khi IT vẫn chỉ 2 đến 3 người kiêm nhiệm.
2. Liên kết số định danh cá nhân (CCCD) với mỗi hồ sơ, và xác nhận bằng chữ ký số, sinh trắc học hoặc phương thức xác nhận điện tử hợp lệ. Hồ sơ bệnh án điện tử khi đó có giá trị pháp lý như bệnh án giấy theo Điều 69 Luật Khám bệnh, chữa bệnh.
3. Toàn vẹn dữ liệu và hạn chế xóa: bệnh án đã ký xác nhận phải giữ toàn vẹn, không chỉnh sửa hay xóa vật lý trái phép; mọi đính chính thực hiện theo cơ chế ghi thêm phiên bản có lưu người sửa và thời gian. Thông tư 13/2025/TT-BYT không tự đặt thời hạn lưu trữ; bệnh án điện tử lưu trữ theo quy định về hồ sơ bệnh án của Luật Khám bệnh, chữa bệnh hiện hành — **Điều 69 Luật số 15/2023/QH15** (Luật KBCB 2009 với Điều 59 đã hết hiệu lực từ 01/01/2024) — và pháp luật về lưu trữ. Luật 15/2023/QH15 không tự ghi số năm như khoản 3 Điều 59 Luật 2009. Thời hạn hiện hành theo Phụ lục Thông tư 33/2025/TT-BYT (hiệu lực 01/07/2025, thay Thông tư 53/2017/TT-BYT; điểm a khoản 2 Điều 1 áp dụng cả cho tài liệu điện tử): bệnh án tử vong 30 năm (dòng 39); bệnh án tâm thần, tai nạn lao động, tai nạn giao thông 20 năm (dòng 40); bệnh án nội trú, ngoại trú 10 năm (dòng 44). Thông tư 53/2017 trước đó ghi tai nạn lao động/sinh hoạt 15 năm. Đồ án không dựa vào các mốc này, chỉ nêu để thấy dấu vết truy cập bệnh án phải giữ lâu hơn nhiều so với vòng quay `.evtx` mặc định.

## 3. Ánh xạ sang CSDL và kịch bản tấn công số 3

### 3.1. Lược đồ CSDL (`Init_HIS_EMR_Schema.sql`)

Bảng `HoSoBenhAn` phản ánh cấu trúc bệnh án điện tử: các trường định danh và lâm sàng (`MaBenhAn`, `SoCCCD`, `MaTheBHYT`, `HoTen`, `NgaySinh`, `ChanDoanICD10`, `PhacDoDieuTri`, `BacSiDieuTri` liên kết tài khoản AD `BS_*`) và các trường kiểm soát tính toàn vẹn (`ChuKySoPKI` chữ ký số, `DaKySoTT13` cờ đã ký, `NgayCapNhat`). Tên cột đúng như trong `Init_HIS_EMR_Schema.sql`.

### 3.2. Cấu hình kiểm toán (`Configure_SQL_Server_Audit_33205.sql`)

- Server Audit đẩy nhật ký xuống Windows Application Log để sinh Event ID 33205 (nguồn MSSQLSERVER), cho Winlogbeat thu về SIEM.
- Database Audit Specification giám sát SELECT, INSERT, UPDATE, DELETE trên bảng `HoSoBenhAn` và nhóm sự kiện thay đổi trạng thái kiểm toán.
- Mọi lần bật `xp_cmdshell` qua `sp_configure` sinh Event ID 15457 trong Application Log.

### 3.3. Hướng leo thang cho Kịch bản 3

Kịch bản 3 cần một mốc hành vi sinh 33205 đổi role để luật V4 bắt. Từ quyền local admin trên SRV02, kẻ tấn công đưa SQL về single-user
mode để có quyền sysadmin, rồi ghi quyền vĩnh viễn bằng `ALTER SERVER ROLE sysadmin ADD MEMBER`. Cách này chỉ dùng công cụ có sẵn của
Windows/SQL và sinh đúng một bản ghi 33205 đổi role.
Nguồn: Microsoft Learn "Connect to SQL Server When System Administrators Are Locked Out".

Ghi chú phạm vi: `SVC_HIS_Database` không được cấp sẵn sysadmin, chỉ có quyền ở mức database để HIS chạy, nên kẻ tấn công phải leo quyền
như trên. Nếu cấp dư sẵn sysadmin thì sẽ không có mốc đổi role để đo.

## 4. Yêu cầu của Thông tư 13 trong luật V4

Yêu cầu của Thông tư 13/2025 được đưa vào luật `sc3_v4_his_emr_tampering_critical_tt13.yml`:

| Hành vi trên CSDL bệnh án (`SRV02`) | Tính chất theo TT13 | Dấu vết kiểm toán (khi Audit đang bật) | Logic luật V4 |
| --- | --- | --- | --- |
| HIS đọc ghi bệnh án định kỳ và đồng bộ XML BHYT | Hợp pháp (đúng tài khoản dịch vụ của phần mềm HIS) | Event ID 33205 action SELECT từ `SVC_HIS_Sync` (chỉ có `db_datareader`; luật không có nhánh giám sát INSERT) (HIS client ở máy trạm `WS01`) | Loại trừ theo ngữ cảnh để giảm cảnh báo giả |
| SELECT bảng `HoSoBenhAn` ngoài hai trường hợp hợp lệ của HIS | Vi phạm phân quyền truy cập bệnh án | 33205 action SELECT. Người rà soát đối chiếu thủ công với 4769 (vé TGS tới `SVC_HIS_Database`) theo Playbook, không có luật tương quan tự động | Cảnh báo, chỉ miễn trừ `SVC_HIS_Sync` và `SVC_HIS_Report` khi tra cứu một hồ sơ |
| UPDATE, DELETE, DROP, TRUNCATE trên bảng `HoSoBenhAn` | Bệnh án đã ký không được sửa hay xóa trái phép. 33205 không cho biết hồ sơ đã ký hay chưa nên báo mọi lệnh | 33205 có `object_name` = `HoSoBenhAn` và `action_id` là `UP` (UPDATE), `DL` (DELETE, TRUNCATE) hoặc `DR` (DROP) | Không whitelist cho bất kỳ ai kể cả `SVC_HIS_Sync` hay `sa`, mức critical. Giới hạn của nhánh UPDATE và ranh giới với tầng CSDL: `docs/METHODOLOGY.md` mục 9 |
| Sửa, tắt, xóa Audit hoặc bật `xp_cmdshell` | Cấm tuyệt đối (phá hủy lưu vết) | 33205 có `action_id` `AL`/`DR` và `class_type` `A`/`SA`/`DA`, và 15457 có `xp_cmdshell` (luật không xét chiều đổi, tắt `xp_cmdshell` cũng báo) | Không whitelist, mức critical |

Lưu ý: tỷ lệ giảm cảnh báo giả ở hàng whitelist sẽ điền sau replay.

## 5. Nguồn tra cứu

- Thông tư 13/2025/TT-BYT (TVPL): https://thuvienphapluat.vn/van-ban/The-thao-Y-te/Thong-tu-13-2025-TT-BYT-huong-dan-trien-khai-ho-so-benh-an-dien-tu-660113.aspx
- Bản phân tích (LuatVietnam): https://luatvietnam.vn/y-te/thong-tu-13-2025-tt-byt-huong-dan-trien-khai-ho-so-benh-an-dien-tu-tu-bo-y-te-402396-d1.html

## 6. Trích dẫn (IEEE)

```text
[1] Bộ Y tế, "Thông tư hướng dẫn triển khai hồ sơ bệnh án điện tử," Thông tư số 13/2025/TT-BYT, Hà Nội, Việt Nam, ngày 06/06/2025, hiệu lực 21/07/2025.
[2] Quốc hội, "Luật Khám bệnh, chữa bệnh," Luật số 15/2023/QH15, Hà Nội, Việt Nam, hiệu lực 01/01/2024.
[3] Bộ Y tế, "Thông tư quy định về hồ sơ bệnh án điện tử," Thông tư số 46/2018/TT-BYT, Hà Nội, Việt Nam, ngày 28/12/2018 (bị Thông tư 13/2025 thay thế).
[4] Bộ Y tế, "Thông tư hướng dẫn việc bảo đảm các điều kiện ứng dụng công nghệ thông tin trong hoạt động khám bệnh, chữa bệnh," Thông tư số 54/2017/TT-BYT, Hà Nội, Việt Nam, ngày 29/12/2017.
[5] Chính phủ, "Nghị định về bảo đảm an toàn hệ thống thông tin theo cấp độ," Nghị định số 85/2016/NĐ-CP, Hà Nội, Việt Nam, ngày 01/07/2016.
[6] Bộ Thông tin và Truyền thông, "Thông tư hướng dẫn Nghị định 85/2016/NĐ-CP về bảo đảm an toàn hệ thống thông tin theo cấp độ," Thông tư số 12/2022/TT-BTTTT, Hà Nội, Việt Nam, ngày 12/08/2022.
[7] Bộ Y tế, "Thông tư quy định về thời hạn bảo quản hồ sơ, tài liệu chuyên môn nghiệp vụ ngành y tế," Thông tư số 53/2017/TT-BYT, Hà Nội, Việt Nam, ngày 29/12/2017, hiệu lực 15/02/2018 (hết hiệu lực từ 01/07/2025).
[8] Bộ Y tế, "Thông tư quy định thời hạn lưu trữ hồ sơ, tài liệu ngành y tế," Thông tư số 33/2025/TT-BYT, Hà Nội, Việt Nam, ngày 01/07/2025.
[9] Microsoft, "SQL Server Audit Records (Event ID 33205)," Microsoft Learn. [Online]. Available: https://learn.microsoft.com/en-us/sql/relational-databases/security/auditing/sql-server-audit-records
```
