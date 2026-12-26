<#
.SYNOPSIS
    evasion_adsi_low_and_slow_spn.ps1
    Kich ban 1B (evasion): do quet AD "low and slow" bang ADSI (.NET) co san
    trong PowerShell. Khong goi cong cu ngoai nen vuot qua V1. Sinh Event ID
    1644 tren DC01 (Directory Service log), khong sinh chu ky tool.
.NOTES
    Lab co lap. MITRE: T1087.002, T1018, T1069.002. Lam bang .NET native, khong tool ngoai.
    Event 1644 chi sinh khi da nap Enable-LDAP-1644-Diagnostics.reg tren DC01.
    4104 ghi ca comment: khong viet ten cong cu tan cong trong file nay, neu khong EP-PS-4104 khop vi chu thich.
    Whitelist V4 neo vao danh tinh SVC_HIS_Sync (+ IP may tram HIS), khong neo vao chuoi filter (docs/PROVENANCE_detection_rules.md muc 5).
#>

param(
    [int]$QueryCount = 8,
    [int]$MinDelaySeconds = 20,
    [int]$MaxDelaySeconds = 60,
    [int]$Seed = 20225135            # seed_2 truyen -Seed 20260002 (guide muc 6)
)

$ErrorActionPreference = "Stop"    # truy van LDAP loi thi dung ngay, khong ghi ground truth
$rng = [System.Random]::new($Seed)

# Ghi moc ground truth ra CSV de gan nhan .evtx
$GtFile = "C:\ground_truth.csv"
if (-not (Test-Path $GtFile)) { "timestamp,scenario,phase" | Set-Content -Path $GtFile -Encoding UTF8 }
$start = Get-Date   # chi ghi vao file khi moi truy van da chay xong

Write-Host "[*] [SC1-1B EVASION] Do quet ADSI low-and-slow (muc tieu: vuot qua V1, sinh 1644)." -ForegroundColor Cyan
Write-Host "    bat dau: $(Get-Date -Format 'o')" -ForegroundColor Yellow

# Cac bo loc LDAP nhay cam: tim SPN dich vu, tai khoan admin, mat khau de lo trong Description.
$Filters = @(
    "(&(objectCategory=user)(servicePrincipalName=*MSSQL*))",   # tim tai khoan SQL co SPN -> Kerberoast
    "(&(objectCategory=user)(servicePrincipalName=*))",         # moi tai khoan co SPN
    "(&(objectCategory=user)(adminCount=1))",                   # tai khoan duoc AdminSDHolder bao ve
    "(&(objectCategory=user)(description=*Pass*))",             # lab khong plant pass (xem discard.md) nhung van sinh 1644 cho V4 bat (recon binh thuong cua ke tan cong)
    "(&(objectCategory=computer)(operatingSystem=*Server*))"    # tim may chu; V2 bat, V4 khong (docs/METHODOLOGY.md muc 6)
)

for ($i = 1; $i -le $QueryCount; $i++) {
    $filter = $Filters[($i - 1) % $Filters.Count]
    $searcher = [adsisearcher]$filter
    $searcher.PageSize  = 1          # tra ve it, cham, giong truy van le hop le
    $searcher.SizeLimit = 5
    # FindAll() chua gui truy van; phai duyet ket qua thi LDAP search moi toi DC -> moi co 1644.
    # Dung foreach, khong dung .Count: PowerShell nuot loi khi doc thuoc tinh nen khong biet truy van hong.
    $results = $searcher.FindAll()
    $n = 0; foreach ($r in $results) { $n++ }
    $results.Dispose()
    Write-Host "[$i/$QueryCount] Truy van ADSI: $filter -> $n ket qua" -ForegroundColor Gray

    # Do tre lon (low and slow) de nam duoi nguong N cua SC1-V3 (N tinh tu baseline)
    if ($i -lt $QueryCount) { Start-Sleep -Seconds $rng.Next($MinDelaySeconds, $MaxDelaySeconds) }   # khong cho sau truy van cuoi de moc END sat truy van
}

$end = Get-Date
"$($start.ToString('o')),SC1-1B,START" | Add-Content -Path $GtFile
"$($end.ToString('o')),SC1-1B,END"     | Add-Content -Path $GtFile

Write-Host "    ket thuc: $(Get-Date -Format 'o')" -ForegroundColor Yellow
Write-Host "[+] [SC1-1B] Xong. Kiem tra DC01 -> Directory Service log -> Event ID 1644." -ForegroundColor Green
