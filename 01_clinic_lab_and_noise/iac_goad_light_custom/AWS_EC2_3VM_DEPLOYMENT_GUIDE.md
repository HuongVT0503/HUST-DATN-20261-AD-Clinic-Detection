# Hướng dẫn dựng lab GOAD-Light Clinic Edition từ con số 0 trên AWS EC2

> Tài liệu tái lập (reproducibility) cho đồ án: *Phát triển giải pháp phát hiện tấn công lẩn tránh nhằm vào CSDL bệnh án trong môi trường Active Directory tại các phòng khám vừa và nhỏ.*
>
> Đây là tài liệu triển khai duy nhất. Bản điều hướng 10 bước: `QUICKSTART.md` (gốc repo).
> Pha phân tích offline: `04_evaluation_and_datasets/REPLAY_RUNBOOK.md`.

---

## 0. Cảnh báo an toàn (đọc trước)

- Lab này **cố tình cấu hình sai** (tài khoản dịch vụ bị Kerberoast, SMB share lỏng, đường leo quyền SQL). Chỉ chạy trong VPC riêng; không mở cổng nào ra Internet ngoài RDP giới hạn IP hợp lệ.
- Dữ liệu bệnh nhân giả lập, mật khẩu (`P@ssw0rd123!`, `Password123!`, `Clinic@2026!`) là mật khẩu lab dùng một lần.
- Có thể terminate cả 3 EC2 sau khi xuất xong `.evtx` để tiết kiệm chi phí.

## 0b. Hai phương thức triển khai
1. **AWS EC2 + PowerShell bootstrap (khuyên dùng cho máy cá nhân ~8GB RAM):** 3 máy Windows Server 2022 trắng, chạy tuần tự 6 script trong `aws_powershell_bootstrap/`. Toàn bộ guide này.
2. **Vagrant + Ansible (máy ≥16GB RAM):** `vagrant up && ansible-playbook -i inventory provisioning_clinic.yml`. Đường phụ, không phải luồng chính.

## 0c. Bắt buộc trước khi dựng
1. **SQL phải Mixed Mode** (`/SECURITYMODE=SQL`): script 04 đã đặt sẵn. Thiếu thì không tạo được SQL Login `SVC_HIS_Sync`.
2. **Thứ tự cố định:** DC01 lên trước (01->02), rồi SRV02/WS01 mới join được (03/04, 05/06).
3. **`sysmon_clinic_config.xml` và `Enable-LDAP-1644-Diagnostics.reg` không rỗng.**
4. Chạy 6 script đúng máy đúng thứ tự (các mục 3–5).

---

## 1. Tài khoản AWS và mạng

### 1.0. Kiểm tra tài khoản trước khi launch
- Chọn region **Asia Pacific (Singapore) `ap-southeast-1`** (key pair, SG, quota đều theo region).
- **Thẻ thanh toán** còn hiệu lực. Windows t3.medium không thuộc Free Tier: ~0.0712 USD/giờ/máy (giá Console hiện lúc launch) -> 3 máy ~0.21 USD/giờ, chưa tính EBS.
- **vCPU quota:** *Service Quotas -> Amazon EC2 ->* `Running On-Demand Standard (A, C, D, H, I, M, R, T, Z) instances`. Cột *Applied account-level quota value* phải **≥ 6** (3 × 2 vCPU).

### 1.0b. Key pair
- *Create key pair*: Name `clinic-lab-key`, type **RSA** (Windows chỉ giải mã password bằng RSA), format **`.pem`**.
- File `.pem` tải về đúng 1 lần, mất là không lấy lại được.

### 1.1. Security Group `SG-Clinic-Lab-Internal`
- Region `ap-southeast-1` (Singapore). VPC: VPC **default** (`172.31.0.0/16`).
- Phải làm 2 lượt vì lúc tạo SG chưa tồn tại nên chưa tự trỏ chính nó được:
  1. *Create security group*: Inbound `RDP 3389/TCP`, Source type **My IP** (AWS tự điền IP public dạng `x.x.x.x/32`). Outbound giữ mặc định All -> `0.0.0.0/0` (để máy tải SQL/Sysmon).
  2. Mở SG vừa tạo -> Add rule: `All traffic`, Source `Custom` -> chọn chính `sg-...` của `SG-Clinic-Lab-Internal` (self-referencing, cho 3 máy nói chuyện đủ cổng AD/DNS/Kerberos/SMB445/MSSQL1433 nội bộ).
