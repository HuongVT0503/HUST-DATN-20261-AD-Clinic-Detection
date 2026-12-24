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
- **Lệch:** rule gốc chỉ bắt chữ ký SharpHound (`Product`/`Company`/`Image`). Nhánh
  `setspn -Q` trong `sc1_v1` là **tự thêm** để đại diện đường native loud, tham chiếu rule SigmaHQ "Potential SPN Enumeration Via Setspn.EXE" (id b2b8de0a-a0b5-4a59-8070-6b0a95f18da8), đã ghi trong `_upstream_reference/NOTICE.md`.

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
Không phải rule công bố sẵn mà là bản "widen" có chủ đích để chứng minh FP tăng mạnh nếu làm như vậy. Cite: các id V1 ở Mục 1
+ Axelsson 2000 (base-rate), DOI 10.1145/357830.357849.

### V3 (ngưỡng / cửa sổ trượt)
Viết bằng **Sigma Correlation** (`event_count`, `group-by`, `timespan`, `condition`), tương đương **Elastic Threshold rule**. Analogue thực tế (phát hiện theo bất thường thay vì chữ ký): Elastic prebuilt "Newly Observed RC4 Kerberos Service Ticket Request" (`new_terms`).

**SC3 có HAI kỹ thuật đọc trộm, cần HAI mô hình khác nhau (V3 và V4 bổ trợ nhau, không thay thế):**
- *Trích xuất LẶP từng hồ sơ dưới danh tính `SVC_HIS_Report` BỊ CHIẾM* (lặp `SELECT ... WHERE MaBenhAn='BA2026_000x'` ~80 lần): chạy dưới dịch vụ báo cáo được V4 miễn trừ cho **tra cứu lẻ** (`filter_lookup_single`: neo DANH TÍNH + hình dạng tra cứu lẻ) → **né V4**; nhưng sinh hàng chục–trăm event 33205/phút → **SC3-V3 (ngưỡng tần suất, group-by `server_principal_name`)** bắt. Đây là pha SC3-P4C — V3 bù *recall* cho điểm mù của whitelist.
- *Đọc rộng / dump một câu* (`SELECT * ... HoSoBenhAn`, kể cả `WHERE 1=1`) từ **bất kỳ principal nào khác `SVC_HIS_Sync`** (kể cả `SVC_HIS_Report` khi KHÔNG phải tra cứu lẻ): SQL Server Audit ghi **1 event 33205 bất kể số dòng** → ngưỡng tần suất bó tay; **SC3-V4 neo DANH TÍNH** bắt. Hai ngoại lệ chỉ áp cho (`SVC_HIS_Sync` đọc rộng) và (`SVC_HIS_Report` tra cứu lẻ) → `WHERE 1=1`/`LIKE '%'` hay đọc rộng của `SVC_HIS_Report` vẫn bị bắt (thỏa Kerckhoffs: không chỉ dựa vào nội dung câu lệnh).
- *Đánh đổi precision V4 vs V3 (có điều kiện, không khẳng định trước):* cụm tra cứu lẻ **hợp lệ** của `SVC_HIS_Report` được **tách ra NGOÀI baseline** — chạy SAU mốc kết thúc baseline (`BASELINE,MARK`) bằng `Invoke-ReportBurstCluster.ps1`, nên ngưỡng auto của V3 (= max baseline + 1) KHÔNG tự trùm lên cụm. **Nếu** cụm (cỡ chốt trước khi chạy, mặc định 40 tra cứu/phút) **vượt** ngưỡng → **SC3-V3 báo FP** (chỉ đếm số lượng), còn **SC3-V4 miễn trừ theo danh tính nên KHÔNG FP** → minh họa V4 *precision* cao hơn V3. **Nếu** cụm KHÔNG vượt ngưỡng thì **SC3-V3 vẫn 0 FP** và báo cáo đúng như vậy (không ép kết quả). Lưu ý: nếu để cụm nằm TRONG baseline (trước mốc) thì N tự cao hơn cụm → V3 không bao giờ FP ở cụm, nên bắt buộc chạy cụm sau mốc. Recall thì không phụ thuộc điều kiện này: P4C (SVC_HIS_Report **bị chiếm**) luôn chỉ V3 bắt. Kết lại: V3 ăn recall (P4C) chắc chắn; V4 ăn precision khi cụm đủ lớn vượt ngưỡng.
- **Giới hạn trung thực:** so khớp chuỗi tĩnh trên `statement` luôn có thể bị né bằng biến thể cú pháp (ví dụ `WHERE MaBenhAn='x' OR 1=1`); nếu kẻ tấn công chiếm chính `SVC_HIS_Sync` thì lọt neo danh tính; trích xuất low-and-slow (vài hồ sơ/phút) nằm dưới cửa sổ 1 phút của V3 → cần cửa sổ dài theo ca/ngày + hồ sơ hành vi định danh (xem mục Giới hạn). Khái niệm thu thập dữ liệu: MITRE ATT&CK T1005.
- https://sigmahq.io/docs/meta/correlations.html
- https://www.elastic.co/guide/en/security/current/rules-ui-create.html
- https://www.elastic.co/docs/reference/security/prebuilt-rules/rules/windows/credential_access_kerberos_service_ticket_rc4
- Ngưỡng là placeholder, tune từ baseline 7 ngày (ghi số + lý do).

### EP-PS-4104 (lớp endpoint PowerShell Script Block Logging)
Rule tự viết, dựa trên category `ps_script` của SigmaHQ và các từ khóa phát hiện phổ biến cho recon/kerberoast (adsisearcher, DirectorySearcher, servicePrincipalName, Rubeus, Invoke-Kerberoast, setspn, FromBase64String). Đây là LỚP TELEMETRY BỔ TRỢ cho SC1 (recon ADSI chạy in-process) và SC2 (kerberoast), KHÔNG phải biến thể V1–V4. Bật qua registry `EnableScriptBlockLogging=1` trên WS01. Tham chiếu: Microsoft about_Logging_Windows; MITRE T1558.003.

