# Cẩm nang Tinh chỉnh Luật SIEM & Quy trình Rà soát Cảnh báo 30 Phút Đầu giờ (Morning Review Playbook)

> **Dành cho:** Bộ phận CNTT kiêm nhiệm (2–3 nhân sự) tại các Phòng khám Đa khoa & Bệnh viện quy mô vừa (~200 nhân sự)  
> **Căn cứ pháp lý:** Thông tư 13/2025/TT-BYT, Luật Bảo vệ dữ liệu cá nhân 91/2025/QH15 và Nghị định 356/2025/NĐ-CP  
> **Phạm vi:** đây là quy trình khuyến nghị khi triển khai. Kênh gửi cảnh báo (Telegram/SMS/Email) và luật V3 chạy trong SIEM phải tự cấu hình thêm.

---

## 1. Chiến lược Vận hành cho Đội ngũ IT Phòng khám Không có SOC 24/7

Tại các phòng khám tuyến quận/huyện hoặc phòng khám đa khoa tư nhân (~200 nhân sự), bộ phận CNTT chỉ làm việc giờ hành chính. Do đó, hệ thống cảnh báo trên SIEM được phân tách thành **2 luồng xử lý**:

| Phân nhóm Cảnh báo | Các Luật Kích hoạt (Bộ luật V4) | Cơ chế Phản ứng Tự động & Quy trình Xử lý |
| :--- | :--- | :--- |
| **Nhóm 1: Khẩn cấp (`CRITICAL` - Xâm phạm Bệnh án & Tắt Giám sát)** | - Tắt SQL Server Audit (`Event ID 33205: STATE = OFF`)<br>- Bật `xp_cmdshell` (`Event ID 15457`)<br>- Lệnh `UPDATE` / `DELETE` / `DROP` / `TRUNCATE` trên bảng `HoSoBenhAn`<br>- Thêm thành viên vào role của SQL Server | **Kích hoạt ngay trong đêm:**<br>1. Gửi cảnh báo qua Telegram/SMS/Email cho IT trực.<br>2. Nếu phát hiện xâm phạm CSDL bệnh án, lập tức thu hồi phiên kết nối của tài khoản dịch vụ bị chiếm quyền.<br>3. Ghi nhận mốc thời gian để lập hồ sơ thông báo vi phạm dữ liệu cá nhân cho Cục A05 (Bộ Công an) theo **Điều 28 NĐ 356/2025/NĐ-CP** (dùng **Mẫu số 08**) khi có rò rỉ. Lưu ý: Luật/NĐ không đặt mốc 72h chung cho dữ liệu y tế; mốc 72h chỉ áp cho dữ liệu tài chính (Đ8 K3) và vị trí/sinh trắc (Đ29 K1). |
| **Nhóm 2: Rà soát Đầu giờ Sáng (`HIGH/MEDIUM` - Morning Review 08:00 – 08:30)** | - Truy vấn LDAP nhạy cảm (`Event ID 1644` chứa `adminCount=1`, `servicePrincipalName=*`)<br>- Kerberoasting nhắm các tài khoản dịch vụ có SPN (SC2-V4 canh cả 5: `SVC_HIS_Database`, `SVC_PACS_Imaging`, `SVC_HIS_Report`, `SVC_Backup_SQL`, `SVC_LIS_Lab`): vé TGS `RC4 (0x17)` tới `SVC_LIS_Lab` (tài khoản legacy chỉ RC4) hoặc `AES256 (0x12)` tới các tài khoản bật AES, bất thường từ máy trạm lễ tân (`WS01`)<br>- Truy vấn `SELECT` vượt ngưỡng cửa sổ trượt trên `HoSoBenhAn` | **Rà soát trong 30 phút đầu giờ sáng:**<br>Bộ lọc ngữ cảnh V4 nhằm giảm cảnh báo giả để nhân viên IT chỉ mất 15–30 phút mỗi sáng để kiểm tra bảng tổng hợp Kibana. |

---

## 2. Quy trình 3 Bước Rà soát 30 Phút Đầu giờ Sáng (08:00 – 08:30)

> **Cách dùng V3 và V4:** bốn phiên bản luật là bốn mô hình được đo riêng, không phải bản sau thay bản trước. Khi triển khai thì chạy V4 làm chính, song song với V3 để bắt hành vi đọc lặp từng hồ sơ, kể cả khi do tài khoản trong whitelist thực hiện.

### Bước 1 (08:00 – 08:10): Kiểm tra Tính toàn vẹn của CSDL Bệnh án & SQL Audit (`SC3_V4`)
1. Mở Kibana Saved Query **`SC3_V4_Tuned_HIS_EMR_Tampering_TT13`**.
2. Kiểm tra xem có bất kỳ bản ghi `Event ID 33205` nào chứa `STATE = OFF` hoặc `DELETE FROM dbo.HoSoBenhAn` trong 24 giờ qua không.
3. Đối chiếu với lịch bảo trì CSDL của phòng khám. Nếu không có lịch bảo trì được phê duyệt -> Đổi mật khẩu tài khoản `SVC_HIS_Database`. 33205 không có IP nguồn, nên muốn biết máy trạm nào gửi lệnh phải đối chiếu thêm 4769 (vé tới `SVC_HIS_Database`) trên DC01 và 4624 trên SRV02 quanh thời điểm cảnh báo, rồi mới cô lập máy đó.

