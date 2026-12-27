<#
.SYNOPSIS
    sharphound_setspn_default.ps1
    Kich ban 1A (DEFAULT / loud): do quet Active Directory bang chu ky cong cu mac dinh
    de luat V1 (SC1-V1) bat.
.DESCRIPTION
    Cach 1 (mac dinh): setspn.exe -Q */* (native RSAT, khong tool ngoai) -> SC1-V1 bat chuoi nay.
    Cach 2 (tuy chon): SharpHound.exe - binary ngoai (SpecterOps), khong co trong repo, tu dat vao C:\Tools.
.NOTES
    Lab co lap. MITRE: T1087.002, T1069.002, T1018.
    Provenance SC1-V1 va cach lay SharpHound: xem docs/PROVENANCE_detection_rules.md.
#>

$ErrorActionPreference = "SilentlyContinue"

$GtFile = "C:\ground_truth.csv"
if (-not (Test-Path $GtFile)) { "timestamp,scenario,phase" | Set-Content -Path $GtFile -Encoding UTF8 }

Write-Host "[*] [SC1-1A DEFAULT] Do quet AD bang chu ky mac dinh (muc tieu: V1 bat trung)." -ForegroundColor Cyan

# --- Dieu kien tien quyet: setspn.exe (06_WS01_Stage2_InitWorkstation.ps1 da cai) ---
# Khong cai trong script nay: thoi gian cai se lot vao cua so ground truth SC1-1A. Thieu setspn thi dung, khong ghi moc.
if (-not (Get-Command setspn.exe -ErrorAction SilentlyContinue)) {
    throw "Khong tim thay setspn.exe tren WS01. Chay lai 06_WS01_Stage2_InitWorkstation.ps1 de cai RSAT AD DS tools truoc khi chay kich ban nay."
}

# Ghi moc ground truth ra CSV de gan nhan .evtx (chi sau khi da chac chan co setspn).
"$(Get-Date -Format 'o'),SC1-1A,START" | Add-Content -Path $GtFile
Write-Host "    bat dau (ghi lai lam ground truth): $(Get-Date -Format 'o')" -ForegroundColor Yellow

# --- Cach 1 (mac dinh): setspn native ---
Write-Host "[1] setspn -Q */* (liet ke SPN toan rung) -> chu ky SC1-V1 bat." -ForegroundColor Gray
setspn.exe -T clinic.local -Q */* | Out-Null

# Liet ke them nhom dac quyen (T1069.002), khong phai chu ky cua V1
net group "Domain Admins" /domain | Out-Null

# --- Cach 2 (tuy chon): SharpHound.exe neu ban da tu dat vao C:\Tools (docs/PROVENANCE_detection_rules.md muc 4) ---
$SharpHound = "C:\Tools\SharpHound.exe"
if (Test-Path $SharpHound) {
    Write-Host "[2] Phat hien SharpHound.exe -> chay thu thap BloodHound day du." -ForegroundColor Gray
    & $SharpHound --CollectionMethods All --Domain clinic.local --OutputDirectory C:\Tools | Out-Null
} else {
    Write-Host "[i] Khong co C:\Tools\SharpHound.exe -> bo qua, chi dua vao setspn (du cho SC1-V1)." -ForegroundColor Gray
}

"$(Get-Date -Format 'o'),SC1-1A,END" | Add-Content -Path $GtFile

Write-Host "    ket thuc: $(Get-Date -Format 'o')" -ForegroundColor Yellow
Write-Host "[+] [SC1-1A] Xong. Kiem tra WS01 -> Sysmon Event ID 1 co ban ghi setspn.exe (va SharpHound.exe neu chay)." -ForegroundColor Green
