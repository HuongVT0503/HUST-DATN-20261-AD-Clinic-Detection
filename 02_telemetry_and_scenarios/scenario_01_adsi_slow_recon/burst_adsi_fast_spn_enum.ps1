<#
.SYNOPSIS
    burst_adsi_fast_spn_enum.ps1
    Kich ban 1C (BURST / high-frequency): do quet AD TAN SUAT CAO bang [adsisearcher] .NET tich hop san
    trong PowerShell. KHONG dung SharpHound/setspn nen KHONG co chu ky tool -> VUOT QUA V1 (giong 1B).
    Nhung chay NHANH (80 truy van trong < 1 phut) nen VUOT NGUONG tan suat cua SC1-V3 -> V3 bat.
.NOTES
    Lab co lap. MITRE: T1087.002, T1018, T1069.002. .NET native, khong tool ngoai.
    Bo doi voi 1B: 1B low-and-slow (DUOI nguong -> V3 BO LOT, chi V4 ngu canh bat); 1C fast-burst (TREN nguong
    -> V3 BAT theo tan suat). Cap 1B/1C cho thay ca HAI mat cua nguong V3: diem mu low-and-slow va kha nang bat burst.
    Event 1644 chi sinh khi da nap Enable-LDAP-1644-Diagnostics.reg tren DC01.
    Whitelist V4 neo vao danh tinh SVC_HIS_Sync (+ IP may tram HIS), khong neo vao chuoi filter (xem README.md).
#>

param(
    [int]$QueryCount = 80,          # du lon de vuot nguong auto cua SC1-V3 (baseline HIS sync nen ~ chuc truy van/phut)
    [int]$MinDelayMs = 150,         # nhip nhanh (ms): 80 truy van ~ 15-45s -> >> 50 truy van/phut
    [int]$MaxDelayMs = 500
)

$ErrorActionPreference = "SilentlyContinue"

# Ghi moc ground truth ra CSV de gan nhan .evtx
$GtFile = "C:\ground_truth.csv"
if (-not (Test-Path $GtFile)) { "timestamp,scenario,phase" | Set-Content -Path $GtFile -Encoding UTF8 }
"$(Get-Date -Format 'o'),SC1-1C,START" | Add-Content -Path $GtFile

Write-Host "[*] [SC1-1C BURST] Do quet ADSI tan suat cao (muc tieu: vuot V1 LAN vuot nguong SC1-V3, sinh 1644)." -ForegroundColor Cyan
Write-Host "    BAT DAU: $(Get-Date -Format 'o')" -ForegroundColor Yellow

# Cung bo loc nhay cam nhu 1B (tim SPN dich vu, tai khoan admin, may chu) -> khop selection_sensitive cua V2/V4.
$Filters = @(
    "(&(objectCategory=user)(servicePrincipalName=*MSSQL*))",
    "(&(objectCategory=user)(servicePrincipalName=*))",
    "(&(objectCategory=user)(adminCount=1))",
    "(&(objectCategory=user)(description=*Pass*))",
    "(&(objectCategory=computer)(operatingSystem=*Server*))"
)

for ($i = 1; $i -le $QueryCount; $i++) {
    $filter = $Filters[($i - 1) % $Filters.Count]
    $searcher = [adsisearcher]$filter
    $searcher.PageSize  = 1
    $searcher.SizeLimit = 5
    $results = $searcher.FindAll()   # phai doc ket qua thi LDAP search moi toi DC -> moi co 1644
    $n = $results.Count
    $results.Dispose()
    if ($i % 10 -eq 0) { Write-Host "[$i/$QueryCount] ... dang burst ADSI (1644)" -ForegroundColor Gray }

    # Do tre NHO (burst) de VUOT nguong tan suat cua V3 (nguoc voi 1B low-and-slow).
    Start-Sleep -Milliseconds (Get-Random -Minimum $MinDelayMs -Maximum $MaxDelayMs)
}

"$(Get-Date -Format 'o'),SC1-1C,END" | Add-Content -Path $GtFile

Write-Host "    KET THUC: $(Get-Date -Format 'o')" -ForegroundColor Yellow
Write-Host "[+] [SC1-1C] Xong. Kiem tra DC01 -> Directory Service log -> Event ID 1644 (cum day trong < 1 phut)." -ForegroundColor Green