- Đổi mạng/VPN/modem cấp IP mới -> RDP không vào được -> sửa lại rule RDP, Source = My IP. Tắt VPN trước khi chọn My IP.

### 1.2. Ghim Private IP tĩnh (fix lỗ hổng tái lập)

Bộ luật V4 và KQL **hardcode SRV02 = `172.31.10.22`** để whitelist. Nếu để AWS cấp IP ngẫu nhiên, whitelist sẽ sai và số FP của V4 vô nghĩa. Chọn một trong hai:

**Cách A (khuyên dùng): ghim Primary IP lúc launch.** Launch từng máy một, ở *Network settings -> Advanced network configuration* điền **Primary IP** trong dải subnet (vd subnet `172.31.0.0/20`):

| Máy | Primary private IP |
|---|---|
| DC01 | `172.31.10.10` |
| SRV02 | `172.31.10.22` |
| WS01 | `172.31.10.30` |

> **Tìm subnet `172.31.0.0/20`:** VPC default có 3 subnet (`172.31.0.0/20`, `172.31.16.0/20`, `172.31.32.0/20`), mỗi cái 1 AZ. AZ nào chứa `172.31.0.0/20` **khác nhau theo từng tài khoản**, nên phải xem cột *IPv4 CIDR*, không đoán theo tên AZ. Ghi lại Subnet ID, dùng cho cả 3 máy.
>
> IP phải thuộc đúng subnet đã chọn và chưa bị dùng. Nếu subnet của lab khác `172.31.0.0/20`, chọn 3 IP hợp lệ trong subnet đó rồi **sửa** mọi chỗ `172.31.10.22` (xem §1.3 và các file luật V4/KQL).

**Cách B — IP ngẫu nhiên rồi sửa luật.** Ghi lại 3 IP được cấp, sửa IP SRV02 trong
`v4_contextual_clinic_tuned/sc1_v4_...yml`, `sc2_v4_...yml`, và `kql_queries/elastic_kibana_saved_queries.ndjson`.

### 1.3. Hướng dẫn tune IP cho phòng khám (dành cho IT triển khai thật)
Whitelist V4 neo theo **IP tĩnh máy chủ HIS** + **tài khoản dịch vụ đồng bộ BHYT**. Khi áp cho phòng khám thật: chạy baseline 7 ngày (xem `Clinic_IT_Morning_Review_Playbook.md` Bước 0), xác định đúng 2 giá trị đó, điền vào trường `IpAddress`/`SubjectUserName`/`source.ip` trong 3 file luật V4 + file KQL.

### 1.4. Launch 3 máy
*EC2 -> Instances -> Launch instances*, điền từ trên xuống:
1. **Name:** `DC01` / `SRV02` / `WS01`.
2. **AMI:** *Quick Start -> Windows ->* **Microsoft Windows Server 2022 Base** (64-bit x86). Không chọn bản *Core* hay *with SQL Server* (SQL do script 04 tự cài trên SRV02).
3. **Instance type:** `t3.medium` (2 vCPU / 4 GiB).
4. **Key pair:** `clinic-lab-key`.
5. **Network settings -> Edit:** VPC default; Subnet = subnet `172.31.0.0/20`; Auto-assign public IP = **Enable**; Firewall = *Select existing security group* -> `SG-Clinic-Lab-Internal`. Mở *Advanced network configuration* -> **Primary IP** theo bảng §1.2.
6. **Storage:** `35` GiB `gp3`.
7. *Advanced details* để nguyên -> Number of instances `1` -> **Launch instance**.

Máy 2, 3: làm như trên nhưng đổi tên và IP.

