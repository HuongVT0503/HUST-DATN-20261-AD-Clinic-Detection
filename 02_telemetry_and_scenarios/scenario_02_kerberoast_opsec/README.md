# Kịch bản 2: Kerberoasting hạ cấp RC4 (0x17) vs OpSec AES256 (0x12)

| File | Vai trò | Event | Tool cần | Luật bắt |
| --- | --- | --- | --- | --- |
| `attack_rc4_downgrade_0x17.ps1` | 2A: ép vé RC4 0x17 (dễ crack) | 4769, etype 0x17 | **Rubeus.exe** (ngoài) | V1 bắt |
| `evasion_aes256_opsec_0x12.ps1` | 2B: xin vé AES256 0x12 | 4769, etype 0x12 | Không (native .NET) | V1 bỏ lọt, V2/V4 bắt |
| `variant_lowslow_single_ticket_0x12.ps1` | 2C: chờ ≥ 60 giây sau 2B, `klist purge`, rồi xin đúng 1 vé 0x12 | 4769, etype 0x12 | Không (native .NET) | V2/V4 bắt; V3 không nhắm kiểu 1-vé |
| `attack_kerberoast_sweep_multi_spn.ps1` | 2D: quét NHIỀU SPN (SVC_PACS/LIS/HIS_Report/Backup_SQL/HIS_Database), 1 client xin vé cho tất cả | nhiều 4769 cùng TargetUserName, ServiceName khác nhau | Không (native .NET) | V2/V4 bắt (V4 whitelist cả 5 SPN đã biết); **V3 bắt theo TẦN SUẤT** (value_count ≥ N SPN riêng biệt/client) |

> **Vai trò riêng của SC2-V3 (sau khi V4 mở rộng canh cả 5 SPN):** V4 bắt kerberoast theo NGỮ CẢNH danh sách 5 service-SPN đã biết nên bắt được 2A–2D; vì vậy trên tập này V3 KHÔNG thêm pha so với V4. Giá trị của V3 là ở **chiều khác, không trùng V4**: phát hiện theo **TẦN SUẤT/số SPN riêng biệt một client xin trong cửa sổ** → bắt được sweep nhắm cả **SPN LẠ, NGOÀI danh sách 5 cái** (vd tài khoản dịch vụ mới thêm mà whitelist V4 chưa liệt kê). Đây là lập luận "phòng thủ đa tầng V3 song song V4" trong Playbook, không phải V3 thừa.

> 2B và 2C xin vé cho cùng một SPN. Nếu không xóa cache vé (`klist purge`) trước khi xin, Windows trả lại vé cũ, không gửi TGS-REQ lên KDC nên DC01 không có Event 4769 mới.

> **Nền hợp lệ đa-SPN (cho SC2-V3):** nhiễu `Invoke-MonitoringHealthCheck_4769.ps1` (SVC_Monitoring) xin vé cho các SQL instance mỗi chu kỳ → baseline có client hợp lệ chạm nhiều SPN riêng biệt, `--threshold auto` ở seed_1 ra N = max nền + 1. Đây là nền, KHÔNG ghi ground truth. Lập luận đầy đủ về N, FP=0 trên seed_1, `-Seed`/value_count và baseline pre-attack: xem `docs/METHODOLOGY.md` §4–§5 (không lặp lại ở đây).

## Vì sao pha 2A cần Rubeus còn 2B thì không

Tài khoản `SVC_HIS_Database` được cấu hình hỗ trợ cả RC4 lẫn AES (trong `Import-ClinicADUsers.ps1`: `Set-ADUser -KerberosEncryptionType RC4,AES128,AES256`). Khi một client Windows Server 2022 xin vé TGS cho SPN đó, KDC sẽ chọn thuật toán MẠNH NHẤT cả hai bên cùng hỗ trợ, tức AES256 (0x12). Nên:

- **Pha 2B (evasion 0x12):** xin vé bằng `.NET KerberosRequestorSecurityToken` là tự nhiên ra 0x12. Zero tooling. Đây chính là cái né được luật V1 (V1 chỉ lọc 0x17).
- **Pha 2A (default 0x17):** muốn ép KDC HẠ CẤP xuống RC4 (0x17) trên một tài khoản vốn hỗ trợ AES thì native không làm được. Phải dùng Rubeus với `/tgtdeleg` (thủ thuật GSS-API xin một TGT ủy quyền, buộc DC cấp vé RC4 trên tài khoản có bật RC4). RC4 crack offline nhanh hơn AES nên kẻ tấn công thích 0x17 nếu không ngại bị bắt. Lưu ý: KHÔNG dùng cờ `/rc4opsec` ở đây, vì `/rc4opsec` lọc BỎ các tài khoản đã bật AES (chính là `SVC_HIS_Database`) để tránh dấu hiệu bất thường, dùng nó thì pha 2A sẽ không sinh được vé 0x17 nào.

Chú ý: khoảng cách giữa 2A và 2B cho thấy điểm yếu nằm ở LUẬT chứ không phải ở hành vi tấn công. V1 kế thừa từ SigmaHQ lọc 4769 theo CA TicketOptions 0x40810000 (có dạng Rubeus/tool hay set) VÀ TicketEncryptionType 0x17. Pha 2B né được vì xin vé 0x12. Lưu ý 0x40810000 cũng là một dấu hiệu yếu (vé TGS Windows thường có TicketOptions khác), nên điểm yếu thật sự vẫn là phụ thuộc chữ ký, đó là lý do V3 (ngưỡng tần suất vé 4769 tới một user-SPN) và V4 (whitelist ngữ cảnh) mới là hướng phát hiện bền.

## Cách lấy Rubeus.exe (dependency ngoài)

1. Lấy `Rubeus.exe`: tự build từ source `https://github.com/GhostPack/Rubeus`, hoặc tải bản precompiled (nhanh hơn) từ `https://github.com/r3motecontrol/Ghostpack-CompiledBinaries` (file `Rubeus.exe` ở thư mục gốc nhánh `master`, ~436 KB):
   ```powershell
   Invoke-WebRequest -Uri "https://github.com/r3motecontrol/Ghostpack-CompiledBinaries/raw/master/Rubeus.exe" -OutFile "C:\Tools\Rubeus.exe"
   ```
2. Trước khi copy vào máy, chạy `Add-MpPreference -ExclusionPath "C:\Tools"` (các script bootstrap đã làm). Defender gắn cờ Rubeus là hacktool, đây là hành vi đúng của Defender, không phải lỗi.
3. Đặt `Rubeus.exe` vào `C:\Tools\`. Nếu không có file, `attack_rc4_downgrade_0x17.ps1` sẽ cảnh báo và bỏ qua pha 2A (vẫn chạy được 2B).

Nếu không muốn dùng tool ngoài chút nào: có thể demo chỉ pha 2B (0x12) và trình bày 2A ở mức lý thuyết, nhưng như vậy bảng Trade-off của SC2 sẽ thiếu một dòng "default bị V1 bắt". Khuyên nên dùng Rubeus cho đủ cặp default/evasion.