### V4 (ngữ cảnh + pháp lý)
- Kerckhoffs: whitelist neo vào danh tính do KDC/DC xác thực (4769 TargetUserName, 1644 tài khoản gọi LDAP), IP máy trạm HIS chỉ là điều kiện phụ; không neo vào nội dung filter (xem Mục 5 ở dưới).
- Funnel of Fidelity (SpecterOps, Jared Atkinson): khung "lọc từ luật lỏng -> high-fidelity".
- Chốt chặn TT13: cấm xóa bệnh án đã ký số-> nhánh critical không whitelist cho ai
  (`docs/legal_compliance_2025_2026/Thong_Tu_13_2025_TT_BYT_BenhAnDienTu.md`).

## 3. Telemetry
- Sysmon: SwiftOnSecurity sysmon-config (https://github.com/SwiftOnSecurity/sysmon-config); Olaf Hartong sysmon-modular (https://github.com/olafhartong/sysmon-modular).
- Event 1644: Microsoft TechCommunity https://techcommunity.microsoft.com/t5/core-infrastructure-and-security/how-to-find-expensive-inefficient-and-long-running-ldap-queries/ba-p/257859
- Event 33205/15457: Microsoft Learn "SQL Server Audit Records" https://learn.microsoft.com/en-us/sql/relational-databases/security/auditing/sql-server-audit-records ; Elastic "MSSQL Audit Stopped or Tampered" (event.code 33205).

## 4. Dependency ngoài (không nằm trong repo, người dựng lab tự tải)
- SharpHound (BloodHound): https://github.com/SpecterOps/BloodHound: chỉ cần cho SC1 bản đầy đủ; SC1 tối thiểu dùng setspn native.
- Rubeus (GhostPack): https://github.com/GhostPack/Rubeus: **KHÔNG còn dùng** trong thiết kế hiện tại. Trước đây định dùng `/tgtdeleg` cho SC2-2A để ép vé RC4, nhưng log thật (thu 15/12) cho thấy trên DC Windows Server 2022, `/tgtdeleg` nhằm tài khoản đã bật AES trả về vé 0x12 (AES), không phải 0x17 (harmj0y "Kerberoasting Revisited" cũng ghi nhận hành vi này không nhất quán giữa các bản DC: https://specterops.io/blog/2019/02/20/kerberoasting-revisited/). Thay vào đó 2A nhằm tài khoản legacy chỉ-RC4 (SVC_LIS_Lab) và xin vé bằng .NET native → vé 0x17 ổn định, không cần tool ngoài. Mọi pha SC2 (2A/2B/2C/2D) nay đều dùng .NET native.
- Atomic Red Team: https://github.com/redcanaryco/atomic-red-team: chỉ dùng làm mẫu lệnh tham chiếu (ánh xạ T-code của baseline), KHÔNG phải runner. Tấn công hiện thực bằng script native để kiểm soát ground-truth.
- Leo thang SQL (SC3 P2, single-user mode): Microsoft Learn "Connect to SQL Server When System Administrators Are Locked Out".

## 5. Vì sao whitelist V4 không vi phạm Kerckhoffs
Nguyên tắc: an toàn không được dựa vào việc kẻ tấn công không biết cơ chế.
- Mô hình lab: HIS client chạy ở máy trạm WS01 dưới `SVC_HIS_Sync`, CSDL ở SRV02 (đúng mô hình client-server của phòng khám nhỏ). Kẻ tấn công cũng xuất phát từ WS01 nên **IP không tách được hợp lệ với tấn công**; điều kiện tách là danh tính.
- SC2-V4 (4769, do KDC sinh): `TargetUserName` là tài khoản đã được KDC xác thực khi xin vé, attacker không tự khai được. Whitelist "bỏ qua khi người xin vé là `SVC_HIS_Sync@` từ WS01" dù attacker biết vẫn không lách được, trừ khi chiếm chính `SVC_HIS_Sync` (giới hạn, xem dưới). Điều kiện IP chỉ thu hẹp: mật khẩu `SVC_HIS_Sync` bị dùng từ máy khác vẫn bị bắt.
- SC1-V4 (1644): tài khoản gọi LDAP nằm ở `param17` (pipeline `clinic-classic-fields` đổi thành `SubjectUserName`), do DC ghi theo phiên đã xác thực. Áp cùng nguyên tắc với SC2-V4.
- Giới hạn: nếu kẻ tấn công chiếm được chính `SVC_HIS_Sync` trên WS01 thì truy vấn dò quét/xin vé rơi vào whitelist của SC1-V4, SC2-V4. Lớp chặn còn lại là SC3-V4 (CRITICAL, không whitelist); hướng khắc phục là giám sát bất thường khối lượng/hành vi của chính tài khoản trong whitelist.

## 6. Kiểm tra Event 1644 có lộ danh tính không (làm 1 lần, sau khi có 1644 thật)
- Kibana: Discover-> `event.code: "1644"`-> mở 1 document -> tab JSON -> đọc `winlog.event_data.*` xem có trường nào (SubjectUserName/User) chứa tên tài khoản không rỗng.
- Hoặc DC01: `Get-WinEvent -LogName "Directory Service" -FilterXPath "*[System[(EventID=1644)]]" -MaxEvents 1 | Format-List *`
- Có danh tính dạng field -> SC1-V4 neo danh tính + IP máy trạm HIS. Chỉ có IP -> không tách được HIS client với kẻ tấn công cùng máy, phải bổ sung trường danh tính trước khi dùng SC1-V4.