### Bước 2 (08:10 – 08:20): Kiểm tra An toàn Định danh Dịch vụ HIS (`SC2_V4`)
1. Mở Kibana Saved Query **`SC2_V4_Tuned_Kerberoast_OpSec_Clinic`**.
2. Kiểm tra trường `source.ip`, `winlog.event_data.ServiceName` (tài khoản dịch vụ bị xin vé) và `winlog.event_data.TargetUserName`. SC2-V4 canh cả 5 tài khoản dịch vụ có SPN đã biết (`SVC_HIS_Database`, `SVC_PACS_Imaging`, `SVC_HIS_Report`, `SVC_Backup_SQL`, `SVC_LIS_Lab`), không chỉ `SVC_HIS_Database`.
3. Nếu IP xuất phát từ máy trạm quầy lễ tân (`WS01`) kèm vé `0x17` tới `SVC_LIS_Lab` (RC4, tài khoản legacy chỉ-RC4), hoặc nhiều SPN dịch vụ bị xin vé trong thời gian ngắn, hoặc `0x12` lặp lại ngoài khung giờ khám bệnh -> Kiểm tra lịch sử đăng nhập ca trực (`Event ID 4624`) trên máy trạm đó.
4. Đối chiếu thủ công với tầng CSDL: tìm 33205 của tài khoản dịch vụ vừa bị xin vé (`winlog.event_data.server_principal_name`) sau thời điểm của 4769. Đồ án không có luật tương quan tự động cho bước này.

### Bước 3 (08:20 – 08:30): Kiểm tra Hoạt động Dò quét Active Directory (`SC1_V4`)
1. Mở Kibana Saved Query **`SC1_V4_Tuned_LDAP_1644_Clinic`**.
2. Xem trường `winlog.event_data.SearchFilter` (sau pipeline `clinic-classic-fields`). Nếu xuất hiện bộ lọc tìm kiếm `(servicePrincipalName=*)` hoặc `(adminCount=1)` từ một tài khoản bác sĩ/y tá (`BS_`, `YT_`, `LT_`) -> Tài khoản nhân viên y tế đó đã bị chiếm quyền để dò quét mạng nội bộ.

---

## 3. Hướng dẫn Áp dụng (Tuning Baseline 7 Ngày) cho Phòng khám Khác

Khi triển khai bộ luật V4 này cho một phòng khám sử dụng phần mềm HIS thương mại khác (ví dụ: Viettel HIS, VNPT-HIS, Medisoft):
### Bước 0 (làm 1 lần, khi vừa có Event 1644 thật): xác định nên whitelist theo danh tính hay theo IP
Event 1644 tùy phiên bản Windows có thể chỉ có IP nguồn mà không có tên tài khoản dạng field riêng. Trước khi tin vào whitelist SC1-V4, kiểm tra 1 lần:
1. Trên Kibana: Discover -> lọc `event.code: "1644"` -> mở 1 document -> tab JSON -> đọc hết `winlog.event_data.*`, xem có trường nào (SubjectUserName / User) chứa tên tài khoản và khác rỗng không.
2. Hoặc trên DC chạy: `Get-WinEvent -LogName "Directory Service" -FilterXPath "*[System[(EventID=1644)]]" -MaxEvents 1 | Format-List *`
- Nếu có danh tính dạng field: whitelist SC1-V4 neo theo danh tính (tài khoản dịch vụ HIS) + IP các máy trạm chạy HIS client.
- Nếu chỉ có IP: không dùng được whitelist SC1-V4, vì HIS client và kẻ tấn công có thể cùng một máy trạm; phải bổ sung trường danh tính (ví dụ ingest pipeline tách tài khoản từ `param17`) trước.
Ghi lại kết quả vào hồ sơ vận hành để lựa chọn whitelist là có căn cứ, không tùy tiện.
1. **Ngày 1 – Ngày 7 (Thu thập Baseline):** Bật `SQL Server Audit 33205` trên máy chủ DB và ghi vết `1644` trên DC. **Cảnh báo:** file `Enable-LDAP-1644-Diagnostics.reg` hạ cả ba ngưỡng LDAP về `1` là cấu hình cho lab (bắt recon low-and-slow). Trên DC thật, giá trị `1` làm DC ghi 1644 cho gần như mọi truy vấn LDAP → nghẽn I/O, quay vòng mất log. Ở phòng khám thật, chỉ bật trong cửa sổ ngắn (giờ thấp điểm) để lấy baseline rồi nâng ngưỡng lên mức hợp lý, hoặc bật trên DC phụ — không để `1` lâu dài. Sau khi nâng ngưỡng, truy vấn nhỏ không còn sinh 1644 nên SC1-V4 sẽ bỏ lọt dò quét chậm; phải ghi rõ giới hạn này khi bàn giao.
2. **Xác định Định danh Dịch vụ:** Ghi nhận chính xác tên tài khoản chạy dịch vụ đồng bộ BHYT (tương ứng với `SVC_HIS_Sync`) và địa chỉ IP tĩnh của các máy trạm chạy HIS client (tương ứng với `WS01`).
3. **Cập nhật Khối `filter_clinic_whitelist`:** Điền tên tài khoản dịch vụ và IP máy trạm HIS vào mục `filter_` trong 3 tệp luật Sigma ở thư mục `v4_contextual_clinic_tuned/` để giảm cảnh báo giả. Nhánh thao túng của SC3-V4 (UPDATE/DELETE/DROP/TRUNCATE) không có whitelist và không được thêm whitelist, vì kẻ chiếm tài khoản được miễn trừ sẽ sửa được bệnh án đã ký. Nếu HIS sửa hồ sơ nháp ngay trên `HoSoBenhAn` thì nhánh UPDATE sẽ báo mỗi lần bác sĩ sửa nháp; khi đó phải tách bảng nháp/chính thức hoặc dùng TRIGGER/SQL Ledger ở tầng CSDL trước khi bật nhánh này (`docs/METHODOLOGY.md` mục 9).
