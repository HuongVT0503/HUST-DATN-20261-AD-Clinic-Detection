# Provenance bộ luật V1–V4 và dependency ngoài

Nguồn các luật, telemetry, tool. Mục 1 có cột "đã kiểm chứng lại" (mở detection.fyi /
research.splunk.com / elastic.co ngày 24/11/2026) kèm 2 điểm lệch.

## 1. Luật V1 (baseline "giải pháp hiện có")

### SC1-V1 (SharpHound / setspn)
- Nguồn: SigmaHQ `proc_creation_win_hktl_bloodhound_sharphound.yml`, Florian Roth.
- id gốc: `f376c8a7-a2d0-4ddc-aa0c-16c17236d962`
- GitHub: https://github.com/SigmaHQ/sigma/blob/master/rules/windows/process_creation/proc_creation_win_hktl_bloodhound_sharphound.yml
- detection.fyi: https://detection.fyi/sigmahq/sigma/windows/process_creation/proc_creation_win_hktl_bloodhound_sharphound
- MITRE: T1087.001/002, T1069.001/002, T1482, T1059.001
- **Lệch:** rule gốc bắt SharpHound theo `Product`/`Description`/`Company`/`Image` (`selection_img`) và ba nhóm tham số dòng lệnh
  (`selection_cli_1..3`). `sc1_v1` không giữ `selection_img`, chỉ khớp `CommandLine` với 4 chuỗi: `SharpHound`, `--CollectionMethods`,
  `-c All`, `Invoke-BloodHound`. Bản này rộng hơn gốc ở phần tham số và mất khả năng nhận ra file đã đổi tên qua metadata.
  Lab chạy `setspn`, không chạy SharpHound, nên khác biệt này không ảnh hưởng số đo.
- Nhánh `setspn -Q` trong `sc1_v1` kế thừa rule SigmaHQ "Potential SPN Enumeration Via Setspn.EXE" (id b2b8de0a-a0b5-4a59-8070-6b0a95f18da8, DRL-1.1), đồ án chỉ gộp hai rule vào một file; đã ghi trong `_upstream_reference/NOTICE.md`.

### SC2-V1 (Kerberoasting RC4 0x17)
- Nguồn: SigmaHQ `win_security_susp_rc4_kerberos.yml`, Florian Roth, 2017-02-06 (modified 2022-06-19).
- id gốc: `496a0e47-0a33-4dca-b009-9e6ca3591f39`
- GitHub: https://github.com/SigmaHQ/sigma/blob/master/rules/windows/builtin/security/win_security_susp_rc4_kerberos.yml
- detection.fyi: https://detection.fyi/sigmahq/sigma/windows/builtin/security/win_security_susp_rc4_kerberos/
- Logic gốc khớp repo: `4769` + `TicketOptions 0x40810000` + `0x17`, `reduction ServiceName endswith '$'`.
- Tham khảo nội tại: adsecurity.org/?p=3458, Trimarc "Detecting Kerberoasting Activity".
- **Lệch:** rule gốc `level: medium`, `status: test`; repo để `high`/`stable` (nâng vì HIS là tài sản trọng yếu).
- **CVE-2026-20833 (nguồn cho lập luận RC4-only là rủi ro thật, trích trong `Import-ClinicADUsers.ps1` và `attack_rc4_downgrade_0x17.ps1`):** Microsoft siết việc KDC cấp vé RC4 cho tài khoản dịch vụ; RC4 (etype 0x17) bị tắt dần, hard-enforcement quanh 14/07/2026. Tài khoản legacy đặt `msDS-SupportedEncryptionTypes` chỉ-RC4 (như `SVC_LIS_Lab`) là đúng loại rủi ro cần phát hiện và di trú sang AES. Nguồn chính thức (kiểm chứng 24/12/2026):
  - Microsoft Support: https://support.microsoft.com/en-us/topic/how-to-manage-kerberos-kdc-usage-of-rc4-for-service-account-ticket-issuance-changes-related-to-cve-2026-20833-1ebcda33-720a-4da8-93c1-b0496e1910dc
  - Microsoft Tech Community: "Kerberos and the End of RC4: Protocol Hardening and Preparing for CVE-2026-20833".

### SC3-V1 (sqlservr.exe sinh shell / xp_cmdshell)
- Nguồn 1 (Elastic, License v2 chỉ tham chiếu): "Execution via MSSQL xp_cmdshell Stored Procedure", logic `process.parent.name:"sqlservr.exe"` + child cmd/powershell, T1059.003. https://www.elastic.co/guide/en/security/current/execution-via-mssql-xp-cmdshell-stored-procedure.html
  Repo luật: https://github.com/elastic/detection-rules
