<#
.SYNOPSIS
    Invoke-ClinicNoiseSoak.ps1  (driver capture nhiễu)
    Chạy 1 đợt soak nhiễu tất định, nén các ca sáng/chiều/đêm và 2 tuần vào 1 lần capture (~30-45 phút).
    Tự nhận máy:
      - WS01 (máy trạm, cài HIS client): giao ca + đồng bộ HIS dưới SVC_HIS_Sync + IT admin.
      - SRV02 (máy chủ CSDL): backup đêm.
.DESCRIPTION
    Driver nén lịch ca + 2 tuần vào 1 chuỗi tất định có seed (Register-ClinicNoiseScheduledTasks.ps1 dùng khi chạy nền liên tục).
    Đồng bộ HIS chạy ở WS01, không chạy trên SRV02 (lý do: guide §6).
.NOTES
    Chạy trước khi tấn công, bằng CLINIC\Administrator (Run as administrator). Xem guide §6.
#>

param(
    [int]$Seed = 20225135,
    [switch]$SkipITAdmin,     # bỏ qua phần rà soát AD và reset mật khẩu của IT_Admin01 (1644 nhạy cảm, 4724)
    [switch]$SkipBackup,
    [switch]$SkipMonitoring,  # bỏ qua health-check monitoring nếu chưa có tài khoản SVC_Monitoring
    [switch]$SkipReport       # bỏ qua tra cứu lẻ hợp lệ của SVC_HIS_Report (nhiễu nền cho SC3-V4)
)

$ErrorActionPreference = "Continue"
$root = $PSScriptRoot
$machine = $env:COMPUTERNAME
$failed = @()   # bước không chạy được đúng danh tính; không chạy thay bằng tài khoản khác
Write-Host "==== soak nhieu tren $machine (seed $Seed) ====" -ForegroundColor Cyan

