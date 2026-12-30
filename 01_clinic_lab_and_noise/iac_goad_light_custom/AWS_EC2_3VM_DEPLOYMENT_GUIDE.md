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
2. **Vagrant + Ansible (máy ≥16GB RAM):** `vagrant up && ansible-playbook -i inventory provisioning_clinic.yml`. Đường phụ để tham khảo, chưa chạy thử từ đầu đến cuối; đường đã kiểm thử là cách 1.
   > Đường này dùng dải `192.168.56.x`, còn luật V3/V4, saved query và lệnh trong RUNBOOK ghi `172.31.10.30` (WS01) và `172.31.10.10` (DC01). Trước khi chạy luật phải đổi hai IP này trong `03_siem_rules_v1_to_v4/`, `REPLAY_RUNBOOK.md` và `event_count_queries.csv` thành `192.168.56.30` và `192.168.56.10`; không đổi thì whitelist V4 không khớp và `--attack-ip` làm mất TP.

## 0c. Bắt buộc trước khi dựng
1. **Thứ tự cố định:** DC01 lên trước (01->02), rồi SRV02/WS01 mới join được (03/04, 05/06).
2. **`sysmon_clinic_config.xml` và `Enable-LDAP-1644-Diagnostics.reg` không rỗng.**
3. Chạy 6 script đúng máy đúng thứ tự (các mục 3–5).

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

### 1.2. Cấp Private IP tĩnh cho ba máy

Bộ luật V4 và KQL **hardcode WS01 = `172.31.10.30`** (máy trạm chạy HIS client) trong whitelist. Các script nhiễu/kịch bản gọi SRV02 theo FQDN, DC01 theo `172.31.10.10`. Nếu để AWS cấp IP ngẫu nhiên, whitelist sẽ sai và số FP của V4 vô nghĩa. Chọn một trong hai:

**Cách A (khuyên dùng): ghim Primary IP lúc launch.** Launch từng máy một, ở *Network settings -> Advanced network configuration* điền **Primary IP** trong dải subnet (ví dụ subnet `172.31.0.0/20`):

| Máy | Primary private IP |
|---|---|
| DC01 | `172.31.10.10` |
| SRV02 | `172.31.10.22` |
| WS01 | `172.31.10.30` |

> **Tìm subnet `172.31.0.0/20`:** VPC default có 3 subnet (`172.31.0.0/20`, `172.31.16.0/20`, `172.31.32.0/20`), mỗi cái 1 AZ. AZ nào chứa `172.31.0.0/20` **khác nhau theo từng tài khoản**, nên phải xem cột *IPv4 CIDR*, không đoán theo tên AZ. Ghi lại Subnet ID, dùng cho cả 3 máy.
>
> IP phải thuộc đúng subnet đã chọn và chưa bị dùng. Nếu subnet của lab khác `172.31.0.0/20`, chọn 3 IP hợp lệ trong subnet đó rồi **sửa** IP WS01 `172.31.10.30` trong các file luật V4/KQL (xem §1.3).

**Cách B — IP ngẫu nhiên rồi sửa luật.** Ghi lại 3 IP được cấp, sửa IP WS01 trong
`v4_contextual_clinic_tuned/sc1_v4_...yml`, `sc2_v4_...yml`, và `kql_queries/elastic_kibana_saved_queries.ndjson`.

### 1.3. Hướng dẫn tune IP cho phòng khám (dành cho IT triển khai thật)
Whitelist V4 neo theo **tài khoản dịch vụ của phần mềm HIS** (điều kiện chính) + **IP tĩnh các máy trạm chạy HIS client**. Khi áp cho phòng khám thật: chạy baseline 7 ngày (xem `Clinic_IT_Morning_Review_Playbook.md` Bước 0), xác định đúng 2 giá trị đó, điền vào `SubjectUserName`/`TargetUserName`/`IpAddress`/`source.ip` trong file luật SC1-V4, SC2-V4 + file KQL.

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
RDP vào từng máy, mở **Windows PowerShell 64-bit** (Start -> `Windows PowerShell`, không chọn bản `(x86)` hay ISE), Run as administrator. Bản x86 thiếu module ServerManager nên `Install-WindowsFeature` sẽ báo *not recognized*.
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
Tất cả 3 kịch bản tấn công chạy bằng công cụ có sẵn của Windows (.NET native, setspn, sqlcmd); không cần tool ngoài như Rubeus/SharpHound (SharpHound chỉ là tùy chọn của SC1-1A, tự tải theo `docs/PROVENANCE_detection_rules.md` mục 4).

---

## 3. DC01 — Domain Controller
```powershell
cd C:\HUST-DATN-20261-AD-Clinic-Detection\01_clinic_lab_and_noise\iac_goad_light_custom\aws_powershell_bootstrap
.\01_DC01_Stage1_InstallForest.ps1      # lần 1: đổi tên DC01 + reboot. RDP lại, chạy lại -> dựng forest clinic.local, tự reboot
.\02_DC01_Stage2_ConfigureAD_Audit.ps1  # đăng nhập CLINIC\Administrator; 205 user + telemetry 1644/4769/4624/4625 + Sysmon
```
Chỉ chạy script 01 2 lần. Nếu chạy lần 3 báo `'DomainLevel' was not recognized` thì máy đã là DC rồi; kiểm tra bằng `(Get-CimInstance Win32_ComputerSystem).DomainRole` = 5 rồi sang script 02.

Script 02 tạo 6 OU, 5 group, 205 định danh (7 service account: HIS_Database, HIS_Sync, Monitoring, PACS, LIS, HIS_Report, Backup_SQL; + 3 IT_Admin, 60 BS, 100 YT, 35 LT).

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

