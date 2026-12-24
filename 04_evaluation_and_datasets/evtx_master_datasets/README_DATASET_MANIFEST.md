# Đặc tả Tập dữ liệu `.evtx` (Master Dataset Manifest)

> Phương pháp: phát lại nhật ký tĩnh (Deterministic Log Replay).
> `.evtx` không nằm trong repo (bị `.gitignore`) -> phân phối qua **GitHub Release** (mục 4).

## 1. Danh mục `.evtx` (9 tệp, khớp AWS_EC2_3VM_DEPLOYMENT_GUIDE.md §8)

Xuất thiếu bất kỳ tệp nào dưới đây sẽ làm kịch bản tương ứng bị bỏ lọt tấn công oan (xem bảng Event ID -> log ở guide §11).

| Tệp | Máy | Kênh log | Event ID | Dùng cho |
| --- | --- | --- | --- | --- |
| `dc01_security_4769_4624_4625.evtx` | DC01 | Security | 4769, 4624, 4625 | SC2 (gồm 2A/2B/2C + 2D sweep nhiều SPN); nhiễu giao ca |
| `dc01_directory_service_1644.evtx` | DC01 | Directory Service | 1644 | SC1-1B (ADSI low-and-slow) + SC1-1C (ADSI burst tần suất cao) |
| `dc01_sysmon.evtx` | DC01 | Sysmon/Operational | 1 | đối chiếu |
| `srv02_application_33205_15457.evtx` | SRV02 | Application | 33205, 15457 | SC3 (audit/xp_cmdshell) |
| `srv02_security_5140_5145.evtx` | SRV02 | Security | 5140, 5145 | nhiễu nền: truy cập SMB `BenhAn$` (không luật nào dùng) |
| `srv02_sysmon_sqlservr.evtx` | SRV02 | Sysmon/Operational | 1 | SC3-P3 (sqlservr->cmd) |
| `ws01_security.evtx` | WS01 | Security | 4624/4625 | đăng nhập máy trạm |
| `ws01_sysmon_setspn.evtx` | WS01 | Sysmon/Operational | 1 | SC1-1A (setspn/SharpHound) |
| `ws01_powershell_4104.evtx` | WS01 | PowerShell/Operational | 4104 | lớp endpoint bổ trợ SC1/SC2 (EP-PS-4104) |

## 2. Ẩn danh hóa
Dữ liệu bệnh nhân là giả lập, bản phát hành công khai được che PII bằng `01_clinic_lab_and_noise/log_anonymizer/` (xem README ở thư mục đó. 2 cách: ES ingest pipeline khi nạp, script `.py` khi xuất file văn bản/chia sẻ).

## 3. Ground truth (gán nhãn thời gian)
| File | Máy | Nội dung | Gán nhãn |
| --- | --- | --- | --- |
| `ground_truth.csv` | WS01 | `timestamp,scenario,phase` (SC1/SC2, START/END) | khoảng tấn công SC1, SC2 |
| `ground_truth_sql.log` | SRV02 | output sqlcmd chứa `SYSUTCDATETIME()` (P2/P3/P4/P4C/P5) | khoảng tấn công SC3 |
| `ground_truth_variant.log` | SRV02 | như trên, cho biến thể tắt audit trước | mục 6b của RUNBOOK |

`ground_truth.csv` còn có dòng `BASELINE,MARK` (hết nhiễu nền, dùng tính ngưỡng V3). Kèm theo là `sid_samaccountname_map.csv` (DC01, cột `SID,SamAccountName`), cần cho RUNBOOK mục 4.3; bảng chỉ chứa tài khoản giả lập của lab.

Quy ước: cảnh báo trong [START,END] một pha -> TP (hoặc FN nếu bỏ lọt); ngoài khoảng -> FP.

## 4. Phân phối dataset qua GitHub Release

**Vì sao Release (không Git LFS):** dataset tĩnh, sinh 1 lần, người đọc chỉ tải 1 lần để replay. Release giữ repo nhẹ, không tốn quota LFS, không yêu cầu người clone cài `git-lfs`.

### 4.1. Cách tải dataset về để replay
- Vào tab **Releases** của repo -> tải `clinic-evtx-dataset-v1.0.zip` -> giải nén vào thư mục này.
- Hoặc bằng `gh`:
  ```bash
  gh release download v1.0-dataset -p "clinic-evtx-dataset-v1.0.zip"
  unzip clinic-evtx-dataset-v1.0.zip -d .
  ```

### 4.2. Cách publish dataset
```bash
# 0) Khử nhận dạng trước khi công khai: ground_truth_sql.log chứa kết quả SELECT (dữ liệu bệnh án mẫu) ->
#    không đóng gói .log thô, và không dựa vào anonymize_sensitive_emr_logs.py để làm sạch .log (script chỉ che
#    giá trị dạng Cột='...' trong câu lệnh, không che đầu ra dạng bảng của SELECT). Chỉ phát hành
#    ground_truth_sql.csv (do convert_sqlcmd_gt_log.py tách ra - chỉ còn timestamp,scenario,phase, không có kết quả).
cd 04_evaluation_and_datasets/evtx_master_datasets
python3 -I ../notebooks_and_scripts/convert_sqlcmd_gt_log.py ground_truth_sql.log ground_truth_sql.csv
python3 -I ../notebooks_and_scripts/convert_sqlcmd_gt_log.py ground_truth_variant.log ground_truth_variant.csv --variant
# 1) Gom 10 .evtx (gồm biến thể) + 3 ground truth (dạng CSV đã tách kết quả) + bảng SID thành 1 zip
zip clinic-evtx-dataset-v1.0.zip *.evtx ground_truth.csv ground_truth_sql.csv ground_truth_variant.csv sid_samaccountname_map.csv

# 2) Tạo release và đính file (cần gh đã đăng nhập)
gh release create v1.0-dataset clinic-evtx-dataset-v1.0.zip \
  --title "Clinic EVTX dataset v1.0" \
  --notes "10 tệp .evtx (3 máy, gồm biến thể SC3) + ground truth (CSV đã tách kết quả). Dữ liệu giả lập, đã khử nhận dạng. Xem README_DATASET_MANIFEST.md."
```
> Giới hạn: ≤2GB/tệp cho release, đủ rộng cho dataset lab. Nếu dataset lớn hơn, tách nhiều zip theo máy.
