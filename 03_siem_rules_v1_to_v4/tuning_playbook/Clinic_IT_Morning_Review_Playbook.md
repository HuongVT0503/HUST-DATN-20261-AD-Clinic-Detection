# Quy trình tinh chỉnh luật SIEM và rà soát cảnh báo 30 phút đầu giờ (Morning Review Playbook)

> **Dành cho:** Bộ phận CNTT kiêm nhiệm (2–3 nhân sự) tại các phòng khám đa khoa và bệnh viện quy mô vừa (~200 nhân sự)  
> **Căn cứ pháp lý:** Thông tư 13/2025/TT-BYT, Luật Bảo vệ dữ liệu cá nhân 91/2025/QH15 và Nghị định 356/2025/NĐ-CP  
> **Phạm vi:** đây là quy trình khuyến nghị khi triển khai. Kênh gửi cảnh báo (Telegram/SMS/Email) và luật V3 chạy trong SIEM phải tự cấu hình thêm. 30 phút là mục tiêu, đồ án chưa đo thời gian xử lý thật.

---

## 1. Cách vận hành khi phòng khám không có SOC 24/7

Tại các phòng khám tuyến quận/huyện hoặc phòng khám đa khoa tư nhân (~200 nhân sự), bộ phận CNTT chỉ làm việc giờ hành chính. Do đó, hệ thống cảnh báo trên SIEM được phân tách thành **2 luồng xử lý**:

| Nhóm cảnh báo | Hành vi và luật (bộ V4) | Cách xử lý |
| :--- | :--- | :--- |
| **Nhóm 1: khẩn cấp** (critical: xâm phạm bệnh án, tắt giám sát) | - Sửa, tắt hoặc xóa SQL Server Audit (`Event ID 33205`, `action_id` `AL`/`DR`)<br>- Bật `xp_cmdshell` (`Event ID 15457`)<br>- Lệnh `DELETE` / `DROP` / `TRUNCATE` trên bảng `HoSoBenhAn`<br>- Lệnh `UPDATE` trên `HoSoBenhAn`: **chỉ bật khi CSDL đã tách bảng nháp và bảng bệnh án đã ký** (mục 3)<br>- Thêm thành viên vào role của SQL Server (`action_id` `APRL`)<br>- Đọc bệnh án ngoài hai trường hợp hợp lệ của HIS (`action_id` `SL` trên `HoSoBenhAn`, SC3-V4 báo)<br>- Đọc lặp từng hồ sơ vượt ngưỡng (SC3-V3) **ngoài giờ làm việc** hoặc ngoài kỳ báo cáo đã đăng ký | **Xử lý ngay, kể cả ban đêm:**<br>1. Gửi cảnh báo qua Telegram/SMS/Email cho IT trực.<br>2. Nếu phát hiện xâm phạm CSDL bệnh án, lập tức thu hồi phiên kết nối của tài khoản dịch vụ bị chiếm quyền.<br>3. Ghi nhận mốc thời gian để lập hồ sơ thông báo vi phạm dữ liệu cá nhân cho Cục A05 (Bộ Công an) theo **Điều 28 NĐ 356/2025/NĐ-CP** (dùng **Mẫu số 08**) khi có rò rỉ. Hạn thông báo: chậm nhất 72 giờ kể từ khi phát hiện, nếu vi phạm có thể xâm phạm tính mạng, sức khỏe, danh dự, nhân phẩm, tài sản của bệnh nhân (**Điều 23 Khoản 1 Luật 91/2025/QH15**), kèm lập biên bản xác nhận (Khoản 2). |
| **Nhóm 2: rà soát đầu giờ sáng** (high/medium, 08:00 – 08:30) | - Script PowerShell dò quét AD hoặc xin vé Kerberos trên máy trạm (`Event ID 4104`, luật EP-PS-4104)<br>- Truy vấn LDAP nhạy cảm (`Event ID 1644`, luật SC1-V4): **chỉ trong đợt săn tìm ngắn hạn** (Bước 3)<br>- Kerberoasting nhắm các tài khoản dịch vụ có SPN (SC2-V4 canh cả 5: `SVC_HIS_Database`, `SVC_PACS_Imaging`, `SVC_HIS_Report`, `SVC_Backup_SQL`, `SVC_LIS_Lab`): vé TGS `RC4 (0x17)` tới `SVC_LIS_Lab` (tài khoản legacy chỉ RC4) hoặc `AES256 (0x12)` tới các tài khoản bật AES, từ bất kỳ máy nào. Chỉ miễn trừ `SVC_HIS_Sync` và `SVC_HIS_Report` khi xin vé tới `SVC_HIS_Database` từ `WS01`; hai tài khoản này bị dùng từ máy khác vẫn bị báo<br>- Đọc lặp vượt ngưỡng trên `HoSoBenhAn` (SC3-V3) trong giờ làm việc và trùng kỳ báo cáo đã đăng ký | **Rà soát trong 30 phút đầu giờ sáng:**<br>Bộ lọc ngữ cảnh V4 nhằm giảm cảnh báo giả để nhân viên IT chỉ mất 15–30 phút mỗi sáng để kiểm tra bảng tổng hợp Kibana. |

