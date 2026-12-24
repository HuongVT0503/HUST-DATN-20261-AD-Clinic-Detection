<#
.SYNOPSIS
    Invoke-HISXmlSync_QD130_QD4750.ps1
    Mô phỏng hoạt động định kỳ hợp lệ của phần mềm HIS, chạy ở máy trạm WS01 ( SVC_HIS_Sync):
    1. Nối SQL trên SRV02 bằng WINDOWS AUTH qua mạng (tcp:FQDN,1433) -> KDC cấp vé AES (0x12) tới
       SPN MSSQLSvc/SRV02.clinic.local:1433 (4769 ServiceName = SVC_HIS_Database, TargetUserName = SVC_HIS_Sync@CLINIC.LOCAL, IP = WS01)
       , rồi tra cứu lẻ hồ sơ bệnh án (Event 33205)
    2. Cuối ngày: đồng bộ incremental các bệnh án CẬP NHẬT TRONG NGÀY (báo cáo BHYT, SELECT có WHERE theo NgayCapNhat) + xuất XML BHYT hàng loạt qua \\SRV02\BenhAn$ (33205 SELECT cụm lớn + 5140/5145 cụm lớn).
    3. Truy vấn LDAP phòng ban hợp lệ, tần suất thấp (Event 1644 nền)
    4. Khởi động (CA KIỂM THỬ chủ động cho whitelist SC1-V4): truy vấn LDAP tìm tài khoản giữ SPN MSSQLSvc
       của SQL service -> Event 1644 CÓ servicePrincipalName (thuộc tính nhạy cảm) từ danh tính SVC_HIS_Sync @ WS01
       -> kỳ vọng KHỚP whitelist SC1-V4 (filter_his_identity_source) = True Negative. Mục đích: cho khối whitelist
       có đầu vào kích hoạt. CHƯA chạy lại lab -> chờ số thực nghiệm, không khẳng định "đã chứng minh".
.NOTES
    - Vé 4769 hợp lệ này là traffic để đo FP của SC2 và kiểm whitelist SC2-V4 (neo danh tính SVC_HIS_Sync + IP máy trạm HIS). Kerberoast từ cùng WS01 nhưng bằng tài khoản khác thì không
      khớp whitelist -> tách hợp lệ/tấn công theo danh tính do KDC xác thực, không theo enc-type.
    - Phải chạy từ máy KHÁC SRV02. Chạy ngay trên SRV02 = loopback -> NTLM/shared memory, không có 4769.
    - Chu kỳ "cuối ngày" tạo nền SELECT hợp lệ CHẠY DƯỚI SVC_HIS_Sync -> SC3-V4 loại theo DANH TÍNH (principal = SVC_HIS_Sync), không phải theo có/không có WHERE
    - Seed cố định: số hồ sơ tra cứu, thứ tự, jitter đều phát từ seed -> tái lập được
    - Yêu cầu: Windows login CLINIC\SVC_HIS_Sync trên SQL (Init_HIS_EMR_Schema.sql mục 1b/4b)
    THAM SỐ TỰ QUYẾT (không có src): số chu kỳ, số hồ sơ đọc cuối ngày, khoảng jitter. Nguồn phương pháp sinh nhiễu: GHOSTS (CMU/SEI-2018-TR-005)
#>

