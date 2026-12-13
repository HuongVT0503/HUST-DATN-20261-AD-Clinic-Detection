<#
.SYNOPSIS
    Invoke-ClinicNoiseSoak_v2.ps1  (driver capture)
    Chạy 1 đợt soak nhiễu tất định, nén các ca sáng/chiều/đêm và 2 tuần vào 1 lần capture (~30-45p).
    WS01 chạy nhiễu giao ca + IT admin; SRV02 chạy nhiễu đồng bộ HIS + backup.
.DESCRIPTION
    VÌ SAO DÙNG DRIVER THAY VÌ CHỈ SCHEDULED TASK:
    - Đợt capture lab chỉ dài ~30-60p, không thể chạy thật qua nhiều ngày/tuần. Driver nén biến thiên lịch ca (sáng/chiều/đêm) và 2 tuần vào 1 chuỗi tất định, có seed -> dataset có đủ biến thiên để trả lời "nhiễu có thay đổi theo ca/tuần và có ngẫu nhiên không", mà vẫn replay tất định.
    - Register-ClinicNoiseScheduledTasks.ps1 vẫn dùng được cho kiểu chạy nền liên tục; driver này là cách capture CANONICAL cho vòng 2 (guide §6 gọi script này).
    - Mọi thành phần phát từ cùng seed -> chạy lại cho ra cùng chuỗi (trừ timestamp thực).
.NOTES
    Chạy TRƯỚC khi tấn công. 
    Trên WS01 chạy bằng quyền có thể LogonUser + (tùy chọn) reset mật khẩu; trên SRV02 chạy bằng tài khoản nối SQL Windows auth được. Xem guide §6.
#>

param(
    [int]$Seed = 20225135,
    [switch]$SkipITAdmin,     # bo qua IT admin neu tai khoan chua co quyen reset
    [switch]$SkipBackup
)

$ErrorActionPreference = "Continue"
$root = $PSScriptRoot
$machine = $env:COMPUTERNAME
Write-Host "==== SOAK NHIEU VONG 2 tren $machine (seed $Seed) ====" -ForegroundColor Cyan

if ($machine -eq "WS01") {
    # Nen 3 ca x 2 tuan -> 6 lan chay giao ca, co 1 su co khoa tai khoan o ca dem tuan 2
    foreach ($week in 1,2) {
        foreach ($shift in "Sang","Chieu","Dem") {
            $incident = ($week -eq 2 -and $shift -eq "Dem")
            Write-Host "`n--- Giao ca: $shift, tuan $week (su co=$incident) ---" -ForegroundColor White
            & (Join-Path $root "Invoke-DoctorShiftChange_4624_4625.ps1") `
                -Shift $shift -WeekNumber $week -Seed $Seed -IncidentLockout:$incident
        }
    }
    if (-not $SkipITAdmin) {
        Write-Host "`n--- Hoat dong quan tri IT hop le (1644 nhay cam + 4724) ---" -ForegroundColor White
        & (Join-Path $root "Invoke-ITAdminActivity_1644_4724.ps1") -Seed $Seed
    } else {
        Write-Host "`n[bo qua] IT admin (tai khoan chua co quyen reset)." -ForegroundColor DarkGray
    }
}
elseif ($machine -eq "SRV02") {
    # HIS sync chay duoi danh tinh CLINIC\SVC_HIS_Sync thi 4769 moi mang TargetUserName=SVC_HIS_Sync -> khop whitelist SC2-V4. Neu chay bang admin thi danh tinh sai
    # Dung Start-Process -Credential de chay phan HIS sync dung danh tinh. Backup chay duoi admin hien tai.
    $syncScript = Join-Path $root "Invoke-HISXmlSync_QD130_QD4750.ps1"
    $secPass = ConvertTo-SecureString "Password123!" -AsPlainText -Force
    $cred    = New-Object System.Management.Automation.PSCredential("CLINIC\SVC_HIS_Sync", $secPass)

    Write-Host "`n--- Dong bo HIS (Windows auth, chu ky le) duoi danh tinh SVC_HIS_Sync ---" -ForegroundColor White
    try {
        Start-Process powershell.exe -Credential $cred -WindowStyle Hidden -Wait -ArgumentList `
            "-NoProfile","-ExecutionPolicy","Bypass","-File","`"$syncScript`"","-SyncCycles","15","-Seed","$Seed"
        Write-Host "`n--- Dong bo HIS cuoi ngay (doc + xuat hang loat) duoi SVC_HIS_Sync ---" -ForegroundColor White
        Start-Process powershell.exe -Credential $cred -WindowStyle Hidden -Wait -ArgumentList `
            "-NoProfile","-ExecutionPolicy","Bypass","-File","`"$syncScript`"","-SyncCycles","3","-Seed","$Seed","-EndOfDayRun"
    } catch {
        Write-Warning "Khong chay duoc duoi SVC_HIS_Sync (can quyen 'Log on as a batch job' + 'Replace a process level token'."
        Write-Warning "Cach khac: dung Scheduled Task da dang ky boi Register-ClinicNoiseScheduledTasks.ps1 (chay dung danh tinh)."
    }

    if (-not $SkipBackup) {
        Write-Host "`n--- Backup dem (co su co roi chay lai) duoi admin hien tai ---" -ForegroundColor White
        & (Join-Path $root "Invoke-SRV02BackupNoise_33205.ps1") -WithIncident
    } else {
        Write-Host "`n[bo qua] Backup noise." -ForegroundColor DarkGray
    }
}
else {
    Write-Warning "May '$machine' khong phai WS01/SRV02. Driver chi chay tren 2 may nay."
}

Write-Host "`n==== HOAN TAT SOAK NHIEU VONG 2 tren $machine ====" -ForegroundColor Cyan
