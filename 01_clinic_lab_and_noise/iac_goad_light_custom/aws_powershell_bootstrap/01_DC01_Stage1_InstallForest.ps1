<#
.SYNOPSIS
    01_DC01_Stage1_InstallForest.ps1
    Chạy trên máy DC01 (Windows Server 2022 trắng trên AWS EC2).
    Đổi hostname -> DC01, cài AD-Domain-Services, dựng Forest clinic.local (NetBIOS CLINIC).
    Máy sẽ tự Reboot sau khi promote xong.
.NOTES
    Bản tách tay của PLAY 1 (provisioning_clinic.yml) để chạy thủ công qua RDP trên AWS.
    Đặt Administrator = P@ssw0rd123! để các script join domain dùng chung 1 mật khẩu miền.
#>

$ErrorActionPreference = "Stop"
$DomainName   = "clinic.local"
$NetbiosName  = "CLINIC"
$AdminPass    = "P@ssw0rd123!"

Write-Host "[*] [DC01 - Stage 1] Bắt đầu dựng Domain Controller cho miền $DomainName..." -ForegroundColor Cyan

# 1. Đặt lại mật khẩu Administrator để thống nhất mật khẩu miền (dùng cho bước join domain)
net user Administrator $AdminPass | Out-Null

# 2. Đổi hostname thành DC01. Install-ADDSForest từ chối chạy khi còn "Name change pending"-> reboot ngay r chạy lại script này (lần 2 bỏ qua bước đổi tên)
if ($env:COMPUTERNAME -ne "DC01") {
    Rename-Computer -NewName "DC01" -Force
    Write-Host "[+] Đã đổi hostname thành DC01. Máy reboot sau 10 giây; RDP lại (Administrator / $AdminPass) rồi CHẠY LẠI script này." -ForegroundColor Yellow
    Start-Sleep -Seconds 10
    Restart-Computer -Force
    exit
}

# 3. Cài feature AD DS kèm công cụ quản trị
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools | Out-Null
Write-Host "[+] Đã cài AD-Domain-Services." -ForegroundColor Green

# 4. Dựng Forest clinic.local. Install-ADDSForest sẽ tự reboot máy khi xong (~3-4 phút)
$SecurePass = ConvertTo-SecureString $AdminPass -AsPlainText -Force
Import-Module ADDSDeployment
Install-ADDSForest `
    -DomainName $DomainName `
    -DomainNetbiosName $NetbiosName `
    -SafeModeAdministratorPassword $SecurePass `
    -ForestMode "WinThreshold" `
    -DomainMode "WinThreshold" `
    -InstallDns `
    -Force

# (Không có dòng nào chạy sau đây vì máy đã Reboot. Sau khi lên lại, đăng nhập
#  CLINIC\Administrator / P@ssw0rd123! rồi chạy tiếp 02_DC01_Stage2_ConfigureAD_Audit.ps1)