**Kiểm tra sau launch:** Private IPv4 addresses phải đúng `.10 / .22 / .30`; cùng subnet; SG đúng. Public IPv4 **đổi mỗi lần Stop/Start** (không có Elastic IP), nên luôn lấy lại trên Console trước khi RDP. Credit specification mặc định của t3 là `unlimited` (chạy CPU cao lâu có thể phát sinh phí ngoài giá giờ).

### 1.5. Lấy password + RDP
Đợi *Status check* = **3/3 checks passed** (~4–5 phút sau Running).
1. Tick máy -> **Connect** -> tab **RDP (Remote Desktop Protocol)** -> **Get password** -> *Upload private key file* (`clinic-lab-key.pem`) -> **Decrypt password**. Username `Administrator`.
2. **Download remote desktop file** -> mở `.rdp` -> Connect -> dán password -> cảnh báo certificate chọn **Yes**.
3. Cả 3 máy dùng chung 1 file `.pem`, nhưng mỗi máy 1 password riêng. Password AWS hết dùng khi: DC01 chạy script 01 (đổi Administrator thành `P@ssw0rd123!`); SRV02/WS01 join domain (script 03/05). Sau đó đăng nhập `CLINIC\Administrator` / `P@ssw0rd123!`.
4. Hostname mặc định dạng `EC2AMAZ-xxxx` là bình thường; script 01/03/05 tự đổi thành DC01/SRV02/WS01. Kiểm tra nhanh: `ipconfig` phải ra đúng IP §1.2, mask `255.255.240.0`.

---

## 2. Đưa mã nguồn lên cả 3 máy
RDP vào từng máy, mở **Windows PowerShell 64-bit** (Start -> `Windows PowerShell`, KHÔNG chọn bản `(x86)` hay ISE), Run as administrator. Bản x86 thiếu module ServerManager nên `Install-WindowsFeature` sẽ báo *not recognized*.
```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
New-Item -Path "C:\Tools" -ItemType Directory -Force | Out-Null
Add-MpPreference -ExclusionPath "C:\Tools"
Add-MpPreference -ExclusionPath "C:\HUST-DATN-20261-AD-Clinic-Detection"
```
Tải repo vào `C:\HUST-DATN-20261-AD-Clinic-Detection`.
```powershell
$u = "https://github.com/HuongVT0503/HUST-DATN-20261-AD-Clinic-Detection/archive/refs/heads/main.zip"
Invoke-WebRequest $u -OutFile C:\repo.zip -UseBasicParsing
Expand-Archive C:\repo.zip -DestinationPath C:\ -Force
Rename-Item C:\HUST-DATN-20261-AD-Clinic-Detection-main HUST-DATN-20261-AD-Clinic-Detection
```
WS01 cần thêm `Rubeus.exe` (GhostPack, repo không kèm) trong `C:\Tools`.

---

## 3. DC01 — Domain Controller
```powershell
cd C:\HUST-DATN-20261-AD-Clinic-Detection\01_clinic_lab_and_noise\iac_goad_light_custom\aws_powershell_bootstrap
.\01_DC01_Stage1_InstallForest.ps1      # lần 1: đổi tên DC01 + reboot. RDP lại, chạy lại -> dựng forest clinic.local, tự reboot
.\02_DC01_Stage2_ConfigureAD_Audit.ps1  # đăng nhập CLINIC\Administrator; 200 user + telemetry 1644/4769/4624/4625 + Sysmon
```
Chỉ chạy script 01 2 lần. Nếu chạy lần 3 báo `'DomainLevel' was not recognized` thì máy đã là DC rồi; kiểm tra bằng `(Get-CimInstance Win32_ComputerSystem).DomainRole` = 5 rồi sang script 02.

Script 02 tạo 6 OU, 5 group, 200 định danh (2 service account, 3 IT_Admin, 60 BS, 100 YT, 35 LT).

Kiểm tra:
```powershell
(Get-ADUser -Filter *).Count     # > 200
Get-ADUser SVC_HIS_Database -Properties ServicePrincipalNames, KerberosEncryptionType, adminCount
dcdiag /q ; Get-Service Sysmon64
```
`dcdiag` báo `failed test DFSREvent` ngay sau khi promote là bình thường với lab 1 DC, bỏ qua được.

---