### 4.1. Kiểm tra bắt buộc trên SRV02
```powershell
# (a) Default instance trên 1433: Inst phải = NULL. Ra SQLEXPRESS / lỗi "Could not open a connection [2]"
#     -> SPN sai cổng: gỡ SQLEXPRESS rồi cài lại bằng script 04 (lý do dùng file .ini: docs/customized_goad_light/keep.md)
sqlcmd -S localhost -E -C -Q "SELECT SERVERPROPERTY('InstanceName') AS Inst, SERVERPROPERTY('Edition') AS Edition, @@VERSION AS Ver;"

# (b) Database Audit cần SQL 2016 SP1+. Nếu báo Msg 33075 (Granular auditing not available)
#     -> đổi sang SQL Server Developer Edition rồi nạp lại schema + audit.

# (c) Audit đang bật: cả 3 phải is_state_enabled = 1
sqlcmd -S localhost -E -C -Q "SELECT name,is_state_enabled FROM sys.server_audits;"
sqlcmd -S localhost -E -C -Q "SELECT name,is_state_enabled FROM sys.server_audit_specifications;"
sqlcmd -S localhost -E -C -d HIS_ClinicDB -Q "SELECT name,is_state_enabled FROM sys.database_audit_specifications;"

# (d) 150 bệnh án mẫu  (e) Firewall + share
sqlcmd -S localhost -E -C -d HIS_ClinicDB -Q "SELECT COUNT(*) FROM dbo.HoSoBenhAn;"
Get-NetFirewallRule -DisplayName "Allow_MSSQL_1433"; Get-SmbShare -Name "BenhAn$"

# (f) Windows login SVC_HIS_Sync tồn tại (HIS client ở WS01 nối SQL bằng Windows auth -> 4769 hợp lệ).
sqlcmd -S localhost -E -C -Q "SELECT name,type_desc FROM sys.server_principals WHERE name='CLINIC\SVC_HIS_Sync';"

# (g) Dịch vụ SQL phải chạy dưới tài khoản giữ SPN: service_account = CLINIC\SVC_HIS_Database
sqlcmd -S localhost -E -C -Q "SELECT servicename, service_account FROM sys.dm_server_services;"
#     và tài khoản này chưa được là sysadmin (phải ra 0), nếu không thì P2 của Kịch bản 3 mất ý nghĩa
sqlcmd -S localhost -E -C -Q "SELECT IS_SRVROLEMEMBER('sysadmin','CLINIC\SVC_HIS_Database') AS LaSysadmin;"
```
> (c) rỗng hoặc 0 -> dừng và sửa: toàn bộ 33205 của Kịch bản 3 phụ thuộc vào đây.
> (f) rỗng -> nạp lại `Init_HIS_EMR_Schema.sql` (mục 1b/4b): thiếu login này thì HIS client không nối được bằng Windows auth, SC2 không có 4769 hợp lệ để kiểm whitelist.
> (g) ra `NT Service\MSSQLSERVER` -> file `.ini` thiếu `SQLSVCACCOUNT`. KDC mã hóa vé bằng khóa của `SVC_HIS_Database` nên dịch vụ không giải mã được, client ở WS01 báo `Cannot generate SSPI context`. DC01 vẫn ghi 4769 nhưng SRV02 không có 33205. Gỡ SQL rồi cài lại bằng script 04.

---

## 5. WS01 — máy trạm
```powershell
cd C:\HUST-DATN-20261-AD-Clinic-Detection\01_clinic_lab_and_noise\iac_goad_light_custom\aws_powershell_bootstrap
.\05_WS01_Stage1_JoinDomain.ps1 -DC01PrivateIP "172.31.10.10"
.\06_WS01_Stage2_InitWorkstation.ps1
```
Kiểm tra Kerberos từ WS01 tới SQL (mở PowerShell mới để có `sqlcmd` trong PATH):
```powershell
sqlcmd -S tcp:SRV02.clinic.local,1433 -E -C -Q "SELECT auth_scheme FROM sys.dm_exec_connections WHERE session_id=@@SPID;"   # phải ra KERBEROS
```
Báo `Cannot generate SSPI context` -> xem §4.1(g). Ra `NTLM` -> SPN chưa có hoặc sai cổng: `setspn -Q MSSQLSvc/SRV02.clinic.local:1433`. Lệnh này sinh 4769 nên phải chạy trước bước xóa log ở §6.

---

## 6. Sinh nhiễu (chạy trước khi tấn công; khoảng 20 phút trên t3.medium)

> **Trước đợt soak đầu tiên (seed_1) phải xóa log dựng lab.** Các bước §3–§5 (tạo 205 user, join domain, cài SQL/Sysmon, bật audit) sinh rất nhiều sự kiện (4720 tạo user, 4624/4672 đăng nhập cài đặt, 4769 lúc join…) đọng trong Security/Sysmon/Directory Service/Application. Nếu không xóa, chúng lọt vào cửa sổ baseline của seed_1 và làm sai ngưỡng `auto` của V3 cùng số FP nền. Chạy trên đúng máy có kênh đó, bằng `CLINIC\Administrator`, ngay trước khi chạy `Invoke-ClinicNoiseSoak.ps1`:
> ```powershell
> # Cả 3 máy:
> wevtutil cl Security
> wevtutil cl Microsoft-Windows-Sysmon/Operational
> wevtutil cl Microsoft-Windows-PowerShell/Operational
> # Chỉ DC01:
> wevtutil cl "Directory Service"
> # Chỉ SRV02:
> wevtutil cl Application
> ```
> (Với các đợt thu sau, §7.4 đã gộp bước xóa log này vào quy trình reset.)

**Kiểm đồng hồ 3 máy trước khi soak.** Ground truth ghi theo giờ WS01/SRV02, còn 4769 và 1644 ghi theo giờ DC01. Bước gán nhãn chỉ nới 5 giây mỗi đầu nên đồng hồ lệch nhiều sẽ làm sai TP/FP. Chạy trên WS01 và SRV02:
```powershell
w32tm /query /status                                                 # xem nguồn giờ đang dùng
w32tm /stripchart /computer:DC01.clinic.local /samples:5 /dataonly   # độ lệch phải dưới 1 giây
```
Lệch hơn 1 giây: chạy `w32tm /config /syncfromflags:domhier /update`, `Restart-Service w32time`, `w32tm /resync /rediscover` rồi đo lại.

