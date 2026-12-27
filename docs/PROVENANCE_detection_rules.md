# Provenance bộ luật V1–V4 và dependency ngoài

Nguồn các luật, telemetry, tool. Các nguồn ở Mục 1 đã được mở lại để đối chiếu ngày 24/11/2026 (detection.fyi, research.splunk.com,
elastic.co). Chỗ luật của đồ án khác luật gốc được ghi ở dòng **Lệch**.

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
- Nhánh `setspn -Q` trong `sc1_v1` kế thừa rule SigmaHQ "Potential SPN Enumeration Via Setspn.EXE", Markus Neis và keepwatch (id 1eeed653-dbc8-4187-ad0c-eeebb20e6599, DRL-1.1), đồ án chỉ gộp hai rule vào một file; đã ghi trong `_upstream_reference/NOTICE.md`.

### SC2-V1 (Kerberoasting RC4 0x17)
- Nguồn: SigmaHQ `win_security_susp_rc4_kerberos.yml`, Florian Roth, 2017-02-06 (modified 2022-06-19).
- id gốc: `496a0e47-0a33-4dca-b009-9e6ca3591f39`
- GitHub: https://github.com/SigmaHQ/sigma/blob/master/rules/windows/builtin/security/win_security_susp_rc4_kerberos.yml
- detection.fyi: https://detection.fyi/sigmahq/sigma/windows/builtin/security/win_security_susp_rc4_kerberos/
- Logic gốc khớp repo: `4769` + `TicketOptions 0x40810000` + `0x17`, `reduction ServiceName endswith '$'`.
- Tham khảo nội tại: adsecurity.org/?p=3458, Trimarc "Detecting Kerberoasting Activity".
- **Lệch:** rule gốc `level: medium`, `status: test`; repo để `high`/`stable` (nâng vì HIS là tài sản trọng yếu).
- **CVE-2026-20833 (nguồn cho lập luận RC4-only là rủi ro thật):** Microsoft siết việc KDC cấp vé RC4 cho tài khoản dịch vụ; RC4 (etype 0x17) bị tắt dần, hard-enforcement quanh 14/07/2026. Tài khoản legacy đặt `msDS-SupportedEncryptionTypes` chỉ-RC4 (như `SVC_LIS_Lab`) là đúng loại rủi ro cần phát hiện và di trú sang AES. Nguồn chính thức (kiểm chứng 24/12/2026):
  - Microsoft Support: https://support.microsoft.com/en-us/topic/how-to-manage-kerberos-kdc-usage-of-rc4-for-service-account-ticket-issuance-changes-related-to-cve-2026-20833-1ebcda33-720a-4da8-93c1-b0496e1910dc
  - Microsoft Tech Community: "Kerberos and the End of RC4: Protocol Hardening and Preparing for CVE-2026-20833".

### SC3-V1 (sqlservr.exe sinh shell / xp_cmdshell)
- Nguồn 1 (Elastic, License v2 chỉ tham chiếu): "Execution via MSSQL xp_cmdshell Stored Procedure", logic `process.parent.name:"sqlservr.exe"` + child cmd/powershell, T1059.003. https://www.elastic.co/guide/en/security/current/execution-via-mssql-xp-cmdshell-stored-procedure.html
  Repo luật: https://github.com/elastic/detection-rules
- Nguồn 2 (Splunk, Apache-2.0): "Windows Sqlservr Spawning Shell", id `d33aac9f-030c-4830-8701-0c2dd75bb6cb`, data source Sysmon 1 + Security 4688. https://research.splunk.com/endpoint/d33aac9f-030c-4830-8701-0c2dd75bb6cb/
- MITRE chuỗi Kịch bản 3: T1558.003 (P1) -> T1078/T1098 (P2) -> T1059.003 (P3) -> T1005 (P4a) -> T1485 (P4b) -> T1685 (P5). Từ ATT&CK v19 (04/2026) T1562.001 được thay bằng T1685 "Disable or Modify Tools"; tag trong luật SC3-V4 vẫn ghi mã cũ. Nguồn: https://attack.mitre.org/resources/updates/updates-april-2026/

## 2. Luật tự viết V2/V3/V4

### V2 (nới lỏng)
Bản nới lỏng, dùng để đo FP tăng bao nhiêu khi mở rộng điều kiện bắt. Cite: các id V1 ở Mục 1
+ Axelsson 2000 (base-rate), DOI 10.1145/357830.357849. SC2-V2 kế thừa khung `selection`/`reduction` của rule SigmaHQ `496a0e47-...` nên giữ DRL-1.1; SC1-V2 và SC3-V2 tự viết.

### V3 (ngưỡng / cửa sổ trượt)
Viết bằng **Sigma Correlation** (`event_count`, `group-by`, `timespan`, `condition`), tương đương **Elastic Threshold rule**. Luật công khai liên quan (phát hiện theo bất thường thay vì chữ ký): Elastic prebuilt "Newly Observed RC4 Kerberos Service Ticket Request" (`new_terms`).

