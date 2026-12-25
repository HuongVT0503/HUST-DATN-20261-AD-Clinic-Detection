<#
.SYNOPSIS
    Invoke-ReportBurstCluster.ps1 - Ghi moc ket thuc baseline; voi -Drift (chi seed_2) chay them cum bao cao hop le.

.DESCRIPTION
    Chay sau khi nhieu nen da xong tren ca WS01 va SRV02, truoc khi tan cong:
      1. ghi dong BASELINE,MARK vao C:\ground_truth.csv (nguong V3 chi tinh tren su kien truoc moc nay)
      2. chi khi co -Drift: cho, chay cum tra cuu le duoi CLINIC\SVC_HIS_Report (ca kiem thu vuot nguong co chu dich).
      3. cho truoc khi tan cong.
    seed_1 (hieu chinh) khong chay cum; seed_2 (kiem chung) chay cum. Ly do: docs/METHODOLOGY.md muc 4 va 9.

.NOTES
    Chay tren WS01, bang CLINIC\Administrator (Run as administrator). SVC_HIS_Report phai co quyen log on + login
    SQL (Init_HIS_EMR_Schema muc 1c/4c). Xem AWS guide muc 6.1.
#>
param(
    [string]$GtFile       = "C:\ground_truth.csv",
    [int]$Seed            = 20225135,
    [int]$WaitSeconds     = 75,            # > 60s truoc va sau cum, tach moc/cum/tan cong ro rang
    [int]$BurstLookups    = 40,            # co cum, ly do: docs/METHODOLOGY.md muc 4
    [switch]$Drift                         # chi dung o seed_2
)

$ErrorActionPreference = "Continue"
$root = $PSScriptRoot

if ($env:COMPUTERNAME -ne "WS01") {
    Write-Warning "Script nay chay tren WS01 (SVC_HIS_Report -> SRV02 qua Kerberos). May hien tai: $env:COMPUTERNAME."
}

# 1. Ghi moc ket thuc baseline
if (-not (Test-Path $GtFile)) { "timestamp,scenario,phase" | Set-Content -Path $GtFile -Encoding UTF8 }
$markTs = (Get-Date).ToUniversalTime().ToString('o')
"$markTs,BASELINE,MARK" | Add-Content -Path $GtFile
Write-Host "[+] Da ghi moc ket thuc baseline: $markTs,BASELINE,MARK -> $GtFile" -ForegroundColor Cyan
Write-Host "    (Chi su kien truoc moc nay moi tinh vao baseline nguong V3.)" -ForegroundColor Gray

if ($Drift) {
# 2. Cho > 1 phut: tach ro moc baseline voi cum bao cao.
Write-Host "`n[*] Cho $WaitSeconds giay truoc khi chay cum bao cao..." -ForegroundColor White
Start-Sleep -Seconds $WaitSeconds

# 3. Chay cum bao cao duoi CLINIC\SVC_HIS_Report. Nhieu hop le nen khong ghi ground truth.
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
    if (Select-String -Path $burstLog -SimpleMatch "[LOI SQL]" -Quiet) { Write-Warning "Cum bao cao loi SQL, xem $burstLog." }
    Get-Content $burstLog | Select-Object -Last 1
    Write-Host "    Log: $burstLog" -ForegroundColor Gray
} catch {
    Write-Warning "Khong chay duoc cum bao cao duoi SVC_HIS_Report: $($_.Exception.Message)"
    Write-Warning "Can: SVC_HIS_Report co quyen log on + login SQL (Init_HIS_EMR_Schema muc 1c/4c)."
}
} else {
    Write-Host "`n[*] Khong co -Drift: bo qua cum bao cao (seed_1)." -ForegroundColor Gray
}

# 4. Cho > 1 phut truoc khi tan cong.
Write-Host "`n[*] Cho $WaitSeconds giay nua truoc khi chay tan cong (scenario_01/02/03)..." -ForegroundColor White
Start-Sleep -Seconds $WaitSeconds

Write-Host "`n[+] Xong moc baseline$(if ($Drift) { ' + cum bao cao' }). Gio moi chay cac script tan cong." -ForegroundColor Cyan
