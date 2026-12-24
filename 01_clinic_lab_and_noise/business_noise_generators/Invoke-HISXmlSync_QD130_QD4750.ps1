<#
.SYNOPSIS
    Invoke-HISXmlSync_QD130_QD4750.ps1
    Mô phỏng hoạt động định kỳ hợp lệ của phần mềm HIS, chạy ở máy trạm WS01 ( SVC_HIS_Sync):
    1. Nối SQL trên SRV02 bằng WINDOWS AUTH qua mạng (tcp:FQDN,1433) -> KDC cấp vé AES (0x12) tới
       SPN MSSQLSvc/SRV02.clinic.local:1433 (4769 ServiceName = SVC_HIS_Database, TargetUserName = SVC_HIS_Sync@CLINIC.LOCAL, IP = WS01)
       , rồi tra cứu lẻ hồ sơ bệnh án (Event 33205)
    2. Cuối ngày: đồng bộ incremental các bệnh án cập nhật trong ngày (báo cáo BHYT, SELECT có WHERE theo NgayCapNhat) + xuất XML BHYT hàng loạt qua \\SRV02\BenhAn$ (33205 SELECT cụm lớn + 5140/5145 cụm lớn).
    3. Truy vấn LDAP phòng ban hợp lệ, tần suất thấp (Event 1644 nền)
    4. Khởi động (ca kiểm thử chủ động cho whitelist SC1-V4): truy vấn LDAP tìm tài khoản giữ SPN MSSQLSvc
       -> Event 1644 có servicePrincipalName từ danh tính SVC_HIS_Sync @ WS01 -> kỳ vọng True Negative.
       (Lý do neo whitelist theo danh tính: docs/METHODOLOGY.md mục 6.)
.NOTES
    - Vé 4769 hợp lệ này là traffic để đo FP của SC2 và kiểm whitelist SC2-V4 (neo danh tính SVC_HIS_Sync + IP máy trạm HIS).
    - Phải chạy từ máy khác SRV02. Chạy ngay trên SRV02 = loopback -> NTLM/shared memory, không có 4769.
    - Chu kỳ "cuối ngày" tạo nền SELECT hợp lệ chạy dưới SVC_HIS_Sync -> SC3-V4 loại theo danh tính (principal = SVC_HIS_Sync), không phải theo có/không có WHERE
    - Seed cố định: số hồ sơ tra cứu, thứ tự, jitter đều phát từ seed -> tái lập được
    - Yêu cầu: Windows login CLINIC\SVC_HIS_Sync trên SQL (Init_HIS_EMR_Schema.sql mục 1b/4b)
    Tham số tự quyết (không có nguồn chuẩn để trích): số chu kỳ, số hồ sơ đọc cuối ngày, khoảng jitter. Nguồn phương pháp sinh nhiễu: GHOSTS (CMU/SEI-2018-TR-005)
#>

param(
    [string]$TargetServer   = "SRV02.clinic.local",
    [string]$DomainName     = "clinic.local",
    [int]$SyncCycles        = 15,
    [int]$Seed              = 20225135,   # seed cố định -> noise tái lập được
    [switch]$EndOfDayRun                   # chu kỳ cuối ngày: đọc + xuất hàng loạt
)

$ErrorActionPreference = "SilentlyContinue"
$rng = [System.Random]::new($Seed)
Write-Host "[*] Khoi chay Bo sinh nhieu Dong bo XML BHYT (QD 130/4750) & Tra cuu HIS (Windows auth)..." -ForegroundColor Cyan
Write-Host "    -> Seed = $Seed (nhieu tai lap duoc). Ket noi Windows auth toi tcp:$TargetServer,1433." -ForegroundColor Gray

$SyncUser  = "SVC_HIS_Sync"
$SharePath = "\\$TargetServer\BenhAn$"

# Chuỗi kết nối Windows auth, ép TCP + FQDN để dùng Kerberos (sinh 4769 tới SVC_HIS_Database).
# -E = Trusted Connection (danh tính Windows của tiến trình = CLINIC\SVC_HIS_Sync).
$SqlConn = "tcp:$TargetServer,1433"

# -C: tin chứng chỉ tự ký của SQL Server trong lab. -b: lỗi SQL -> exit code khác 0.
function Invoke-HisQuery([string]$Query) {
    $out = sqlcmd -S $SqlConn -E -C -b -Q $Query 2>&1
    if ($LASTEXITCODE -eq 0) { return $true }
    Write-Host "   [LOI SQL] $($out | Out-String)" -ForegroundColor Red
    return $false
}

# 0. Khởi động: ca kiểm thử chủ động cho whitelist SC1-V4: truy vấn LDAP tìm tài khoản giữ SPN MSSQLSvc
#    (chạy dưới SVC_HIS_Sync @ WS01) -> 1644 có servicePrincipalName từ đúng danh tính+IP -> kỳ vọng True Negative.
#    Đây là ca kiểm thử chủ định đặt vào (client Kerberos thường tự ghép SPN, không cần LDAP) -> xem docs/METHODOLOGY.md mục 6.
# Lưu ý PowerShell: dùng ${TargetServer} vì "$TargetServer:1433" bị đọc như biến có scope/drive -> rỗng.
$spnSearcher = [adsisearcher]"(&(objectClass=user)(servicePrincipalName=MSSQLSvc/${TargetServer}:1433))"
$spnSearcher.PageSize = 1
$null = $spnSearcher.FindOne()
Write-Host "   [khoi dong] Ca kiem thu: truy van SPN MSSQLSvc/${TargetServer}:1433 (1644 nhay cam hop le, ky vong khop whitelist SC1-V4)." -ForegroundColor Gray