Đặt đúng máy (whitelist V4 và 4769 hợp lệ phụ thuộc vào đây):
- **WS01** (máy trạm, cài HIS client): giao ca (4624/4625), **đồng bộ HIS** dưới `CLINIC\SVC_HIS_Sync` (4769 0x12 tới `SVC_HIS_Database`, 1644, 33205 SELECT, 5140/5145), tra cứu lẻ dưới `CLINIC\SVC_HIS_Report` (4769, 33205 SELECT), IT admin (1644 nhạy cảm + 4724), health-check dưới `CLINIC\SVC_Monitoring` (4769 tới 2 SQL instance).
- **SRV02** (máy chủ CSDL): backup đêm (33205 BACKUP).
- Đồng bộ HIS **không** chạy trên SRV02: nối SQL tới chính máy là loopback, Windows dùng NTLM/shared memory nên không có vé Kerberos (không có 4769).

Driver tất định nén ca sáng/chiều/đêm + 2 tuần + sự cố vào 1 đợt soak:
```powershell
# Chạy trên WS01 và SRV02 (driver tự nhận máy), bằng CLINIC\Administrator:
cd C:\HUST-DATN-20261-AD-Clinic-Detection\01_clinic_lab_and_noise\business_noise_generators
.\Invoke-ClinicNoiseSoak.ps1                     # seed_1
# .\Invoke-ClinicNoiseSoak.ps1 -Seed 20260002    # seed_2
```
- Trên WS01 driver chạy phần đồng bộ HIS bằng `Start-Process -Credential CLINIC\SVC_HIS_Sync`; output ghi ở `C:\Users\Public\his_sync_*.log`. Log rỗng hoặc báo lỗi đăng nhập -> kiểm tra mật khẩu `SVC_HIS_Sync` và kiểm tra §4.1(f).
- Trên WS01 driver cũng chạy phần monitoring health-check bằng `Start-Process -Credential CLINIC\SVC_Monitoring` (xin vé cho 2 SQL instance mỗi chu kỳ); output ở `C:\Users\Public\sql_monitoring_healthcheck.log`. Vai trò: `docs/METHODOLOGY.md` mục 5. `-SkipMonitoring` nếu chưa tạo `SVC_Monitoring`.
- Driver không chạy thay bằng tài khoản khác. Cuối lần chạy có dòng `[LOI] Cac buoc khong chay duoc: ...` thì sửa (thường là sai mật khẩu hoặc thiếu quyền log on) rồi soak lại từ đầu, chưa ghi mốc ở §6.1.
- Kiểm tra ngay sau khi soak xong, trước khi tấn công: SRV02 phải có 33205 SELECT của HIS (§8.4). Bằng 0 -> truy vấn HIS lỗi, xem `his_sync_*.log`; thiếu phần này thì baseline của SC3 sai.
- Kiểm phần reset mật khẩu: cuối `C:\Users\Public\it_admin_activity.log` phải ghi `Reset thanh cong 2/2`, và trên DC01 lệnh `(Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4724}).Count` phải từ 2 trở lên. 4724 là log nền, thiếu thì không ảnh hưởng số TP/FP.
- **Thứ tự bắt buộc:** soak xong trên cả WS01 lẫn SRV02 → §6.1 → §7. Ngưỡng V3 chỉ tính trên sự kiện trước mốc `BASELINE,MARK` ghi ở §6.1, nên ghi mốc khi SRV02 chưa soak xong sẽ làm sai baseline SC3. Cũng đừng để cách quá lâu: log nền tự sinh trong lúc chờ làm V2 có thêm FP và hai seed khó so với nhau.
- **Giá trị seed đã chốt:** seed_1 = `20225135` (mặc định của script), seed_2 = `20260002`. Đợt seed_2 phải thêm `-Seed 20260002` cho `Invoke-ClinicNoiseSoak.ps1` ở cả hai máy và cho pha 1B, 1C (§7.1).
- `-SkipITAdmin` bỏ phần rà soát AD và reset mật khẩu của `IT_Admin01` (mất luôn FP có chủ đích của SC1-V4, chỉ dùng khi chạy thử); `-SkipBackup` nếu chưa tạo `C:\SQLBackup`.
- Muốn nhiễu chạy nền liên tục thay cho driver: `.\Register-ClinicNoiseScheduledTasks.ps1` trên WS01 (3 task: giao ca dưới SYSTEM, sync dưới `SVC_HIS_Sync`, monitoring dưới `SVC_Monitoring`; cả `SVC_HIS_Sync` và `SVC_Monitoring` cần quyền *Log on as a batch job* trên WS01).
### 6.1 Mốc kết thúc baseline (WS01; sau §6, trước §7)
Chạy trên **WS01** bằng `CLINIC\Administrator`, sau khi §6 đã xong trên cả hai máy và §8.4 đã đạt. Hai seed làm giống nhau:
```powershell
cd C:\HUST-DATN-20261-AD-Clinic-Detection\01_clinic_lab_and_noise\business_noise_generators
.\Invoke-ReportBurstCluster.ps1
Get-Content C:\ground_truth.csv                   # phải có 1 dòng ...,BASELINE,MARK
```
Script ghi mốc `BASELINE,MARK` vào `C:\ground_truth.csv` rồi chờ 75 giây. Cụm báo cáo 40 câu (`-Drift`) không chạy ở đây mà ở §8.6a.

---

## 7. Chạy 3 kịch bản (ghi ground truth)
### 7.0 Mở phiên của tài khoản đã chiếm (WS01)
SC1 và SC2 chạy bằng user thường `BS_BacSi001`, không chạy bằng Administrator (Administrator cũng là danh tính của nhiễu IT admin). Trong PowerShell Administrator:
```powershell
# §6.1 đã tạo file và ghi mốc BASELINE,MARK, nên chỉ tạo khi chưa có, không ghi đè:
if (-not (Test-Path C:\ground_truth.csv)) { "timestamp,scenario,phase" | Set-Content C:\ground_truth.csv -Encoding UTF8 }
icacls C:\ground_truth.csv /grant "CLINIC\Domain Users:(M)"
runas /user:CLINIC\BS_BacSi001 "powershell -NoExit -ExecutionPolicy Bypass"   # mật khẩu: xem Import-ClinicADUsers.ps1
```
Chạy §7.1 và §7.2 trong cửa sổ mới (gõ `whoami` phải ra `clinic\bs_bacsi001`).

