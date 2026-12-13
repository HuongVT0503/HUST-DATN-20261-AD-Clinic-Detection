<#
.SYNOPSIS
    Invoke-HISXmlSync_QD130_QD4750.ps1
    Mô phỏng hoạt động định kỳ hợp lệ của phần mềm HIS:
    1. SVC_HIS_Sync nối SQL bằng WINDOWS AUTH (Kerberos) -> sinh vé 4769 AES (0x12) HỢP LỆ tới SPN MSSQLSvc/SRV02.clinic.local:1433, và tra cứu lẻ hồ sơ bệnh án (Event 33205)
    2. Cuối ngày: đọc bệnh án HÀNG LOẠT hợp lệ (báo cáo BHYT) + xuất XML BHYT hàng loạt qua \\SRV02\BenhAn$ (33205 SELECT cụm lớn + 5140/5145 cụm lớn)
    3. Truy vấn LDAP phòng ban hợp lệ, tần suất thấp (Event 1644 nền).
.NOTES
    - Nối SQL bằng Windows auth (sqlcmd -E qua tcp:FQDN). SVC_HIS_Sync xin vé AES 0x12 tới MSSQLSvc (cần Windows login, xem Init schema 1c).
      Vé này khớp whitelist SC2-V4 (TargetUserName=SVC_HIS_Sync, IpAddress=SRV02). Tấn công Kerberoast ép RC4 0x17 từ máy khác không khớp whitelist -> tách được hợp lệ/tấn công theo danh tính+IP
    - Chu kỳ "cuối ngày": đọc bệnh án hàng loạt + xuất XML hàng loạt. bulk hợp lệ để kiểm FP của SC3-V3 (ngưỡng bulk 33205 SELECT): phải phân biệt báo cáo cuối ngày hợp lệ với dump tấn công.
    - Thêm seed ngẫu nhiên (tái lập được): số hồ sơ tra cứu, thứ tự, jitter đều phát từ seed.

    THAM SỐ TỰ QUYẾT (không có src): số chu kỳ, số hồ sơ đọc cuối ngày,khoảng jitter. Nguồn phương pháp sinh nhiễu: GHOSTS (CMU/SEI-2018-TR-005).

    GIẢ ĐỊNH KỸ THUẬT: nối tcp:SRV02.clinic.local,1433 từ chính SRV02 vẫn xin vé qua KDC (DC01) nên
    4769 vẫn ghi ở DC01 Security. Kiểm lại bằng bước xác minh trong guide §6/§8 (thấy 4769 cho
    SVC_HIS_Sync -> MSSQLSvc, enc 0x12). Nếu không ra 4769, chạy nhiễu sync từ WS01 (đổi IP whitelist).
#>

param(
    [string]$TargetServer   = "SRV02.clinic.local",
    [string]$TargetServerIP = "172.31.10.22",
    [string]$DomainName     = "clinic.local",
    [int]$SyncCycles        = 15,
    [int]$Seed              = 20225135,   # seed co dinh -> noise tai lap duoc
    [switch]$EndOfDayRun                   # chu ky cuoi ngay: doc + xuat hang loat
)

$ErrorActionPreference = "SilentlyContinue"
$rng = [System.Random]::new($Seed)
Write-Host "[*] Khoi chay Bo sinh nhieu Dong bo XML BHYT (QD 130/4750) & Tra cuu HIS (Windows auth)..." -ForegroundColor Cyan
Write-Host "    -> Seed = $Seed (nhieu tai lap duoc). Ket noi Windows auth toi tcp:$TargetServer,1433." -ForegroundColor Gray

$SyncUser  = "SVC_HIS_Sync"
$SharePath = "\\$TargetServer\BenhAn$"

# Chuoi ket noi Windows auth, ep TCP + FQDN de dung Kerberos (sinh 4769 MSSQLSvc)
# -E = Trusted Connection (dung danh tinh Windows cua task = CLINIC\SVC_HIS_Sync)
$SqlConn = "tcp:$TargetServer,1433"

