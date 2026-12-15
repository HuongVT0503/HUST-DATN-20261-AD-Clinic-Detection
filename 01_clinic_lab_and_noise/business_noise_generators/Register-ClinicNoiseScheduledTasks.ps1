<#
.SYNOPSIS
    Register-ClinicNoiseScheduledTasks.ps1
    Đăng ký 2 kịch bản sinh nhiễu nghiệp vụ phòng khám (Giao ca 4624/4625 và Đồng bộ XML BHYT)
    vào Windows Task Scheduler trên WS01 để tự động chạy ngầm định kỳ mỗi 5 phút.
.NOTES
    Cách capture chính là driver Invoke-ClinicNoiseSoak.ps1 (nén ca sáng/chiều/đêm + 2 tuần + sự cố
    vào 1 đợt soak tất định). Script này là tùy chọn khi muốn nhiễu chạy NỀN liên tục.
    Chạy trên WS01 (máy trạm cài HIS client), Run as administrator.
#>

$ErrorActionPreference = "Stop"
$ShiftScript = Join-Path $PSScriptRoot "Invoke-DoctorShiftChange_4624_4625.ps1"
$SyncScript  = Join-Path $PSScriptRoot "Invoke-HISXmlSync_QD130_QD4750.ps1"

Write-Host "[*] Đang đăng ký Scheduled Tasks cho Bộ sinh nhiễu Phòng khám..." -ForegroundColor Cyan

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
                       


# Task sync phai chay tren may tram (WS01): ket noi WS01 -> SRV02 moi di Kerberos (sinh 4769 hop le).
# Chay tren SRV02 la loopback -> NTLM/shared memory, khong co 4769.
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

Write-Host "[+] Đã đăng ký thành công 2 Scheduled Tasks chạy ngầm định kỳ mỗi 5 phút!" -ForegroundColor Green
Write-Host "    - Task Giao ca chạy dưới SYSTEM (dùng LogonUser truyền cred từng nhân viên)." -ForegroundColor Gray
Write-Host "    - Task Đồng bộ HIS chạy dưới CLINIC\SVC_HIS_Sync (đúng danh tính phần mềm HIS)." -ForegroundColor Gray