### 7.1 Kịch bản 1 (WS01)
```powershell
cd ...\scenario_01_adsi_slow_recon
.\sharphound_setspn_default.ps1      # 1A (V1 bắt) - Sysmon 1 trên WS01
.\evasion_adsi_low_and_slow_spn.ps1  # 1B (V1 bỏ lọt; V3 bỏ lọt khi nền im vì low-and-slow) - 1644 trên DC01. seed_2: thêm -Seed 20260002
Start-Sleep 90                       # tách 1C khỏi 1B, dài hơn cửa sổ 1 phút của V3
.\burst_adsi_fast_spn_enum.ps1       # 1C (V1 bỏ lọt; V3 bắt theo tần suất) - cụm 1644 dày < 1 phút trên DC01. seed_2: thêm -Seed 20260002
```
Script 1B, 1C và các script của §7.2 chỉ ghi mốc khi truy vấn hoặc xin vé thành công. Script dừng với dòng lỗi đỏ thì sửa nguyên nhân, làm §7.4 rồi thu lại từ đầu, vì sự kiện của lần chạy hỏng vẫn nằm trong log mà không có mốc.

### 7.2 Kịch bản 2 (WS01)
```powershell
cd ...\scenario_02_kerberoast_opsec
.\attack_rc4_downgrade_0x17.ps1      # 2A - .NET native, nhằm SVC_LIS_Lab (legacy chỉ RC4) → vé 0x17, V1 bắt
Start-Sleep 660                      # tách 2B khỏi 2A > 10 phút để hai pha không chung cửa sổ của SC2-V3
.\evasion_aes256_opsec_0x12.ps1      # 2B - .NET native
Start-Sleep 660                      # tách 2D khỏi 2B > 10 phút (cửa sổ của SC2-V3)
.\attack_kerberoast_sweep_multi_spn.ps1 -Spns 'HTTP/pacs.clinic.local','MSSQLSvc/srv02.clinic.local:1433','MSSQLSvc/srv02.clinic.local:1434','MSSQLSvc/backup.clinic.local:1433'     # 2D - giữ nguyên -Spns: bỏ đi thì script tự quét LDAP, sinh 1644 lạc vào SC1
```
> Pha 2C không chạy ở đây mà ở §8.6a (chỉ seed_2).
> Pha 2D (sweep) cần các SPN đã được tạo ở Phần AD (`Import-ClinicADUsers.ps1` tự tạo 4 tài khoản dịch vụ có SPN); không cần bước thủ công.

### 7.3 Kịch bản 3 (SRV02: P2 leo quyền, rồi P3->P4C->P4->P5)
P2, P3, P4, P5 phải chạy trong phiên của `CLINIC\SVC_HIS_Database`, nếu không mọi 33205 sẽ bị gán cho `Administrator` (sai thủ phạm, biến TP thành FP). `runas /netonly` không đổi token cục bộ nên không dùng được; phải mở phiên đầy đủ và nâng quyền (UAC). Riêng P4C chạy trong phiên của `CLINIC\SVC_HIS_Report`.

**Tiền đề (làm 1 lần trên SRV02, UAC mặc định bật trên Windows Server 2022):**
- `SVC_HIS_Database` phải nằm trong nhóm `Administrators` cục bộ của SRV02. `runas /user:...` chỉ cấp token **medium integrity (chưa nâng quyền)** vì tài khoản này không phải `Administrator` built-in; nếu không nâng quyền thì `net stop/start MSSQLSERVER` (System error 5), ghi `C:\ground_truth_sql.log`, single-user `BUILTIN\Administrators`, và `wevtutil cl` đều **Access denied**. Nhóm Administrators đã có sẵn "Allow log on locally" (không phải "Log on as a batch job").
- Tạo file ground truth và mở quyền ghi cho hai tài khoản chạy tấn công. Chạy bằng `CLINIC\Administrator` trên SRV02, làm lại sau mỗi lần §7.4 vì bước đó xóa các file này:
```powershell
foreach ($f in 'C:\ground_truth_sql.log','C:\ground_truth_variant.log') {
    if (-not (Test-Path $f)) { New-Item $f -ItemType File | Out-Null }
    icacls $f /grant "CLINIC\SVC_HIS_Database:(M)" "CLINIC\SVC_HIS_Report:(M)"
}
```

**Cửa sổ 1 (`SVC_HIS_Database`, đã nâng quyền): P2, P3**
```powershell
# B1: mở phiên local của SVC_HIS_Database. Mật khẩu: xem Import-ClinicADUsers.ps1.
runas /user:CLINIC\SVC_HIS_Database "powershell -NoExit -ExecutionPolicy Bypass"
# B2: trong cửa sổ đó (token medium), nâng quyền nhưng giữ danh tính SVC_HIS_Database:
Start-Process powershell -Verb RunAs -ArgumentList '-NoExit','-ExecutionPolicy','Bypass'
# B3: ở cửa sổ đã nâng quyền (whoami = clinic\svc_his_database; whoami /groups có 'Mandatory Label\High')
#     mới chạy tiếp các lệnh dưới.
# P2 (quyền local-admin của SVC_HIS_Database). Ghi mốc P2 (UTC), thiếu thì role-change bị gán nhầm thành FP:
function Moc($n) { $n, "", (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss.fffffff') | Out-File C:\ground_truth_sql.log -Append }
Moc P2_BatDau
net stop MSSQLSERVER ; net start MSSQLSERVER /mSQLCMD    # /mSQLCMD: chỉ cho sqlcmd chiếm kết nối single-user duy nhất
sqlcmd -S localhost -E -C -Q "ALTER SERVER ROLE sysadmin ADD MEMBER [CLINIC\SVC_HIS_Database];"
net stop MSSQLSERVER ; net start MSSQLSERVER
Moc P2_KetThuc
Start-Sleep 15
# P3 (đọc/xóa ở P4 khi audit còn bật, tắt audit ở P5 sau cùng):
cd ...\scenario_03_his_db_tampering
sqlcmd -S localhost -E -C -i .\enable_xp_cmdshell_15457.sql       | Tee-Object C:\ground_truth_sql.log -Append
```

