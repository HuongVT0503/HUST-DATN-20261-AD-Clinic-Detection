<#
.SYNOPSIS
    Invoke-ITAdminActivity_1644_4724.ps1
    Mô phỏng hoạt động quản trị HỢP LỆ của IT phòng khám (2-3 người kiêm nhiệm):
    1. Truy vấn LDAP thuộc tính NHẠY CẢM hợp lệ (rà SPN, adminCount) để kiểm kê, vá bảo mật.
       -> Sinh Event 1644 có servicePrincipalName/adminCount trong SearchFilter.
    2. Reset mật khẩu cho nhân viên quên mật khẩu (-> Event 4724 trên DC).
.DESCRIPTION
    VÌ SAO QUAN TRỌNG:
    - 1644 nhạy cảm từ IT_Admin KHỚP điều kiện bắt của SC1-V4 (selection_sensitive) nhưng KHÔNG khớp
      whitelist (whitelist chỉ neo danh tính SVC_HIS_Sync + IP máy trạm HIS) -> FP CÒN LẠI có
      chủ đích: chứng minh whitelist neo danh tính không tự động nuốt mọi hoạt động quản trị, kể cả khi
      IT chạy từ chính máy trạm HIS. Phòng khám tự quyết có thêm tài khoản IT vào filter hay không
      (đúng như falsepositives ghi trong luật, và UC02).
    - Trả lời câu "nguồn trong whitelist bị chiếm / IT dùng chính công cụ recon thì sao": luật V4 vẫn
      cảnh báo khi hoạt động nhạy cảm đến từ danh tính/IP ngoài whitelist, kể cả IT hợp lệ. Đây là
      đánh đổi Precision-Recall có chủ đích, không phải lỗ hổng che giấu.
.NOTES
    THAM SỐ TỰ QUYẾT (không có nguồn tham khảo cụ thể, tác giả tự chọn): số lần truy vấn, số lần reset, tài khoản IT dùng
    YÊU CẦU: chạy dưới 1 tài khoản có quyền reset mật khẩu (GRP_IT_Admin hoặc CLINIC\Administrator).
    Chạy từ WS01: cùng máy với HIS client, nên chỉ danh tính tách được IT với SVC_HIS_Sync
    Nếu tài khoản không có quyền reset, phần 4724 bỏ qua, phần 1644 vẫn chạy
#>

param(
    [string]$AdminUser   = "IT_Admin01",         # tai khoan IT thuoc GRP_IT_Admin (sua theo lab)
    [string]$DomainName  = "clinic.local",
    [int]$QueryRounds    = 3,                      # so vong truy van LDAP nhay cam
    [int]$ResetCount     = 2,                      # so lan reset mat khau nhan vien
    [int]$Seed           = 20225135
)

$ErrorActionPreference = "SilentlyContinue"
$rng = [System.Random]::new($Seed)
Write-Host "[*] Mo phong hoat dong quan tri IT hop le (1644 nhay cam + 4724)..." -ForegroundColor Cyan
Write-Host "    -> Danh tinh IT = $AdminUser (khong phai SVC_HIS_Sync) -> 1644 nhay cam nam ngoai whitelist SC1-V4." -ForegroundColor Gray
if ($env:USERNAME -and $AdminUser -and ($env:USERNAME -notlike "*$AdminUser*")) {
    Write-Warning "Script dang chay duoi '$env:USERNAME', khong phai $AdminUser. 1644 se mang danh tinh '$env:USERNAME'. Chay qua Invoke-ClinicNoiseSoak de co dung danh tinh IT_Admin01."
}

# 1. Truy van LDAP thuoc tinh nhay cam HOP LE (ra soat SPN, adminCount) -> 1644 khop selection_sensitive SC1-V4.
for ($r = 1; $r -le $QueryRounds; $r++) {
    # 1a. Ra soat tai khoan co SPN (kiem ke Kerberoastable) - viec bao mat hop le cua IT.
    $s1 = [adsisearcher]"(&(objectCategory=user)(servicePrincipalName=*))"
    $s1.PageSize = 10
    $res = $s1.FindAll(); $null = $res.Count; $res.Dispose()   # doc ket qua thi truy van moi duoc gui toi DC
    Write-Host "   [vong $r] Ra soat tai khoan co servicePrincipalName (1644, selection_sensitive)." -ForegroundColor Yellow

    # 1b. Ra soat tai khoan quyen cao (adminCount=1) - kiem ke dinh ky.
    $s2 = [adsisearcher]"(&(objectCategory=user)(adminCount=1))"
    $s2.PageSize = 10
    $res = $s2.FindAll(); $null = $res.Count; $res.Dispose()
    Write-Host "   [vong $r] Ra soat tai khoan adminCount=1 (1644, selection_sensitive)." -ForegroundColor Yellow

    Start-Sleep -Milliseconds $rng.Next(1000, 3000)
}

# 2. Reset mat khau nhan vien quen mat khau -> Event 4724 tren DC (hoat dong IT dien hinh).
#    Can quyen Reset Password. Dung Set-ADAccountPassword neu co module AD; neu khong, dung net user.
$targets = @("YT_YTa005","LT_LeTan003","BS_BacSi012") | Select-Object -First $ResetCount
foreach ($t in $targets) {
    $newPass = ConvertTo-SecureString "ResetTemp@2026!" -AsPlainText -Force
    if (Get-Command Set-ADAccountPassword -ErrorAction SilentlyContinue) {
        Set-ADAccountPassword -Identity $t -Reset -NewPassword $newPass -ErrorAction SilentlyContinue
    } else {
        net user $t "ResetTemp@2026!" /domain 2>$null | Out-Null
    }
    Write-Host "   Reset mat khau cho $DomainName\$t (Event 4724 - IT ho tro nhan vien quen mat khau)." -ForegroundColor Green
    Start-Sleep -Milliseconds $rng.Next(800, 2000)
}

Write-Host "`n[+] Hoan tat mo phong hoat dong quan tri IT hop le!" -ForegroundColor Cyan
