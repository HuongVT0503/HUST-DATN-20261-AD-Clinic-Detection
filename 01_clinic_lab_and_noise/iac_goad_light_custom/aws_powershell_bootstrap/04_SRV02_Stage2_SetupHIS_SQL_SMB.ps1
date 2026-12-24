<#
.SYNOPSIS
    04_SRV02_Stage2_SetupHIS_SQL_SMB.ps1
    Chạy trên SRV02 sau khi đã join miền và đăng nhập lại bằng CLINIC\Administrator.
    - Thêm service account vào Local Administrators.
    - Tạo SMB Share ẩn \\SRV02\BenhAn$ + SACL (gọi Setup_SMB_BenhAn_Share.ps1).
    - Cài MS SQL Server Express (Mixed Mode), nạp HIS_ClinicDB + SQL Audit 33205.
    - Cài Sysmon.
.NOTES
    Bản tách tay của PLAY 4 trong provisioning_clinic.yml.
    SQL cài ở Mixed Mode (/SECURITYMODE=SQL) vì SQL Express cần Mixed Mode cho setup; nhưng toàn bộ nhiễu
    và kịch bản chỉ nối bằng Windows auth (-E), không dùng `sa`/SQL auth. Vì vậy `sa` đặt mật khẩu mạnh
    riêng (không trùng Password123! của SVC_HIS_Database) để không tạo backdoor "sa yếu" — nhất quán với tiền đề
    Threat Model ở scenario_03/README (điểm tựa là foothold Windows-auth + quyền local-admin, không phải sa yếu).
    Nếu muốn full Server Audit chuẩn hơn thì cân nhắc SQL Developer Edition
    (miễn phí cho lab) thay cho Express, xem ghi chú trong keep.md.
#>

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
Write-Host "[*] [SRV02 - Stage 2] Repo root: $RepoRoot" -ForegroundColor Cyan

# 1. Local Administrators của SRV02: chỉ SVC_HIS_Database (over-privilege có chủ đích, là điểm tựa
#    leo thang single-user mode của Kịch bản 3 - xem scenario_03/README.md) + nhóm IT.
#    Không thêm SVC_HIS_Sync (tài khoản đồng bộ chỉ đọc, không được là local admin - least privilege).
Add-LocalGroupMember -Group "Administrators" -Member "CLINIC\SVC_HIS_Database", "CLINIC\GRP_IT_Admin" -ErrorAction SilentlyContinue

# 2. Cài Chocolatey nếu chưa có
Set-ExecutionPolicy Bypass -Scope Process -Force
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
if (-not (Get-Command choco -ErrorAction SilentlyContinue)) {
    Invoke-Expression ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
}

# 3. Tạo SMB Share BenhAn$ + 20 file XML BHYT mẫu + SACL (Event ID 5140/5145)
$SmbScript = Join-Path $RepoRoot "01_clinic_lab_and_noise\his_mssql_database\Setup_SMB_BenhAn_Share.ps1"
powershell.exe -ExecutionPolicy Bypass -File $SmbScript

# 4. Cài MS SQL Server Express: DEFAULT instance MSSQLSERVER, Mixed Mode, TCP 1433
#    (khớp SPN MSSQLSvc/SRV02.clinic.local:1433 cho Kịch bản 2).
#    Gói choco chỉ nhận /ConfigurationFile: (bỏ qua /INSTANCENAME...) -> phải dùng file .ini, không có thì nó cài mặc định instance SQLEXPRESS.
New-Item -Path "C:\Tools" -ItemType Directory -Force | Out-Null
$SqlIni = "C:\Tools\sql_default_instance.ini"
# SAPWD dat manh de sa khong thanh backdoor "sa yeu"; khong kich ban/nhieu nao dung sa (tat ca Windows auth -E).
# Luu y: khong viet comment trong here-string ben duoi. Noi dung here-string se ghi nguyen van ra file .ini;
#        SQL Server config dung ';' lam dau comment, nen '#' (hoac bat ky chu thich nao) tren dong SAPWD se bi
#        tinh la mot phan gia tri mat khau -> cai dat that bai.
@"
[OPTIONS]
ACTION="Install"
FEATURES=SQLENGINE
INSTANCENAME="MSSQLSERVER"
INSTANCEID="MSSQLSERVER"
SECURITYMODE="SQL"
SAPWD="Str0ng!sa_Clinic2026_Xk9x"
TCPENABLED="1"
SQLSYSADMINACCOUNTS="CLINIC\Administrator"
IACCEPTSQLSERVERLICENSETERMS="True"
QUIET="True"
UPDATEENABLED="False"
"@ | Set-Content -Path $SqlIni -Encoding ASCII
choco install sql-server-express -y --params="'/ConfigurationFile:$SqlIni'"
choco install sqlserver-cmdlineutils -y
# Nạp lại PATH để session hiện tại thấy sqlcmd vừa cài (không cần mở PowerShell mới)
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
New-NetFirewallRule -DisplayName "Allow_MSSQL_1433" -Direction Inbound -Protocol TCP -LocalPort 1433 -Action Allow -ErrorAction SilentlyContinue

# 5. Nạp schema CSDL và bật SQL Server Audit (dùng Windows auth -E, Administrator là sysadmin mặc định)
$SchemaScript = Join-Path $RepoRoot "01_clinic_lab_and_noise\his_mssql_database\Init_HIS_EMR_Schema.sql"
$AuditScript  = Join-Path $RepoRoot "01_clinic_lab_and_noise\his_mssql_database\Configure_SQL_Server_Audit_33205.sql"
sqlcmd -S localhost -E -C -i $SchemaScript
sqlcmd -S localhost -E -C -i $AuditScript
wevtutil sl Application /ms:536870912

# 6. Cài Sysmon
$SysmonConfig = Join-Path $RepoRoot "02_telemetry_and_scenarios\telemetry_configs\sysmon_clinic_config.xml"
New-Item -Path "C:\Tools" -ItemType Directory -Force | Out-Null
if (-not (Get-Service Sysmon64 -ErrorAction SilentlyContinue)) {
    Invoke-WebRequest -Uri "https://download.sysinternals.com/files/Sysmon.zip" -OutFile "C:\Tools\Sysmon.zip"
    Expand-Archive -Path "C:\Tools\Sysmon.zip" -DestinationPath "C:\Tools\Sysmon" -Force
    if ((Test-Path $SysmonConfig) -and ((Get-Item $SysmonConfig).Length -gt 0)) {
        C:\Tools\Sysmon\Sysmon64.exe -accepteula -i $SysmonConfig
    } else {
        Write-Warning "sysmon_clinic_config.xml đang rỗng. Cài Sysmon mặc định tạm thời, nhớ điền file này."
        C:\Tools\Sysmon\Sysmon64.exe -accepteula -i
    }
}

Write-Host "[+] [SRV02 - Stage 2] Hoàn tất HIS SQL + SMB + Audit." -ForegroundColor Green