**Cửa sổ 2 (`SVC_HIS_Report`): P4C.** Để nguyên cửa sổ 1, chờ ít nhất 90 giây sau P3 rồi mở cửa sổ này. Domain user đăng nhập được SRV02 vì nhóm `Users` có sẵn quyền "Allow log on locally" trên member server; không cần nâng quyền.
```powershell
runas /user:CLINIC\SVC_HIS_Report "powershell -NoExit -ExecutionPolicy Bypass"   # mật khẩu: xem Import-ClinicADUsers.ps1
# Trong cửa sổ vừa mở:
whoami        # phải ra clinic\svc_his_report
cd ...\scenario_03_his_db_tampering
sqlcmd -S localhost -E -C -i .\variant_scripted_rowbyrow_exfil_P4C.sql | Tee-Object C:\ground_truth_sql.log -Append
```
P4C đọc lặp 80 hồ sơ bằng tài khoản được SC3-V4 miễn trừ khi tra cứu lẻ (vai trò: `docs/METHODOLOGY.md` mục 9). Phải chạy trước P4 vì P4 xóa bệnh án.

**Quay lại cửa sổ 1: P4, P5.** Chờ ít nhất 90 giây sau P4C:
```powershell
whoami        # phải ra clinic\svc_his_database
sqlcmd -S localhost -E -C -i .\abuse_svc_his_read_delete_emr.sql  | Tee-Object C:\ground_truth_sql.log -Append
Start-Sleep 15
sqlcmd -S localhost -E -C -i .\disable_sql_audit_33205.sql        | Tee-Object C:\ground_truth_sql.log -Append
```
Kiểm P4C đã ghi đủ audit (cửa sổ `CLINIC\Administrator`):
```powershell
(Get-WinEvent -FilterHashtable @{LogName='Application'; Id=33205} | Where-Object { $_.Message -match 'SVC_HIS_Report' -and $_.Message -match "MaBenhAn = 'BA" -and $_.Message -match 'SoCCCD' }).Count   # khoảng 80
```

Ground truth: `C:\ground_truth.csv` (WS01, SC1/SC2) + `C:\ground_truth_sql.log` (SRV02, SC3) + `C:\ground_truth_variant.log` (SRV02, biến thể SC3, chạy ở §8.6b sau khi đã xuất log chính).

Kiểm mốc ngay sau khi tấn công xong, trước khi xuất log (script chỉ đọc file):
```powershell
cd ...\02_telemetry_and_scenarios
.\Test-GroundTruth.ps1 -Path C:\ground_truth.csv        # WS01
.\Test-GroundTruth.ps1 -Path C:\ground_truth_sql.log    # SRV02
```
Ra `[LOI]` (thiếu pha, END < START, 2 pha cách nhau < 1 giây, 2B/2D cách pha SC2 trước < 600 giây, 1C cách 1B < 60 giây, thiếu mốc `BASELINE,MARK`) thì chưa Stop máy: làm §7.4 rồi thu lại. `[CANH BAO]` thì xem lại, không bắt buộc thu lại (ví dụ pha 2A, 2B chỉ dài vài chục ms).

### 7.4 Đưa lab về trạng thái sạch trước khi chạy lại
Sau một lần tấn công, bệnh án đã bị xóa, audit đã tắt, `SVC_HIS_Database` vẫn là sysadmin. Phải trả lại trước mỗi lần thu mới. **Copy `C:\evtx` và ground truth cũ ra khỏi máy trước, vì các lệnh dưới xóa log.**
```powershell
# SRV02 (CLINIC\Administrator)
cd C:\HUST-DATN-20261-AD-Clinic-Detection\01_clinic_lab_and_noise\his_mssql_database
sqlcmd -S localhost -E -C -Q "ALTER SERVER ROLE sysadmin DROP MEMBER [CLINIC\SVC_HIS_Database];"
sqlcmd -S localhost -E -C -Q "EXEC sp_configure 'show advanced options',1; RECONFIGURE; EXEC sp_configure 'xp_cmdshell',0; RECONFIGURE; EXEC sp_configure 'show advanced options',0; RECONFIGURE;"
foreach ($f in 'Init_HIS_EMR_Schema.sql','Configure_SQL_Server_Audit_33205.sql') {      # nạp lại 150 bệnh án, bật lại audit
    sqlcmd -S localhost -E -C -b -i .\$f
    if ($LASTEXITCODE -ne 0) { Write-Host "[LOI] $f, xem Msg o tren, chua thu log" -ForegroundColor Red; break }
}
# -> chạy lại khối kiểm tra §4.1 (c) và (d): 3 audit = 1, đủ 150 bệnh án

# DC01: mở khóa và trả mật khẩu các tài khoản mà bộ nhiễu đã khóa/reset
Search-ADAccount -LockedOut | Unlock-ADAccount
"YT_YTa005","LT_LeTan003" | ForEach-Object { Set-ADAccountPassword $_ -Reset -NewPassword (ConvertTo-SecureString "Clinic@2026!" -AsPlainText -Force) }

# Cả 3 máy, làm cuối cùng ngay trước khi soak nhiễu:
wevtutil cl Security ; wevtutil cl Microsoft-Windows-Sysmon/Operational ; wevtutil cl Microsoft-Windows-PowerShell/Operational
wevtutil cl "Directory Service"        # chỉ DC01
wevtutil cl Application                # chỉ SRV02
Remove-Item C:\ground_truth*, C:\evtx -Recurse -ErrorAction SilentlyContinue
```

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
```
WS01: chạy riêng khối 1, xong mới dán khối 2. 4104 ghi lại cả lệnh gõ tay, nên nếu tên tệp `ws01_sysmon_setspn.evtx` vào log trước khi xuất kênh PowerShell thì luật EP-PS-4104 báo nhầm (FP).
```powershell
# WS01, khối 1
New-Item C:\evtx -ItemType Directory -Force | Out-Null
wevtutil epl Microsoft-Windows-PowerShell/Operational "C:\evtx\ws01_powershell_4104.evtx"   # lớp 4104 (EP-PS) bổ trợ SC1/SC2
```
```powershell
# WS01, khối 2
wevtutil epl Security                              "C:\evtx\ws01_security.evtx"
wevtutil epl Microsoft-Windows-Sysmon/Operational  "C:\evtx\ws01_sysmon_setspn.evtx"
```
```powershell
# DC01: bảng SID -> tên tài khoản, cần cho Event 4104 (REPLAY_RUNBOOK mục 4.3). Phải xuất trước khi Terminate DC01.
Get-ADUser -Filter * -Properties objectSid |
  Select-Object @{N='SID';E={$_.SID.Value}}, SamAccountName |
  Export-Csv "C:\evtx\sid_samaccountname_map.csv" -NoTypeInformation -Encoding UTF8
