<#
.SYNOPSIS
    Invoke-ReportBurstCluster.ps1 - Ghi moc ket thuc baseline; voi -Drift thi chay cum bao cao hop le (dot bien the cua seed_2).

.DESCRIPTION
    Khong co -Drift (ca hai seed, sau khi nhieu nen xong tren WS01 va SRV02, truoc khi tan cong):
      ghi dong BASELINE,MARK vao C:\ground_truth.csv (nguong V3 chi tinh tren su kien truoc moc nay) roi cho.
    Co -Drift (chi seed_2, sau khi da xuat 9 .evtx chinh, guide muc 8.6a):
      chay cum tra cuu le duoi CLINIC\SVC_HIS_Report va ghi DRIFT,START / DRIFT,END vao C:\ground_truth_drift.csv.
      Day la nhieu hop le vuot nguong co chu dich, khong phai pha tan cong. Ly do tach rieng: docs/METHODOLOGY.md muc 11.

.NOTES
    Chay tren WS01, bang CLINIC\Administrator (Run as administrator). SVC_HIS_Report phai co quyen log on + login
    SQL (Init_HIS_EMR_Schema muc 1c/4c).
#>
param(
    [string]$GtFile       = "C:\ground_truth.csv",
    [string]$DriftGtFile  = "C:\ground_truth_drift.csv",
    [int]$Seed            = 20225135,
    [int]$WaitSeconds     = 75,            # > 60s, tach moc baseline voi pha tan cong dau tien
    [int]$BurstLookups    = 40,            # co cum, ly do: docs/METHODOLOGY.md muc 4
    [switch]$Drift                         # chi dung o dot bien the cua seed_2
)

$ErrorActionPreference = "Continue"
$root = $PSScriptRoot

if ($env:COMPUTERNAME -ne "WS01") {
    Write-Warning "Script nay chay tren WS01 (SVC_HIS_Report -> SRV02 qua Kerberos). May hien tai: $env:COMPUTERNAME."
}

if (-not $Drift) {
    if (-not (Test-Path $GtFile)) { "timestamp,scenario,phase" | Set-Content -Path $GtFile -Encoding UTF8 }
    $markTs = (Get-Date).ToUniversalTime().ToString('o')
    "$markTs,BASELINE,MARK" | Add-Content -Path $GtFile
    Write-Host "[+] Da ghi moc ket thuc baseline: $markTs,BASELINE,MARK -> $GtFile" -ForegroundColor Cyan
    Write-Host "    (Chi su kien truoc moc nay moi tinh vao baseline nguong V3.)" -ForegroundColor Gray
    Write-Host "`n[*] Cho $WaitSeconds giay truoc khi chay tan cong (scenario_01/02/03)..." -ForegroundColor White
    Start-Sleep -Seconds $WaitSeconds
    Write-Host "`n[+] Xong moc baseline. Gio moi chay cac script tan cong." -ForegroundColor Cyan
    return
}

$reportScript = Join-Path $root "Invoke-HISReportLookup_33205.ps1"
$secPassR = ConvertTo-SecureString "Password123!" -AsPlainText -Force
$credR    = New-Object System.Management.Automation.PSCredential("CLINIC\SVC_HIS_Report", $secPassR)
$burstLog = "C:\Users\Public\his_report_burst.log"
Write-Host "`n--- Cum bao cao (burst, $BurstLookups tra cuu le) duoi SVC_HIS_Report, WS01 -> SRV02 ---" -ForegroundColor White
if (-not (Test-Path $DriftGtFile)) { "timestamp,scenario,phase" | Set-Content -Path $DriftGtFile -Encoding UTF8 }
"$((Get-Date).ToUniversalTime().ToString('o')),DRIFT,START" | Add-Content -Path $DriftGtFile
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
"$((Get-Date).ToUniversalTime().ToString('o')),DRIFT,END" | Add-Content -Path $DriftGtFile
Write-Host "`n[+] Xong cum bao cao. Moc: $DriftGtFile" -ForegroundColor Cyan
