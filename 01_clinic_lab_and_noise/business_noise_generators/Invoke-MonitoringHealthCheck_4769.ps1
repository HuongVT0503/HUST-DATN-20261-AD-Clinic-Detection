<#
.SYNOPSIS
    Invoke-MonitoringHealthCheck_4769.ps1  (chay DUOI tai khoan SVC_Monitoring)
    Nhieu HOP LE: mot client giam sat (SVC_Monitoring) dinh ky health-check 2 SQL instance
    -> moi chu ky xin ve TGS cho 2 SPN RIENG BIET (MSSQLSvc :1433 va :1434).
.DESCRIPTION
    VI SAO CO NHIEU NAY (lam baseline SC2-V3 co nghia):
    - Thuc te phong kham co cong cu monitoring (vd Zabbix/SCOM/health-check script) dinh ky kiem tra
      nhieu dich vu. Mot client hop le xin ve cho >1 SPN la binh thuong.
    - Nho co client da-SPN HOP LE nay, baseline SC2-V3 (value_count theo ServiceName, group-by TargetUserName)
      co nen cham TRAN = so SQL instance monitoring kiem -> `--threshold auto` seed_1 ra N = max nen + 1.
    - -Seed sinh REALIZATION khac nhau giua seed_1/seed_2 (so chu ky, nhip, so instance moi chu ky), nen:
      + FP=0 tren CHINH nen seed_1 la hien nhien theo dinh nghia (N = max nen + 1), khong chung minh gi;
      + Bang chung "tach bach" o seed_2 dung N cua seed_1 tren mot LAN RUT DOC LAP: nen giam sat duoi N, sweep (nhieu SPN) vuot N.
      TRAN so SPN rieng biet cua nen (= so SQL instance) la tham so CAU TRUC cua lab; -Seed chi bien thien realization duoi tran do,
      KHONG bien no thanh hang so co dinh moi lan chay (tra loi phan bien "2<3<4 luon dung").
    - CANH BAO: pha nay xin ve :1433 (ServiceName = SVC_HIS_Database) nen KHOP SC2-V4 -> sinh FP cho V4 (xem README scenario_02 + falsepositives trong sc2_v4...yml).
    - Day la NEN (benign), KHONG ghi marker vao ground_truth.csv. Cac 4769 nay phai bi luat V3 BO QUA
      (duoi nguong) va la mau am de tinh FP.
.NOTES
    Ky thuat: .NET KerberosRequestorSecurityToken xin ve TGS cho tung SPN (native, khong can tool ngoai).
    Moi SPN sinh 1 Event 4769 tren DC01 (ServiceName = tai khoan dich vu, TargetUserName = SVC_Monitoring).
    YEU CAU: chay DUOI context SVC_Monitoring (vd scheduled task) de TargetUserName = SVC_Monitoring.
    THAM SO TU QUYET (khong co nguon tham khao cu the, tac gia tu chon): so chu ky, nhip giua cac chu ky. Mac dinh mo phong vai lan health-check.
    KHONG dung chung TargetUserName voi tai khoan chay pha tan cong sweep (SC2-2D), de 2 nhom tach bach.
#>

param(
    # 2 SPN dich vu SQL ma monitoring kiem tra dinh ky (hop le). Giu <= 2 de nam DUOI nguong sweep.
    [string[]]$Spns = @("MSSQLSvc/SRV02.clinic.local:1433", "MSSQLSvc/srv02.clinic.local:1434"),
    [int]$Cycles = 3,              # so lan health-check (moi lan cach nhau > cua so V3 cang tot)
    [int]$GapSeconds = 5,          # nhip giua cac chu ky
    [int]$Seed = 1                 # seed_1 (hieu chinh) vs seed_2 (danh gia) -> REALIZATION KHAC NHAU
)

$ErrorActionPreference = "SilentlyContinue"
Add-Type -AssemblyName System.IdentityModel

# -Seed: seed_1 va seed_2 sinh REALIZATION khac nhau (so chu ky, nhip, so instance kiem moi chu ky) tu cung tien trinh nen.
#   Nho the N tune o seed_1 duoc KIEM TRA tren mot lan rut doc lap (seed_2), khong phai chay lai cung hang so 2<3<4.
#   TRAN so SPN rieng biet cua nen = so SQL instance monitoring kiem (tham so CAU TRUC cua lab); -Seed bien thien
#   realization DUOI tran do: moi chu ky kiem 1 hoac 2 instance (ngau nhien theo seed), thu tu va nhip cung doi.
$rng = [System.Random]::new($Seed)
$Cycles = $Cycles + $rng.Next(0, 2)       # +0 hoac +1 chu ky tuy seed

Write-Host "[*] [NHIEU HOP LE] SVC_Monitoring health-check SQL instance, $Cycles chu ky (Seed=$Seed)." -ForegroundColor Cyan
Write-Host "    (KHONG ghi ground_truth - day la nen, phai duoi nguong SC2-V3.)" -ForegroundColor DarkGray

for ($c = 1; $c -le $Cycles; $c++) {
    klist purge | Out-Null   # xoa ve cu de moi chu ky deu sinh TGS-REQ moi (4769)
    # Moi chu ky kiem 1..N instance (ngau nhien theo seed), thu tu xao tron -> realization bien thien giua cac seed.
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

Write-Host "[+] Xong. DC01 -> Security: 4769 cua SVC_Monitoring (nen hop le, duoi nguong sweep; realization tuy Seed)." -ForegroundColor Green