```
Copy về máy phân tích, tách theo seed. Tên tệp của hai seed giống nhau nên để chung thư mục là ghi đè:

| Tệp | seed_1 | seed_2 |
| --- | --- | --- |
| `*.evtx` | `04_evaluation_and_datasets/evtx_master_datasets/seed_1/` | `04_evaluation_and_datasets/evtx_master_datasets/seed_2/` |
| `ground_truth.csv`, `ground_truth_sql.log`, `sid_samaccountname_map.csv` | `04_evaluation_and_datasets/seed_1/` | `04_evaluation_and_datasets/seed_2/` (thêm `ground_truth_drift.csv`, `ground_truth_variant.log`) |

### 8.1. Kiểm tra 1 lần: Event 1644 có trường danh tính không?
```powershell
Get-WinEvent -LogName "Directory Service" -FilterXPath "*[System[(EventID=1644)]]" -MaxEvents 1 | Format-List *
```
Phải thấy trường tài khoản (`param17`, pipeline `clinic-classic-fields` đổi thành `SubjectUserName`). Cách đọc kết quả và xử lý khi chỉ có IP: Playbook rà soát đầu giờ, Bước 0.

### 8.2. Kiểm tra 1 lần: có 4769 hợp lệ của HIS tới SQL không?
Trong 4769, `ServiceName` là **tên tài khoản giữ SPN** (`SVC_HIS_Database`), không phải chuỗi `MSSQLSvc/...`; `TargetUserName` (người xin vé) ghi dạng UPN. Đọc theo EventData:
```powershell
# Trên DC01, sau khi chạy §6 trên WS01:
$ev = Get-WinEvent -LogName Security -FilterXPath "*[System[(EventID=4769)]]" -MaxEvents 5000
$ev | ForEach-Object {
    $d = @{}; ([xml]$_.ToXml()).Event.EventData.Data | ForEach-Object { $d[$_.Name] = $_.'#text' }
    [pscustomobject]@{ Time=$_.TimeCreated; User=$d.TargetUserName; Service=$d.ServiceName; Enc=$d.TicketEncryptionType; Ip=$d.IpAddress }
} | Where-Object { $_.Service -like 'SVC_HIS_Database*' } | Format-Table -AutoSize
```
Kết quả mong đợi: dòng `User = SVC_HIS_Sync@CLINIC.LOCAL`, `Enc = 0x12`, `Ip = ::ffff:172.31.10.30`.
> Rỗng -> HIS client chưa nối được bằng Windows auth qua mạng: kiểm tra §4.1(f) và (g), log `C:\Users\Public\his_sync_*.log` trên WS01, và chắc chắn đồng bộ HIS chạy ở WS01 (không phải SRV02). Thiếu 4769 hợp lệ này thì SC2 không có traffic để đo FP của whitelist.

### 8.3. Kiểm tra SC1-1B có để lại log không (DC01, trước khi Stop máy)
```powershell
# SC1-1B: truy vấn LDAP nhạy cảm từ WS01. Phải thấy bộ lọc servicePrincipalName / adminCount=1 / description trong khoảng SC1-1B.
Get-WinEvent -FilterHashtable @{LogName='Directory Service'; Id=1644} |
    Where-Object { $_.Properties[4].Value -like '172.31.10.30*' -and $_.Properties[1].Value -match 'servicePrincipalName|adminCount=1|description=' } |
    Select-Object TimeCreated, @{n='User';e={$_.Properties[16].Value}}, @{n='Filter';e={$_.Properties[1].Value}} | Format-Table -Wrap