## 4. SRV02 — máy chủ HIS (SQL + SMB)
```powershell
cd C:\HUST-DATN-20261-AD-Clinic-Detection\01_clinic_lab_and_noise\iac_goad_light_custom\aws_powershell_bootstrap
.\03_SRV02_Stage1_JoinDomain.ps1 -DC01PrivateIP "172.31.10.10"   # join, tự reboot
.\04_SRV02_Stage2_SetupHIS_SQL_SMB.ps1                            # SMB + SQL Express + Audit + Sysmon
```

### 4.3. Kiểm tra bắt buộc trên SRV02
```powershell
# (a) Default instance trên 1433: Inst phải = NULL. Ra SQLEXPRESS / lỗi "Could not open a connection [2]"
#     -> SPN sai cổng: gỡ SQLEXPRESS rồi cài lại bằng file .ini (gói choco chỉ nhận /ConfigurationFile:, xem script 04)
sqlcmd -S localhost -E -Q "SELECT SERVERPROPERTY('InstanceName') AS Inst, SERVERPROPERTY('Edition') AS Edition, @@VERSION AS Ver;"

# (b) Database Audit cần SQL 2016 SP1+. Nếu báo Msg 33075 (Granular auditing not available)
#     -> đổi sang SQL Server Developer Edition rồi nạp lại schema + audit.

# (c) Audit đang bật: cả 3 phải is_state_enabled = 1
sqlcmd -S localhost -E -Q "SELECT name,is_state_enabled FROM sys.server_audits;"
sqlcmd -S localhost -E -Q "SELECT name,is_state_enabled FROM sys.server_audit_specifications;"
sqlcmd -S localhost -E -d HIS_ClinicDB -Q "SELECT name,is_state_enabled FROM sys.database_audit_specifications;"

# (d) 50 bệnh án mẫu  (e) Firewall + share
sqlcmd -S localhost -E -d HIS_ClinicDB -Q "SELECT COUNT(*) FROM dbo.HoSoBenhAn;"
Get-NetFirewallRule -DisplayName "Allow_MSSQL_1433"; Get-SmbShare -Name "BenhAn$"

# (f) Windows login SVC_HIS_Sync tồn tại (nhiễu HIS nối SQL bằng Windows auth để sinh 4769 hợp lệ).
sqlcmd -S localhost -E -Q "SELECT name,type_desc FROM sys.server_principals WHERE name='CLINIC\SVC_HIS_Sync';"
```
> (c) rỗng hoặc 0 -> dừng và sửa: toàn bộ 33205 của Kịch bản 3 phụ thuộc vào đây.
> (f) rỗng -> nạp lại `Init_HIS_EMR_Schema.sql` (mục 1c/4c): thiếu login này thì nhiễu HIS không nối được bằng Windows auth, SC2 không có 4769 hợp lệ để kiểm whitelist.

---

## 5. WS01 — máy trạm
```powershell
cd C:\HUST-DATN-20261-AD-Clinic-Detection\01_clinic_lab_and_noise\iac_goad_light_custom\aws_powershell_bootstrap
.\05_WS01_Stage1_JoinDomain.ps1 -DC01PrivateIP "172.31.10.10"
.\06_WS01_Stage2_InitWorkstation.ps1
```

---

## 6. Sinh nhiễu (chạy TRƯỚC khi tấn công; để song song ~30–60 phút)
Whitelist V4 dựa vào IP nguồn, nên đặt đúng máy:
- Nhiễu **giao ca** (4624/4625), **IT admin** (1644 nhạy cảm + 4724) -> **WS01**.
- Nhiễu **đồng bộ HIS** (1644/33205/5140 + 4769 MSSQLSvc hợp lệ), **backup** (33205) -> **SRV02**, dưới `SVC_HIS_Sync`.

