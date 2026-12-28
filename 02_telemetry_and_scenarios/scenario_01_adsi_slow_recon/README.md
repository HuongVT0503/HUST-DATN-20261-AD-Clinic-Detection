# Kịch bản 1: Dò quét AD và SPN (mặc định ồn ào vs ADSI low-and-slow vs burst tần suất cao)

Thư mục này chứa 3 pha của Kịch bản 1. Mục tiêu detection engineering: pha mặc định phải bị V1 bắt; pha lẩn tránh phải vượt V1. Cặp 1B/1C cho thấy cả hai mặt của ngưỡng tần suất V3: 1B low-and-slow nằm dưới ngưỡng khi nền im (V3 bỏ lọt, chỉ V4 ngữ cảnh bắt; khi HIS chạy cùng lúc thì xem `docs/METHODOLOGY.md` mục 8); 1C burst nằm trên ngưỡng (V3 bắt theo tần suất).

| File | Vai trò | Event sinh ra | Luật bắt |
| --- | --- | --- | --- |
| `sharphound_setspn_default.ps1` | 1A: dò quét bằng chữ ký công cụ mặc định | Sysmon Event ID 1 (setspn.exe / SharpHound.exe); 1644 trên DC01 vì setspn gửi truy vấn LDAP `servicePrincipalName` | V1 bắt (Sysmon 1); V2/V4 cũng bắt qua 1644; V3 thường không bắt vì ít truy vấn |
| `evasion_adsi_low_and_slow_spn.ps1` | 1B: dò quét chậm qua `[adsisearcher]` (low-and-slow) | Event ID 1644 (Directory Service, trên DC01) | V1 bỏ lọt; **V3 bỏ lọt khi nền im** (dưới ngưỡng); V2/V4 bắt |
| `burst_adsi_fast_spn_enum.ps1` | 1C: dò quét nhanh qua `[adsisearcher]` (burst ~80 truy vấn < 1 phút) | Event ID 1644 (Directory Service, trên DC01) | V1 bỏ lọt; V2/V3/V4 bắt (V3 bắt theo tần suất) |

Cả 3 script chạy trên WS01.