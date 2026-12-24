<#
.SYNOPSIS
    Invoke-DoctorShiftChange_4624_4625.ps1
    Sinh nhiễu nền: y bác sĩ đăng nhập đổi ca trên máy trạm chung WS01, tạo Event ID 4624/4625 bằng P/Invoke LogonUser (native, không giả log).
.DESCRIPTION
    THIẾT KẾ:
    - Lịch ca sáng/chiều/đêm, số nhân sự mỗi ca KHÁC nhau, đổi theo tuần (xoay người trực). Ca đêm kíp trực mỏng
    - Jitter ngẫu nhiên CÓ SEED: cùng seed cho ra cùng dữ liệu (tái lập được cho replay tất định)
    - Sự cố vận hành ngẫu nhiên (tùy chọn -IncidentLockout): 1 nhân viên dùng mật khẩu CŨ đã đổi
      (máy cache sai) -> gõ sai liên tiếp sinh nhiều 4625 rồi 4740 (khóa tài khoản). Mô phỏng sự cố nhân sự thật ngoài giờ.
      Lưu ý: 4625/4740 KHÔNG đụng luật SC1/SC2/SC3 (các luật key theo 1644/4769/33205) -> nhiễu NỀN tăng tính thực, không phải nguồn FP
    - NHIỄU SMB phụ: mỗi lần đăng nhập THÀNH CÔNG, script `net use \\SRV02\BenhAn$` rồi gỡ ngay -> sinh thêm
      Event 5140/5145 (truy cập share) trên SRV02. Đây là nền hợp lệ cho SC3-V2 (luật SMB ShareName), KHÔNG chỉ 4624/4625.
.NOTES
    CƠ SỞ HỌC THUẬT (chi tiết: docs/academic_references/Noise_Generation_GHOSTS_Methodology.md):
    - GHOSTS Framework, Updyke et al., CMU/SEI-2018-TR-005 (2018). github.com/cmu-sei/GHOSTS
    - ATLASv2 (arXiv:2401.01341), HIKARI-2021 (Appl. Sci. 2021, 11, 7868).
    - CISA #StopRansomware HPH, AA20-302A (rui ro tai khoan dung chung nganh y te).
    THAM SỐ TỰ QUYẾT (không có nguồn tham khảo cụ thể, tác giả tự chọn): số nhân sự mỗi ca, tỉ lệ gõ sai 5%, lịch ca, seed, số lần gõ sai gây lockout. Dùng LogonUser sinh đúng 4624/4625 native.
#>

param(
    [ValidateSet("Sang","Chieu","Dem")]
    [string]$Shift = "Sang",
    [int]$WeekNumber = 1,                   # tuan chay thu may -> doi phan ca theo tuan
    [int]$TypoFailureRatePercent = 5,
    [int]$Seed = 20225135,                   # seed co dinh -> nhieu tai lap duoc
    [switch]$IncidentLockout,                # su co: 1 nhan vien bi khoa tai khoan (4625 x N -> 4740)
    [string]$DomainName = "clinic.local",
    [string]$TargetServer = "SRV02.clinic.local",
    # Tai khoan DANH RIENG cho kich ban tan cong (BS_BacSi001 = tai khoan bi chiem chay SC1/SC2, xem
    # AWS_EC2_3VM_DEPLOYMENT_GUIDE.md muc runas). KHONG duoc chon lam nan nhan lockout: neu khoa trung
    # tai khoan tan cong thi SC1/SC2 khong dang nhap duoc -> hong thi nghiem. Loai khoi khau chon nan nhan.
    [string[]]$ReservedAccounts = @("BS_BacSi001")
)

$ErrorActionPreference = "SilentlyContinue"
# Phai dua $Shift vao seed: neu khong, ca Sang (45 luot) va ca Chieu (35 luot) dung chung $Pool/$offset
# va cung chuoi rng -> 35 luot dau cua Chieu trung 100% ca Sang trong cung tuan (mat bien thien theo ca).
$ShiftOffset = switch ($Shift) { "Sang" { 0 } "Chieu" { 10000 } "Dem" { 20000 } default { 0 } }
$rng = [System.Random]::new($Seed + $WeekNumber + $ShiftOffset)   # doi theo tuan VA theo ca, van tai lap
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

# Danh sach nhan su theo vai tro: 30 BS + 40 YT + 15 LT = 85 tai khoan co dang nhap tren may tram dung chung.
# (AD co 205 dinh danh; ~115 con lai la nhan su hanh chinh/khong truc ca/khong dung may tram chung -> ton tai lam
#  nen danh ba thuc te + doi tuong cho SC1 do quet, nhung khong sinh 4624/4625 moi lan chay de giu nhieu bam sat ca truc.)
$BacSi  = 1..30 | ForEach-Object { "BS_BacSi{0:D3}" -f $_ }
$YTa    = 1..40 | ForEach-Object { "YT_YTa{0:D3}"   -f $_ }
$LeTan  = 1..15 | ForEach-Object { "LT_LeTan{0:D3}" -f $_ }

# Phan ca: ca sang/chieu dong nhan su; ca dem kip truc mong. Doi nhe theo tuan (xoay nguoi truc).
switch ($Shift) {
    "Sang"  { $Pool = $BacSi + $YTa + $LeTan; $Count = 45 }
    "Chieu" { $Pool = $BacSi + $YTa + $LeTan; $Count = 35 }
    "Dem"   { $Pool = ($BacSi | Select-Object -First 6) + ($YTa | Select-Object -First 8); $Count = 10 }
}
# Xoay nguoi truc theo tuan de khong lap y het giua cac tuan.
# LUU Y: khi $offset = 0 (ví dụ tuan boi so cua Pool.Count) thi KHONG xoay; neu van chay
# $Pool[0..($offset-1)] voi $offset=0 se thanh $Pool[0..0] -> nhan doi phan tu dau. Chi xoay khi offset > 0.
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
        # 5% go nham pass luc voi giao ca -> 4625, roi go lai dung -> 4624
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

# SU CO NGAU NHIEN: 1 nhan vien dung mat khau CU (may cache sai) -> go sai lien tiep -> 4625 x N -> 4740.
# De ra duoc 4740, domain phai co Account Lockout Threshold -> dat o DC bootstrap (02_DC01_Stage2_ConfigureAD_Audit.ps1 muc 3b, threshold 5).
if ($IncidentLockout) {
    # Chon nan nhan tu pool DA LOAI tai khoan danh rieng cho tan cong (tranh khoa trung BS_BacSi001 -> hong SC1/SC2).
    $VictimPool = $Pool | Where-Object { $ReservedAccounts -notcontains $_ }
    if (-not $VictimPool -or $VictimPool.Count -eq 0) { $VictimPool = $Pool }
    $Victim = $VictimPool[$rng.Next(0, $VictimPool.Count)]
    $OldPass = "Clinic@2025_Old!"   # mat khau cu da doi, may cache sai
    $FailCount = 6                   # go sai 6 lan de vuot nguong khoa (thuong dat 5)
    Write-Host "`n[SU CO] $DomainName\$Victim dung mat khau cu (may cache) -> go sai $FailCount lan..." -ForegroundColor Red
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
