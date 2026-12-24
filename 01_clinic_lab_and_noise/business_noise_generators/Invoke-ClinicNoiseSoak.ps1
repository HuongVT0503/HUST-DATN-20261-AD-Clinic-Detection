<#
.SYNOPSIS
    Invoke-ClinicNoiseSoak.ps1  (driver capture nhiễu)
    Chạy 1 đợt soak nhiễu tất định, nén các ca sáng/chiều/đêm và 2 tuần vào 1 lần capture (~30-45 phút).
    Tự nhận máy:
      - WS01 (máy trạm, cài HIS client): giao ca + đồng bộ HIS dưới SVC_HIS_Sync + IT admin.
      - SRV02 (máy chủ CSDL): backup đêm.
.DESCRIPTION
    VÌ SAO DÙNG DRIVER THAY VÌ CHỈ SCHEDULED TASK:
    - Đợt capture lab chỉ dài ~30-60 phút, không chạy thật qua nhiều ngày/tuần được. Driver nén lịch ca (sáng/chiều/đêm) và 2 tuần vào 1 chuỗi tất định có seed -> dataset có biến thiên theo ca/tuần mà vẫn replay tất định
      Register-ClinicNoiseScheduledTasks.ps1 dùng khi muốn chạy nền liên tục.
    VÌ SAO ĐỒNG BỘ HIS CHẠY Ở WS01:
    - Phòng khám vừa và nhỏ dùng HIS dạng client-server: phần mềm cài ở máy trạm, CSDL tập trung ở SRV02
      Kết nối máy trạm -> SRV02 là kết nối mạng thật nên Windows dùng Kerberos, KDC ghi 4769 tới SVC_HIS_Database (tài khoản giữ SPN MSSQLSvc)
      Nếu chạy ngay trên SRV02 thì là loopback, Windows dùng NTLM/shared memory, không xin vé -> không có 4769 hợp lệ để đo FP của SC2
.NOTES
    Chạy TRƯỚC khi tấn công, bằng CLINIC\Administrator (Run as administrator). Xem guide §6.
#>

param(
    [int]$Seed = 20225135,
    [switch]$SkipITAdmin,     # bo qua IT admin neu tai khoan chua co quyen reset
    [switch]$SkipBackup,
    [switch]$SkipMonitoring   # bo qua health-check monitoring neu chua co tai khoan SVC_Monitoring
)

$ErrorActionPreference = "Continue"
$root = $PSScriptRoot
$machine = $env:COMPUTERNAME
Write-Host "==== SOAK NHIEU tren $machine (seed $Seed) ====" -ForegroundColor Cyan

