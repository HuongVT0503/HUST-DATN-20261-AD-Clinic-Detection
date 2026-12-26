<#
.SYNOPSIS
    burst_adsi_fast_spn_enum.ps1
    Kich ban 1C (burst / high-frequency): do quet AD tan suat cao bang ADSI (.NET) co san
    trong PowerShell. Khong goi cong cu ngoai nen khong co chu ky tool -> vuot qua V1 (giong 1B).
    Nhung chay nhanh (80 truy van trong < 1 phut) nen vuot nguong tan suat cua SC1-V3 -> V3 bat.
.NOTES
    Lab co lap. MITRE: T1087.002, T1018, T1069.002. .NET native, khong tool ngoai.
    Bo doi voi 1B: 1B low-and-slow (duoi nguong -> V3 bo lot, chi V4 ngu canh bat); 1C fast-burst (tren nguong
    -> V3 bat theo tan suat). Cap 1B/1C cho thay ca hai mat cua nguong V3: diem mu low-and-slow va kha nang bat burst.
    Event 1644 chi sinh khi da nap Enable-LDAP-1644-Diagnostics.reg tren DC01.
    4104 ghi ca comment: khong viet ten cong cu tan cong trong file nay, neu khong EP-PS-4104 khop vi chu thich.
    Whitelist V4 neo vao danh tinh SVC_HIS_Sync (+ IP may tram HIS), khong neo vao chuoi filter (docs/PROVENANCE_detection_rules.md muc 5).
#>

param(
    [int]$QueryCount = 80,          # du lon de vuot nguong auto cua SC1-V3 (baseline HIS sync nen ~ chuc truy van/phut)
    [int]$MinDelayMs = 150,         # nhip nhanh (ms): 80 truy van trong khoang 12-40 giay
    [int]$MaxDelayMs = 500,
    [int]$Seed = 20225135           # seed_2 truyen -Seed 20260002 (guide muc 6)
)

$ErrorActionPreference = "Stop"    # truy van LDAP loi thi dung ngay, khong ghi ground truth
$rng = [System.Random]::new($Seed)

# Ghi moc ground truth ra CSV de gan nhan .evtx
$GtFile = "C:\ground_truth.csv"
if (-not (Test-Path $GtFile)) { "timestamp,scenario,phase" | Set-Content -Path $GtFile -Encoding UTF8 }
$start = Get-Date   # chi ghi vao file khi moi truy van da chay xong

Write-Host "[*] [SC1-1C BURST] Do quet ADSI tan suat cao (muc tieu: vuot V1 lan vuot nguong SC1-V3, sinh 1644)." -ForegroundColor Cyan
Write-Host "    bat dau: $(Get-Date -Format 'o')" -ForegroundColor Yellow

# Cung 5 bo loc nhu 1B, chay xoay vong. Bo loc operatingSystem chi V2 bat, V4 khong: 1/8 truy van o 1B, 16/80 (1/5) o 1C
# (docs/METHODOLOGY.md muc 6).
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
    $results = $searcher.FindAll()
    foreach ($r in $results) { }     # phai duyet ket qua thi LDAP search moi toi DC -> moi co 1644
    $results.Dispose()
    if ($i % 10 -eq 0) { Write-Host "[$i/$QueryCount] ... dang burst ADSI (1644)" -ForegroundColor Gray }

    # Do tre nho (burst) de vuot nguong tan suat cua V3 (nguoc voi 1B low-and-slow).
    Start-Sleep -Milliseconds $rng.Next($MinDelayMs, $MaxDelayMs)
}

$end = Get-Date
"$($start.ToString('o')),SC1-1C,START" | Add-Content -Path $GtFile
"$($end.ToString('o')),SC1-1C,END"     | Add-Content -Path $GtFile

Write-Host "    ket thuc: $(Get-Date -Format 'o')" -ForegroundColor Yellow
Write-Host "[+] [SC1-1C] Xong. Kiem tra DC01 -> Directory Service log -> Event ID 1644 (cum day trong < 1 phut)." -ForegroundColor Green