**Cách capture canonical (vòng 2):** driver tất định nén ca sáng/chiều/đêm + 2 tuần + sự cố vào 1 đợt soak.
```powershell
# Chạy trên cả WS01 và SRV02 (driver tự nhận máy):
cd ...\business_noise_generators ; .\Invoke-ClinicNoiseSoak_v2.ps1
```
- Trên SRV02 driver chạy phần HIS sync dưới danh tính `CLINIC\SVC_HIS_Sync` (để 4769 mang đúng `TargetUserName`). Cần cấp `SVC_HIS_Sync` quyền *Log on as a batch job* + *Replace a process level token* (`secpol.msc`). Nếu không chạy được dưới credential đó, dùng  `.\Register-ClinicNoiseScheduledTasks.ps1` (task chạy đúng danh tính).
- `-SkipITAdmin` nếu tài khoản chưa có quyền reset mật khẩu; `-SkipBackup` nếu chưa tạo `C:\SQLBackup`.

> Cách cũ (chạy nền liên tục): `.\Register-ClinicNoiseScheduledTasks.ps1` (task sync dưới `SVC_HIS_Sync`).

---

## 7. Chạy 3 kịch bản (ghi ground truth)
### 7.1 Kịch bản 1 (WS01)
```powershell
cd ...\scenario_01_adsi_slow_recon
.\sharphound_setspn_default.ps1      # 1A (V1 bắt) - Sysmon 1 trên WS01
.\evasion_adsi_low_and_slow_spn.ps1  # 1B (V1 bỏ lọt) - 1644 trên DC01
```
### 7.2 Kịch bản 2 (WS01)
```powershell
cd ...\scenario_02_kerberoast_opsec
.\attack_rc4_downgrade_0x17.ps1      # 2A - cần Rubeus.exe trong C:\Tools
.\evasion_aes256_opsec_0x12.ps1      # 2B - .NET native
.\variant_lowslow_single_ticket_0x12.ps1   # 2C BIẾN THỂ (chỉ lần thu đánh giá): 1 vé, né ngưỡng V3, V4 vẫn bắt theo ngữ cảnh
```
> Biến thể 2C chỉ chạy ở lần thu dùng để ĐÁNH GIÁ, KHÔNG dùng lúc tune ngưỡng V3 (giữ tính độc lập tune/test).

### 7.3 Kịch bản 3 (SRV02: P2 leo quyền, rồi P3->P4->P5)
`SVC_HIS_Database` là Windows login -> dùng `runas /netonly`, không `-U/-P`.
```powershell
# P2 (quyền local-admin của SVC_HIS_Database):
net stop MSSQLSERVER ; net start MSSQLSERVER /m
sqlcmd -S localhost -E -Q "ALTER SERVER ROLE sysadmin ADD MEMBER [CLINIC\SVC_HIS_Database];"
net stop MSSQLSERVER ; net start MSSQLSERVER
# P3 -> P4 -> P5 (đọc/xóa khi audit CÒN ON; tắt audit CUỐI):
cd ...\scenario_03_his_db_tampering
sqlcmd -S SRV02.clinic.local -E -i .\enable_xp_cmdshell_15457.sql       | Tee-Object C:\ground_truth_sql.log -Append
sqlcmd -S SRV02.clinic.local -E -i .\abuse_svc_his_read_delete_emr.sql  | Tee-Object C:\ground_truth_sql.log -Append
sqlcmd -S SRV02.clinic.local -E -i .\disable_sql_audit_33205.sql        | Tee-Object C:\ground_truth_sql.log -Append
```
Biến thể SC3 (chỉ lần thu đánh giá, thứ tự KHÁC: tắt audit TRƯỚC rồi mới đọc/xóa, để chứng minh lệnh tắt audit tự sinh 33205 CRITICAL). Chạy trên 1 bản dataset riêng vì sau khi tắt audit sẽ không còn 33205 cho các bước sau:
```powershell
sqlcmd -S SRV02.clinic.local -E -i .\variant_disable_audit_first.sql    | Tee-Object C:\ground_truth_sql.log -Append
```
Ground truth: `C:\ground_truth.csv` (WS01, SC1/SC2) + `C:\ground_truth_sql.log` (SRV02, SC3).

---