for ($cycle = 1; $cycle -le $SyncCycles; $cycle++) {
    Write-Host "`n--- [Chu ky dong bo HIS/BHYT $cycle / $SyncCycles] ---" -ForegroundColor Cyan

    # 1. Truy van LDAP le hop le (Event 1644 tan suat thap < nguong 50/p)
    $Searcher = [adsisearcher]"(&(objectCategory=person)(objectClass=user)(department=Khoa Kham Benh))"
    $Searcher.PageSize = 5
    $null = $Searcher.FindOne()
    Write-Host "   Da thuc hien 1 truy van LDAP hop le kiem tra danh muc Khoa Kham Benh (Event 1644)." -ForegroundColor Gray

    # 2. Tra cuu le 1 ho so benh an qua Windows auth (33205 SELECT hop le + 4769 MSSQLSvc 0x12)
    $RandomID = "BA2026_{0:D4}" -f ($rng.Next(1, 51))
    $SingleQuery = "SET NOCOUNT ON; SELECT MaBenhAn, HoTen, ChanDoanICD10, DaKySoTT13 FROM HIS_ClinicDB.dbo.HoSoBenhAn WHERE MaBenhAn = '$RandomID';"
    sqlcmd -S $SqlConn -E -Q $SingleQuery 2>$null | Out-Null
    Write-Host "   Tra cuu le 01 ho so benh an ($RandomID) qua Kerberos (Event 33205 + 4769 MSSQLSvc 0x12)." -ForegroundColor Green

    # 3. Dong bo XML BHYT (QD 130/4750) qua SMB Share (Event 5140/5145), chu ky vai phut
    if (Test-Path $SharePath) {
        $XmlFiles = Get-ChildItem -Path $SharePath -Filter "BHYT_QD130_*.xml" | Select-Object -First 2
        foreach ($file in $XmlFiles) { $null = Get-Content -Path $file.FullName -TotalCount 5 }
        $SyncLogFile = Join-Path $SharePath ("HIS_Sync_Heartbeat_{0:D2}.xml" -f ($cycle % 5))
        "<SYNC_STATUS><TIME>$(Get-Date -Format 'o')</TIME><ACCOUNT>$SyncUser</ACCOUNT><STANDARD>QD130_QD4750_BYT</STANDARD></SYNC_STATUS>" | Set-Content -Path $SyncLogFile -Encoding UTF8
        Write-Host "   Dong bo thanh cong tep XML BHYT qua SMB Share $SharePath (Event 5140/5145)." -ForegroundColor Green
    }

    Start-Sleep -Milliseconds $rng.Next(800, 2500)
}

# 4. CHU KY CUOI NGAY (B2 + B4): doc benh an hang loat + xuat XML hang loat HOP LE.
#    Nen bulk hop le nay de kiem FP cua SC3-V3 (nguong bulk 33205)
if ($EndOfDayRun) {
    Write-Host "`n=== [CHU KY CUOI NGAY] Bao cao BHYT: doc hang loat + xuat XML hang loat ===" -ForegroundColor Yellow

    # 4a. Doc hang loat hop le: ca ngay benh an de lap bao cao BHYT (33205 SELECT cum lon, HOP LE).
    #     So ho so doc = toan bo 50, mo phong tong hop cuoi ngay. Day la FP tiem tang cua SC3-V3.
    $BulkQuery = "SET NOCOUNT ON; SELECT MaBenhAn, MaTheBHYT, ChanDoanICD10, PhacDoDieuTri, DaKySoTT13 FROM HIS_ClinicDB.dbo.HoSoBenhAn ORDER BY NgayCapNhat;"
    sqlcmd -S $SqlConn -E -Q $BulkQuery 2>$null | Out-Null
    Write-Host "   Doc hang loat toan bo ho so lap bao cao BHYT cuoi ngay (33205 SELECT cum lon, HOP LE)." -ForegroundColor Green

    # 4b. Xuat XML BHYT hang loat ra share (5140/5145 cum lon, HOP LE).
    if (Test-Path $SharePath) {
        for ($f = 1; $f -le 20; $f++) {
            $OutFile = Join-Path $SharePath ("BHYT_QD130_EndOfDay_{0:D3}.xml" -f $f)
            "<HOSOBHYT><STT>$f</STT><TIME>$(Get-Date -Format 'o')</TIME><STANDARD>QD130_QD4750_BYT</STANDARD></HOSOBHYT>" | Set-Content -Path $OutFile -Encoding UTF8
        }
        Write-Host "   Xuat hang loat 20 tep XML BHYT cuoi ngay qua SMB Share (5140/5145 cum lon, HOP LE)." -ForegroundColor Green
    }
}

Write-Host "`n[+] Hoan tat mo phong luu luong dong bo HIS & XML BHYT (Windows auth)!" -ForegroundColor Cyan
