# Khử nhận dạng dữ liệu bệnh nhân

Hai đường dưới đây là che hẳn (redact, pipeline) và giả danh hóa (pseudonymization, script băm), đều chưa phải ẩn danh hóa thật. Tên thư mục và tên file giữ chữ `anonymize` để không đổi đường dẫn đã dùng.

## 1 — Live (log vào SIEM): ES ingest pipeline `emr-anonymize`
Dùng khi Winlogbeat chạy ngay trên DC, máy chủ SQL và máy trạm. Winlogbeat không chạy được script ngoài, nên che dữ liệu ở Elasticsearch: Winlogbeat gửi sang ES, ES chạy pipeline `emr-anonymize` trước khi lưu index. Pipeline thay mọi giá trị trong dấu nháy đơn của câu lệnh chạm `HoSoBenhAn` (33205, và cả dòng lệnh trong Sysmon 1, script trong 4104), chỉ giữ mã hồ sơ, và giữ nguyên trường ECS nên luật KQL/Sigma chạy bình thường.

- Cấu hình mẫu: `02_telemetry_and_scenarios/telemetry_configs/winlogbeat_live_example.yml`.
- Các bước cài và kiểm: `04_evaluation_and_datasets/REPLAY_RUNBOOK.md` Phụ lục A. Phải PUT `clinic-classic-fields` trước `emr-anonymize`; thiếu thì mọi document rơi vào `on_failure`, bỏ qua `winlogbeat-8.12.2-routing` và mất trường ECS.
- Phép thử với dữ liệu giả: `docs/manual_verification/05_khu_nhan_dang_live.py`.
- Chỗ còn lọt và việc chưa thử: `docs/METHODOLOGY.md` mục 7.

Dataset replay của đồ án không dùng đường này mà dùng `emr-anonymize-postingest` (RUNBOOK mục 4.2).

## 2 — EXPORT/SHARE (văn bản công khai): `anonymize_sensitive_emr_logs.py`
Dùng cho file văn bản công khai: CSV cảnh báo xuất từ Kibana, log mẫu cho phụ lục, hoặc bộ `.evtx` đã convert ra text/JSON để phát hành dataset.
```bash
# Bắt buộc: đặt salt qua biến môi trường EMR_ANON_SALT trước khi chạy (script thoát ngay nếu chưa đặt).
# Salt không hardcode vì salt công khai + CCCD không gian hẹp -> dễ brute-force. Dùng cùng một salt cho mọi file
# để các giá trị băm đối sánh tương quan được giữa các file.
export EMR_ANON_SALT="chuoi-bi-mat-cua-ban"        # Windows PowerShell: $env:EMR_ANON_SALT="chuoi-bi-mat-cua-ban"
python3 -I anonymize_sensitive_emr_logs.py -i alerts_export.csv -o alerts_export_public.csv
```
> **Kiểm lại bằng mắt trước khi công khai:** script vẫn để lọt họ tên ngoài danh sách mẫu và giá trị trong `INSERT ... VALUES`.
>
> **Không dùng cho `ground_truth_sql.log`:** chỉ phát hành `ground_truth_sql.csv`. Lý do: `docs/METHODOLOGY.md` mục 7.

Script này băm (SHA-256 + salt, giữ 10 ký tự để đối sánh tương quan), khác pipeline live (redact hẳn). Không đọc `.evtx` trực tiếp vì file ẩn danh dạng text/JSON nếu nạp lại bằng Filebeat sẽ mất ánh xạ ECS.

## Vì sao tách 2 làn
- Cách 1 giữ ECS để phân tích; redact là đủ cho an toàn vận hành.
- Cách 2 tạo bản sao công khai có thể đối sánh (hash) để kiểm chứng mà không lộ PII.