Vai trò của V3 và V4 với hai kiểu đọc trộm bệnh án, cách chọn N và điểm mù: `docs/METHODOLOGY.md` mục 4, 9, 10. Kỹ thuật: MITRE ATT&CK T1005.
- https://sigmahq.io/docs/meta/correlations.html
- https://www.elastic.co/guide/en/security/current/rules-ui-create.html
- https://www.elastic.co/docs/reference/security/prebuilt-rules/rules/windows/credential_access_kerberos_service_ticket_rc4
- Ngưỡng là placeholder, tune từ baseline 7 ngày (ghi số + lý do).

### EP-PS-4104 (lớp endpoint PowerShell Script Block Logging)
Rule tự viết, dựa trên category `ps_script` của SigmaHQ và các từ khóa phát hiện phổ biến cho recon/kerberoast (adsisearcher, DirectorySearcher, servicePrincipalName, Rubeus, Invoke-Kerberoast, setspn, FromBase64String). Đây là lớp telemetry bổ trợ cho SC1 (recon ADSI chạy in-process) và SC2 (kerberoast), không phải biến thể V1–V4. Bật qua registry `EnableScriptBlockLogging=1` trên WS01. Tham chiếu: Microsoft about_Logging_Windows; MITRE T1558.003.

### V4 (ngữ cảnh + pháp lý)
- SC2-V4 giữ lại khung `selection` (4769, `TicketEncryptionType`) và `reduction` (`ServiceName` kết thúc bằng `$`) của rule SigmaHQ `496a0e47-...` nên dùng DRL-1.1 như SC2-V2. Danh sách 5 tài khoản dịch vụ và whitelist là phần tự viết. SC1-V4 và SC3-V4 tự viết, MIT.
- Whitelist ưu tiên neo vào danh tính do KDC/DC xác thực (4769 TargetUserName, 1644 tài khoản gọi LDAP), IP máy trạm HIS chỉ là điều kiện phụ; để giảm phụ thuộc vào nội dung câu lệnh (xem mục 5).
- Ý tưởng lọc dần qua nhiều tầng: J. Atkinson, "Introducing the Funnel of Fidelity", SpecterOps Blog, 20/11/2019. https://specterops.io/blog/2019/11/20/introducing-the-funnel-of-fidelity/
- Nhánh toàn vẹn bệnh án: Điều 7 khoản 10 Luật 15/2023/QH15 cấm tẩy xóa, sửa chữa hồ sơ bệnh án nhằm làm sai lệch thông tin -> nhánh critical không whitelist cho ai
  (`docs/legal_compliance_2025_2026/Thong_Tu_13_2025_TT_BYT_BenhAnDienTu.md`).