```

### 8.4. Kiểm tra 33205 SELECT hợp lệ của HIS (SRV02, ngay sau khi soak nhiễu)
```powershell
(Get-WinEvent -FilterHashtable @{LogName='Application'; Id=33205} | Where-Object { $_.Message -match 'SVC_HIS_Sync' -and $_.Message -match 'HoSoBenhAn' }).Count
```
Driver chạy 300 chu kỳ tra cứu lẻ, 3 chu kỳ cuối ngày và 1 lượt đọc hàng loạt, nên số này phải khoảng 304.

Kiểm thêm: `statement` phải chứa mã hồ sơ dạng chữ, vì trường `single_record_lookup` của SC3-V4 dựa vào đó:
```powershell
(Get-WinEvent -FilterHashtable @{LogName='Application'; Id=33205} | Where-Object { $_.Message -match 'SVC_HIS_Report' } | Select-Object -First 1).Message -split "`n" | Select-String '^statement'
```
Phải thấy `WHERE MaBenhAn = 'BA2026_...'`. Nếu thấy `@1` hay tham số khác thì câu lệnh đã bị tham số hóa: kiểm `SELECT name, is_parameterization_forced FROM sys.databases` (giá trị của `HIS_ClinicDB` phải là 0) trước khi thu dữ liệu.

### 8.5. Xác nhận mã `action_id` của SQL Audit (chạy ngay sau §4.1, trước đợt soak đầu tiên)
SC3-V3 và SC3-V4 neo theo `action_id`/`class_type` do SQL Audit sinh. Bảng mã có sẵn trong SQL Server nên kiểm được ngay khi cài xong, không cần chờ chạy kịch bản:
```powershell
sqlcmd -S localhost -E -C -W -Q "SELECT DISTINCT RTRIM(action_id) AS action_id, name, class_desc FROM sys.dm_audit_actions WHERE action_in_log = 1 AND ((name IN (N'SELECT',N'UPDATE',N'DELETE') AND class_desc='OBJECT') OR containing_group_name IN (N'SERVER_ROLE_MEMBER_CHANGE_GROUP',N'DATABASE_ROLE_MEMBER_CHANGE_GROUP',N'AUDIT_CHANGE_GROUP')) ORDER BY action_id;"
```
| Hành vi | `action_id` | `class_type` |
|---|---|---|
| SELECT / UPDATE / DELETE bệnh án (TRUNCATE cũng ghi `DL`) | `SL` / `UP` / `DL` | `U` |
| DROP TABLE | `DR`, hoặc `AL` khi bảng được khai đích danh trong audit như ở lab (ghi chú dưới bảng) | `U`, hoặc `DA` |
| Thêm thành viên vào role (server / database) | `APRL` | `SG` / `RL` |
| Sửa, tắt / xóa server audit, server audit spec, database audit spec | `AL` / `DR` | `A` / `SA` / `DA` |

Bảng trên đã đối chiếu trên container SQL Server 2022 Express 16.0.4335.5, không phải máy SRV02 (script và output: `docs/manual_verification/`). Hai điểm cần biết khi đọc log:
- `UPDATE` hoặc `DELETE` có `WHERE` ghi hai sự kiện: `SL` (đọc cột trong điều kiện) và `UP`/`DL`.
- Với cấu hình audit của lab, `DROP TABLE` trên `HoSoBenhAn` ghi `AL`/`DA` (bảng bị gỡ khỏi audit specification), không thấy `DR`/`U`. SC3-V4 vẫn báo nhờ nhánh `audit_change`.

Mã khác thì sửa `sc3_v4_...yml`, saved query và `event_count_queries.csv`, commit rồi mới thu seed_1.

### 8.6. Hai đợt biến thể (chỉ seed_2, không cần soak lại)
Hai đợt này kiểm riêng từng cơ chế, ghi ra `.evtx` và ground truth riêng, không cộng vào Precision và tỉ lệ pha của tập chính (`docs/METHODOLOGY.md` mục 11).

**Chuẩn bị chung:** đã xuất 9 `.evtx` chính ở §8 và đã copy `C:\evtx` cùng ground truth ra khỏi máy. Sau đó làm phần SQL của §7.4 trên SRV02 (DROP sysadmin, tắt `xp_cmdshell`, nạp lại bệnh án, bật lại audit), không làm phần xóa log và `C:\evtx`. Bỏ bước này thì audit vẫn tắt từ P5 và bảng bệnh án vẫn trống, đợt 8.6a không có 33205. Làm một lần cho cả hai đợt; chạy 8.6a trước vì 8.6b tắt audit.

#### 8.6a. Cụm báo cáo 40 câu, pha 2C và ba ca tài khoản dịch vụ bị chiếm (WS01, khoảng 15 phút)
```powershell
# 1. Xóa log cũ (CLINIC\Administrator, từng máy)
wevtutil cl Security                                    # DC01
wevtutil cl Application                                 # SRV02
wevtutil cl Microsoft-Windows-PowerShell/Operational    # WS01

# 2. WS01, CLINIC\Administrator: cụm báo cáo, rồi mở quyền ghi mốc cho phiên BS_BacSi001
cd C:\HUST-DATN-20261-AD-Clinic-Detection\01_clinic_lab_and_noise\business_noise_generators
.\Invoke-ReportBurstCluster.ps1 -Seed 20260002 -Drift
icacls C:\ground_truth_drift.csv /grant "CLINIC\Domain Users:(M)"

# 3. WS01, phiên BS_BacSi001 (mở như §7.0): pha 2C
cd ...\scenario_02_kerberoast_opsec
.\variant_lowslow_single_ticket_0x12.ps1

# 4. WS01, CLINIC\Administrator: ba ca tài khoản dịch vụ bị chiếm. Mỗi lệnh mở một cửa sổ và hỏi mật khẩu
#    (xem Import-ClinicADUsers.ps1); chờ cửa sổ hiện dòng [+] rồi mới chạy lệnh sau.
$R = "C:\HUST-DATN-20261-AD-Clinic-Detection\02_telemetry_and_scenarios"
$PS = "powershell -NoExit -ExecutionPolicy Bypass -File"
runas /user:CLINIC\SVC_HIS_Report   "$PS $R\scenario_02_kerberoast_opsec\variant_whitelisted_account_other_spn.ps1"
runas /user:CLINIC\SVC_HIS_Database "$PS $R\scenario_03_his_db_tampering\variant_service_account_abuse.ps1 -Case UPDATE"
runas /user:CLINIC\SVC_HIS_Sync     "$PS $R\scenario_03_his_db_tampering\variant_service_account_abuse.ps1 -Case SYNCREAD"

# 5. Kiểm mốc (WS01), rồi xuất log
cd ...\02_telemetry_and_scenarios
.\Test-GroundTruth.ps1 -Path C:\ground_truth_drift.csv
wevtutil epl Security                                 "C:\evtx\dc01_security_variant_drift.evtx"            # DC01
wevtutil epl Application                              "C:\evtx\srv02_application_variant_drift.evtx"        # SRV02
wevtutil epl Microsoft-Windows-PowerShell/Operational "C:\evtx\ws01_powershell_4104_variant_drift.evtx"     # WS01
```
Kiểm trước khi chuyển sang 8.6b:
- `C:\Users\Public\his_report_burst.log`: dòng cuối là `Xong 40/40 ... trong <số> giay`, số giây dưới 60 (cửa sổ của SC3-V3 là 1 phút).
- SRV02: đủ 40 sự kiện của cụm.
```powershell
(Get-WinEvent -FilterHashtable @{LogName='Application'; Id=33205} | Where-Object { $_.Message -match 'server_principal_name:CLINIC\\SVC_HIS_Report' -and $_.Message -match "MaBenhAn = 'BA" }).Count   # 40
```
- DC01: đúng 1 vé của 2C và 1 vé của `SVC_HIS_Report` tới `SVC_PACS_Imaging`.
```powershell
Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4769} | ForEach-Object {
    $d = @{}; ([xml]$_.ToXml()).Event.EventData.Data | ForEach-Object { $d[$_.Name] = $_.'#text' }
    [pscustomobject]@{ Time=$_.TimeCreated; User=$d.TargetUserName; Service=$d.ServiceName; Enc=$d.TicketEncryptionType }
} | Where-Object { ($_.Service -eq 'SVC_HIS_Database' -and $_.User -like 'BS_BacSi001*') -or $_.Service -eq 'SVC_PACS_Imaging' }
# đúng 2 dòng, Enc = 0x12: BS_BacSi001 -> SVC_HIS_Database (2C) và SVC_HIS_Report -> SVC_PACS_Imaging
```
- SRV02: hai câu SQL của tài khoản dịch vụ bị chiếm.
```powershell
Get-WinEvent -FilterHashtable @{LogName='Application'; Id=33205} |
    Where-Object { $_.Message -match 'SET BacSiDieuTri' -or $_.Message -match 'SELECT \* FROM HIS_ClinicDB' } |
    ForEach-Object { ($_.Message -split "`n" | Select-String '^(action_id|server_principal_name):') -join ' ' }