if ($machine -eq "WS01") {
    # 1. Giao ca: nen 3 ca x 2 tuan -> 6 lan chay, 1 su co khoa tai khoan o ca dem tuan 2
    foreach ($week in 1,2) {
        foreach ($shift in "Sang","Chieu","Dem") {
            $incident = ($week -eq 2 -and $shift -eq "Dem")
            Write-Host "`n--- Giao ca: $shift, tuan $week (su co=$incident) ---" -ForegroundColor White
            & (Join-Path $root "Invoke-DoctorShiftChange_4624_4625.ps1") `
                -Shift $shift -WeekNumber $week -Seed $Seed -IncidentLockout:$incident
        }
    }

    # 2. Dong bo HIS duoi danh tinh CLINIC\SVC_HIS_Sync (4769 mang TargetUserName = SVC_HIS_Sync@CLINIC.LOCAL)
    #    Start-Process -Credential = dang nhap interactive; Domain Users mac dinh duoc log on locally o may tram
    #    -WorkingDirectory: thu muc repo (SVC_HIS_Sync doc duoc), tranh loi "The directory name is invalid"
    #    Output ghi ra C:\Users\Public de kiem tra sau (cua so an, khong thay loi tren man hinh)
    $syncScript = Join-Path $root "Invoke-HISXmlSync_QD130_QD4750.ps1"
    $secPass = ConvertTo-SecureString "Password123!" -AsPlainText -Force
    $cred    = New-Object System.Management.Automation.PSCredential("CLINIC\SVC_HIS_Sync", $secPass)
    $runs = @(
        @{ Name = "chu ky le";  Args = @("-SyncCycles","80","-Seed","$Seed");                 Log = "C:\Users\Public\his_sync_cycles.log" },   # 80 (tang mat do): nen nhieu LDAP/4769/33205 le hop le hon -> tune nguong V3 (SC1/SC2/SC3) sat baseline that, tach ro voi pha tan cong
        @{ Name = "cuoi ngay";  Args = @("-SyncCycles","3","-Seed","$($Seed + 7)","-EndOfDayRun");   Log = "C:\Users\Public\his_sync_endofday.log" }
    )
    foreach ($r in $runs) {
        Write-Host "`n--- Dong bo HIS ($($r.Name)) duoi SVC_HIS_Sync, WS01 -> SRV02 ---" -ForegroundColor White
        try {
            $argList = @("-NoProfile","-ExecutionPolicy","Bypass","-File","`"$syncScript`"") + $r.Args
            Start-Process powershell.exe -Credential $cred -WorkingDirectory $root -WindowStyle Hidden -Wait `
                -ArgumentList $argList -RedirectStandardOutput $r.Log -ErrorAction Stop
            if (Select-String -Path $r.Log -SimpleMatch "[LOI SQL]" -Quiet) {
                Write-Warning "HIS sync chay nhung truy van SQL LOI -> khong co 33205 hop le. Xem $($r.Log), sua xong moi tan cong."
            }
            Write-Host "    Xong. Log: $($r.Log)" -ForegroundColor Gray
        } catch {
            Write-Warning "Khong chay duoc duoi SVC_HIS_Sync: $($_.Exception.Message)"
            Write-Warning "Cach khac: Register-ClinicNoiseScheduledTasks.ps1 tren WS01 (task chay dung danh tinh)."
        }
    }

    # 3. IT admin hop le (1644 nhay cam + 4724) - chay DUOI DANH TINH IT_Admin01, khong phai Administrator,
    #    de 1644 nhay cam mang dung danh tinh IT (ngoai whitelist SC1-V4), tach bach voi nhieu/attacker.
    if (-not $SkipITAdmin) {
        Write-Host "`n--- Hoat dong quan tri IT hop le (1644 nhay cam + 4724) duoi IT_Admin01 ---" -ForegroundColor White
        $itScript = Join-Path $root "Invoke-ITAdminActivity_1644_4724.ps1"
        $itPass   = ConvertTo-SecureString "Clinic@2026!" -AsPlainText -Force
        $itCred   = New-Object System.Management.Automation.PSCredential("CLINIC\IT_Admin01", $itPass)
        $itLog    = "C:\Users\Public\it_admin_activity.log"
        try {
            $itArgs = @("-NoProfile","-ExecutionPolicy","Bypass","-File","`"$itScript`"","-AdminUser","IT_Admin01","-Seed","$Seed")
            Start-Process powershell.exe -Credential $itCred -WorkingDirectory $root -WindowStyle Hidden -Wait `
                -ArgumentList $itArgs -RedirectStandardOutput $itLog -ErrorAction Stop
            Write-Host "    Xong (danh tinh IT_Admin01). Log: $itLog" -ForegroundColor Gray
        } catch {
            Write-Warning "Khong chay duoc duoi IT_Admin01 ($($_.Exception.Message)); chay tam duoi tai khoan hien tai."
            & $itScript -AdminUser "IT_Admin01" -Seed $Seed
        }
    } else {
        Write-Host "`n[bo qua] IT admin (tai khoan chua co quyen reset)." -ForegroundColor DarkGray
    }

    # 4. Monitoring health-check HOP LE duoi danh tinh CLINIC\SVC_Monitoring: xin ve cho 2 SQL instance moi chu ky.
    #    -> baseline SC2-V3 co 1 client da-SPN (2 SPN rieng biet) HOP LE, nen `--threshold auto` seed_1 ra N=3.
    #    LUU Y: FP=0 tren chinh nen seed_1 la hien nhien (N=max+1); tach bach chi chung minh duoc o seed_2. KHONG ghi ground_truth (la nen).
    #    (Pha nay xin :1433 nen cung sinh FP cho SC2-V4 - xem README scenario_02.)
    if (-not $SkipMonitoring) {
        Write-Host "`n--- Monitoring health-check 2 SQL instance duoi SVC_Monitoring (nen SC2-V3) ---" -ForegroundColor White
        $monScript = Join-Path $root "Invoke-MonitoringHealthCheck_4769.ps1"
        $monPass   = ConvertTo-SecureString "Password123!" -AsPlainText -Force
        $monCred   = New-Object System.Management.Automation.PSCredential("CLINIC\SVC_Monitoring", $monPass)
        $monLog    = "C:\Users\Public\sql_monitoring_healthcheck.log"
        try {
            $monArgs = @("-NoProfile","-ExecutionPolicy","Bypass","-File","`"$monScript`"","-Cycles","3","-Seed","$Seed")
            Start-Process powershell.exe -Credential $monCred -WorkingDirectory $root -WindowStyle Hidden -Wait `
                -ArgumentList $monArgs -RedirectStandardOutput $monLog -ErrorAction Stop
            Write-Host "    Xong (danh tinh SVC_Monitoring, Seed=$Seed). Log: $monLog" -ForegroundColor Gray
        } catch {
            Write-Warning "Khong chay duoc duoi SVC_Monitoring ($($_.Exception.Message)); chay tam duoi tai khoan hien tai (TargetUserName se khac SVC_Monitoring)."
            & $monScript -Cycles 3 -Seed $Seed
        }
    } else {
        Write-Host "`n[bo qua] Monitoring health-check." -ForegroundColor DarkGray
    }
}
elseif ($machine -eq "SRV02") {
    # Backup dem chay tai may chu CSDL duoi admin hien tai (33205 BACKUP, khong can Kerberos).
    if (-not $SkipBackup) {
        Write-Host "`n--- Backup dem (co su co roi chay lai) ---" -ForegroundColor White
        & (Join-Path $root "Invoke-SRV02BackupNoise_33205.ps1") -WithIncident -Seed $Seed
    } else {
        Write-Host "`n[bo qua] Backup noise." -ForegroundColor DarkGray
    }
}
else {
    Write-Warning "May '$machine' khong phai WS01/SRV02. Driver chi chay tren 2 may nay."
}

Write-Host "`n==== HOAN TAT SOAK NHIEU tren $machine ====" -ForegroundColor Cyan
