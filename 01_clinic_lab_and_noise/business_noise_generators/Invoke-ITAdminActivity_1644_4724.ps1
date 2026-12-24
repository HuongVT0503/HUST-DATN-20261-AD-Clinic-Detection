<#
.SYNOPSIS
    Invoke-ITAdminActivity_1644_4724.ps1
    Mô phỏng hoạt động quản trị hợp lệ của IT phòng khám (2-3 người kiêm nhiệm):
    1. Truy vấn LDAP thuộc tính nhạy cảm hợp lệ (rà SPN, adminCount) để kiểm kê, vá bảo mật.
       -> Sinh Event 1644 có servicePrincipalName/adminCount trong SearchFilter.
    2. Reset mật khẩu cho nhân viên quên mật khẩu (-> Event 4724 trên DC).
.DESCRIPTION
    1644 nhạy cảm từ IT_Admin khớp selection_sensitive của SC1-V4 nhưng không khớp whitelist (chỉ neo
    SVC_HIS_Sync + IP máy trạm HIS) -> FP có chủ đích: whitelist neo danh tính không nuốt mọi hoạt
    động quản trị. Đánh đổi Precision-Recall có chủ đích (use-case tinh chỉnh whitelist - xem bảng ký hiệu
    README). Lý lẽ đầy đủ: docs/METHODOLOGY.md §6.
.NOTES
    Tham số tự quyết (tác giả chọn): số lần truy vấn, số lần reset, tài khoản IT.
    Yêu cầu: chạy dưới 1 tài khoản có quyền reset mật khẩu (GRP_IT_Admin hoặc CLINIC\Administrator).
    Chạy từ WS01: cùng máy với HIS client, nên chỉ danh tính tách được IT với SVC_HIS_Sync.
    Reset lỗi thì script in lỗi và đếm số lần thành công, phần 1644 vẫn chạy. 4724 là log nền, không luật nào dùng.
#>

param(
    [string]$AdminUser   = "IT_Admin01",         # tài khoản IT thuộc GRP_IT_Admin (sửa theo lab)
    [string]$DomainName  = "clinic.local",
    [int]$QueryRounds    = 3,                      # số vòng truy vấn LDAP nhạy cảm
    [int]$ResetCount     = 2,                      # số lần reset mật khẩu nhân viên
    [int]$Seed           = 20225135
)

$ErrorActionPreference = "SilentlyContinue"
$rng = [System.Random]::new($Seed)
Write-Host "[*] Mo phong hoat dong quan tri IT hop le (1644 nhay cam + 4724)..." -ForegroundColor Cyan
Write-Host "    -> Danh tinh IT = $AdminUser (khong phai SVC_HIS_Sync) -> 1644 nhay cam nam ngoai whitelist SC1-V4." -ForegroundColor Gray
if ($env:USERNAME -and $AdminUser -and ($env:USERNAME -notlike "*$AdminUser*")) {
    Write-Warning "Script dang chay duoi '$env:USERNAME', khong phai $AdminUser. 1644 se mang danh tinh '$env:USERNAME'. Chay qua Invoke-ClinicNoiseSoak de co dung danh tinh IT_Admin01."
}

# 1. Truy vấn LDAP thuộc tính nhạy cảm hợp lệ (rà soát SPN, adminCount) -> 1644 khớp selection_sensitive SC1-V4.
for ($r = 1; $r -le $QueryRounds; $r++) {
    # 1a. Rà soát tài khoản có SPN (kiểm kê Kerberoastable) - việc bảo mật hợp lệ của IT.
    $s1 = [adsisearcher]"(&(objectCategory=user)(servicePrincipalName=*))"
    $s1.PageSize = 10
    $res = $s1.FindAll(); $null = $res.Count; $res.Dispose()   # đọc kết quả thì truy vấn mới được gửi tới DC
    Write-Host "   [vong $r] Ra soat tai khoan co servicePrincipalName (1644, selection_sensitive)." -ForegroundColor Yellow

    # 1b. Rà soát tài khoản quyền cao (adminCount=1) - kiểm kê định kỳ.
    $s2 = [adsisearcher]"(&(objectCategory=user)(adminCount=1))"
    $s2.PageSize = 10
    $res = $s2.FindAll(); $null = $res.Count; $res.Dispose()
    Write-Host "   [vong $r] Ra soat tai khoan adminCount=1 (1644, selection_sensitive)." -ForegroundColor Yellow

    Start-Sleep -Milliseconds $rng.Next(1000, 3000)
}

# 2. Reset mật khẩu nhân viên quên mật khẩu -> Event 4724 trên DC (hoạt động IT điển hình).
#    Cần quyền Reset Password. Dùng Set-ADAccountPassword nếu có module AD; nếu không, dùng net user.
$okCount = 0
$targets = @("YT_YTa005","LT_LeTan003","BS_BacSi012") | Select-Object -First $ResetCount
foreach ($t in $targets) {
    $newPass = ConvertTo-SecureString "ResetTemp@2026!" -AsPlainText -Force
    try {
        if (Get-Command Set-ADAccountPassword -ErrorAction SilentlyContinue) {
            Set-ADAccountPassword -Identity $t -Reset -NewPassword $newPass -ErrorAction Stop
        } else {
            $out = net user $t "ResetTemp@2026!" /domain 2>&1
            if ($LASTEXITCODE -ne 0) { throw "net user tra ma $LASTEXITCODE - $out" }
        }
        $okCount++
        Write-Host "   Reset mat khau cho $DomainName\$t (Event 4724 - IT ho tro nhan vien quen mat khau)." -ForegroundColor Green
    } catch {
        # Ghi ra stdout để vào log của Invoke-ClinicNoiseSoak (driver chỉ chuyển hướng stdout)
        Write-Host "   [LOI] Khong reset duoc mat khau cho ${t}: $($_.Exception.Message)" -ForegroundColor Red
    }
    Start-Sleep -Milliseconds $rng.Next(800, 2000)
}

Write-Host "`n[+] Hoan tat mo phong hoat dong quan tri IT hop le. Reset thanh cong $okCount/$($targets.Count) tai khoan." -ForegroundColor Cyan