param(
    [string]$TargetServer   = "SRV02.clinic.local",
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

# Chuoi ket noi Windows auth, ep TCP + FQDN de dung Kerberos (sinh 4769 toi SVC_HIS_Database).
# -E = Trusted Connection (danh tinh Windows cua tien trinh = CLINIC\SVC_HIS_Sync).
$SqlConn = "tcp:$TargetServer,1433"

# -C: tin chung chi tu ky cua SQL Server trong lab. -b: loi SQL -> exit code khac 0.
function Invoke-HisQuery([string]$Query) {
    $out = sqlcmd -S $SqlConn -E -C -b -Q $Query 2>&1
    if ($LASTEXITCODE -eq 0) { return $true }
    Write-Host "   [LOI SQL] $($out | Out-String)" -ForegroundColor Red
    return $false
}

# 0. [KHOI DONG] CA KIEM THU CHU DONG cho whitelist SC1-V4: truy van LDAP tim tai khoan giu SPN MSSQLSvc cua
#    SQL service (vd cong cu kiem ke/soat cau hinh HIS). Chay duoi SVC_HIS_Sync @ WS01 -> sinh 1644 CO
#    servicePrincipalName (khop selection_sensitive) tu dung danh tinh+IP whitelist -> ky vong True Negative.
#    MUC DICH: dua mot ban ghi 1644 nhay cam HOP LE vao de khoi whitelist filter_his_identity_source co dau vao
#    kich hoat (khong con la nhanh khong bao gio chay). CHUA chay lai lab -> con la cho-cho so thuc nghiem; dung
#    noi "da chung minh". LUU Y: client Kerberos thuong tu ghep SPN tu ten may roi xin ve, KHONG can LDAP tim SPN,
#    nen day la ca kiem thu chu dinh dat vao, khong phai nghiep vu HIS dien hinh.
# PS gotcha: dung ${TargetServer} vi "$TargetServer:1433" se bi doc nhu bien co scope/drive -> rong.
$spnSearcher = [adsisearcher]"(&(objectClass=user)(servicePrincipalName=MSSQLSvc/${TargetServer}:1433))"
$spnSearcher.PageSize = 1
$null = $spnSearcher.FindOne()
Write-Host "   [khoi dong] Ca kiem thu: truy van SPN MSSQLSvc/${TargetServer}:1433 (1644 nhay cam HOP LE, ky vong khop whitelist SC1-V4)." -ForegroundColor Gray

for ($cycle = 1; $cycle -le $SyncCycles; $cycle++) {
    Write-Host "`n--- [Chu ky dong bo HIS/BHYT $cycle / $SyncCycles] ---" -ForegroundColor Cyan

    # 1. Truy van LDAP le hop le (Event 1644 tan suat thap < nguong 50/p)
    $Searcher = [adsisearcher]"(&(objectCategory=person)(objectClass=user)(department=Khoa Kham Benh))"
    $Searcher.PageSize = 5
    $null = $Searcher.FindOne()
    Write-Host "   Da thuc hien 1 truy van LDAP hop le kiem tra danh muc Khoa Kham Benh (Event 1644)." -ForegroundColor Gray

    # 2. Tra cuu le 1 ho so benh an qua Windows auth (33205 SELECT hop le + 4769 0x12 toi SVC_HIS_Database).
    # ARTIFACT LAB CO CHU DICH: purge cache Kerberos moi chu ky de lan ket noi SQL duoi day BUOC KDC cap 4769 MOI.
    #   HIS that cache ve nen 80 chu ky chi ~1 ve 4769 -> nen SC2 (dem 4769/whitelist) mat co so; purge/chu ky cho
    #   mat do 4769 hop le on dinh de do FP SC2-V2 va kiem whitelist SC2-V4. Day la nen do-dac, KHONG phai hanh vi
    #   HIS that -> ghi ro trong GIOI_HAN (cung nhom voi "nen thoi gian"). Chi xoa cache cua chinh tien trinh nay.
    klist purge 2>$null | Out-Null
    $RandomID = "BA2026_{0:D4}" -f ($rng.Next(1, 151))
    $SingleQuery = "SET NOCOUNT ON; SELECT MaBenhAn, HoTen, ChanDoanICD10, DaKySoTT13 FROM HIS_ClinicDB.dbo.HoSoBenhAn WHERE MaBenhAn = '$RandomID';"
    if (Invoke-HisQuery $SingleQuery) { Write-Host "   Tra cuu le 01 ho so benh an ($RandomID) qua Kerberos (Event 33205 + 4769 0x12 toi SVC_HIS_Database)." -ForegroundColor Green }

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

# 4. CHU KY CUOI NGAY: doc benh an hang loat + xuat XML hang loat HOP LE.
#    Nen bulk hop le nay de kiem FP cua SC3-V3 (nguong bulk 33205). Khong chay moi chu ky, chi cuoi ngay.
if ($EndOfDayRun) {
    Write-Host "`n=== [CHU KY CUOI NGAY] Bao cao BHYT: doc hang loat + xuat XML hang loat ===" -ForegroundColor Yellow

    # 4a. Dong bo incremental cuoi ngay: doc cac benh an CAP NHAT TRONG NGAY de lap bao cao BHYT (33205 SELECT co WHERE, HOP LE).
    #     Truy van chay duoi SVC_HIS_Sync -> SC3-V4 loai theo DANH TINH (principal = SVC_HIS_Sync), KHONG dua vao co/khong co WHERE.
    #     (WHERE theo ngay chi de giong nghiep vu that; neu principal khac SVC_HIS_Sync thi du co WHERE 1=1 van bi SC3-V4 bat.)
    $BulkQuery = "SET NOCOUNT ON; SELECT MaBenhAn, MaTheBHYT, ChanDoanICD10, PhacDoDieuTri, DaKySoTT13 FROM HIS_ClinicDB.dbo.HoSoBenhAn WHERE NgayCapNhat >= CAST(CAST(GETDATE() AS date) AS datetime) ORDER BY NgayCapNhat;"
    if (Invoke-HisQuery $BulkQuery) { Write-Host "   Dong bo incremental cuoi ngay cac ho so cap nhat trong ngay (33205 SELECT co WHERE, HOP LE)." -ForegroundColor Green }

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
