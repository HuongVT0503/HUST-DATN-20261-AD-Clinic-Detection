# Luật Bảo vệ dữ liệu cá nhân số 91/2025/QH15 và Nghị định 356/2025/NĐ-CP

Căn cứ pháp lý và ánh xạ sang giải pháp kỹ thuật trong đồ án.
Áp dụng cho: `01_clinic_lab_and_noise/log_anonymizer/anonymize_sensitive_emr_logs.py` và `03_siem_rules_v1_to_v4/v4_contextual_clinic_tuned/`.

## 1. Thông tin văn bản

| Thuộc tính | Luật Bảo vệ dữ liệu cá nhân | Nghị định hướng dẫn |
| --- | --- | --- |
| Cơ quan ban hành | Quốc hội khóa XV | Chính phủ |
| Số hiệu | 91/2025/QH15 | 356/2025/NĐ-CP |
| Ngày thông qua / ban hành | 26/06/2025 (kỳ họp thứ 9) | 31/12/2025 |
| Người ký | Chủ tịch Quốc hội Trần Thanh Mẫn | Phó Thủ tướng Nguyễn Hòa Bình |
| Hiệu lực | 01/01/2026 | 01/01/2026 (thay thế Nghị định 13/2023/NĐ-CP) |
| Bố cục | 5 Chương, 39 Điều | 5 Chương, 42 Điều, 1 Phụ lục (10 hồ sơ, biểu mẫu) |
| Cơ quan quản lý | Bộ Công an — Cục An ninh mạng và phòng, chống tội phạm sử dụng công nghệ cao (A05) | Cổng thông tin quốc gia về BVDLCN: baovedlcn.gov.vn |

## 2. Phân loại dữ liệu và phạm vi áp dụng tại phòng khám

Trong CSDL bệnh án trên `SRV02` (bảng `HoSoBenhAn`) và hệ thống định danh Active Directory trên `DC01`, dữ liệu chia làm hai nhóm theo Điều 3 và Điều 4 Nghị định 356/2025/NĐ-CP:

- Dữ liệu cá nhân nhạy cảm: tình trạng sức khỏe, lịch sử khám chữa bệnh, chẩn đoán (mã ICD-10), kết quả xét nghiệm (LIS), chẩn đoán hình ảnh (PACS), dữ liệu sinh trắc học, di truyền, ảnh thẻ CCCD và thông tin định danh VNeID của bệnh nhân lẫn nhân viên y tế.
- Dữ liệu cá nhân cơ bản: họ tên, ngày sinh, giới tính, địa chỉ, số điện thoại, số định danh cá nhân (CCCD), mã thẻ BHYT, quan hệ gia đình.

Cách xử lý từng nhóm khi nạp log trực tiếp vào SIEM (pipeline `emr-anonymize`, `docs/METHODOLOGY.md` mục 7). Hai dòng cuối do đồ án tự tách ra để thiết kế, không phải cách chia của Nghị định:

| Nhóm | Ví dụ trong log | Cách xử lý |
| --- | --- | --- |
| Nhạy cảm | Chẩn đoán, phác đồ | Che trước khi lưu |
| Cơ bản | Họ tên, ngày sinh, CCCD, mã thẻ BHYT | Che trước khi lưu |
| Mã hồ sơ (`BA2026_0001`) | Điều kiện tra cứu trong câu lệnh SQL | Giữ để điều tra, cần giới hạn người xem vì ai có CSDL bệnh án thì tra ngược được |
| Tài khoản, IP, tên máy | `SVC_HIS_Report`, `172.31.10.30` | Giữ vì luật phát hiện cần |

