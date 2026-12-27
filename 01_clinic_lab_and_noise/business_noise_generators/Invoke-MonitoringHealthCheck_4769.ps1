<#
.SYNOPSIS
    Invoke-MonitoringHealthCheck_4769.ps1 (chay duoi SVC_Monitoring)
    Nen hop le cho baseline SC2-V3: client giam sat health-check 2 SQL instance, moi chu ky xin ve TGS cho
    cac SPN MSSQLSvc :1433/:1434 (.NET native, khong tool ngoai). Moi SPN = 1 Event 4769 tren DC01.
.NOTES
    - Khong ghi ground_truth (la nen); cac 4769 nay phai duoi nguong SC2-V3 -> mau am tinh FP.
    - Chay duoi context SVC_Monitoring (TargetUserName = SVC_Monitoring); khong dung chung TargetUserName voi pha sweep SC2-2D.
    - Khop SC2-V4 (:1433=SVC_HIS_Database, :1434=SVC_HIS_Report) nen sinh FP cho V4 (nhieu hop le chua khai bao trong whitelist, xem METHODOLOGY muc 5).
    - Lap luan N=max+1, vai tro seed_1/seed_2, union cua so 10m: docs/METHODOLOGY.md muc 5.
#>

param(
    # 2 SPN dich vu SQL ma monitoring kiem tra dinh ky (hop le). Giu <= 2 de nam duoi nguong sweep.
    [string[]]$Spns = @("MSSQLSvc/SRV02.clinic.local:1433", "MSSQLSvc/srv02.clinic.local:1434"),
    [int]$Cycles = 3,              # so lan health-check trong cung mot cua so V3 (dat co chu dich, xem GapSeconds)
    [int]$GapSeconds = 5,          # cac chu ky nam gon trong 1 cua so 10m cua SC2-V3 (METHODOLOGY muc 5)
    [int]$Seed = 1                 # seed_1 (hieu chinh) vs seed_2 (kiem tra lap lai) -> chuoi ngau nhien khac nhau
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
