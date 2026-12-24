<#
.SYNOPSIS
    Invoke-ReportBurstCluster.ps1 - Ghi MOC ket thuc baseline roi chay CUM BAO CAO (burst) TACH khoi baseline.

.DESCRIPTION
    Cum bao cao (mot cum tra cuu le hop le don trong thoi gian ngan cua SVC_HIS_Report) da duoc TACH ra NGOAI
    baseline, theo quyet dinh "tach cum bao cao khoi baseline". Thu tu BAT BUOC:

        soak (nhieu nen, da xong tren CA WS01 lan SRV02)
          -> [script nay] ghi moc BASELINE,MARK vao C:\ground_truth.csv
          -> cho > 1 phut
          -> chay cum bao cao (Invoke-HISReportLookup_33205.ps1 -BurstMode) duoi CLINIC\SVC_HIS_Report
          -> cho > 1 phut
          -> MOI chay tan cong (scenario_01/02/03)

    Vi sao tach: label_alerts_from_ground_truth.py tinh nguong V3 (--threshold auto / --sweep) CHI tren su kien
    TRUOC moc BASELINE,MARK. Neu cum nam trong soak (truoc moc) thi nguong auto = max baseline + 1 se tu dong cao
    hon cum -> V3 khong bao gio FP o cum -> khong the minh hoa V3 kem chinh xac hon V4. Dat cum SAU moc thi:
      - Neu cum vuot nguong -> SC3-V3 bao FP (that), SC3-V4 mien tru theo danh tinh (filter_lookup_single) -> 0 FP.
      - Neu cum KHONG vuot nguong -> SC3-V3 van 0 FP; bao cao ket qua dung nhu vay, KHONG khang dinh truoc.
    Co cum (LookupCount/burst) phai CHOT TRUOC khi chay, KHONG chinh lai sau khi xem ket qua.

    Moc BASELINE,MARK KHONG phai pha tan cong: build_intervals bo qua, chi dung de cat baseline.

.NOTES
    Chay TREN WS01, bang CLINIC\Administrator (Run as administrator). SVC_HIS_Report phai co quyen log on + login
    SQL (Init_HIS_EMR_Schema muc 1c/4c). Xem REPLAY_RUNBOOK.md §6 va AWS guide §7.
#>
param(
    [string]$GtFile       = "C:\ground_truth.csv",
    [int]$Seed            = 20225135,
    [int]$WaitSeconds     = 75,            # > 60s truoc va sau cum, tach moc/cum/tan cong ro rang
    [int]$BurstLookups    = 40             # co cum CHOT TRUOC khi chay (khong chinh sau khi xem ket qua)
)

$ErrorActionPreference = "Continue"
$root = $PSScriptRoot

if ($env:COMPUTERNAME -ne "WS01") {
    Write-Warning "Script nay chay tren WS01 (SVC_HIS_Report -> SRV02 qua Kerberos). May hien tai: $env:COMPUTERNAME."
}

# 1. Ghi MOC ket thuc baseline. Phai chay SAU khi soak da xong tren ca WS01 lan SRV02.
if (-not (Test-Path $GtFile)) { "timestamp,scenario,phase" | Set-Content -Path $GtFile -Encoding UTF8 }
$markTs = (Get-Date).ToUniversalTime().ToString('o')
"$markTs,BASELINE,MARK" | Add-Content -Path $GtFile
Write-Host "[+] Da ghi moc ket thuc baseline: $markTs,BASELINE,MARK -> $GtFile" -ForegroundColor Cyan
Write-Host "    (Moi su kien TRUOC moc nay moi tinh vao baseline nguong V3.)" -ForegroundColor Gray

# 2. Cho > 1 phut: tach ro moc baseline voi cum bao cao.
Write-Host "`n[*] Cho $WaitSeconds giay truoc khi chay cum bao cao..." -ForegroundColor White
Start-Sleep -Seconds $WaitSeconds

# 3. Chay CUM BAO CAO (burst) duoi CLINIC\SVC_HIS_Report. KHONG ghi ground truth (nhieu hop le).
$reportScript = Join-Path $root "Invoke-HISReportLookup_33205.ps1"
$secPassR = ConvertTo-SecureString "Password123!" -AsPlainText -Force
$credR    = New-Object System.Management.Automation.PSCredential("CLINIC\SVC_HIS_Report", $secPassR)
$burstLog = "C:\Users\Public\his_report_burst.log"
Write-Host "`n--- Cum bao cao (burst, $BurstLookups tra cuu le) duoi SVC_HIS_Report, WS01 -> SRV02 ---" -ForegroundColor White
try {
    $argListR = @("-NoProfile","-ExecutionPolicy","Bypass","-File","`"$reportScript`"",
                  "-Seed","$($Seed + 7)","-LookupCount","$BurstLookups","-BurstMode")
    Start-Process powershell.exe -Credential $credR -WorkingDirectory $root -WindowStyle Hidden -Wait `
        -ArgumentList $argListR -RedirectStandardOutput $burstLog -ErrorAction Stop
    Write-Host "    Xong. Log: $burstLog" -ForegroundColor Gray
} catch {
    Write-Warning "Khong chay duoc cum bao cao duoi SVC_HIS_Report: $($_.Exception.Message)"
    Write-Warning "Can: SVC_HIS_Report co quyen log on + login SQL (Init_HIS_EMR_Schema muc 1c/4c)."
}

# 4. Cho > 1 phut truoc khi tan cong.
Write-Host "`n[*] Cho $WaitSeconds giay nua truoc khi chay tan cong (scenario_01/02/03)..." -ForegroundColor White
Start-Sleep -Seconds $WaitSeconds

Write-Host "`n[+] Xong moc baseline + cum bao cao. Gio moi chay cac script tan cong." -ForegroundColor Cyan
