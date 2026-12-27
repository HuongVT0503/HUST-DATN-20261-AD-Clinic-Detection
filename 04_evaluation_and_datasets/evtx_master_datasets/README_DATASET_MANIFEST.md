# Đặc tả Tập dữ liệu `.evtx` (Master Dataset Manifest)

> Phương pháp: phát lại nhật ký tĩnh (Deterministic Log Replay).
> `.evtx` không nằm trong repo (bị `.gitignore`) -> phân phối qua **GitHub Release** (mục 4).

Mỗi seed một thư mục con: `seed_1/` (9 tệp chính) và `seed_2/` (9 tệp chính cùng tên, cộng 4 tệp biến thể). Ground truth và bảng SID nằm ở `04_evaluation_and_datasets/seed_1/`, `seed_2/`.
Giá trị seed của bộ sinh nhiễu và pha 1B, 1C: seed_1 = `20225135`, seed_2 = `20260002`.

## 1. Danh mục `.evtx` (9 tệp chính khớp AWS_EC2_3VM_DEPLOYMENT_GUIDE.md §8, cộng 4 tệp của hai đợt biến thể ở cuối bảng: 3 tệp của §8.6a, 1 tệp của §8.6b)

Xuất thiếu bất kỳ tệp nào dưới đây sẽ làm kịch bản tương ứng bị bỏ lọt tấn công oan (xem bảng Event ID -> log ở guide §11).

| Tệp | Máy | Kênh log | Event ID | Dùng cho |
| --- | --- | --- | --- | --- |
| `dc01_security_4769_4624_4625.evtx` | DC01 | Security | 4769, 4624, 4625 | SC2 (2A, 2B và 2D sweep nhiều SPN); nhiễu giao ca |
| `dc01_directory_service_1644.evtx` | DC01 | Directory Service | 1644 | SC1-1B (ADSI low-and-slow) + SC1-1C (ADSI burst tần suất cao); 1A (setspn) cũng sinh 1644 |
| `dc01_sysmon.evtx` | DC01 | Sysmon/Operational | 1 | đối chiếu |
| `srv02_application_33205_15457.evtx` | SRV02 | Application | 33205, 15457 | SC3 (audit/xp_cmdshell) |
| `srv02_security_5140_5145.evtx` | SRV02 | Security | 5140, 5145 | nhiễu nền: truy cập SMB `BenhAn$` (không luật nào dùng) |
| `srv02_sysmon_sqlservr.evtx` | SRV02 | Sysmon/Operational | 1 | SC3-P3 (sqlservr->cmd) |
| `ws01_security.evtx` | WS01 | Security | 4624/4625 | đăng nhập máy trạm |
| `ws01_sysmon_setspn.evtx` | WS01 | Sysmon/Operational | 1 | SC1-1A (setspn/SharpHound) |
| `ws01_powershell_4104.evtx` | WS01 | PowerShell/Operational | 4104 | lớp endpoint bổ trợ SC1/SC2 (EP-PS-4104) |
| `srv02_application_variant_audit_first.evtx` | SRV02 | Application | 33205, 15457 | biến thể SC3 tắt audit trước (guide §8.6b, chỉ seed_2) |
| `dc01_security_variant_drift.evtx` | DC01 | Security | 4769 | biến thể 2C, `SC2-VAR-SPN` (guide §8.6a, chỉ seed_2) |
| `srv02_application_variant_drift.evtx` | SRV02 | Application | 33205 | biến thể cụm báo cáo 40 câu, `SC3-VAR-UPDATE`, `SC3-VAR-SYNCREAD` (guide §8.6a, chỉ seed_2) |
| `ws01_powershell_4104_variant_drift.evtx` | WS01 | PowerShell/Operational | 4104 | biến thể 2C, `SC2-VAR-SPN`, lớp EP-PS-4104 (guide §8.6a, chỉ seed_2) |

## 2. Khử nhận dạng
Tệp `.evtx` phát hành là log gốc, **không** qua bước khử nhận dạng. Điều này chấp nhận được vì toàn bộ bệnh nhân, nhân viên, mật khẩu trong lab là giả lập. `01_clinic_lab_and_noise/log_anonymizer/`
chỉ xử lý index Elasticsearch (ingest pipeline) và tệp văn bản như CSV cảnh báo (script `.py`), không sửa được `.evtx`.

Thứ duy nhất có thể là thông tin thật: IP công cộng và tên máy của người dựng lab, do phiên RDP để lại trong log Security (4624, 4625). Phải kiểm và lọc trước khi phát hành (mục 4.2, bước 1).

## 3. Ground truth (gán nhãn thời gian)
| File | Máy | Nội dung | Gán nhãn |
| --- | --- | --- | --- |
| `ground_truth.csv` | WS01 | `timestamp,scenario,phase` (SC1/SC2, START/END) | khoảng tấn công SC1, SC2 |
| `ground_truth_sql.log` | SRV02 | output sqlcmd chứa `SYSUTCDATETIME()` (P2/P3/P4/P4C/P5) | khoảng tấn công SC3 |
| `ground_truth_variant.log` | SRV02 | như trên, cho biến thể tắt audit trước | mục 6b của RUNBOOK |
| `ground_truth_drift.csv` | WS01 | `DRIFT` (cụm báo cáo, hợp lệ), `SC2-2C`, `SC2-VAR-SPN`, `SC3-VAR-UPDATE`, `SC3-VAR-SYNCREAD`, START/END | mục 6c của RUNBOOK |