Lưu ý: theo Luật 91/2025 và Nghị định 356/2025, miễn trừ dành cho doanh nghiệp nhỏ, khởi nghiệp, siêu nhỏ và hộ kinh doanh (đối với Điều 21, Điều 22 và khoản 2 Điều 33 của Luật) không áp dụng khi trực tiếp xử lý dữ liệu cá nhân nhạy cảm (gồm tình trạng sức khỏe) hoặc xử lý dữ liệu của từ 100.000 chủ thể trở lên (Điều 38 khoản 2, 3 Luật 91/2025; Điều 41 Nghị định 356/2025). Phòng khám xử lý bệnh án nên phải tuân thủ đầy đủ ngay từ đầu: bổ nhiệm nhân sự hoặc bộ phận bảo vệ dữ liệu (DPO, theo Điều 13 Nghị định 356), nộp hồ sơ đánh giá tác động xử lý dữ liệu (DPIA) lên A05, và bảo vệ kỹ thuật cho dữ liệu nhạy cảm.

### Về mức phạt

Điều 8 Luật 91/2025/QH15 đặt mức phạt tiền tối đa cho tổ chức, cá nhân bằng một nửa (khoản 6):

- Mua, bán dữ liệu cá nhân: 10 lần khoản thu có được từ vi phạm (khoản 3).
- Vi phạm quy định chuyển dữ liệu cá nhân xuyên biên giới: 5% doanh thu năm trước liền kề (khoản 4).
- Các vi phạm khác trong lĩnh vực bảo vệ dữ liệu cá nhân, gồm cả bảo mật bệnh án: 3 tỷ đồng (khoản 5). Mức này cũng áp dụng khi khoản 3, 4 tính ra thấp hơn hoặc không có khoản thu, doanh thu.

Mức phạt cụ thể cho từng hành vi nằm ở Nghị định 330/2026/NĐ-CP ngày 19/08/2026 về xử phạt vi phạm hành chính trong lĩnh vực an ninh mạng và bảo vệ dữ liệu cá nhân. Nghị định 356/2025 chỉ hướng dẫn tuân thủ, không có mức phạt.

## 3. Ánh xạ yêu cầu pháp lý sang kỹ thuật trong đồ án

| Yêu cầu pháp lý | Thách thức tại phòng khám | Giải pháp trong đồ án |
| --- | --- | --- |
| Thông báo vi phạm cho cơ quan chuyên trách BVDLCN (Bộ Công an) chậm nhất 72 giờ kể từ khi phát hiện, nếu vi phạm có thể xâm phạm sức khỏe, danh dự, nhân phẩm, tài sản của người bệnh (Điều 23 Khoản 1 Luật 91/2025/QH15), và lập biên bản xác nhận (Khoản 2). Cách gửi: Điều 28 Nghị định 356/2025/NĐ-CP, Mẫu số 08 | IT mỏng 2 đến 3 người, không trực 24/7; luật SIEM nới lỏng (V2) sinh quá nhiều cảnh báo giả. Đồ án chọn luật hộp trắng tất định thay cho ML/UEBA vì từng cảnh báo giải thích được bằng điều kiện luật và không cần dữ liệu huấn luyện sạch; đổi lại vẫn phải bảo trì ELK, pipeline và whitelist (`docs/METHODOLOGY.md` mục 8) | Luật hộp trắng tất định (V4): mỗi cảnh báo nêu rõ ai (`SubjectUserName`/`TargetUserName` với 1644/4769, `server_principal_name` với 33205), từ máy nào (`source.ip` với 1644/4769; 33205 không có IP nguồn nên chỉ biết máy chủ SQL ghi log), lúc nào (timestamp), vi phạm gì (tắt Audit 33205 hoặc đọc trộm bảng HoSoBenhAn) |
| Khử nhận dạng và bảo vệ dữ liệu nhạy cảm khi lưu trữ, truyền đưa, phân tích | Bật SQL Server Audit (Event ID 33205) để bắt SELECT/DELETE trái phép thì trường statement trong .evtx có thể lưu lại CCCD, họ tên, chẩn đoán thật, biến SIEM thành điểm rò rỉ mới | (a) Đường nạp ELK — Ingest Pipeline `emr-anonymize-postingest` redact định danh trực tiếp (CCCD, BHYT, họ tên) và chẩn đoán, phác đồ dạng `Cột = 'giá trị'` ngay trong index (PoC theo lược đồ lab); (b) `anonymize_sensitive_emr_logs.py` — băm một chiều (SHA-256 kèm salt)/che mặt nạ PII/PHI gồm cả trường lâm sàng (CCCD, thẻ BHYT, họ tên; `ChanDoanICD10` và `PhacDoDieuTri` qua `REGEX_CLINICAL` khi câu lệnh ghi dạng `Cột='giá trị'`) cho file log/dataset dạng văn bản trước khi công khai. Không phát hành `ground_truth_sql.log` (lý do: `docs/METHODOLOGY.md` mục 7). Giữ nguyên các trường phục vụ logic phát hiện. Không tuyên bố tuân thủ đầy đủ — là cơ chế minh họa cho dữ liệu giả lập. |
| Phân quyền giới hạn truy cập và biện pháp bảo mật khi xử lý dữ liệu nhạy cảm (Điều 4 Khoản 2 Nghị định 356/2025) | Tài khoản `SVC_HIS_Database` có quyền đọc ghi toàn bộ bảng bệnh án; kẻ tấn công chiếm nó qua Kerberoasting để vượt phân quyền CSDL | Giám sát cả tầng AD (4769) và tầng SQL (15457, 33205) bằng các luật riêng; người rà soát đối chiếu hai tầng thủ công theo Playbook. Không miễn trừ tài khoản nào với hành vi tắt Audit hoặc xóa bệnh án |

