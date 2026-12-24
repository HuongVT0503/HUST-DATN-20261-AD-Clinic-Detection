<#
.SYNOPSIS
    Invoke-MonitoringHealthCheck_4769.ps1 (chay duoi SVC_Monitoring)
    Nen hop le cho baseline SC2-V3: client giam sat health-check 2 SQL instance, moi chu ky xin ve TGS cho
    cac SPN MSSQLSvc :1433/:1434 (.NET native, khong tool ngoai). Moi SPN = 1 Event 4769 tren DC01.
.NOTES
    - Khong ghi ground_truth (la nen); cac 4769 nay phai duoi nguong SC2-V3 -> mau am tinh FP.
    - Chay duoi context SVC_Monitoring (TargetUserName = SVC_Monitoring); khong dung chung TargetUserName voi pha sweep SC2-2D.
    - Khop SC2-V4 (:1433=SVC_HIS_Database, :1434=SVC_HIS_Report) nen sinh FP cho V4 - FP co chu dich (xem sc2_v4...yml).
    - Lap luan N=max+1, vai tro seed_1/seed_2, union cua so 10m: docs/METHODOLOGY.md §5.
#>

param(
    # 2 SPN dich vu SQL ma monitoring kiem tra dinh ky (hop le). Giu <= 2 de nam duoi nguong sweep.
    [string[]]$Spns = @("MSSQLSvc/SRV02.clinic.local:1433", "MSSQLSvc/srv02.clinic.local:1434"),
    [int]$Cycles = 3,              # so lan health-check trong cung mot cua so V3 (dat co chu dich, xem GapSeconds)
    [int]$GapSeconds = 5,          # nhip ngan: cac chu ky nam gon trong 1 cua so 10m cua SC2-V3 -> value_count
                                   #   dem hop (union) ServiceName ca cua so = dau an SPN cua client giam sat.
                                   #   Tran = so SQL instance (2) nen tran distinct-SPN/cua so = 2 -> auto N=3.
    [int]$Seed = 1                 # seed_1 (hieu chinh) vs seed_2 (danh gia) -> chuoi ngau nhien khac nhau
)

$ErrorActionPreference = "SilentlyContinue"
Add-Type -AssemblyName System.IdentityModel

# -Seed: seed_1/seed_2 cho chuoi ngau nhien khac nhau (so chu ky, nhip, so instance kiem) -> N tune o seed_1 duoc kiem
#   tren lan rut doc lap seed_2. Tran so SPN rieng biet = so SQL instance monitoring kiem (tham so cau truc lab).
$rng = [System.Random]::new($Seed)
$Cycles = $Cycles + $rng.Next(0, 2)       # +0 hoac +1 chu ky tuy seed

Write-Host "[*] [nhieu hop le] SVC_Monitoring health-check SQL instance, $Cycles chu ky (Seed=$Seed)." -ForegroundColor Cyan
Write-Host "    (khong ghi ground_truth - day la nen, phai duoi nguong SC2-V3.)" -ForegroundColor DarkGray

for ($c = 1; $c -le $Cycles; $c++) {
    klist purge | Out-Null   # xoa ve cu de moi chu ky deu sinh TGS-REQ moi (4769)
    # Moi chu ky kiem 1..2 instance (ngau nhien theo seed). Luu y: vi cac chu ky nam gon trong 1 cua so 10m,
    # value_count dem hop qua ca cua so -> distinct-SPN/cua so hau nhu luon = 2 (ca hai instance bi cham it nhat 1 lan);
    # chi khi moi chu ky deu rut dung 1 SPN giong nhau (xac suat ~3% voi 3-4 chu ky) thi union=1 -> N=2 (truong hop hiem, ghi o METHODOLOGY muc 5).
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
