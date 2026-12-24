<#
.SYNOPSIS
    02_DC01_Stage2_ConfigureAD_Audit.ps1
    Chạy trên DC01 sau khi đã reboot và đăng nhập lại bằng CLINIC\Administrator.
    - Nạp 6 OU, 5 Group, 205 định danh gồm 7 tài khoản dịch vụ (gọi Import-ClinicADUsers.ps1).
    - Bật telemetry phía phòng thủ: Registry 1644, auditpol 4769/4624/4625, nới .evtx.
    - Cài Sysmon trên DC01.
.NOTES
    Bản tách tay của PLAY 2 trong provisioning_clinic.yml.
#>

$ErrorActionPreference = "Stop"
# Thư mục gốc repo = lùi 3 cấp từ thư mục chứa script này (aws_powershell_bootstrap)
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
Write-Host "[*] [DC01 - Stage 2] Repo root: $RepoRoot" -ForegroundColor Cyan

# 1. Nạp định danh phòng khám (script tự sinh đủ 205 user vào CSV nếu CSV chưa đủ)
$ImportScript = Join-Path $RepoRoot "01_clinic_lab_and_noise\ad_identity_200_users\Import-ClinicADUsers.ps1"
powershell.exe -ExecutionPolicy Bypass -File $ImportScript

# 2. Bật log truy vấn LDAP expensive/inefficient (Event ID 1644) và hạ ngưỡng để bắt mọi truy vấn ADSI
#    Nguồn registry key: Microsoft - How to find expensive/inefficient LDAP queries (xem keep.md)
$RegFile = Join-Path $RepoRoot "02_telemetry_and_scenarios\telemetry_configs\Enable-LDAP-1644-Diagnostics.reg"
reg import $RegFile
Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\NTDS\Diagnostics" -Name "15 Field Engineering" -Value 5 -Type DWord
New-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\NTDS\Parameters" -Name "Expensive Search Results Threshold" -Value 1 -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\NTDS\Parameters" -Name "Inefficient Search Results Threshold" -Value 1 -PropertyType DWord -Force | Out-Null

# 3. Bật Advanced Audit Policy cho Kerberos (4769) và Logon/Logoff (4624/4625) + nới dung lượng .evtx lên 512MB
auditpol /set /subcategory:"Kerberos Service Ticket Operations" /success:enable /failure:enable | Out-Null
auditpol /set /subcategory:"Kerberos Authentication Service" /success:enable /failure:enable | Out-Null
auditpol /set /subcategory:"Logon" /success:enable /failure:enable | Out-Null
auditpol /set /subcategory:"Logoff" /success:enable | Out-Null
# User Account Management: cho Event 4740 (khóa tài khoản) và 4724 (reset mật khẩu) của nhiễu sự cố + IT admin.
auditpol /set /subcategory:"User Account Management" /success:enable /failure:enable | Out-Null
wevtutil sl Security /ms:536870912
wevtutil sl "Directory Service" /ms:536870912

# 3b. Đặt ngưỡng khóa tài khoản để nhiễu sự cố (Invoke-DoctorShiftChange -IncidentLockout) sinh được Event 4740.
#     Không đặt: gõ sai liên tiếp chỉ ra 4625 lặp lại, không có 4740. Ngưỡng 5 an toàn:
#     giao ca chỉ gõ sai 1 lần rồi dừng ngay nên không tự khóa; chỉ sự cố >5 lần liên tiếp mới khóa.
#     4740 là nhiễu nền (không đụng luật SC1/SC2/SC3), đặt ngưỡng để dữ liệu có cả sự kiện khóa tài khoản.
Set-ADDefaultDomainPasswordPolicy -Identity clinic.local `
    -LockoutThreshold 5 `
    -LockoutDuration (New-TimeSpan -Minutes 30) `
    -LockoutObservationWindow (New-TimeSpan -Minutes 30)

# 4. Cài Sysmon trên DC01
$SysmonConfig = Join-Path $RepoRoot "02_telemetry_and_scenarios\telemetry_configs\sysmon_clinic_config.xml"
New-Item -Path "C:\Tools" -ItemType Directory -Force | Out-Null
if (-not (Get-Service Sysmon64 -ErrorAction SilentlyContinue)) {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
    Invoke-WebRequest -Uri "https://download.sysinternals.com/files/Sysmon.zip" -OutFile "C:\Tools\Sysmon.zip"
    Expand-Archive -Path "C:\Tools\Sysmon.zip" -DestinationPath "C:\Tools\Sysmon" -Force
    if ((Test-Path $SysmonConfig) -and ((Get-Item $SysmonConfig).Length -gt 0)) {
        C:\Tools\Sysmon\Sysmon64.exe -accepteula -i $SysmonConfig
    } else {
        Write-Warning "sysmon_clinic_config.xml dang rong. Cai Sysmon voi cau hinh mac dinh tam thoi."
        Write-Warning "Hay dien file nay truoc khi chay that, neu khong se thieu Event ID 1 (ProcessCreate) cho 3 kich ban."
        C:\Tools\Sysmon\Sysmon64.exe -accepteula -i
    }
}

Write-Host "[+] [DC01 - Stage 2] Hoan tat. Kiem tra: (Get-ADUser -Filter *).Count phai > 200." -ForegroundColor Green