if ($machine -eq "WS01") {
    # 1. Giao ca: nén 3 ca x 2 tuần -> 6 lần chạy, 1 sự cố khóa tài khoản ở ca đêm tuần 2
    foreach ($week in 1,2) {
        foreach ($shift in "Sang","Chieu","Dem") {
            $incident = ($week -eq 2 -and $shift -eq "Dem")
            Write-Host "`n--- Giao ca: $shift, tuan $week (su co=$incident) ---" -ForegroundColor White
            & (Join-Path $root "Invoke-DoctorShiftChange_4624_4625.ps1") `
                -Shift $shift -WeekNumber $week -Seed $Seed -IncidentLockout:$incident
        }
    }

    # 2. Đồng bộ HIS dưới danh tính CLINIC\SVC_HIS_Sync (4769 mang TargetUserName = SVC_HIS_Sync@CLINIC.LOCAL)
    #    Start-Process -Credential = đăng nhập interactive; Domain Users mặc định được log on locally ở máy trạm
    #    -WorkingDirectory: thư mục repo (SVC_HIS_Sync đọc được), tránh lỗi "The directory name is invalid"
    #    Output ghi ra C:\Users\Public để kiểm tra sau (cửa sổ ẩn, không thấy lỗi trên màn hình)
    $syncScript = Join-Path $root "Invoke-HISXmlSync_QD130_QD4750.ps1"
    $secPass = ConvertTo-SecureString "Password123!" -AsPlainText -Force
    $cred    = New-Object System.Management.Automation.PSCredential("CLINIC\SVC_HIS_Sync", $secPass)
    $runs = @(
        @{ Name = "chu ky le";  Args = @("-SyncCycles","300","-Seed","$Seed");                Log = "C:\Users\Public\his_sync_cycles.log" },   # 300 chu kỳ: nền dài hơn pha 1B (docs/METHODOLOGY.md mục 8)
        @{ Name = "cuoi ngay";  Args = @("-SyncCycles","3","-Seed","$($Seed + 7)","-EndOfDayRun");   Log = "C:\Users\Public\his_sync_endofday.log" }
    )
    foreach ($r in $runs) {
        Write-Host "`n--- Dong bo HIS ($($r.Name)) duoi SVC_HIS_Sync, WS01 -> SRV02 ---" -ForegroundColor White
        try {
            $argList = @("-NoProfile","-ExecutionPolicy","Bypass","-File","`"$syncScript`"") + $r.Args
            Start-Process powershell.exe -Credential $cred -WorkingDirectory $root -WindowStyle Hidden -Wait `
                -ArgumentList $argList -RedirectStandardOutput $r.Log -ErrorAction Stop
            if (Select-String -Path $r.Log -SimpleMatch "[LOI SQL]" -Quiet) {
                Write-Warning "HIS sync chay nhung truy van SQL loi -> khong co 33205 hop le. Xem $($r.Log), sua xong moi tan cong."
            }
            Write-Host "    Xong. Log: $($r.Log)" -ForegroundColor Gray
        } catch {
            $failed += "SVC_HIS_Sync ($($r.Name))"
            Write-Warning "Khong chay duoc duoi SVC_HIS_Sync: $($_.Exception.Message)"
            Write-Warning "Cach khac: Register-ClinicNoiseScheduledTasks.ps1 tren WS01 (task chay dung danh tinh)."
        }
    }

    # 2b. SVC_HIS_Report tra cứu lẻ, nhịp thường (thuộc baseline SC3). Cụm báo cáo chạy riêng ở đợt biến thể của seed_2
    #     bằng Invoke-ReportBurstCluster.ps1 -Drift (guide 8.6a). Không ghi ground truth.
    if (-not $SkipReport) {
        $reportScript = Join-Path $root "Invoke-HISReportLookup_33205.ps1"
        $secPassR = ConvertTo-SecureString "Password123!" -AsPlainText -Force
        $credR    = New-Object System.Management.Automation.PSCredential("CLINIC\SVC_HIS_Report", $secPassR)
        $rLog = "C:\Users\Public\his_report_normal.log"
        Write-Host "`n--- Tra cuu le SVC_HIS_Report (nhip thuong -> baseline), WS01 -> SRV02 ---" -ForegroundColor White
        try {
            $argListR = @("-NoProfile","-ExecutionPolicy","Bypass","-File","`"$reportScript`"","-LookupCount","12","-Seed","$Seed")
            Start-Process powershell.exe -Credential $credR -WorkingDirectory $root -WindowStyle Hidden -Wait `
                -ArgumentList $argListR -RedirectStandardOutput $rLog -ErrorAction Stop
            if (Select-String -Path $rLog -SimpleMatch "[LOI SQL]" -Quiet) {
                Write-Warning "Tra cuu cua SVC_HIS_Report loi SQL. Xem $rLog, sua xong moi tan cong."
            }
            Write-Host "    Xong. Log: $rLog" -ForegroundColor Gray
            Write-Host "    [!] Khi soak xong tren ca WS01 va SRV02, chay tiep:" -ForegroundColor Yellow
            Write-Host "        Invoke-ReportBurstCluster.ps1   (ghi moc baseline, guide 6.1)" -ForegroundColor Yellow
        } catch {
            $failed += "SVC_HIS_Report"
            Write-Warning "Khong chay duoc duoi SVC_HIS_Report: $($_.Exception.Message)"
            Write-Warning "Can: SVC_HIS_Report co quyen log on + login SQL (Init_HIS_EMR_Schema muc 1c/4c). Hoac bo qua: -SkipReport."
        }
    }

    # 3. IT admin hợp lệ (1644 nhạy cảm + 4724) - chạy dưới danh tính IT_Admin01, không phải Administrator,
    #    để 1644 nhạy cảm mang đúng danh tính IT (ngoài whitelist SC1-V4), tách bạch với nhiễu/attacker.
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
            $failed += "IT_Admin01"
            Write-Warning "Khong chay duoc duoi IT_Admin01: $($_.Exception.Message)"
        }
    } else {
        Write-Host "`n[bo qua] IT admin (tai khoan chua co quyen reset)." -ForegroundColor DarkGray
    }

    # 4. Monitoring health-check hợp lệ dưới danh tính CLINIC\SVC_Monitoring: xin vé cho 2 SQL instance mỗi chu kỳ.
    #    Nền đa-SPN cho ngưỡng SC2-V3 (docs/METHODOLOGY.md mục 5). Không ghi ground truth.
    #    Vé tới :1433 và :1434 đều sinh FP cho SC2-V4 (cùng mục 5).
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
            $failed += "SVC_Monitoring"
            Write-Warning "Khong chay duoc duoi SVC_Monitoring: $($_.Exception.Message)"
        }
    } else {
        Write-Host "`n[bo qua] Monitoring health-check." -ForegroundColor DarkGray
    }
}
elseif ($machine -eq "SRV02") {
    # Backup đêm chạy tại máy chủ CSDL dưới admin hiện tại (33205 BACKUP, nối localhost).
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

if ($failed) {
    Write-Host "`n[LOI] Cac buoc khong chay duoc: $($failed -join ', '). Nen thieu nhieu hop le, sua roi soak lai tu dau, chua ghi moc baseline." -ForegroundColor Red
    exit 1
}
Write-Host "`n==== hoan tat soak nhieu tren $machine ====" -ForegroundColor Cyan