for ($cycle = 1; $cycle -le $SyncCycles; $cycle++) {
    Write-Host "`n--- [Chu ky dong bo HIS/BHYT $cycle / $SyncCycles] ---" -ForegroundColor Cyan

    # 1. Truy vấn LDAP lẻ hợp lệ (Event 1644 tần suất thấp < ngưỡng 50/p)
    $Searcher = [adsisearcher]"(&(objectCategory=person)(objectClass=user)(department=Khoa Kham Benh))"
    $Searcher.PageSize = 5
    $null = $Searcher.FindOne()
    Write-Host "   Da thuc hien 1 truy van LDAP hop le kiem tra danh muc Khoa Kham Benh (Event 1644)." -ForegroundColor Gray

    # 2. Tra cứu lẻ 1 hồ sơ bệnh án qua Windows auth (33205 SELECT hợp lệ + 4769 0x12 tới SVC_HIS_Database).
    # Artifact lab có chủ đích: purge cache Kerberos mỗi chu kỳ để mỗi lần nối SQL buộc KDC cấp 4769 mới (HIS thật cache vé).
    #   Mục đích: mật độ 4769 hợp lệ ổn định để đo FP SC2. Là nền đo-đạc, không phải hành vi HIS thật -> xem Threats docs/METHODOLOGY.md §8.
    klist purge 2>$null | Out-Null
    $RandomID = "BA2026_{0:D4}" -f ($rng.Next(1, 151))
    $SingleQuery = "SET NOCOUNT ON; SELECT MaBenhAn, HoTen, ChanDoanICD10, DaKySoTT13 FROM HIS_ClinicDB.dbo.HoSoBenhAn WHERE MaBenhAn = '$RandomID';"
    if (Invoke-HisQuery $SingleQuery) { Write-Host "   Tra cuu le 01 ho so benh an ($RandomID) qua Kerberos (Event 33205 + 4769 0x12 toi SVC_HIS_Database)." -ForegroundColor Green }

    # 3. Đồng bộ XML BHYT (QĐ 130/4750) qua SMB share (Event 5140/5145), chu kỳ vài phút
    if (Test-Path $SharePath) {
        $XmlFiles = Get-ChildItem -Path $SharePath -Filter "BHYT_QD130_*.xml" | Select-Object -First 2
        foreach ($file in $XmlFiles) { $null = Get-Content -Path $file.FullName -TotalCount 5 }
        $SyncLogFile = Join-Path $SharePath ("HIS_Sync_Heartbeat_{0:D2}.xml" -f ($cycle % 5))
        "<SYNC_STATUS><TIME>$(Get-Date -Format 'o')</TIME><ACCOUNT>$SyncUser</ACCOUNT><STANDARD>QD130_QD4750_BYT</STANDARD></SYNC_STATUS>" | Set-Content -Path $SyncLogFile -Encoding UTF8
        Write-Host "   Dong bo thanh cong tep XML BHYT qua SMB Share $SharePath (Event 5140/5145)." -ForegroundColor Green
    }

    Start-Sleep -Milliseconds $rng.Next(800, 2500)
}

# 4. Chu kỳ cuối ngày: 1 SELECT incremental + xuất XML hàng loạt hợp lệ.
#    Chỉ có 1 câu SELECT nên chỉ thêm 1 sự kiện 33205 (SQL Audit ghi theo câu lệnh, không theo số dòng). Vai trò: kiểm SC3-V4
#    miễn trừ theo danh tính SVC_HIS_Sync. Ngưỡng SC3-V3 chủ yếu do các câu tra cứu lẻ ở mục 2 quyết định.
if ($EndOfDayRun) {
    Write-Host "`n=== [chu ky cuoi ngay] Bao cao BHYT: doc hang loat + xuat XML hang loat ===" -ForegroundColor Yellow

    # 4a. Đồng bộ incremental cuối ngày: đọc các bệnh án cập nhật trong ngày để lập báo cáo BHYT (33205 SELECT có WHERE, hợp lệ).
    #     Truy vấn chạy dưới SVC_HIS_Sync -> SC3-V4 loại theo danh tính (principal = SVC_HIS_Sync), không xét mệnh đề WHERE.
    $BulkQuery = "SET NOCOUNT ON; SELECT MaBenhAn, MaTheBHYT, ChanDoanICD10, PhacDoDieuTri, DaKySoTT13 FROM HIS_ClinicDB.dbo.HoSoBenhAn WHERE NgayCapNhat >= CAST(CAST(GETDATE() AS date) AS datetime) ORDER BY NgayCapNhat;"
    if (Invoke-HisQuery $BulkQuery) { Write-Host "   Dong bo incremental cuoi ngay cac ho so cap nhat trong ngay (33205 SELECT co WHERE, hop le)." -ForegroundColor Green }

    # 4b. Xuất XML BHYT hàng loạt ra share (5140/5145 cụm lớn, hợp lệ).
    if (Test-Path $SharePath) {
        for ($f = 1; $f -le 20; $f++) {
            $OutFile = Join-Path $SharePath ("BHYT_QD130_EndOfDay_{0:D3}.xml" -f $f)
            "<HOSOBHYT><STT>$f</STT><TIME>$(Get-Date -Format 'o')</TIME><STANDARD>QD130_QD4750_BYT</STANDARD></HOSOBHYT>" | Set-Content -Path $OutFile -Encoding UTF8
        }
        Write-Host "   Xuat hang loat 20 tep XML BHYT cuoi ngay qua SMB Share (5140/5145 cum lon, hop le)." -ForegroundColor Green
    }
}

Write-Host "`n[+] Hoan tat mo phong luu luong dong bo HIS & XML BHYT (Windows auth)!" -ForegroundColor Cyan
