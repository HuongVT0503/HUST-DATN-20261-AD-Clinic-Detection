# Kịch bản 2: Kerberoasting vé RC4 0x17 (tài khoản legacy chỉ-RC4) vs OpSec AES256 0x12

> **Thuật ngữ:** 2A KHÔNG phải tấn công "hạ cấp" (downgrade) đúng nghĩa — không có bước ép KDC dùng mã hóa yếu hơn. KDC cấp vé RC4 (0x17) đơn giản vì tài khoản đích (`SVC_LIS_Lab`) là legacy **chỉ** có khóa RC4, không có khóa AES. Đây là Kerberoast nhắm tài khoản mã hóa yếu, không phải downgrade protocol. (Tên tệp `attack_rc4_downgrade_0x17.ps1` giữ theo lịch sử để khỏi vỡ tham chiếu; nội dung đã đúng bản chất.)

| File | Vai trò | Event | Tool cần | Luật bắt |
| --- | --- | --- | --- | --- |
| `attack_rc4_downgrade_0x17.ps1` | 2A: xin vé RC4 0x17 nhằm tài khoản legacy **chỉ RC4** (SVC_LIS_Lab) | 4769, etype 0x17 | Không (native .NET) | V1 bắt |
| `evasion_aes256_opsec_0x12.ps1` | 2B: xin vé AES256 0x12 | 4769, etype 0x12 | Không (native .NET) | V1 bỏ lọt, V2/V4 bắt |
| `variant_lowslow_single_ticket_0x12.ps1` | 2C: chờ ≥ 60 giây sau 2B, `klist purge`, rồi xin đúng 1 vé 0x12 | 4769, etype 0x12 | Không (native .NET) | V2/V4 bắt; V3 không nhắm kiểu 1-vé |
| `attack_kerberoast_sweep_multi_spn.ps1` | 2D: quét NHIỀU SPN (SVC_PACS/HIS_Report/Backup_SQL/HIS_Database — đều RC4+AES), 1 client xin vé cho tất cả | nhiều 4769 cùng TargetUserName, ServiceName khác nhau | Không (native .NET) | V2/V4 bắt (V4 whitelist các SPN đã biết); **V3 bắt theo TẦN SUẤT** (value_count ≥ N SPN riêng biệt/client) |

> **SVC_LIS_Lab KHÔNG nằm trong danh sách sweep 2D.** Tài khoản này chỉ hỗ trợ RC4 nên mọi vé của nó là 0x17 và bị V1 bắt; để nó trong sweep sẽ làm bẩn lập luận "2D vượt qua V1". Các đích sweep 2D đều là tài khoản RC4+AES (xin vé ra 0x12, né V1).

> **Vai trò riêng của SC2-V3 (sau khi V4 mở rộng canh cả 5 SPN):** V4 bắt kerberoast theo NGỮ CẢNH danh sách 5 service-SPN đã biết nên bắt được 2A–2D; vì vậy trên tập này V3 KHÔNG thêm pha so với V4. Giá trị của V3 là ở **chiều khác, không trùng V4**: phát hiện theo **TẦN SUẤT/số SPN riêng biệt một client xin trong cửa sổ** → bắt được sweep nhắm cả **SPN LẠ, NGOÀI danh sách 5 cái** (ví dụ tài khoản dịch vụ mới thêm mà whitelist V4 chưa liệt kê). Đây là lập luận "phòng thủ đa tầng V3 song song V4" trong Playbook, không phải V3 thừa.

> 2B và 2C xin vé cho cùng một SPN. Nếu không xóa cache vé (`klist purge`) trước khi xin, Windows trả lại vé cũ, không gửi TGS-REQ lên KDC nên DC01 không có Event 4769 mới.

> **Nền hợp lệ đa-SPN (cho SC2-V3):** nhiễu `Invoke-MonitoringHealthCheck_4769.ps1` (SVC_Monitoring) xin vé cho các SQL instance mỗi chu kỳ → baseline có client hợp lệ chạm nhiều SPN riêng biệt, `--threshold auto` ở seed_1 ra N = max nền + 1. Đây là nền, KHÔNG ghi ground truth. Lập luận đầy đủ về N, FP=0 trên seed_1, `-Seed`/value_count và baseline pre-attack: xem `docs/METHODOLOGY.md` §4–§5 (không lặp lại ở đây).

## Vì sao 2A ra vé 0x17 còn 2B ra 0x12 (không cần tool ngoài)

Điểm mấu chốt nằm ở **cấu hình mã hóa của tài khoản đích**, không phải ở công cụ tấn công:

- **Pha 2A (default 0x17):** đích là `SVC_LIS_Lab`, tài khoản dịch vụ LEGACY **chỉ** hỗ trợ RC4 (`Set-ADUser -KerberosEncryptionType RC4`, xem `Import-ClinicADUsers.ps1` mục 4.4). Khi xin vé TGS cho SPN này, KDC buộc cấp vé RC4 (0x17) vì tài khoản không có AES để chọn. Xin bằng `.NET KerberosRequestorSecurityToken` là đủ, KHÔNG cần Rubeus.
- **Pha 2B (evasion 0x12):** đích là `SVC_HIS_Database` (hỗ trợ RC4+AES). KDC chọn thuật toán MẠNH NHẤT hai bên cùng có, tức AES256 (0x12). Cũng xin bằng `.NET` native. Vé 0x12 này né được V1 (V1 chỉ lọc 0x17).

> **Vì sao bỏ Rubeus `/tgtdeleg`:** thiết kế cũ dùng `/tgtdeleg` để ép hạ cấp RC4 trên một tài khoản đã bật AES. Log thật thu 15/12 cho thấy trên DC Windows Server 2022, `/tgtdeleg` nhằm tài khoản bật AES trả về vé **0x12 (AES)**, không phải 0x17, nên V1 không bắt được 2A. Harmj0y (Kerberoasting Revisited) cũng ghi nhận hành vi hạ cấp này không nhất quán giữa các bản DC. Dùng tài khoản legacy chỉ-RC4 cho kết quả 0x17 ổn định và loại bỏ hẳn phụ thuộc tool ngoài.

Chú ý: khoảng cách giữa 2A và 2B cho thấy điểm yếu nằm ở LUẬT chứ không phải ở hành vi tấn công. V1 kế thừa từ SigmaHQ lọc 4769 theo `TicketOptions 0x40810000` VÀ `TicketEncryptionType 0x17`. Vé xin bằng `.NET` native có `TicketOptions 0x40810000`, nên 2A (0x17) khớp cả hai điều kiện và bị V1 bắt, còn 2B (cùng 0x40810000 nhưng 0x12) bị loại ở điều kiện encryption-type. Phụ thuộc chữ ký encryption-type là điểm yếu gốc, đó là lý do V3 (ngưỡng tần suất vé 4769) và V4 (whitelist ngữ cảnh) mới là hướng phát hiện bền.
