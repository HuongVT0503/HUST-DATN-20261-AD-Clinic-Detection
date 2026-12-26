# Cơ sở học thuật cho bộ sinh nhiễu nghiệp vụ (Business Noise Generator)

File này lưu vết nguồn cho phần script sinh lưu lượng nền hợp lệ của phòng khám (danh sách ở mục 5). Các nguồn dưới đây đã kiểm chứng link/số hiệu vào ngày 22/11/2026.

## 1. Mô phỏng hành vi người dùng (GHOSTS)

Bộ script của đồ án áp dụng ý tưởng của GHOSTS ở quy mô nhỏ cho nghiệp vụ phòng khám, tự viết và không dùng mã nguồn GHOSTS.

- GHOSTS (CMU/SEI): framework sinh NPC tạo lưu lượng mạng hiện thực, mục tiêu là khiến người quan sát không phân biệt được hoạt động do người hay máy tạo ra.
- Trích dẫn: D. Updyke, G. Dobson, T. Podnar, L. Osterritter, B. Earl, A. Cerini "GHOSTS in the Machine: A Framework for Cyber-Warfare Exercise NPC Simulation." Technical Report CMU/SEI-2018-TR-005, Software Engineering Institute, Carnegie Mellon University, Dec 2018.
- DOI: 10.1184/R1/12363029.v1
- Trang SEI: https://www.sei.cmu.edu/library/ghosts-in-the-machine-a-framework-for-cyber-warfare-exercise-npc-simulation/
- Mã nguồn: https://github.com/cmu-sei/GHOSTS ; tài liệu: https://cmu-sei.github.io/GHOSTS

## 2. Dataset có cả benign + attack gán nhãn theo thời gian

Source cho quy trình "trộn nhiễu hợp lệ + tấn công rồi gán nhãn tĩnh theo timestamp", và cho tỉ lệ sự kiện tấn công thấp so với nền hợp lệ.

- ATLASv2: dataset log Windows Security Audit + Sysmon + DNS, gồm 4 ngày benign rồi 1 ngày tấn công với 10 kịch bản, gán nhãn theo mốc thời gian. Đúng mô hình static labeling trong đồ án.
  - A. Riddle, K. Westfall, A. Bates. "ATLASv2: ATLAS Attack Engagements, Version 2." University of Illinois Urbana-Champaign, arXiv:2401.01341 (2023/2024).
  - https://arxiv.org/abs/2401.01341

- HIKARI-2021: dataset chứa cả benign và synthetic attack, nêu rõ yêu cầu khi tự sinh dataset.
  - A. Ferriyan, A. H. Thamrin, K. Takeda, J. Murai. "Generating Network Intrusion Detection Dataset Based on Real and Encrypted Synthetic Attack Traffic." Applied Sciences, 2021, 11(17), 7868.
  - DOI: 10.3390/app11177868 ; https://www.mdpi.com/2076-3417/11/17/7868

## 3. Vì sao cảnh báo giả quan trọng

- S. Axelsson. "The Base-Rate Fallacy and the Difficulty of Intrusion Detection." ACM TISSEC, 2000.
  Chi tiết và cách dùng: xem Base_Rate_Fallacy_Axelsson2000.md.

## 4. Bối cảnh an ninh y tế (ngữ cảnh thực tế cho noise + 3 kịch bản)

- CISA #StopRansomware: Healthcare and Public Health (HPH) Sector. Ransomware lây qua Active Directory, tài khoản dùng chung. Dùng để chọn kỹ thuật tấn công cho kịch bản và nêu bối cảnh.
  - https://www.cisa.gov/stopransomware/healthcare-and-public-health-sector
  - Advisory AA20-302A (Ryuk/Conti nhắm ngành y tế): https://www.cisa.gov/news-events/cybersecurity-advisories/aa20-302a
- Bối cảnh pháp lý Việt Nam (vì sao phòng khám phải giám sát và bảo vệ bệnh án khỏi sửa, xóa trái phép): Luật 15/2023/QH15, Thông tư 13/2025/TT-BYT, Luật 91/2025/QH15, QĐ 130 & 4750/QĐ-BYT. Xem thư mục docs/legal_compliance_2025_2026/.

## 4b. Bối cảnh phòng khám VN: cái gì có nguồn, cái gì là giả định

**Có nguồn (văn bản thật, trích được):**
- Cơ sở triển khai bệnh án điện tử phải có giải pháp bảo mật thông tin (Điều 2 khoản 1), sẵn sàng phục hồi và truy xuất dữ liệu (Điều 2 khoản 4), và ban hành quy chế quản lý, sử dụng, an toàn thông tin đối với hồ sơ (Điều 6 khoản 3 điểm b): Thông tư 13/2025/TT-BYT ngày 06/06/2025, hiệu lực 21/07/2025. Thông tư không ghi rõ yêu cầu phân quyền hay lưu vết thao tác.
- Hồ sơ bệnh án phải được lưu giữ và giữ bí mật (Điều 69 khoản 2); cấm tẩy xóa, sửa chữa hồ sơ nhằm làm sai lệch thông tin (Điều 7 khoản 10): Luật 15/2023/QH15.
- Phải xuất dữ liệu XML giám định BHYT theo QĐ 130/QĐ-BYT (18/01/2023) và QĐ 4750/QĐ-BYT (29/12/2023), gửi chính thức từ 01/7/2024 lên Cổng tiếp nhận dữ liệu của BHXH Việt Nam: Công văn 3646/BYT-BH ngày 28/06/2024 của Bộ Y tế. https://luatvietnam.vn/y-te/cong-van-3646-byt-bh-cua-bo-y-te-ve-viec-huong-dan-mot-so-noi-dung-ve-trien-khai-gui-du-lieu-chinh-thuc-tu-01-7-2024-theo-quyet-dinh-4750-qd-byt-358209-d6.html
- Rủi ro ransomware lây qua AD và tài khoản dùng chung trong ngành y tế: CISA AA20-302A.

**Là giả định mô hình hóa của tác giả (không có văn bản nguồn):**
- Ba ca sáng, chiều, đêm và số người đăng nhập mỗi ca. Driver chạy liền nhau, không theo giờ thật.
- Nhịp đồng bộ 0,8–2,5 giây mỗi chu kỳ (quy định chỉ bắt buộc gửi dữ liệu, không quy định nhịp; tác giả nén lại để thu log nhanh, xem `docs/METHODOLOGY.md` mục 8).
- Dịch vụ báo cáo, công cụ giám sát SQL, việc rà soát AD của IT và lịch backup: tác giả tự đặt để có các ca hợp lệ dễ bị báo nhầm.
- Máy trạm quầy tiếp đón/cấp cứu dùng chung giữa các ca (hợp lý về vận hành nhưng không có nguồn VN cụ thể).

## 5. Map nguồn vào từng script

- Invoke-DoctorShiftChange (4624/4625): mục 1 (GHOSTS), mục 2 (ATLASv2/HIKARI), mục 4 (CISA, tài khoản dùng chung).
- Invoke-HISXmlSync (1644, 4769, 33205, 5140/5145): mục 1 (GHOSTS), mục 3 (Axelsson), QĐ 130/4750.
- Invoke-HISReportLookup (4769, 33205): mục 1; nghiệp vụ là giả định ở mục 4b.
- Invoke-ITAdminActivity (1644, 4724): mục 1; nghiệp vụ là giả định ở mục 4b.
- Invoke-MonitoringHealthCheck (4769): mục 1; nghiệp vụ là giả định ở mục 4b.
- Invoke-SRV02BackupNoise (33205 BACKUP): mục 1; nghiệp vụ là giả định ở mục 4b.
