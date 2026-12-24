<#
.SYNOPSIS
    Invoke-SRV02BackupNoise_33205.ps1  (chạy trên SRV02)
    Mô phỏng backup CSDL đêm hợp lệ, có sự cố ngẫu nhiên: 1 lần backup thất bại (đường dẫn hỏng)
    rồi IT chạy lại thành công. Sinh Event 33205 (nhờ BACKUP_RESTORE_GROUP trong audit spec).
.DESCRIPTION
    Nhiễu nền: backup đêm hợp lệ, có sự cố ngẫu nhiên rồi chạy lại.
    33205 BACKUP không nằm trong selection_tamper của SC3-V4 (chỉ bắt ALTER ROLE/STATE=OFF/DELETE/DROP/TRUNCATE)
    nên backup không gây FP cho SC3-V4 -> minh họa base-rate và tính chọn lọc của luật.
.NOTES
    Tham số tự quyết (tác giả chọn): số lần backup, có/không sự cố.
    Yêu cầu: chạy trên SRV02, dưới tài khoản có quyền BACKUP DATABASE (ví dụ SVC_HIS_Database hoặc admin).
    Thư mục backup: C:\SQLBackup (tạo trước). Audit spec phải có BACKUP_RESTORE_GROUP (Configure_SQL_Server_Audit_33205.sql mục 3).
#>

param(
    [string]$TargetServer = "localhost",         # nối cục bộ, không đi qua Kerberos
    [string]$Database     = "HIS_ClinicDB",
    [string]$BackupDir    = "C:\SQLBackup",
    [switch]$WithIncident,                     # bật: 1 lần backup lỗi rồi chạy lại
    [int]$Seed = 1                             # seed_1 vs seed_2 -> số backup phụ khác nhau (biến thiên nền 33205 chung)
)

$ErrorActionPreference = "SilentlyContinue"
# -Seed biến thiên số lần backup phụ -> nền 33205 BACKUP (base-rate) khác nhau giữa seed_1/seed_2.
# 33205 do BACKUP thuộc BACKUP_RESTORE_GROUP (không phải action_id='SL' trên HoSoBenhAn) nên không là đầu vào SC3-V3;
#   ý nghĩa: tạo nền 33205 lớn minh họa base-rate fallacy. Chi tiết base-rate: docs/METHODOLOGY.md.
$rng = [System.Random]::new($Seed)
$ExtraBackups = $rng.Next(0, 3)               # 0..2 backup phụ, tùy seed
Write-Host "[*] Mo phong backup CSDL benh an dem (33205 BACKUP_RESTORE), Seed=$Seed, +$ExtraBackups backup phu..." -ForegroundColor Cyan

if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }
$SqlConn = $TargetServer

# 1. Nếu bật sự cố: backup vào đường dẫn hỏng -> thất bại (sinh 33205 BACKUP thất bại + lỗi).
if ($WithIncident) {
    $BadPath = "Z:\KhongTonTai\his_fail.bak"
    $qFail = "BACKUP DATABASE [$Database] TO DISK = N'$BadPath' WITH INIT;"
    sqlcmd -S $SqlConn -E -C -Q $qFail 2>$null | Out-Null
    Write-Host "   [su co] Backup vao '$BadPath' that bai (o/duong dan hong). IT se chay lai." -ForegroundColor Red
    Start-Sleep -Seconds 2
}

# 2. Backup thành công vào đường dẫn đúng (33205 BACKUP hợp lệ).
$OutBak = Join-Path $BackupDir ("{0}_{1:yyyyMMdd_HHmmss}.bak" -f $Database, (Get-Date))
$qOk = "BACKUP DATABASE [$Database] TO DISK = N'$OutBak' WITH INIT, STATS = 10;"
sqlcmd -S $SqlConn -E -C -b -Q $qOk 2>$null | Out-Null
if ($LASTEXITCODE -eq 0) { Write-Host "   Backup thanh cong -> $OutBak (Event 33205 BACKUP hop le)." -ForegroundColor Green }
else { Write-Warning "Backup loi (sqlcmd exit $LASTEXITCODE). Kiem quyen ghi $BackupDir cua tai khoan dich vu SQL." }

# 3. Backup phụ ad-hoc (số lượng tùy Seed) -> nền 33205 biến thiên giữa các seed.
for ($i = 1; $i -le $ExtraBackups; $i++) {
    Start-Sleep -Seconds $rng.Next(1, 5)
    $OutExtra = Join-Path $BackupDir ("{0}_adhoc{1}_{2:yyyyMMdd_HHmmss}.bak" -f $Database, $i, (Get-Date))
    sqlcmd -S $SqlConn -E -C -Q "BACKUP DATABASE [$Database] TO DISK = N'$OutExtra' WITH INIT, STATS = 10;" 2>$null | Out-Null
    Write-Host "   [phu $i/$ExtraBackups] Backup -> $OutExtra (33205 hop le)." -ForegroundColor DarkGreen
}

Write-Host "`n[+] Hoan tat mo phong backup dem!" -ForegroundColor Cyan