## 3. Telemetry
- Sysmon: SwiftOnSecurity sysmon-config (https://github.com/SwiftOnSecurity/sysmon-config); Olaf Hartong sysmon-modular (https://github.com/olafhartong/sysmon-modular).
- Event 1644: Microsoft TechCommunity https://techcommunity.microsoft.com/t5/core-infrastructure-and-security/how-to-find-expensive-inefficient-and-long-running-ldap-queries/ba-p/257859
- Event 33205/15457: Microsoft Learn "SQL Server Audit Records" https://learn.microsoft.com/en-us/sql/relational-databases/security/auditing/sql-server-audit-records ; NetSPI PowerUpSQL "SQL Server Detective Control Cheat Sheet" https://github.com/NetSPI/PowerUpSQL/wiki/SQL-Server-Detective-Control-Cheat-Sheet
- Luật công khai cùng nguồn log với SC3-V4 (SigmaHQ, DRL-1.1, Nasreddine Bencherchali, mở lại ngày 24/12/2026), dẫn làm công trình liên quan: "MSSQL Disable Audit Settings" (`350dfb37-3706-4cdc-9e2e-5e24bc3a46df`, 33205) https://github.com/SigmaHQ/sigma/blob/master/rules/windows/builtin/application/mssqlserver/win_mssql_disable_audit_settings.yml ; "MSSQL XPCmdshell Option Change" (`d08dd86f-681e-4a00-a92c-1db218754417`, 15457) https://github.com/SigmaHQ/sigma/blob/master/rules/windows/builtin/application/mssqlserver/win_mssql_xp_cmdshell_change.yml
  - Nhánh sửa/tắt audit của SC3-V4 viết khác: luật SigmaHQ khớp chuỗi `statement:ALTER SERVER AUDIT` hoặc `statement:DROP SERVER AUDIT`, SC3-V4 khớp `action_id`/`class_type`. So sánh: `docs/METHODOLOGY.md` mục 9.
  - Nhánh `xp_cmdshell` viết theo đặc tả Event 15457 (Microsoft Learn), có cùng điều kiện với luật SigmaHQ `d08dd86f-...` (15457 chứa `xp_cmdshell`). Không chép từ luật đó nên SC3-V4 giữ MIT.

## 4. Dependency ngoài (không nằm trong repo, người dựng lab tự tải)
- SharpHound (BloodHound): https://github.com/SpecterOps/BloodHound: chỉ cần cho SC1 bản đầy đủ; SC1 tối thiểu dùng setspn native.
- Rubeus (GhostPack): https://github.com/GhostPack/Rubeus: không dùng. Thử `/tgtdeleg` ngày 15/12 trên DC Windows Server 2022 với tài khoản đã bật AES thì nhận vé 0x12, không phải 0x17 (hành vi không nhất quán giữa các bản DC: https://specterops.io/blog/2019/02/20/kerberoasting-revisited/). Vì vậy 2A nhắm tài khoản chỉ có RC4 (`SVC_LIS_Lab`), và mọi pha SC2 xin vé bằng .NET native.
- Atomic Red Team: https://github.com/redcanaryco/atomic-red-team: chỉ dùng làm mẫu lệnh tham chiếu (ánh xạ T-code của baseline), không phải công cụ chạy. Tấn công hiện thực bằng script native để kiểm soát ground-truth.
- Leo thang SQL (SC3 P2, single-user mode): Microsoft Learn "Connect to SQL Server When System Administrators Are Locked Out".

## 5. Vì sao whitelist V4 neo theo danh tính
Nguyên tắc tham khảo (Kerckhoffs): luật nên còn tác dụng khi kẻ tấn công đã biết nội dung luật. V4 tiến gần nguyên tắc này bằng cách neo vào danh tính thay cho chữ ký, nhưng không đạt trọn vẹn: người biết luật và chiếm được tài khoản trong whitelist vẫn né được.
- Mô hình lab: HIS client chạy ở máy trạm WS01 dưới `SVC_HIS_Sync`, CSDL ở SRV02 (đúng mô hình client-server của phòng khám nhỏ). Kẻ tấn công cũng xuất phát từ WS01 nên **IP không tách được hợp lệ với tấn công**; điều kiện tách là danh tính.
- SC2-V4 (4769, do KDC sinh): `TargetUserName` là tài khoản đã được KDC xác thực khi xin vé, kẻ tấn công không tự khai được. Whitelist "bỏ qua khi người xin vé là `SVC_HIS_Sync@` hoặc `SVC_HIS_Report@` từ WS01 và vé tới `SVC_HIS_Database`" vẫn có tác dụng khi kẻ tấn công biết luật, trừ khi họ chiếm được chính tài khoản này; khi đó vé tới các SPN khác vẫn bị báo. Điều kiện IP chỉ thu hẹp: mật khẩu `SVC_HIS_Sync` bị dùng từ máy khác vẫn bị bắt.
- SC1-V4 (1644): tài khoản gọi LDAP nằm ở `param17` (pipeline `clinic-classic-fields` đổi thành `SubjectUserName`), do DC ghi theo phiên đã xác thực. Áp cùng nguyên tắc với SC2-V4.
- SC3-V4: các nhánh thao túng neo theo `action_id`/`class_type` do SQL Audit sinh (guide §8.5). Ngoại lệ của `SVC_HIS_Report` gồm danh tính và mẫu câu lệnh (`single_record_lookup`), nên vẫn phụ thuộc một phần vào nội dung.
- Hai vai trò của một tài khoản trong 4769, không được lẫn: `ServiceName` là tài khoản **giữ SPN** (đích của vé, tức mục tiêu Kerberoast), `TargetUserName` là tài khoản **xin vé**. Whitelist miễn trừ theo `TargetUserName`. `SVC_HIS_Sync` chỉ xuất hiện ở vai xin vé vì không có SPN.
- Đường chiếm tài khoản trong whitelist: `SVC_HIS_Sync` không có SPN nên không Kerberoast được, tức whitelist này không mở thêm đường cho chính kiểu tấn công mà SC2 canh. Tài khoản chỉ mất khi lộ mật khẩu, là một mối đe dọa khác: cần quyền admin cục bộ trên WS01 để lấy mật khẩu của Scheduled Task từ LSA Secrets, hoặc mật khẩu ghi rõ trong script. `SVC_HIS_Report` có SPN, nhưng xin vé tới nó thì SC2-V4 báo. Đây là lập luận, lab không thử bước lấy mật khẩu.
- Đồ án đánh giá V4 dưới giả định các tài khoản dịch vụ HIS chưa bị chiếm. Giới hạn khi chính tài khoản trong whitelist bị chiếm: `docs/METHODOLOGY.md` mục 10.

## 6. Kiểm tra Event 1644 có lộ danh tính không
Làm 1 lần sau khi có 1644 thật. Cách kiểm và cách chọn whitelist: Playbook rà soát đầu giờ, Bước 0 (`03_siem_rules_v1_to_v4/tuning_playbook/Clinic_IT_Morning_Review_Playbook.md`). Trong lab chạy ở guide §8.1.