## 8. Xuất `.evtx`
```powershell
# DC01
New-Item C:\evtx -ItemType Directory -Force | Out-Null
wevtutil epl Security                              "C:\evtx\dc01_security_4769_4624_4625.evtx"
wevtutil epl "Directory Service"                   "C:\evtx\dc01_directory_service_1644.evtx"
wevtutil epl Microsoft-Windows-Sysmon/Operational  "C:\evtx\dc01_sysmon.evtx"
# SRV02
New-Item C:\evtx -ItemType Directory -Force | Out-Null
wevtutil epl Application                           "C:\evtx\srv02_application_33205_15457.evtx"
wevtutil epl Security                              "C:\evtx\srv02_security_5140_5145.evtx"
wevtutil epl Microsoft-Windows-Sysmon/Operational  "C:\evtx\srv02_sysmon_sqlservr.evtx"
# WS01
New-Item C:\evtx -ItemType Directory -Force | Out-Null
wevtutil epl Security                              "C:\evtx\ws01_security.evtx"
wevtutil epl Microsoft-Windows-Sysmon/Operational  "C:\evtx\ws01_sysmon_setspn.evtx"
```
Copy tất cả `.evtx` + 2 file ground truth về `04_evaluation_and_datasets/evtx_master_datasets/`.

### 8.1. Kiểm tra 1 lần: Event 1644 có trường danh tính không?
```powershell
Get-WinEvent -LogName "Directory Service" -FilterXPath "*[System[(EventID=1644)]]" -MaxEvents 1 | Format-List *
```
Có `SubjectUserName`/`User` -> whitelist SC1-V4 theo danh tính + IP. Chỉ có IP -> whitelist theo IP SRV02.

### 8.2. Kiểm tra 1 lần: có 4769 HỢP LỆ của HIS tới MSSQLSvc không?
```powershell
# Trên DC01: 4769 với ServiceName chứa MSSQLSvc và TargetUserName = SVC_HIS_Sync (enc 0x12 AES).
Get-WinEvent -LogName Security -FilterXPath "*[System[(EventID=4769)]]" -MaxEvents 50 |
  Where-Object { $_.Message -match 'MSSQLSvc' -and $_.Message -match 'SVC_HIS_Sync' } | Select-Object -First 1 | Format-List *
```
> Rỗng -> nhiễu HIS chưa nối được bằng Windows auth (xem kiểm tra 4.3(f)). Thiếu 4769 hợp lệ này thì SC2 không có traffic để đo FP của whitelist.

---

## 9. Hủy hạ tầng
Xác nhận đủ 8 `.evtx` + 2 ground truth đọc được, rồi EC2 -> chọn 3 máy -> Instance state -> **Terminate**.

---

## 10. Phân tích offline
Xem `04_evaluation_and_datasets/REPLAY_RUNBOOK.md` (bật ELK, nạp `.evtx`, chạy V1->V4, gán nhãn, tính số, vẽ).

---

## 11. Bảng Event ID -> log nào -> kịch bản nào (để không xuất thiếu)
| Event ID | Kênh log | Máy | Dùng cho |
|---|---|---|---|
| 1 (ProcessCreate) | Microsoft-Windows-Sysmon/Operational | WS01, SRV02 | SC1-1A (setspn), SC3-P3 (sqlservr->cmd) |
| 1644 | Directory Service | DC01 | SC1-1B (ADSI low-and-slow) |
| 4624/4625 | Security | DC01, WS01 | Nhiễu giao ca |
| 4740 | Security | DC01 | Nhiễu sự cố khóa tài khoản (nền, không đụng luật) |
| 4724 | Security | DC01 | Nhiễu IT admin reset mật khẩu (nền, không đụng luật) |
| 4769 | Security | DC01 | SC2 (tấn công 0x17/0x12 + HIS hợp lệ 0x12 tới MSSQLSvc) |
| 5140/5145 | Security | SRV02 | Truy cập SMB BenhAn$ (lẻ + xuất XML hàng loạt cuối ngày) |
| 15457 | Application | SRV02 | SC3-P3 (xp_cmdshell) |
| 33205 | Application | SRV02 | SC3 (role-change, SELECT/DELETE, tắt audit) + nền backup + đọc hàng loạt hợp lệ |

Dòng nào không có `.evtx` tương ứng ở §8 -> xuất thiếu.