**Vì sao SC3-V3 chia theo giờ.** Đọc trộm hàng chục hồ sơ không nhẹ hơn một câu `SELECT` lạ, nhưng SC3-V3 báo nhầm mỗi khi có chu kỳ báo cáo chưa nằm trong baseline, nên gửi khẩn mọi lần sẽ làm IT quen bỏ qua tin nhắn.
SC3-V4 gửi khẩn được vì chỉ báo khi tài khoản hoặc câu lệnh nằm ngoài danh sách đã khai báo. Chia theo giờ làm việc và lịch báo cáo giữ được cả hai: đọc hàng loạt lúc không ai làm báo cáo thì xử lý ngay. Cái giá là kẻ tấn công đọc
đúng kỳ báo cáo thì tới sáng hôm sau mới bị rà.

---

## 2. Ba bước rà soát đầu giờ sáng (08:00 – 08:30)

> **Cách dùng V3 và V4:** bốn phiên bản luật là bốn mô hình được đo riêng, không phải bản sau thay bản trước. Khi triển khai thì chạy V4 làm chính, song song với V3 để bắt hành vi đọc lặp từng hồ sơ, kể cả khi do tài khoản trong whitelist thực hiện.

### Bước 1 (08:00 – 08:10): kiểm tra bệnh án và SQL Audit (`SC3_V4`, V3)
1. Mở Kibana Saved Query **`SC3_V4_Tuned_HIS_EMR_Tampering_TT13`**.
2. Kiểm tra xem có bản ghi `Event ID 33205` nào về sửa/tắt audit (`action_id` `AL`/`DR`, `class_type` `A`/`SA`/`DA`), thêm thành viên vào role (`APRL`), xóa bệnh án (`DL`) hoặc đọc bệnh án ngoài hai trường hợp hợp lệ (`SL`), hay `Event ID 15457` bật `xp_cmdshell`, trong 24 giờ qua không. Với `SL`, xem `server_principal_name` và `statement` để biết ai đọc và đọc bao nhiêu hồ sơ.
3. Đối chiếu với lịch bảo trì CSDL của phòng khám. Nếu không có lịch bảo trì được phê duyệt -> Đổi mật khẩu tài khoản `SVC_HIS_Database`. 33205 không có IP nguồn, nên muốn biết máy trạm nào gửi lệnh phải đối chiếu thêm 4769 (vé tới `SVC_HIS_Database`) trên DC01 và 4624 trên SRV02 quanh thời điểm cảnh báo, rồi mới cô lập máy đó.
4. Xem cảnh báo ngưỡng của V3 trên `HoSoBenhAn` (đếm 33205 `action_id` `SL` theo `server_principal_name` trong 1 phút). V3 cần cấu hình thành threshold rule trong SIEM; chưa có thì vẽ biểu đồ số sự kiện theo phút trên Kibana cho saved query `SC3_V3`, tách theo `server_principal_name`. Tài khoản vượt ngưỡng ngoài kỳ báo cáo đã biết, nhất là `SVC_HIS_Report` hoặc `SVC_HIS_Sync`, thì xử lý như Nhóm 1. Trường hợp trùng kỳ báo cáo thì hỏi người phụ trách báo cáo và so số hồ sơ đã đọc với số hồ sơ cần cho báo cáo.