Số đo trong lab: V2 có 104 FP ở seed_1 và 178 ở seed_2, V4 còn 7 FP ở cả hai (`docs/METHODOLOGY.md` mục 11). Số này không ước lượng mức giảm ở phòng khám thật.

## 4. Nguồn tra cứu

- Luật 91/2025/QH15 (TVPL): https://thuvienphapluat.vn/van-ban/Cong-nghe-thong-tin/Luat-Bao-ve-du-lieu-ca-nhan-2025-91-2025-QH15-625628.aspx
- Luật 91/2025/QH15 (LuatVietnam, có PDF bản ký): https://luatvietnam.vn/dan-su/luat-bao-ve-du-lieu-ca-nhan-2025-so-91-2025-qh15-405135-d1.html
- Nghị định 356/2025/NĐ-CP (TVPL): https://thuvienphapluat.vn/van-ban/Quyen-dan-su/Nghi-dinh-356-2025-ND-CP-huong-dan-Luat-Bao-ve-du-lieu-ca-nhan-687428.aspx
- Nghị định 356/2025/NĐ-CP (LuatVietnam, có PDF bản ký): https://luatvietnam.vn/dan-su/nghi-dinh-356-2025-nd-cp-quy-dinh-chi-tiet-luat-bao-ve-du-lieu-ca-nhan-422896-d1.html
- Nghị định 356 bản gốc (Bộ Tư pháp): https://vbpl.moj.gov.vn/TW/Lists/vbpq/Attachments/187276/ND.356.2025.doc
- Nghị định 330/2026/NĐ-CP (toàn văn, LuatVietnam): https://luatvietnam.vn/vi-pham-hanh-chinh/nghi-dinh-330-2026-nd-cp-xu-phat-vi-pham-hanh-chinh-trong-an-ninh-mang-va-bao-ve-du-lieu-445214-d1.html

## 5. Trích dẫn (IEEE)

```text
[1] Quốc hội, "Luật Bảo vệ dữ liệu cá nhân," Luật số 91/2025/QH15, Hà Nội, Việt Nam, ngày 26/06/2025, hiệu lực 01/01/2026.
[2] Chính phủ, "Nghị định quy định chi tiết một số điều và biện pháp thi hành Luật Bảo vệ dữ liệu cá nhân," Nghị định số 356/2025/NĐ-CP, Hà Nội, Việt Nam, ngày 31/12/2025, hiệu lực 01/01/2026.
[3] Chính phủ, "Nghị định quy định xử phạt vi phạm hành chính trong lĩnh vực an ninh mạng và bảo vệ dữ liệu cá nhân," Nghị định số 330/2026/NĐ-CP, Hà Nội, Việt Nam, ngày 19/08/2026.
```