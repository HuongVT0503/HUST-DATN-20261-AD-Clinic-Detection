<#
.SYNOPSIS
    Invoke-DoctorShiftChange_4624_4625.ps1
    Sinh nhiễu nền: y bác sĩ đăng nhập đổi ca trên máy trạm chung WS01, tạo Event ID 4624/4625 bằng P/Invoke LogonUser (native, không giả log).
.DESCRIPTION
    - Lịch ca sáng/chiều/đêm, số nhân sự mỗi ca khác nhau, xoay người trực theo tuần; cùng seed cho ra cùng dữ liệu.
    - -IncidentLockout: 1 nhân viên dùng mật khẩu cũ -> nhiều 4625 rồi 4740.
    - Mỗi lần đăng nhập thành công mở share BenhAn$ trên SRV02 (5140/5145).
    - 4624/4625/4740/5140/5145 chỉ là log nền, không luật nào dùng.
.NOTES
    Nguồn phương pháp: docs/academic_references/Noise_Generation_GHOSTS_Methodology.md.
    Tác giả tự chọn: số nhân sự mỗi ca, tỉ lệ gõ sai 5%, lịch ca, seed, số lần gõ sai gây khóa.
#>

param(
    [ValidateSet("Sang","Chieu","Dem")]
    [string]$Shift = "Sang",
    [int]$WeekNumber = 1,                   # tuần chạy thứ mấy -> đổi phân ca theo tuần
    [int]$TypoFailureRatePercent = 5,
    [int]$Seed = 20225135,                   # seed cố định -> nhiễu tái lập được
    [switch]$IncidentLockout,                # sự cố: 1 nhân viên bị khóa tài khoản (4625 x N -> 4740)
    [string]$DomainName = "clinic.local",
    [string]$TargetServer = "SRV02.clinic.local",
    # Tài khoản dùng cho kịch bản tấn công SC1/SC2, không được chọn làm nạn nhân bị khóa.
    [string[]]$ReservedAccounts = @("BS_BacSi001")
)

$ErrorActionPreference = "SilentlyContinue"
# Đưa $Shift vào seed để ca Sáng và ca Chiều trong cùng tuần không trùng dãy đăng nhập.
$ShiftOffset = switch ($Shift) { "Sang" { 0 } "Chieu" { 10000 } "Dem" { 20000 } default { 0 } }
$rng = [System.Random]::new($Seed + $WeekNumber + $ShiftOffset)   # đổi theo tuần và theo ca, vẫn tái lập
Write-Host "[*] Bo sinh nhieu Giao ca Y te - ca '$Shift' (tuan $WeekNumber, seed $Seed)..." -ForegroundColor Cyan

$LogonApiCode = @"
using System;
using System.Runtime.InteropServices;
public class Win32Auth {
    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool LogonUser(string lpszUsername, string lpszDomain, string lpszPassword,
        int dwLogonType, int dwLogonProvider, out IntPtr phToken);
    [DllImport("kernel32.dll", CharSet = CharSet.Auto)]
    public static extern bool CloseHandle(IntPtr handle);
}
"@
Add-Type -TypeDefinition $LogonApiCode -ErrorAction SilentlyContinue

# Danh sách nhân sự theo vai trò: 30 BS + 40 YT + 15 LT = 85 tài khoản có đăng nhập trên máy trạm dùng chung.
# Các định danh còn lại trong AD không trực ca nên không đăng nhập ở đây.
$BacSi  = 1..30 | ForEach-Object { "BS_BacSi{0:D3}" -f $_ }
$YTa    = 1..40 | ForEach-Object { "YT_YTa{0:D3}"   -f $_ }
$LeTan  = 1..15 | ForEach-Object { "LT_LeTan{0:D3}" -f $_ }

# Phân ca: ca sáng/chiều đông nhân sự; ca đêm kíp trực mỏng. Đổi nhẹ theo tuần (xoay người trực).
switch ($Shift) {
    "Sang"  { $Pool = $BacSi + $YTa + $LeTan; $Count = 45 }
    "Chieu" { $Pool = $BacSi + $YTa + $LeTan; $Count = 35 }
    "Dem"   { $Pool = ($BacSi | Select-Object -First 6) + ($YTa | Select-Object -First 8); $Count = 10 }
}
# Xoay người trực theo tuần để không lặp y hệt giữa các tuần.
# $offset = 0 thì bỏ qua: $Pool[0..-1] trong PowerShell không phải mảng rỗng.
$offset = ($WeekNumber * 7) % $Pool.Count
if ($offset -gt 0) {
    $Pool = $Pool[$offset..($Pool.Count-1)] + $Pool[0..($offset-1)]
}

