<#
.SYNOPSIS
    variant_whitelisted_account_other_spn.ps1  (SC2-VAR-SPN, chỉ dùng ở đợt biến thể của seed_2, guide §8.6a)
    Tài khoản SVC_HIS_Report bị chiếm, xin 1 vé TGS tới SVC_PACS_Imaging.
    Mục đích: SC2-V4 miễn trừ SVC_HIS_Report chỉ với vé tới SVC_HIS_Database, nên vé này phải bị báo.
.NOTES
    Lab cô lập. MITRE T1558.003. Chạy trên WS01 dưới CLINIC\SVC_HIS_Report.
    Chỉ ghi ground truth khi xin được vé. END = START + Stopwatch (lý do: variant_lowslow_single_ticket_0x12.ps1).
#>
param(
    [string]$Spn    = "HTTP/pacs.clinic.local",
    [string]$GtFile = "C:\ground_truth_drift.csv"
)

$start = Get-Date
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$ErrorActionPreference = "Stop"

if ($env:USERNAME -ne "SVC_HIS_Report") { throw "Phai chay duoi CLINIC\SVC_HIS_Report, dang la $env:USERNAME. Khong ghi ground truth." }
Add-Type -AssemblyName System.IdentityModel

klist purge | Out-Null   # vé cũ còn trong cache thì không có 4769 mới
try {
    $token = New-Object System.IdentityModel.Tokens.KerberosRequestorSecurityToken -ArgumentList $Spn
}
catch {
    throw "Khong xin duoc ve toi $Spn, khong ghi ground truth. Loi: $($_.Exception.Message)"
}
$sw.Stop()
$end = $start.AddTicks($sw.Elapsed.Ticks)

"$($start.ToString('o')),SC2-VAR-SPN,START" | Add-Content -Path $GtFile
"$($end.ToString('o')),SC2-VAR-SPN,END"     | Add-Content -Path $GtFile
Write-Host "[+] [SC2-VAR-SPN] Xong. DC01: 1 Event 4769 co ServiceName = SVC_PACS_Imaging, TargetUserName = SVC_HIS_Report@..." -ForegroundColor Green