- Nguồn 2 (Splunk, Apache-2.0): "Windows Sqlservr Spawning Shell", id `d33aac9f-030c-4830-8701-0c2dd75bb6cb`, data source Sysmon 1 + Security 4688. https://research.splunk.com/endpoint/d33aac9f-030c-4830-8701-0c2dd75bb6cb/
- MITRE chuỗi Kịch bản 3: T1558.003 (P1) -> T1078/T1098 (P2) -> T1059.003 (P3) -> T1005 (P4a) -> T1485 (P4b) -> T1562.001 (P5).

## 2. Luật tự viết V2/V3/V4

### V2 (nới lỏng)
Bản nới lỏng tự viết, dùng để đo FP tăng bao nhiêu khi mở rộng điều kiện bắt. Cite: các id V1 ở Mục 1
+ Axelsson 2000 (base-rate), DOI 10.1145/357830.357849.

### V3 (ngưỡng / cửa sổ trượt)
Viết bằng **Sigma Correlation** (`event_count`, `group-by`, `timespan`, `condition`), tương đương **Elastic Threshold rule**. Analogue thực tế (phát hiện theo bất thường thay vì chữ ký): Elastic prebuilt "Newly Observed RC4 Kerberos Service Ticket Request" (`new_terms`).

**SC3 có hai kiểu đọc trộm, mỗi kiểu cần một mô hình:**
- *Lặp từng hồ sơ* dưới `SVC_HIS_Report` bị chiếm (pha P4C, khoảng 80 câu): từng câu là tra cứu hợp lệ nên V4 miễn trừ, V3 bắt theo số
  sự kiện 33205 mỗi phút.
- *Đọc cả bảng bằng một câu:* SQL Server Audit ghi 1 sự kiện 33205 bất kể số dòng, nên V3 không thấy. V4 bắt vì danh tính hoặc dạng
  câu lệnh không nằm trong ngoại lệ.
- FP của V3 ở cụm báo cáo, cách chọn N và điểm mù còn lại: `docs/METHODOLOGY.md` mục 4 và 9.
- Giới hạn: kẻ chiếm `SVC_HIS_Sync` đọc được mà V4 không báo; đọc chậm vài hồ sơ mỗi phút nằm dưới ngưỡng V3, cần cửa sổ dài hơn. Phần
  mềm HIS gửi truy vấn tham số hóa (`sp_executesql`) thì `statement` chứa `@tham_số` thay cho mã hồ sơ, khi đó phải sửa mẫu
  `single_record_lookup`. Kỹ thuật: MITRE ATT&CK T1005.
- https://sigmahq.io/docs/meta/correlations.html
- https://www.elastic.co/guide/en/security/current/rules-ui-create.html
- https://www.elastic.co/docs/reference/security/prebuilt-rules/rules/windows/credential_access_kerberos_service_ticket_rc4
- Ngưỡng là placeholder, tune từ baseline 7 ngày (ghi số + lý do).

### EP-PS-4104 (lớp endpoint PowerShell Script Block Logging)
Rule tự viết, dựa trên category `ps_script` của SigmaHQ và các từ khóa phát hiện phổ biến cho recon/kerberoast (adsisearcher, DirectorySearcher, servicePrincipalName, Rubeus, Invoke-Kerberoast, setspn, FromBase64String). Đây là lớp telemetry bổ trợ cho SC1 (recon ADSI chạy in-process) và SC2 (kerberoast), không phải biến thể V1–V4. Bật qua registry `EnableScriptBlockLogging=1` trên WS01. Tham chiếu: Microsoft about_Logging_Windows; MITRE T1558.003.

### V4 (ngữ cảnh + pháp lý)
- Whitelist ưu tiên neo vào danh tính do KDC/DC xác thực (4769 TargetUserName, 1644 tài khoản gọi LDAP), IP máy trạm HIS chỉ là điều kiện phụ; để giảm phụ thuộc vào nội dung câu lệnh (xem mục 5).
- Funnel of Fidelity (SpecterOps, Jared Atkinson): khung "lọc từ luật lỏng -> high-fidelity".
- Chốt chặn TT13: bệnh án đã ký không được sửa hay xóa trái phép -> nhánh critical không whitelist cho ai
  (`docs/legal_compliance_2025_2026/Thong_Tu_13_2025_TT_BYT_BenhAnDienTu.md`).