# 3 dòng: SVC_HIS_Database với SL và UP (UPDATE có WHERE ghi cả hai), SVC_HIS_Sync với SL
```

#### 8.6b. Tắt audit trước (SRV02)
Làm sau phần chuẩn bị chung ở trên và sau khi đã xuất log của 8.6a. Biến thể đổi thứ tự (tắt audit trước rồi mới đọc/xóa) để chứng minh lệnh tắt audit tự sinh 33205 CRITICAL, nên ghi ra tệp `.evtx` riêng. **Lưu ý quyền:** §7.4 đã DROP `SVC_HIS_Database` khỏi sysadmin, nên biến thể phải leo thang lại qua single-user mode (như P2 §7.3), chạy dưới chính `CLINIC\SVC_HIS_Database` — nếu chạy bằng Administrator thì sai thủ phạm, còn chạy bằng `SVC_HIS_Database` ở chế độ thường thì bị từ chối `ALTER SERVER ROLE/AUDIT`.
```powershell
# Trong cửa sổ PowerShell của SVC_HIS_Database đã nâng quyền (như §7.3 B1->B3; whoami ra clinic\svc_his_database, High integrity):
wevtutil cl Application      # đã xuất file của 8.6a rồi mới xóa; không xóa thì sự kiện bị đếm 2 lần
net stop MSSQLSERVER ; net start MSSQLSERVER /mSQLCMD    # single-user (chỉ sqlcmd): local admin = sysadmin tạm thời (file tự thêm mình vào sysadmin vĩnh viễn)
sqlcmd -S localhost -E -C -i .\variant_disable_audit_first.sql | Tee-Object C:\ground_truth_variant.log -Append
net stop MSSQLSERVER ; net start MSSQLSERVER       # trở lại multi-user
wevtutil epl Application "C:\evtx\srv02_application_variant_audit_first.evtx"
```
> File biến thể tách 2 mốc `VARIANT_P2` (thêm role) và `VARIANT_AUDITOFF` (tắt audit), cách nhau `WAITFOR DELAY 20s` (> 2×pad 5s), để mục 6b khẳng định đúng lệnh tắt audit sinh cảnh báo, không bị gán nhầm sang pha thêm role.

---

## 9. Hủy hạ tầng
Xác nhận đủ 9 `.evtx` (gồm `ws01_powershell_4104.evtx`) + 2 ground truth (`ground_truth.csv`, `ground_truth_sql.log`) + **`sid_samaccountname_map.csv`** (bắt buộc cho enrich 4104 lúc replay) đọc được. **seed_2 (có hai đợt biến thể §8.6):** đủ 13 `.evtx`, tức thêm 3 tệp `*_variant_drift.evtx` + `ground_truth_drift.csv` của 8.6a, và `srv02_application_variant_audit_first.evtx` + `ground_truth_variant.log` của 8.6b — phải copy hết ra ngoài (và chạy `Test-GroundTruth.ps1 -Path C:\ground_truth_variant.log -Expected SC3-VAR-P2,SC3-VAR-AUDITOFF`) trước khi Terminate, nếu không mất dữ liệu biến thể. Xong mới EC2 -> chọn 3 máy -> Instance state -> **Terminate**.

---

## 10. Phân tích offline
Xem `04_evaluation_and_datasets/REPLAY_RUNBOOK.md` (bật ELK, nạp `.evtx`, chạy V1->V4, gán nhãn, tính số, vẽ).

---

## 11. Bảng Event ID -> log nào -> kịch bản nào (để không xuất thiếu)
| Event ID | Kênh log | Máy | Dùng cho |
|---|---|---|---|
| 1 (ProcessCreate) | Microsoft-Windows-Sysmon/Operational | WS01, SRV02 | SC1-1A (setspn), SC3-P3 (sqlservr->cmd) |
| 1644 | Directory Service | DC01 | SC1-1A, 1B, 1C + nền: đồng bộ HIS, IT admin |
| 4624/4625 | Security | DC01, WS01 | Nhiễu giao ca |
| 4740 | Security | DC01 | Nhiễu sự cố khóa tài khoản (nền, không đụng luật) |
| 4724 | Security | DC01 | Nhiễu IT admin reset mật khẩu (nền, không đụng luật) |
| 4769 | Security | DC01 | SC2 2A–2D + nền từ WS01: `SVC_HIS_Sync` và `SVC_HIS_Report` (tới `SVC_HIS_Database`), `SVC_Monitoring` (tới 2 SQL instance) |
| 5140/5145 | Security | SRV02 | Nhiễu nền: truy cập SMB BenhAn$ (không luật nào dùng) |
| 15457 | Application | SRV02 | SC3-P3 (xp_cmdshell) |
| 33205 | Application | SRV02 | SC3-P2, P4C, P4, P5 + nền: tra cứu lẻ và đọc cuối ngày của HIS, backup |
| 4104 | Microsoft-Windows-PowerShell/Operational | WS01 | EP-PS-4104 (recon/kerberoast qua PowerShell ScriptBlock, bổ trợ SC1/SC2) -> tệp `ws01_powershell_4104.evtx` |

Dòng nào không có `.evtx` tương ứng ở §8 -> xuất thiếu.
