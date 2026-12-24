<#
.SYNOPSIS
    sharphound_setspn_default.ps1
    Kich ban 1A (DEFAULT / loud): do quet Active Directory bang CHU KY cong cu mac dinh
    de luat V1 (SC1-V1) bat trung. Day la "giai phap hien co" de so sanh.
.DESCRIPTION
    Cach 1 (mac dinh): setspn.exe -Q */* (native RSAT, khong tool ngoai) -> SC1-V1 bat chuoi nay.
    Cach 2 (tuy chon): SharpHound.exe - binary ngoai (GhostPack), khong co trong repo, tu dat vao C:\Tools.
.NOTES
    Lab co lap. MITRE: T1087.002, T1069.002, T1018.
    Provenance SC1-V1 va cach lay SharpHound: xem docs/PROVENANCE_detection_rules.md.
#>

$ErrorActionPreference = "SilentlyContinue"

$GtFile = "C:\ground_truth.csv"
if (-not (Test-Path $GtFile)) { "timestamp,scenario,phase" | Set-Content -Path $GtFile -Encoding UTF8 }

Write-Host "[*] [SC1-1A DEFAULT] Do quet AD bang chu ky mac dinh (muc tieu: V1 bat trung)." -ForegroundColor Cyan

# --- Chuan bi TRUOC moc START: cai RSAT neu thieu ---
# setspn.exe thuoc RSAT AD Tools. Add-WindowsCapability co the mat 30-60s (tai + cai), KHONG phai recon.
# Phai lam TRUOC khi ghi moc START, neu khong thoi gian cai se lot vao cua so ground truth SC1-1A (khong co su kien
# tan cong nao) -> lam lech interval gan nhan. Sau khi dam bao co setspn moi bat dau "dong ho" tan cong.
if (-not (Get-Command setspn.exe -ErrorAction SilentlyContinue)) {
    Write-Host "[i] WS01 chua co setspn.exe. Dang cai RSAT AD Tools (tinh nang san cua Windows, co the lau)..." -ForegroundColor Gray
    Add-WindowsCapability -Online -Name "Rsat.ActiveDirectory.DS-LDAP.Tools~~~~0.0.1.0" | Out-Null
}

# Ghi moc ground truth ra CSV de gan nhan .evtx (chi SAU khi RSAT da san sang).
"$(Get-Date -Format 'o'),SC1-1A,START" | Add-Content -Path $GtFile
Write-Host "    BAT DAU (ghi lai lam ground truth): $(Get-Date -Format 'o')" -ForegroundColor Yellow

# --- Cach 1 (mac dinh): setspn native ---
Write-Host "[1] setspn -Q */* (liet ke SPN toan rung) -> chu ky SC1-V1 bat." -ForegroundColor Gray
setspn.exe -T clinic.local -Q */* | Out-Null

# Liet ke them nhom dac quyen (T1069.002), khong phai chu ky V1 nhung tao them nhieu recon native
net group "Domain Admins" /domain | Out-Null

# --- Cach 2 (tuy chon): SharpHound.exe neu ban da tu dat vao C:\Tools (xem README.md) ---
$SharpHound = "C:\Tools\SharpHound.exe"
if (Test-Path $SharpHound) {
    Write-Host "[2] Phat hien SharpHound.exe -> chay thu thap BloodHound day du." -ForegroundColor Gray
    & $SharpHound --CollectionMethods All --Domain clinic.local --OutputDirectory C:\Tools | Out-Null
} else {
    Write-Host "[i] Khong co C:\Tools\SharpHound.exe -> bo qua, chi dua vao setspn (du cho SC1-V1)." -ForegroundColor Gray
}

"$(Get-Date -Format 'o'),SC1-1A,END" | Add-Content -Path $GtFile

Write-Host "    KET THUC: $(Get-Date -Format 'o')" -ForegroundColor Yellow
Write-Host "[+] [SC1-1A] Xong. Kiem tra WS01 -> Sysmon Event ID 1 co ban ghi setspn.exe (va SharpHound.exe neu chay)." -ForegroundColor Green
