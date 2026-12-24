<#
.SYNOPSIS
    Invoke-HISReportLookup_33205.ps1 - Nhiễu hợp lệ: dịch vụ báo cáo SVC_HIS_Report tra cứu từng hồ sơ bệnh án.

.DESCRIPTION
    Mỗi câu SELECT ... WHERE MaBenhAn = '...' sinh 1 Event 33205 (action_id = SL). Không ghi ground truth.
    - Mặc định: tra cứu rải rác, thuộc baseline (Invoke-ClinicNoiseSoak.ps1 gọi).
    - -BurstMode: dồn một cụm tra cứu, chạy sau mốc baseline, chỉ ở seed_2 (Invoke-ReportBurstCluster.ps1 -Drift gọi).
    Vai trò với SC3-V3/V4: docs/METHODOLOGY.md mục 9.

.NOTES
    Chạy dưới danh tính CLINIC\SVC_HIS_Report (Windows auth). Login và quyền đọc: Init_HIS_EMR_Schema.sql mục 1c/4c.
#>
param(
    [string]$TargetServer = "SRV02.clinic.local",
    [int]$LookupCount     = 12,            # số tra cứu lẻ mỗi lần chạy; -BurstMode không truyền thì dùng 40
    [int]$RecordMax       = 150,           # BA2026_0001..BA2026_0150 (khớp dữ liệu Init_HIS_EMR_Schema)
    [int]$Seed            = 20225135,      # seed cố định -> nhiễu tái lập
    [switch]$BurstMode                      # chu kỳ báo cáo: dồn một cụm tra cứu lẻ
)

$ErrorActionPreference = "SilentlyContinue"
$rng = [System.Random]::new($Seed + ($(if ($BurstMode) { 777 } else { 0 })))
# Một kết nối dùng lại cho cả lượt chạy: nhịp truy vấn chỉ còn phụ thuộc Start-Sleep, không cộng thời gian mở sqlcmd.exe.
$SqlConn = New-Object System.Data.SqlClient.SqlConnection "Server=tcp:$TargetServer,1433;Integrated Security=SSPI;TrustServerCertificate=True;Connect Timeout=15"

Write-Host "[*] SVC_HIS_Report tra cuu le ho so benh an (33205 SL hop le)$(if ($BurstMode) { ' - chu ky bao cao (burst)' })..." -ForegroundColor Cyan
Write-Host "    -> Windows auth toi tcp:$TargetServer,1433 duoi danh tinh tien trinh (phai la CLINIC\SVC_HIS_Report)." -ForegroundColor Gray

function Invoke-ReportLookup([string]$MaBenhAn) {
    # Đúng mẫu tra cứu một hồ sơ -> single_record_lookup = true -> SC3-V4 miễn trừ.
    $q = "SET NOCOUNT ON; SELECT MaBenhAn, HoTen, ChanDoanICD10 FROM HIS_ClinicDB.dbo.HoSoBenhAn WHERE MaBenhAn = '$MaBenhAn';"
    try {
        $cmd = $SqlConn.CreateCommand(); $cmd.CommandText = $q
        $rd = $cmd.ExecuteReader(); while ($rd.Read()) { }; $rd.Close()
        return $true
    } catch {
        Write-Host "   [LOI SQL] $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

if ($BurstMode -and -not $PSBoundParameters.ContainsKey("LookupCount")) { $LookupCount = 40 }
try { $SqlConn.Open() } catch { Write-Host "   [LOI SQL] Khong mo duoc ket noi: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
$okCount = 0; $sw = [Diagnostics.Stopwatch]::StartNew()
for ($i = 1; $i -le $LookupCount; $i++) {
    $id = "BA2026_" + ("{0:D4}" -f ($rng.Next(1, $RecordMax + 1)))
    $ok = Invoke-ReportLookup $id
    if ($ok) { $okCount++; Write-Host "   Tra cuu le ho so $id (33205 SL hop le)." -ForegroundColor Green }
    # Nhịp thường: giãn cách rộng (rải rác trong ngày). Burst: giãn cách rất ngắn (dồn cụm báo cáo).
    if ($BurstMode) { Start-Sleep -Milliseconds $rng.Next(150, 500) }
    else            { Start-Sleep -Milliseconds $rng.Next(1500, 4000) }
}
$SqlConn.Close()
Write-Host "[+] Xong $okCount/$LookupCount tra cuu le hop le cua SVC_HIS_Report trong $([Math]::Round($sw.Elapsed.TotalSeconds, 1)) giay." -ForegroundColor Cyan
