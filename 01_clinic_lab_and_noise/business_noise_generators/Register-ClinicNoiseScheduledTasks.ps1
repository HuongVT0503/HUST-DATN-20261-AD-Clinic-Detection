<#
.SYNOPSIS
    Register-ClinicNoiseScheduledTasks.ps1
    Đăng ký 3 kịch bản sinh nhiễu nghiệp vụ phòng khám (Giao ca 4624/4625, Đồng bộ XML BHYT,
    và Monitoring health-check 2 SQL instance) vào Windows Task Scheduler trên WS01, chạy ngầm định kỳ mỗi 5 phút.
.NOTES
    Cách capture chính là driver Invoke-ClinicNoiseSoak.ps1 (nén ca sáng/chiều/đêm + 2 tuần + sự cố
    vào 1 đợt soak tất định). Script này là tùy chọn khi muốn nhiễu chạy nền liên tục.
    Chạy trên WS01 (máy trạm cài HIS client), Run as administrator.
#>

$ErrorActionPreference = "Stop"
$ShiftScript = Join-Path $PSScriptRoot "Invoke-DoctorShiftChange_4624_4625.ps1"
$SyncScript  = Join-Path $PSScriptRoot "Invoke-HISXmlSync_QD130_QD4750.ps1"
$MonScript   = Join-Path $PSScriptRoot "Invoke-MonitoringHealthCheck_4769.ps1"

Write-Host "[*] Dang dang ky Scheduled Tasks cho Bo sinh nhieu Phong kham..." -ForegroundColor Cyan

# 1. Task mô phỏng giao ca trực y bác sĩ
$ActionShift  = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ShiftScript`" -Shift Sang -WeekNumber 1"
$TriggerShift = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 1)
$Principal    = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest

Register-ScheduledTask -TaskName "ClinicLab_DoctorShiftChange_Noise" `
                       -Action $ActionShift `
                       -Trigger $TriggerShift `
                       -Principal $Principal `
                       -Description "Mo phong Y Bac si dang nhap doi ca truc (Event ID 4624/4625)" `
                       -Force | Out-Null
                       


# Task sync phải chạy trên máy trạm (WS01): kết nối WS01 -> SRV02 mới đi Kerberos (sinh 4769 hợp lệ).
# Chạy trên SRV02 là loopback -> NTLM/shared memory, không có 4769.
if ($env:COMPUTERNAME -ne "WS01") {
    Write-Warning "Task HIS Sync phai dang ky tren WS01, khong phai $env:COMPUTERNAME. Bo qua task sync o may nay."
    return
}

# 2. Task đồng bộ XML BHYT & tra cứu HIS lẻ.
# Chạy dưới SVC_HIS_Sync (không phải SYSTEM) để 4769/1644/33205 gán đúng danh tính HIS -> whitelist V4 theo tài khoản.
$SyncUser = "CLINIC\SVC_HIS_Sync"
$SyncPass = "Password123!"
$ActionSync  = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$SyncScript`" -SyncCycles 5"
$TriggerSync = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 1)

# Chạy bằng credential SVC_HIS_Sync. Task cần quyền "Log on as a batch job" cho SVC_HIS_Sync trên WS01
# (secpol.msc -> Local Policies -> User Rights Assignment); thiếu thì task không khởi động.
Register-ScheduledTask -TaskName "ClinicLab_HIS_XML_BHYT_Sync_Noise" `
                       -Action $ActionSync `
                       -Trigger $TriggerSync `
                       -User $SyncUser `
                       -Password $SyncPass `
                       -RunLevel Limited `
                       -Description "Mo phong dong bo XML BHYT QD130/4750 va truy van le HIS_ClinicDB" `
                       -Force | Out-Null

# 3. Task monitoring health-check: client hợp lệ (SVC_Monitoring) xin vé cho 2 SQL instance mỗi chu kỳ.
#    -> baseline SC2-V3 có client đa-SPN (2 SPN) hợp lệ, để `--threshold auto` seed_1 ra N=3. (FP=0 trên nền seed_1 là hiển nhiên; tách bạch chỉ ở seed_2.)
#    Lưu ý: pha này xin :1433 nên cũng sinh FP cho SC2-V4 - xem README scenario_02.
#    Chạy dưới SVC_Monitoring (không phải SYSTEM) để TargetUserName = SVC_Monitoring. Cần "Log on as a batch job" cho SVC_Monitoring trên WS01.
$MonUser = "CLINIC\SVC_Monitoring"
$MonPass = "Password123!"
$ActionMon  = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$MonScript`" -Cycles 3"
$TriggerMon = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 1)
Register-ScheduledTask -TaskName "ClinicLab_SQL_Monitoring_Noise" `
                       -Action $ActionMon `
                       -Trigger $TriggerMon `
                       -User $MonUser `
                       -Password $MonPass `
                       -RunLevel Limited `
                       -Description "Mo phong monitoring health-check 2 SQL instance (client hop le da-dich-vu, nen SC2-V3)" `
                       -Force | Out-Null

Write-Host "[+] Da dang ky thanh cong 3 Scheduled Tasks chay ngam dinh ky moi 5 phut!" -ForegroundColor Green
Write-Host "    - Task Giao ca chay duoi SYSTEM (dung LogonUser truyen cred tung nhan vien)." -ForegroundColor Gray
Write-Host "    - Task Dong bo HIS chay duoi CLINIC\SVC_HIS_Sync (dung danh tinh phan mem HIS)." -ForegroundColor Gray
Write-Host "    - Task Monitoring chay duoi CLINIC\SVC_Monitoring (client hop le xin ve 2 SQL instance)." -ForegroundColor Gray
