<#
.SYNOPSIS
    Invoke-MonitoringHealthCheck_4769.ps1 (chay duoi SVC_Monitoring)
    Nen hop le cua SC2-V3: moi chu ky xin ve TGS cho 2 SPN MSSQLSvc :1433/:1434 (.NET native). Moi SPN = 1 Event 4769 tren DC01.
.NOTES
    Khong ghi ground truth. Hai ve nay khop SC2-V4 nen sinh FP cho V4. Vai tro va cach chon N: docs/METHODOLOGY.md muc 5.
#>

param(
    # 2 SPN dich vu SQL ma monitoring kiem tra dinh ky.
    [string[]]$Spns = @("MSSQLSvc/SRV02.clinic.local:1433", "MSSQLSvc/srv02.clinic.local:1434"),
    [int]$Cycles = 3,              # so lan health-check
    [int]$GapSeconds = 5,          # cac chu ky nam gon trong 1 cua so 10m cua SC2-V3 (METHODOLOGY muc 5)
    [int]$Seed = 1                 # driver truyen seed cua dot chay
)

$ErrorActionPreference = "SilentlyContinue"
Add-Type -AssemblyName System.IdentityModel

$rng = [System.Random]::new($Seed)
$Cycles = $Cycles + $rng.Next(0, 2)       # +0 hoac +1 chu ky tuy seed

Write-Host "[*] [nhieu hop le] SVC_Monitoring health-check SQL instance, $Cycles chu ky (Seed=$Seed)." -ForegroundColor Cyan
Write-Host "    (khong ghi ground_truth - day la nen, phai duoi nguong SC2-V3.)" -ForegroundColor DarkGray

for ($c = 1; $c -le $Cycles; $c++) {
    klist purge | Out-Null   # xoa ve cu de moi chu ky deu sinh TGS-REQ moi (4769)
    # Moi chu ky kiem 1..2 instance ngau nhien theo seed
    $k = $rng.Next(1, $Spns.Count + 1)
    $cycleSpns = $Spns | Sort-Object { $rng.Next() } | Select-Object -First $k
    foreach ($spn in $cycleSpns) {
        try {
            $null = New-Object System.IdentityModel.Tokens.KerberosRequestorSecurityToken -ArgumentList $spn
            Write-Host "    [chu ky $c] + health-check $spn (xin ve TGS)" -ForegroundColor Gray
        } catch {
            Write-Host "    [chu ky $c] - khong xin duoc ve cho $spn (bo qua)" -ForegroundColor DarkGray
        }
    }
    if ($c -lt $Cycles) { Start-Sleep -Seconds ($GapSeconds + $rng.Next(0, 4)) }
}

Write-Host "[+] Xong. DC01 -> Security: 4769 cua SVC_Monitoring (nen hop le, duoi nguong sweep; so chu ky tuy Seed)." -ForegroundColor Green
