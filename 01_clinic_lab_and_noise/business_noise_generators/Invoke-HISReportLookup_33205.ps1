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
$SqlConn = "tcp:$TargetServer,1433"

Write-Host "[*] SVC_HIS_Report tra cuu le ho so benh an (33205 SL hop le)$(if ($BurstMode) { ' - chu ky bao cao (burst)' })..." -ForegroundColor Cyan
Write-Host "    -> Windows auth toi tcp:$TargetServer,1433 duoi danh tinh tien trinh (phai la CLINIC\SVC_HIS_Report)." -ForegroundColor Gray

function Invoke-ReportLookup([string]$MaBenhAn) {
    # Đúng mẫu tra cứu một hồ sơ -> single_record_lookup = true -> SC3-V4 miễn trừ.
    $q = "SET NOCOUNT ON; SELECT MaBenhAn, HoTen, ChanDoanICD10 FROM HIS_ClinicDB.dbo.HoSoBenhAn WHERE MaBenhAn = '$MaBenhAn';"
    $null = sqlcmd -S $SqlConn -E -C -b -Q $q 2>&1
    return ($LASTEXITCODE -eq 0)
}

if ($BurstMode -and -not $PSBoundParameters.ContainsKey("LookupCount")) { $LookupCount = 40 }
for ($i = 1; $i -le $LookupCount; $i++) {
    $id = "BA2026_" + ("{0:D4}" -f ($rng.Next(1, $RecordMax + 1)))
    $ok = Invoke-ReportLookup $id
    if ($ok) { Write-Host "   Tra cuu le ho so $id (33205 SL hop le)." -ForegroundColor Green }
    # Nhịp thường: giãn cách rộng (rải rác trong ngày). Burst: giãn cách rất ngắn (dồn cụm báo cáo).
    if ($BurstMode) { Start-Sleep -Milliseconds $rng.Next(150, 500) }
    else            { Start-Sleep -Milliseconds $rng.Next(1500, 4000) }
}
Write-Host "[+] Xong $LookupCount tra cuu le hop le cua SVC_HIS_Report." -ForegroundColor Cyan
