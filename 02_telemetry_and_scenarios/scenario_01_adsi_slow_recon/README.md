# Kịch bản 1: Dò quét AD và SPN (mặc định ồn ào vs ADSI low-and-slow vs burst tần suất cao)

Thư mục này chứa 3 pha của Kịch bản 1. Mục tiêu detection engineering: pha mặc định phải bị V1 bắt; pha lẩn tránh phải vượt V1. Cặp 1B/1C cho thấy CẢ HAI mặt của ngưỡng tần suất V3: 1B low-and-slow nằm DƯỚI ngưỡng (V3 bỏ lọt, chỉ V4 ngữ cảnh bắt); 1C burst nằm TRÊN ngưỡng (V3 bắt theo tần suất).

| File | Vai trò | Event sinh ra | Luật bắt |
| --- | --- | --- | --- |
| `sharphound_setspn_default.ps1` | 1A: dò quét bằng chữ ký công cụ mặc định | Sysmon Event ID 1 (setspn.exe / SharpHound.exe) | V1 bắt |
| `evasion_adsi_low_and_slow_spn.ps1` | 1B: dò quét CHẬM qua `[adsisearcher]` (low-and-slow) | Event ID 1644 (Directory Service, trên DC01) | V1 bỏ lọt; **V3 bỏ lọt** (dưới ngưỡng); V2/V4 bắt |
| `burst_adsi_fast_spn_enum.ps1` | 1C: dò quét NHANH qua `[adsisearcher]` (burst ~80 truy vấn < 1 phút) | Event ID 1644 (Directory Service, trên DC01) | V1 bỏ lọt; V2/V3/V4 bắt (V3 bắt theo tần suất) |

Cả 3 script chạy TRÊN WS01.