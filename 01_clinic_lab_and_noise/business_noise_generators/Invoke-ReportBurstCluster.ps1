<#
.SYNOPSIS
    Invoke-ReportBurstCluster.ps1 - Ghi moc ket thuc baseline roi chay cum bao cao hop le.

.DESCRIPTION
    Chay sau khi nhieu nen da xong tren ca WS01 va SRV02, truoc khi tan cong:
      1. ghi dong BASELINE,MARK vao C:\ground_truth.csv (nguong V3 chi tinh tren su kien truoc moc nay)
      2. cho, chay cum tra cuu le hop le duoi CLINIC\SVC_HIS_Report, cho tiep.
    Cum nam sau moc nen khong lam tang nguong V3. Ly do va cach chon co cum: docs/METHODOLOGY.md muc 4 va 9.

.NOTES
    Chay tren WS01, bang CLINIC\Administrator (Run as administrator). SVC_HIS_Report phai co quyen log on + login
    SQL (Init_HIS_EMR_Schema muc 1c/4c). Xem AWS guide §6.5.
#>
param(
    [string]$GtFile       = "C:\ground_truth.csv",
    [int]$Seed            = 20225135,
    [int]$WaitSeconds     = 75,            # > 60s truoc va sau cum, tach moc/cum/tan cong ro rang
    [int]$BurstLookups    = 40             # co cum, chot truoc khi chay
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
    Write-Host "    Xong. Log: $burstLog" -ForegroundColor Gray
} catch {
    Write-Warning "Khong chay duoc cum bao cao duoi SVC_HIS_Report: $($_.Exception.Message)"
    Write-Warning "Can: SVC_HIS_Report co quyen log on + login SQL (Init_HIS_EMR_Schema muc 1c/4c)."
}

# 4. Cho > 1 phut truoc khi tan cong.
Write-Host "`n[*] Cho $WaitSeconds giay nua truoc khi chay tan cong (scenario_01/02/03)..." -ForegroundColor White
Start-Sleep -Seconds $WaitSeconds

Write-Host "`n[+] Xong moc baseline + cum bao cao. Gio moi chay cac script tan cong." -ForegroundColor Cyan
