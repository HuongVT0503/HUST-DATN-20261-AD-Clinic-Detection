<#
.SYNOPSIS
    variant_service_account_abuse.ps1  (chỉ dùng ở đợt biến thể của seed_2, guide §8.6a)
    Hai ca lạm dụng tài khoản dịch vụ HIS bị chiếm, mỗi ca một câu SQL gửi từ WS01:
      -Case UPDATE   : SVC_HIS_Database sửa bệnh án đã ký. Ground truth SC3-VAR-UPDATE. Dự kiến SC3-V4 báo (action_id UP).
      -Case SYNCREAD : SVC_HIS_Sync đọc cả bảng. Ground truth SC3-VAR-SYNCREAD. Dự kiến SC3-V4 không báo (điểm mù, METHODOLOGY mục 10).
.NOTES
    Lab cô lập. MITRE T1565.001 (UPDATE), T1005 (SYNCREAD). Không cần sysadmin: SVC_HIS_Database có db_datawriter và chỉ bị DENY DELETE,
    SVC_HIS_Sync có db_datareader (Init_HIS_EMR_Schema.sql mục 4).
    UPDATE đổi BacSiDieuTri, không đổi cột chẩn đoán hay phác đồ, để log không có giá trị lâm sàng.
    Chỉ ghi ground truth khi câu lệnh chạy thành công (sqlcmd -b).
#>
param(
    [Parameter(Mandatory = $true)][ValidateSet("UPDATE", "SYNCREAD")][string]$Case,
    [string]$TargetServer = "SRV02.clinic.local",
    [string]$GtFile       = "C:\ground_truth_drift.csv"
)

$ErrorActionPreference = "Stop"
if ($Case -eq "UPDATE") {
    $account = "SVC_HIS_Database"
    $query   = "UPDATE HIS_ClinicDB.dbo.HoSoBenhAn SET BacSiDieuTri = 'CLINIC\BS_BacSi001' WHERE DaKySoTT13 = 1;"
} else {
    $account = "SVC_HIS_Sync"
    $query   = "SELECT * FROM HIS_ClinicDB.dbo.HoSoBenhAn;"
}
if ($env:USERNAME -ne $account) { throw "Ca $Case phai chay duoi CLINIC\$account, dang la $env:USERNAME. Khong ghi ground truth." }

$start = Get-Date
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$out = sqlcmd -S "tcp:$TargetServer,1433" -E -C -b -Q $query
if ($LASTEXITCODE -ne 0) { throw "Cau lenh loi, khong ghi ground truth. $($out | Out-String)" }
$sw.Stop()
$end = $start.AddTicks($sw.Elapsed.Ticks)

"$($start.ToString('o')),SC3-VAR-$Case,START" | Add-Content -Path $GtFile
"$($end.ToString('o')),SC3-VAR-$Case,END"     | Add-Content -Path $GtFile
$out | Select-Object -Last 1        # dòng "(150 rows affected)"
Write-Host "[+] [SC3-VAR-$Case] Xong duoi CLINIC\$account." -ForegroundColor Green