$CorrectPass = "Clinic@2026!"
$WrongPass   = "Clinic@2026_Typo!"

Write-Host "    -> Ca '$Shift': mo phong $Count luot dang nhap tu $($Pool.Count) nhan su." -ForegroundColor Gray

for ($i = 1; $i -le $Count; $i++) {
    $SelectedUser = $Pool[$rng.Next(0, $Pool.Count)]
    $Token = [IntPtr]::Zero

    if ($rng.Next(1, 101) -le $TypoFailureRatePercent) {
        # 5% gõ nhầm pass lúc vội giao ca -> 4625, rồi gõ lại đúng -> 4624
        [Win32Auth]::LogonUser($SelectedUser, $DomainName, $WrongPass, 2, 0, [ref]$Token) | Out-Null
        Write-Host "[$i/$Count] [4625 go nham] $DomainName\$SelectedUser" -ForegroundColor Yellow
        Start-Sleep -Milliseconds $rng.Next(800, 1800)
        [Win32Auth]::LogonUser($SelectedUser, $DomainName, $CorrectPass, 2, 0, [ref]$Token) | Out-Null
        if ($Token -ne [IntPtr]::Zero) { [Win32Auth]::CloseHandle($Token) | Out-Null }
    }
    else {
        [Win32Auth]::LogonUser($SelectedUser, $DomainName, $CorrectPass, 2, 0, [ref]$Token) | Out-Null
        if ($Token -ne [IntPtr]::Zero) { [Win32Auth]::CloseHandle($Token) | Out-Null }
        net use "\\$TargetServer\BenhAn$" $CorrectPass /user:"$DomainName\$SelectedUser" 2>$null | Out-Null
        net use "\\$TargetServer\BenhAn$" /delete /y 2>$null | Out-Null
        Write-Host "[$i/$Count] [4624 hop le] $DomainName\$SelectedUser" -ForegroundColor Green
    }
    Start-Sleep -Milliseconds $rng.Next(400, 2000)
}

# Sự cố ngẫu nhiên: 1 nhân viên dùng mật khẩu cũ (máy cache sai) -> gõ sai liên tiếp -> 4625 x N -> 4740.
# Để ra được 4740, domain phải có Account Lockout Threshold -> đặt ở DC bootstrap (02_DC01_Stage2_ConfigureAD_Audit.ps1 mục 3b, threshold 5).
if ($IncidentLockout) {
    $VictimPool = $Pool | Where-Object { $ReservedAccounts -notcontains $_ }
    if (-not $VictimPool -or $VictimPool.Count -eq 0) { $VictimPool = $Pool }
    $Victim = $VictimPool[$rng.Next(0, $VictimPool.Count)]
    $OldPass = "Clinic@2025_Old!"   # mật khẩu cũ đã đổi, máy cache sai
    $FailCount = 6                   # gõ sai 6 lần để vượt ngưỡng khóa (thường đặt 5)
    Write-Host "`n[su co] $DomainName\$Victim dung mat khau cu (may cache) -> go sai $FailCount lan..." -ForegroundColor Red
    for ($k = 1; $k -le $FailCount; $k++) {
        $Token = [IntPtr]::Zero
        [Win32Auth]::LogonUser($Victim, $DomainName, $OldPass, 2, 0, [ref]$Token) | Out-Null
        Write-Host "   [4625 su co $k/$FailCount] $Victim dang nhap that bai (mat khau cu)." -ForegroundColor DarkYellow
        Start-Sleep -Milliseconds $rng.Next(500, 1500)
    }
    Write-Host "   -> Vuot nguong khoa tai khoan (neu domain co dat): sinh Event 4740 (Account Lockout)." -ForegroundColor Red
    Write-Host "   -> IT mo khoa lai sau do la buoc thu cong (khong mo phong trong script nay)." -ForegroundColor Gray
}

Write-Host "`n[+] Hoan tat mo phong luu luong giao ca truc ca '$Shift'!" -ForegroundColor Cyan
