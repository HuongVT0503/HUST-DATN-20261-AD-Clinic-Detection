<#
.SYNOPSIS
    Invoke-SRV02BackupNoise_33205.ps1  (chạy trên SRV02)
    Mô phỏng backup CSDL đêm HỢP LỆ, có sự cố ngẫu nhiên: 1 lần backup thất bại (đường dẫn hỏng)
    rồi IT chạy lại thành công. Sinh Event 33205 (nhờ BACKUP_RESTORE_GROUP trong audit spec).
.DESCRIPTION
    VÌ SAO (quyển 3.3 - sự cố vận hành ngẫu nhiên):
    - Phòng khám thật backup CSDL bệnh án hằng đêm; thỉnh thoảng lỗi (ổ đầy, đường dẫn sai) rồi chạy lại. Nhiễu này làm bộ dữ liệu có sự cố thật, không sạch giả tạo.
    - Backup là thao tác admin hợp lệ trên SQL. 33205 BACKUP không nằm trong selection_tamper của
      SC3-V4 (chỉ bắt ALTER ROLE / STATE=OFF / DELETE / DROP / TRUNCATE), nên backup KHÔNG gây FP cho
      SC3-V4. Audit ghi mọi thao tác (nền 33205 lớn) trong khi luật V4 chỉ bắt đúng nhóm phá hoại ->
      minh họa nghịch lý base-rate và tính chọn lọc của luật.
.NOTES
    THAM SỐ TỰ QUYẾT (không có nguồn tham khảo cụ thể, tác giả tự chọn): số lần backup, có/không sự cố.
    YÊU CẦU: chạy trên SRV02, dưới tài khoản có quyền BACKUP DATABASE (vd SVC_HIS_Database hoặc admin).
    Thu muc backup: C:\SQLBackup (tao truoc). Audit spec phai co BACKUP_RESTORE_GROUP (Configure_SQL_Server_Audit_33205.sql muc 3).
#>

param(
    [string]$TargetServer = "SRV02.clinic.local",
    [string]$Database     = "HIS_ClinicDB",
    [string]$BackupDir    = "C:\SQLBackup",
    [switch]$WithIncident                      # bat: 1 lan backup loi roi chay lai
)

$ErrorActionPreference = "SilentlyContinue"
Write-Host "[*] Mo phong backup CSDL benh an dem (33205 BACKUP_RESTORE)..." -ForegroundColor Cyan

if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }
$SqlConn = "tcp:$TargetServer,1433"

# 1. Neu bat su co: backup vao duong dan HONG -> that bai (sinh 33205 BACKUP that bai + loi).
if ($WithIncident) {
    $BadPath = "Z:\KhongTonTai\his_fail.bak"
    $qFail = "BACKUP DATABASE [$Database] TO DISK = N'$BadPath' WITH INIT;"
    sqlcmd -S $SqlConn -E -C -Q $qFail 2>$null | Out-Null
    Write-Host "   [SU CO] Backup vao '$BadPath' THAT BAI (o/duong dan hong). IT se chay lai." -ForegroundColor Red
    Start-Sleep -Seconds 2
}

# 2. Backup thanh cong vao duong dan dung (33205 BACKUP hop le).
$OutBak = Join-Path $BackupDir ("{0}_{1:yyyyMMdd_HHmmss}.bak" -f $Database, (Get-Date))
$qOk = "BACKUP DATABASE [$Database] TO DISK = N'$OutBak' WITH INIT, STATS = 10;"
sqlcmd -S $SqlConn -E -C -Q $qOk 2>$null | Out-Null
Write-Host "   Backup thanh cong -> $OutBak (Event 33205 BACKUP hop le)." -ForegroundColor Green

Write-Host "`n[+] Hoan tat mo phong backup dem!" -ForegroundColor Cyan