`ground_truth.csv` còn có dòng `BASELINE,MARK` (hết nhiễu nền, dùng tính ngưỡng V3). Kèm theo là `sid_samaccountname_map.csv` (DC01, cột `SID,SamAccountName`), cần cho RUNBOOK mục 4.3; bảng chỉ chứa tài khoản giả lập của lab.

Quy ước: cảnh báo trong [START,END] một pha -> TP (hoặc FN nếu bỏ lọt); ngoài khoảng -> FP.

## 4. Phân phối dataset qua GitHub Release

**Vì sao Release (không Git LFS):** dataset tĩnh, sinh 1 lần, người đọc chỉ tải 1 lần để replay. Release giữ repo nhẹ, không tốn quota LFS, không yêu cầu người clone cài `git-lfs`.

### 4.1. Cách tải dataset về để replay
- Vào tab **Releases** của repo -> tải `clinic-evtx-dataset-v1.0.zip` -> giải nén vào `04_evaluation_and_datasets/`.
- Hoặc bằng `gh`:
  ```bash
  gh release download v1.0-dataset -p "clinic-evtx-dataset-v1.0.zip"
  unzip clinic-evtx-dataset-v1.0.zip -d 04_evaluation_and_datasets/     # chạy ở thư mục gốc repo
  ```

### 4.2. Cách publish dataset
**Bước 1. Tìm IP công cộng trong log Security (PowerShell, máy phân tích, làm sau khi đã phân tích xong).**
```powershell
cd 04_evaluation_and_datasets\evtx_master_datasets
$rieng = '^(0|10|127|169\.254|192\.168|172\.(1[6-9]|2\d|3[01]))\.'
Get-ChildItem seed_*\*security*.evtx | ForEach-Object {
    $f = $_
    Get-WinEvent -Path $f.FullName | ForEach-Object {
        $e = $_; [regex]::Matches($e.ToXml(), '\b(?:\d{1,3}\.){3}\d{1,3}\b') | Where-Object { $_.Value -notmatch $rieng } |
            ForEach-Object { [pscustomobject]@{ Tep = $f.Name; Id = $e.Id; IP = $_.Value } }
    }
} | Group-Object Tep, Id, IP | Sort-Object Count -Descending | Format-Table Count, Name -AutoSize
```
Không ra dòng nào thì sang bước 2. Có IP thì tạo bản phát hành đã bỏ các sự kiện chứa IP đó (tệp `loc.xml`, thay đường dẫn và IP):
```xml
<QueryList><Query Id="0" Path="file://C:\evtx\seed_1\ws01_security.evtx">
  <Select Path="file://C:\evtx\seed_1\ws01_security.evtx">*</Select>
  <Suppress Path="file://C:\evtx\seed_1\ws01_security.evtx">*[EventData[Data[@Name='IpAddress']='203.0.113.10']]</Suppress>
</Query></QueryList>
```
```powershell
wevtutil epl .\loc.xml .\ws01_security_phat_hanh.evtx /sq:true
```
Thay tệp gốc trong bản phát hành bằng tệp đã lọc (giữ tên cũ), chạy lại lệnh kiểm. Còn thấy IP thì chưa được phát hành. Đọc thêm trường `WorkstationName` của 4624/4625 để chắc không còn tên máy cá nhân.
Không luật nào đọc 4624/4625 nên bỏ các sự kiện này không đổi kết quả luật, nhưng tổng số sự kiện của kênh Security sẽ khác bản dùng để phân tích; ghi số đã bỏ vào ghi chú của Release.

**Bước 2. Đóng gói.** Không đóng gói `ground_truth_sql.log` và `ground_truth_variant.log`, chỉ phát hành bản CSV đã tách (lý do: `docs/METHODOLOGY.md` mục 7).
```bash
cd 04_evaluation_and_datasets
C=notebooks_and_scripts/convert_sqlcmd_gt_log.py
for S in seed_1 seed_2; do python3 -I $C $S/ground_truth_sql.log $S/ground_truth_sql.csv; done
python3 -I $C seed_2/ground_truth_variant.log seed_2/ground_truth_variant.csv --variant
# 22 tệp .evtx (seed_1: 9, seed_2: 13) + ground truth dạng CSV + bảng SID của từng seed
zip clinic-evtx-dataset-v1.0.zip evtx_master_datasets/seed_[12]/*.evtx seed_[12]/ground_truth.csv seed_[12]/ground_truth_sql.csv \
  seed_[12]/sid_samaccountname_map.csv seed_2/ground_truth_variant.csv seed_2/ground_truth_drift.csv
unzip -l clinic-evtx-dataset-v1.0.zip          # kiểm đủ 22 .evtx, không có tệp .log
```
**Bước 3. Tạo release** (cần `gh` đã đăng nhập):
```bash
gh release create v1.0-dataset clinic-evtx-dataset-v1.0.zip \
  --title "Clinic EVTX dataset v1.0" \
  --notes "22 tệp .evtx của hai seed (3 máy, gồm hai đợt biến thể ở seed_2) và ground truth dạng CSV. Log gốc của lab, bệnh nhân và nhân viên đều là dữ liệu giả lập. Xem README_DATASET_MANIFEST.md."
```
> Giới hạn: ≤2GB/tệp cho release, đủ rộng cho dataset lab. Nếu dataset lớn hơn, tách nhiều zip theo máy.
