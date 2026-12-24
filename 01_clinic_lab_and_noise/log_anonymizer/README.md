# Khử nhận dạng dữ liệu bệnh nhân

Hai đường dưới đây là che hẳn (redact, pipeline) và giả danh hóa (pseudonymization, script băm), đều chưa phải ẩn danh hóa thật. Tên thư mục và tên file giữ chữ `anonymize` để không đổi đường dẫn đã dùng.

## 1 — Live (log vào SIEM): ES ingest pipeline `emr-anonymize`
Luồng nạp log là `.evtx -> Winlogbeat -> Elasticsearch`. Winlogbeat không chạy được script ngoài, nên che dữ liệu ở Elasticsearch ingest pipeline: Winlogbeat gửi sang ES, ES chạy pipeline `emr-anonymize` (redact CCCD/BHYT/tên bằng `gsub`) trước khi lưu index. Cách này giữ nguyên trường ECS nên luật KQL/Sigma chạy bình thường.

Bật theo đúng thứ tự ở `04_evaluation_and_datasets/REPLAY_RUNBOOK.md` Phụ lục A: PUT `clinic-classic-fields` (mục 4.1) trước, rồi mới PUT `emr-anonymize`, rồi đổi `pipeline:` trong `winlogbeat_evtx_replay.yml`. `emr-anonymize` gọi `clinic-classic-fields` ở bước đầu; thiếu pipeline này thì mọi document rơi vào `on_failure`, bỏ qua `winlogbeat-8.12.2-routing` và mất trường ECS.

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
> **Không dùng cho `ground_truth_sql.log`:** chỉ phát hành `ground_truth_sql.csv`. Lý do: `docs/METHODOLOGY.md` mục 7.

Script này băm (SHA-256 + salt, giữ 10 ký tự để đối sánh tương quan), khác pipeline live (redact hẳn). Không đọc `.evtx` trực tiếp vì file ẩn danh dạng text/JSON nếu nạp lại bằng Filebeat sẽ mất ánh xạ ECS.

## Vì sao tách 2 làn
- Cách 1 giữ ECS để phân tích; redact là đủ cho an toàn vận hành.
- Cách 2 tạo bản sao công khai có thể đối sánh (hash) để kiểm chứng mà không lộ PII.
