<#
.SYNOPSIS
    Invoke-HISReportLookup_33205.ps1 - Nhiễu HỢP LỆ: dịch vụ báo cáo SVC_HIS_Report tra cứu LẺ từng hồ sơ bệnh án.

.DESCRIPTION
    Mô phỏng dịch vụ báo cáo/thống kê HIS (SVC_HIS_Report) tra cứu LẺ từng hồ sơ (SELECT ... WHERE MaBenhAn='BA2026_000x').
    Mỗi câu = 1 Event 33205 (action_id = SL) dưới server_principal_name = CLINIC\SVC_HIS_Report. Đây là NHIỄU HỢP LỆ
    (không phải tấn công) nên KHÔNG ghi ground truth.

    Vai trò cho SC3-V3 vs SC3-V4 (xem docs/METHODOLOGY.md §5, §9; PROVENANCE §2):
    - Nhịp thường: tra cứu lẻ rải rác -> baseline cho SC3-V3 (ngưỡng auto).
    - Chu kỳ BÁO CÁO (-BurstMode): một CỤM tra cứu lẻ dồn trong thời gian ngắn, CÓ THỂ vượt ngưỡng SC3-V3 ->
      SC3-V3 báo FP (chỉ đếm số lượng, không phân biệt hợp lệ). SC3-V4 MIỄN TRỪ theo DANH TÍNH + hình dạng tra cứu lẻ
      (filter_lookup_single) nên KHÔNG FP -> minh họa V4 chính xác hơn V3.
    - Nếu chính SVC_HIS_Report BỊ CHIẾM lặp tra cứu lẻ hàng loạt (pha tấn công P4C, có ghi ground truth) thì V4 bỏ qua,
      chỉ SC3-V3 bắt -> V3 bù recall. V4 vẫn bắt nếu SVC_HIS_Report ĐỌC RỘNG (không phải tra cứu lẻ).

    YÊU CẦU: chạy DƯỚI danh tính CLINIC\SVC_HIS_Report (Windows auth). Login + db_datareader đặt ở
    Init_HIS_EMR_Schema.sql (mục 1c/4c). Điều phối bởi Invoke-ClinicNoiseSoak.ps1.

.NOTES
    Lab cô lập. KHÔNG sinh CCCD/BHYT/họ tên literal (chỉ tra theo MaBenhAn). 33205 action_id=SL, object_name=HoSoBenhAn.
#>
param(
    [string]$TargetServer = "SRV02.clinic.local",
    [int]$LookupCount     = 12,            # so tra cuu le NHIP THUONG moi lan chay
    [int]$RecordMax       = 150,           # BA2026_0001..BA2026_0150 (khop du lieu Init_HIS_EMR_Schema)
    [int]$Seed            = 20225135,      # seed co dinh -> nhieu tai lap
    [switch]$BurstMode                      # chu ky bao cao: don mot cum tra cuu le (co the vuot nguong SC3-V3)
)

$ErrorActionPreference = "SilentlyContinue"
$rng = [System.Random]::new($Seed + ($(if ($BurstMode) { 777 } else { 0 })))
$SqlConn = "tcp:$TargetServer,1433"

Write-Host "[*] SVC_HIS_Report tra cuu le ho so benh an (33205 SL hop le)$(if ($BurstMode) { ' - CHU KY BAO CAO (burst)' })..." -ForegroundColor Cyan
Write-Host "    -> Windows auth toi tcp:$TargetServer,1433 duoi danh tinh tien trinh (phai la CLINIC\SVC_HIS_Report)." -ForegroundColor Gray

function Invoke-ReportLookup([string]$MaBenhAn) {
    # Tra cuu LE 1 ho so hop le: co dau '=' giua MaBenhAn va 'BA...' -> khop ngoai le filter_lookup_single cua SC3-V4.
    $q = "SET NOCOUNT ON; SELECT MaBenhAn, HoTen, ChanDoanICD10 FROM HIS_ClinicDB.dbo.HoSoBenhAn WHERE MaBenhAn = '$MaBenhAn';"
    $null = sqlcmd -S $SqlConn -E -C -b -Q $q 2>&1
    return ($LASTEXITCODE -eq 0)
}

$count = if ($BurstMode) { [Math]::Max($LookupCount, 40) } else { $LookupCount }   # burst: cum lon hon de co the cham nguong
for ($i = 1; $i -le $count; $i++) {
    $id = "BA2026_" + ("{0:D4}" -f ($rng.Next(1, $RecordMax + 1)))
    $ok = Invoke-ReportLookup $id
    if ($ok) { Write-Host "   Tra cuu le ho so $id (33205 SL hop le)." -ForegroundColor Green }
    # Nhip thuong: gian cach rong (rai rac trong ngay). Burst: gian cach rat ngan (d01 cum bao cao).
    if ($BurstMode) { Start-Sleep -Milliseconds $rng.Next(150, 500) }
    else            { Start-Sleep -Milliseconds $rng.Next(1500, 4000) }
}
Write-Host "[+] Xong $count tra cuu le hop le cua SVC_HIS_Report." -ForegroundColor Cyan