### Bước 2 (08:10 – 08:20): kiểm tra tài khoản dịch vụ HIS (`SC2_V4`)
1. Mở Kibana Saved Query **`SC2_V4_Tuned_Kerberoast_OpSec_Clinic`**.
2. Kiểm tra trường `source.ip`, `winlog.event_data.ServiceName` (tài khoản dịch vụ bị xin vé) và `winlog.event_data.TargetUserName`. SC2-V4 canh cả 5 tài khoản dịch vụ có SPN đã biết (`SVC_HIS_Database`, `SVC_PACS_Imaging`, `SVC_HIS_Report`, `SVC_Backup_SQL`, `SVC_LIS_Lab`), không chỉ `SVC_HIS_Database`.
3. Nếu có vé `0x17` tới `SVC_LIS_Lab` (RC4, tài khoản legacy chỉ-RC4), hoặc `SVC_HIS_Sync`/`SVC_HIS_Report` xin vé từ máy khác `WS01`, hoặc nhiều SPN dịch vụ bị xin vé trong thời gian ngắn, hoặc vé `0x12` tới bất kỳ tài khoản nào trong 5 tài khoản trên từ một danh tính không phải dịch vụ đã biết (bác sĩ, lễ tân), vào bất kỳ giờ nào -> Kiểm tra lịch sử đăng nhập ca trực (`Event ID 4624`) trên máy có `source.ip` trong cảnh báo.
4. Đối chiếu thủ công với tầng CSDL: tìm 33205 của tài khoản dịch vụ vừa bị xin vé (`winlog.event_data.server_principal_name`) sau thời điểm của 4769. Đồ án không có luật tương quan tự động cho bước này.

### Bước 3 (08:20 – 08:30): kiểm tra dò quét Active Directory
**Hằng ngày (EP-PS-4104):**
1. Mở Kibana Saved Query **`EP_PS_ScriptBlock_Recon_Kerberoast_4104`**, xem `winlog.user.name` và `powershell.file.script_block_text`.
2. Tài khoản bác sĩ/y tá/lễ tân chạy script chứa `adsisearcher`, `servicePrincipalName` hoặc `KerberosRequestorSecurityToken` là bất thường, phải điều tra. Tài khoản IT thì đối chiếu với việc đã làm hôm trước.

Lớp này chỉ thấy PowerShell trên máy đã bật Script Block Logging; công cụ không chạy qua PowerShell hoặc script bị làm rối chuỗi sẽ lọt.

**Trong đợt săn tìm (SC1-V4):** luật này cần 1644 ghi đủ, tức phải hạ ngưỡng LDAP trên DC, nên không chạy thường trực được (mục 3). Bật theo cửa sổ ngắn 15–30 phút trong giờ làm việc, lúc kẻ chiếm tài khoản dễ trà trộn nhất, theo lịch định kỳ hoặc khi Bước 2 hay EP-PS-4104 có nghi vấn. Theo dõi I/O đĩa và dung lượng log của DC trong lúc bật, xong trả ngưỡng về như cũ.
1. Mở Kibana Saved Query **`SC1_V4_Tuned_LDAP_1644_Clinic`**, giới hạn thời gian đúng đợt săn tìm.
2. Xem trường `winlog.event_data.SearchFilter` (sau pipeline `clinic-classic-fields`). Nếu xuất hiện bộ lọc tìm kiếm `(servicePrincipalName=*)` hoặc `(adminCount=1)` từ một tài khoản bác sĩ/y tá (`BS_`, `YT_`, `LT_`) -> Nghi tài khoản đó bị chiếm để dò quét mạng nội bộ, đối chiếu 4624 của ca trực rồi khóa tài khoản.
3. Bộ lọc tra đúng một SPN (ví dụ `servicePrincipalName=host/SRV02...`), không có IP nguồn và tài khoản là `UNAVAILABLE` hoặc tài khoản dịch vụ -> thường là truy vấn nội bộ của DC hoặc của SQL Server lúc khởi động (`docs/METHODOLOGY.md` mục 6). Đối chiếu với giờ khởi động dịch vụ, để xử lý sau các cảnh báo quét `*`.

---

## 3. Áp dụng cho phòng khám khác (lấy baseline 7 ngày)