## 3. Telemetry
- Sysmon: SwiftOnSecurity sysmon-config (https://github.com/SwiftOnSecurity/sysmon-config); Olaf Hartong sysmon-modular (https://github.com/olafhartong/sysmon-modular).
- Event 1644: Microsoft TechCommunity https://techcommunity.microsoft.com/t5/core-infrastructure-and-security/how-to-find-expensive-inefficient-and-long-running-ldap-queries/ba-p/257859
- Event 33205/15457: Microsoft Learn "SQL Server Audit Records" https://learn.microsoft.com/en-us/sql/relational-databases/security/auditing/sql-server-audit-records ; Elastic "MSSQL Audit Stopped or Tampered" (event.code 33205).

## 4. Dependency ngoài (không nằm trong repo, người dựng lab tự tải)
- SharpHound (BloodHound): https://github.com/SpecterOps/BloodHound: chỉ cần cho SC1 bản đầy đủ; SC1 tối thiểu dùng setspn native.
- Rubeus (GhostPack): https://github.com/GhostPack/Rubeus: không dùng. Thử `/tgtdeleg` ngày 15/12 trên DC Windows Server 2022 với tài khoản đã bật AES thì nhận vé 0x12, không phải 0x17 (hành vi không nhất quán giữa các bản DC: https://specterops.io/blog/2019/02/20/kerberoasting-revisited/). Vì vậy 2A nhắm tài khoản chỉ có RC4 (`SVC_LIS_Lab`), và mọi pha SC2 xin vé bằng .NET native.
- Atomic Red Team: https://github.com/redcanaryco/atomic-red-team: chỉ dùng làm mẫu lệnh tham chiếu (ánh xạ T-code của baseline), không phải công cụ chạy. Tấn công hiện thực bằng script native để kiểm soát ground-truth.
- Leo thang SQL (SC3 P2, single-user mode): Microsoft Learn "Connect to SQL Server When System Administrators Are Locked Out".

## 5. Vì sao whitelist V4 neo theo danh tính
Nguyên tắc tham khảo (Kerckhoffs): luật nên còn tác dụng khi kẻ tấn công đã biết nội dung luật. V4 tiến gần nguyên tắc này bằng cách neo vào danh tính thay cho chữ ký, nhưng không đạt trọn vẹn: người biết luật và chiếm được tài khoản trong whitelist vẫn né được.
- Mô hình lab: HIS client chạy ở máy trạm WS01 dưới `SVC_HIS_Sync`, CSDL ở SRV02 (đúng mô hình client-server của phòng khám nhỏ). Kẻ tấn công cũng xuất phát từ WS01 nên **IP không tách được hợp lệ với tấn công**; điều kiện tách là danh tính.
- SC2-V4 (4769, do KDC sinh): `TargetUserName` là tài khoản đã được KDC xác thực khi xin vé, kẻ tấn công không tự khai được. Whitelist "bỏ qua khi người xin vé là `SVC_HIS_Sync@` hoặc `SVC_HIS_Report@` từ WS01" vẫn có tác dụng khi kẻ tấn công biết luật, trừ khi họ chiếm được chính tài khoản này. Điều kiện IP chỉ thu hẹp: mật khẩu `SVC_HIS_Sync` bị dùng từ máy khác vẫn bị bắt.
- SC1-V4 (1644): tài khoản gọi LDAP nằm ở `param17` (pipeline `clinic-classic-fields` đổi thành `SubjectUserName`), do DC ghi theo phiên đã xác thực. Áp cùng nguyên tắc với SC2-V4.
- SC3-V4: ngoại lệ của `SVC_HIS_Report` gồm danh tính và mẫu câu lệnh (`single_record_lookup`), nên vẫn phụ thuộc một phần vào nội dung.
- Giới hạn: nếu kẻ tấn công chiếm được chính `SVC_HIS_Sync` trên WS01 thì truy vấn dò quét/xin vé rơi vào whitelist của SC1-V4, SC2-V4. Lớp chặn còn lại là các nhánh phá hoại của SC3-V4 (không miễn trừ ai); hướng khắc phục là giám sát bất thường khối lượng/hành vi của chính tài khoản trong whitelist.

## 6. Kiểm tra Event 1644 có lộ danh tính không (làm 1 lần, sau khi có 1644 thật)
- Kibana: Discover-> `event.code: "1644"`-> mở 1 document -> tab JSON -> đọc `winlog.event_data.*` xem có trường nào (SubjectUserName/User) chứa tên tài khoản không rỗng.
- Hoặc DC01: `Get-WinEvent -LogName "Directory Service" -FilterXPath "*[System[(EventID=1644)]]" -MaxEvents 1 | Format-List *`
- Có danh tính dạng field -> SC1-V4 neo danh tính + IP máy trạm HIS. Chỉ có IP -> không tách được HIS client với kẻ tấn công cùng máy, phải bổ sung trường danh tính trước khi dùng SC1-V4.