Khi triển khai bộ luật V4 này cho một phòng khám sử dụng phần mềm HIS thương mại khác (ví dụ: Viettel HIS, VNPT-HIS, Medisoft):

### Bước 0 (làm 1 lần, khi vừa có Event 1644 thật): xác định nên whitelist theo danh tính hay theo IP
Event 1644 tùy phiên bản Windows có thể chỉ có IP nguồn mà không có tên tài khoản dạng field riêng. Trước khi tin vào whitelist SC1-V4, kiểm tra 1 lần:
1. Trên Kibana: Discover -> lọc `event.code: "1644"` -> mở 1 document -> tab JSON -> đọc hết `winlog.event_data.*`, xem có trường nào (SubjectUserName / User) chứa tên tài khoản và khác rỗng không.
2. Hoặc trên DC chạy: `Get-WinEvent -LogName "Directory Service" -FilterXPath "*[System[(EventID=1644)]]" -MaxEvents 1 | Format-List *`
- Nếu có danh tính dạng field: whitelist SC1-V4 neo theo danh tính (tài khoản dịch vụ HIS) + IP các máy trạm chạy HIS client.
- Nếu chỉ có IP: không dùng được whitelist SC1-V4, vì HIS client và kẻ tấn công có thể cùng một máy trạm; phải bổ sung trường danh tính (ví dụ ingest pipeline tách tài khoản từ `param17`) trước.
Ghi lại kết quả vào hồ sơ vận hành để lựa chọn whitelist là có căn cứ, không tùy tiện.

### Các bước triển khai
1. **Ngày 1 – ngày 7 (thu baseline):** Bật SQL Server Audit (`33205`) trên máy chủ CSDL, audit *Kerberos Service Ticket Operations* (`4769`) và `1644` trên DC, PowerShell Script Block Logging (`4104`) trên máy trạm. Riêng `1644` không bật liên tục 7 ngày: file `Enable-LDAP-1644-Diagnostics.reg` hạ ngưỡng về `1` là cấu hình lab, để lâu trên DC thật sẽ nghẽn I/O và quay vòng mất log. Lấy mẫu bằng nhiều cửa sổ 15–30 phút rải trong giờ làm việc (đầu ca, giữa ca, giờ đồng bộ HIS, cuối ngày), ưu tiên trên DC phụ nếu HIS trỏ được sang đó, theo dõi I/O đĩa, xong trả ngưỡng về. Không lấy mẫu lúc vắng, vì khi đó HIS và nhân viên hầu như không truy vấn nên baseline thiếu đúng phần nhiễu cần biết. Giới hạn của SC1-V4 khi ngưỡng đã nâng: `docs/METHODOLOGY.md` mục 8; ghi rõ khi bàn giao.
2. **Xác định tài khoản dịch vụ:** Ghi nhận chính xác tên tài khoản chạy dịch vụ đồng bộ BHYT (tương ứng với `SVC_HIS_Sync`) và địa chỉ IP tĩnh của các máy trạm chạy HIS client (tương ứng với `WS01`).
3. **Cập nhật whitelist:** Điền tên tài khoản dịch vụ, IP máy trạm HIS và SPN mà tài khoản đó thật sự cần (SC2-V4) vào mục `filter_` trong 3 tệp luật Sigma ở thư mục `v4_contextual_clinic_tuned/` để giảm cảnh báo giả. Whitelist HIS của SC1-V4 chỉ bật khi baseline cho thấy HIS có truy vấn LDAP nhạy cảm hợp lệ; không thấy thì bỏ `filter_his_identity_source`, vì giữ lại chỉ thêm điểm mù khi tài khoản đó bị chiếm. Nhánh thao túng của SC3-V4 (UPDATE/DELETE/DROP/TRUNCATE) không có whitelist và không được thêm whitelist, vì kẻ chiếm tài khoản được miễn trừ sẽ sửa được bệnh án đã ký. Nếu HIS sửa hồ sơ nháp ngay trên `HoSoBenhAn` thì nhánh UPDATE sẽ báo mỗi lần bác sĩ sửa nháp; khi đó phải tách bảng nháp/chính thức hoặc dùng TRIGGER/SQL Ledger ở tầng CSDL trước khi bật nhánh này (`docs/METHODOLOGY.md` mục 9).
