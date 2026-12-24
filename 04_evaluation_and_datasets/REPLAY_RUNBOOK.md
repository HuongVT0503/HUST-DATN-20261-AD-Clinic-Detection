# Runbook: nạp `.evtx` vào ELK, chạy luật V1→V4, xuất số

> Pha phân tích offline (sau khi đã có `.evtx` + ground truth từ AWS). Máy 8GB RAM, ELK trên WSL2 Docker.
> Mọi lệnh gõ tuần tự từ trên xuống. Kết quả mỗi seed ghi vào thư mục riêng (`seed_1/`, `seed_2/`) để không ghi đè nhau.

## 0. Yêu cầu trước
- Đã có các `.evtx` trong `04_evaluation_and_datasets/evtx_master_datasets/` (danh sách đầy đủ ở `AWS_EC2_3VM_DEPLOYMENT_GUIDE.md` mục 8). Phải đủ **9 nguồn**: Sysmon (DC01/SRV02/WS01), Security (DC01/SRV02/WS01), Directory Service (DC01, chứa 1644), Application (SRV02, chứa 33205/15457) và **PowerShell/Operational (WS01, chứa 4104)** — thiếu kênh 4104 thì lớp bổ trợ `EP-PS-4104` không có log để chạy.
- Đã có `ground_truth.csv` (WS01: SC1/SC2 và mốc `BASELINE,MARK`), `ground_truth_sql.log` (SRV02, SC3) và `sid_samaccountname_map.csv` (DC01). Copy cả 3 vào thư mục của seed (`04_evaluation_and_datasets/seed_1/`).
- `winlogbeat.exe` **đúng bản `8.12.2`** (phải khớp tag `winlogbeat-8.12.2-routing` hard-code trong các pipeline ở repo; tải bản khác như 8.12.1/8.12.3 sẽ lỗi gọi routing pipeline): https://www.elastic.co/downloads/beats/winlogbeat

**Phân loại PII và quy ước git cho thư mục này:**
- `.evtx` (Event 33205) chỉ ghi **câu lệnh SQL**, không ghi kết quả truy vấn — đúng cơ chế SQL Server Audit.
- `ground_truth_sql.log` / `ground_truth_variant.log` chứa cả kết quả `SELECT` (lý do không phát hành: `docs/METHODOLOGY.md` mục 7).
- Vì vậy: `.evtx`, `ground_truth*.csv/log` (raw dataset) **không push git**, phát hành sau qua GitHub Release riêng.
- `alerts_exported_csv/*.csv` (đã qua pipeline ẩn danh mục 4.2), các file `*_labeled.csv`, `metrics_*.csv`, `figures/*.png` **push bình thường** — đây là kết quả phân tích.

## 1. Bật ELK
```bash
cd 03_siem_rules_v1_to_v4/elk_docker_wsl2
mkdir -p esdata && sudo chown -R 1000:0 esdata   # ES chạy uid 1000; thiếu bước này -> AccessDeniedException node.lock
docker compose up -d
# đợi ~1 phút: http://localhost:9200 (JSON) và http://localhost:5601 (Kibana)
```
Máy 8GB: WSL2 mặc định chỉ được ~50% RAM, ES (heap 1.5GB) + Kibana dễ bị OOM (`docker ps -a` thấy `Exited (137)`). Cách xử lý:
- Tạo `%UserProfile%\.wslconfig` với `[wsl2]` / `memory=5GB` / `swap=4GB`, rồi `wsl --shutdown`.
- Khi nạp `.evtx` (mục 2) thì `docker compose stop kibana`; nạp xong mới `docker compose start kibana`.

## 2. Nạp từng `.evtx` (deterministic replay)
Winlogbeat đọc `.evtx` qua Windows Event Log API nên **chạy `winlogbeat.exe` trên Windows** (ES trong WSL2 vẫn gọi được qua `localhost:9200`). Config dùng routing pipeline `winlogbeat-%{[agent.version]}-routing` (bắt buộc, thiếu thì không có `process.command_line`/`process.parent.name` → luật Sysmon 0 hit).

File config `winlogbeat_evtx_replay.yml` nằm ở `02_telemetry_and_scenarios/telemetry_configs/`. Copy `winlogbeat.exe` + file config này vào **cùng một thư mục làm việc** (ví dụ `03_siem_rules_v1_to_v4/elk_docker_wsl2/`) để khỏi gõ đường dẫn dài:
```powershell
copy ..\..\02_telemetry_and_scenarios\telemetry_configs\winlogbeat_evtx_replay.yml .
```
**Đường dẫn `.evtx`:** trên máy phân tích, `.evtx` nằm ở `04_evaluation_and_datasets/evtx_master_datasets/`. Trước khi chạy, copy chúng sang `C:\evtx\` (các lệnh dưới dùng đường dẫn tuyệt đối này cho gọn và ổn định):
```powershell
mkdir C:\evtx 2>$null
copy ..\..\04_evaluation_and_datasets\evtx_master_datasets\*.evtx C:\evtx\
```
**Trước khi nạp — đặt mapping `wildcard` cho các trường bản-chữ-thường (bắt buộc, một lần).** Các trường `ScriptBlockText_lc` (ScriptBlock của script tấn công dài ~1.600–2.500 ký tự), `statement_lc`, `SearchFilter_lc` nếu để kiểu `keyword` mặc định sẽ bị `ignore_above` (~1024) cắt âm thầm → không index được giá trị dài → luật V4 và `EP-PS-4104` bỏ lọt. Đặt mapping kiểu `wildcard` (không giới hạn độ dài) qua index template trước khi có doc đầu tiên, để khỏi phải nạp lại. Chạy trong WSL2 (ES đã lên ở §1):
```bash
curl -s -X PUT "localhost:9200/_index_template/clinic-replay-lc" -H 'Content-Type: application/json' -d '{
  "index_patterns": ["winlogbeat-clinic-replay-*"],
  "priority": 500,
  "template": { "mappings": { "properties": { "winlog": { "properties": { "event_data": { "properties": {
    "ScriptBlockText_lc": { "type": "wildcard" },
    "statement_lc":       { "type": "wildcard" },
    "SearchFilter_lc":    { "type": "wildcard" }
  }}}}}}}
}'
```
> `priority: 500` cao hơn template của Winlogbeat nên mapping này được ưu tiên cho 3 trường trên; các trường khác vẫn theo template Winlogbeat. (Kiểu `wildcard` lưu nguyên giá trị dài và vẫn truy vấn được wildcard như `keyword`.)

```powershell
# Chạy 1 lần để cài sẵn ingest pipeline của Winlogbeat vào ES:
.\winlogbeat.exe setup --pipelines -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\dc01_sysmon.evtx"
# Mỗi .evtx chạy 1 lần (đọc tĩnh, hết file tự dừng) — đúng 9 tệp cho tập đánh giá chính:
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\dc01_directory_service_1644.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\dc01_security_4769_4624_4625.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\dc01_sysmon.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\srv02_application_33205_15457.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\srv02_security_5140_5145.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\srv02_sysmon_sqlservr.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\ws01_security.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\ws01_sysmon_setspn.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\ws01_powershell_4104.evtx"   # tệp thứ 9 (kênh PowerShell/Operational, Event 4104) - thiếu thì EP-PS-4104 không có log
# Lưu ý: không nạp biến thể SC3 "tắt audit trước" vào index chính này (sẽ đếm SC3 hai lần, làm bẩn Precision/DR).
#        Biến thể chạy ở mục 6b, vào index riêng.
```
Nạp lại từ đầu: `curl -X DELETE "http://localhost:9200/winlogbeat-clinic-replay-*"` + xóa `evtx-registry.yml` (registry nhớ vị trí đã đọc). (Lưu ý: `winlogbeat_evtx_replay.yml` đặt `setup.ilm.enabled: false` + `index: winlogbeat-clinic-replay-%{+yyyy.MM.dd}` nên đây là index thường theo ngày, không phải data stream — lệnh `DELETE /_data_stream/...` sẽ trả 404; xóa theo pattern index như trên.) Nếu ES ngắt giữa chừng (Winlogbeat báo `retry`), event gửi lại có thể trùng → nạp lại từ đầu, kiểm trùng ở mục 3.

## 3. Xác nhận log đã vào index
```bash
curl "http://localhost:9200/winlogbeat-clinic-replay-*/_count"
for c in 1 1644 4104 4769 4624 4625 5140 5145 33205 15457; do
  echo -n "$c: "; curl -s "http://localhost:9200/winlogbeat-clinic-replay-*/_count?q=event.code:$c"; echo
done
curl -s "http://localhost:9200/winlogbeat-clinic-replay-*/_count?q=_exists_:process.command_line"   # >0 = routing pipeline chạy đúng
```
Nếu một `event.code` kỳ vọng = 0 → đã xuất thiếu `.evtx` đó (quay lại mục 8 của guide). Mã `4104` = 0 nghĩa là chưa nạp `ws01_powershell_4104.evtx`.

## 4. Chuẩn hóa dữ liệu trong index

### 4.1. Tách trường cho event "classic" (1644, 33205)
Máy phân tích không phải DC/SQL Server nên Winlogbeat không dịch được mô tả 1644/33205: không có `message`, dữ liệu nằm ở `param1..param17` (33205 `param1` là blob dài, vượt `ignore_above` của trường `keyword` trong mapping mặc định Winlogbeat nên **không index được** — đó là lý do phải tách ra trường riêng). Pipeline `clinic-classic-fields` (đồ án tự viết) đổi sang tên trường theo Sigma: 1644 → `SearchFilter`, `SubjectUserName`, `IpAddress` + `source.ip`; 33205 → `statement`, `action_id`, `object_name`, `server_principal_name`… và `single_record_lookup` (`true` khi cả câu đúng mẫu tra cứu một `MaBenhAn`; SC3-V4 dùng để miễn trừ `SVC_HIS_Report`).
```bash
cd 03_siem_rules_v1_to_v4/elk_docker_wsl2
python3 -I -c "import json,sys;d=json.load(open(sys.argv[1]));[d.pop(k) for k in list(d) if k.startswith('_comment')];print(json.dumps(d))" clinic_classic_fields_pipeline.json \
| curl -s -X PUT "localhost:9200/_ingest/pipeline/clinic-classic-fields" -H 'Content-Type: application/json' --data-binary @-
curl -s -X POST "localhost:9200/winlogbeat-clinic-replay-*/_update_by_query?pipeline=clinic-classic-fields&conflicts=proceed&q=event.code:(1644%20OR%2033205)"
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=_exists_:winlog.event_data.SearchFilter"   # = số 1644
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=_exists_:winlog.event_data.action_id"      # = số 33205 (thấp hơn: có sự kiện tách trường lỗi, mở 1 document để xem)
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=winlog.event_data.single_record_lookup:true"  # > 0 (tra cứu lẻ của HIS và P4C)
```

### 4.2. Khử nhận dạng dataset replay (bắt buộc cho đồ án — chạy sau 4.1, một lần)
Lý do tách riêng: `statement`/`SearchFilter` chỉ sinh ra sau khi `clinic-classic-fields` chạy (4.1), nên ẩn danh phải chạy sau. Dùng pipeline rút gọn `emr-anonymize-postingest` (không forward sang routing pipeline, khác bản ở **Phụ lục A** dành cho nạp trực tiếp từ DC/SQL thật). Pipeline này cũng tạo các trường chữ thường `statement_lc`, `SearchFilter_lc`, `ScriptBlockText_lc` mà luật V4 và `EP-PS-4104` dùng.

Pipeline này chỉ che định danh trực tiếp (CCCD, BHYT, họ tên) và là bản thử theo lược đồ lab; phạm vi và giới hạn: `docs/METHODOLOGY.md` mục 7. Câu lệnh trong lab chỉ chứa tên cột và mã hồ sơ giả lập, nên không có giá trị nào bị thay thế là bình thường.
```bash
cd 03_siem_rules_v1_to_v4/elk_docker_wsl2
python3 -I -c "import json,sys;d=json.load(open(sys.argv[1]));[d.pop(k) for k in list(d) if k.startswith('_comment')];print(json.dumps(d))" emr_anonymize_postingest_pipeline.json \
| curl -s -X PUT "localhost:9200/_ingest/pipeline/emr-anonymize-postingest" -H 'Content-Type: application/json' --data-binary @-
curl -s -X POST "localhost:9200/winlogbeat-clinic-replay-*/_update_by_query?pipeline=emr-anonymize-postingest&conflicts=proceed&q=event.code:(1644%20OR%2033205%20OR%204104)"
#   q= giới hạn chỉ 3 event.code mà pipeline xử lý (1644/33205/4104). Không có q= thì ES đọc+ghi đè cả chục nghìn
#   doc 4624/4625/4769/Sysmon vô can trên heap 1.5GB (máy 8GB) -> dễ timeout/OOM.
# Xác nhận pipeline đã chạy: khi gsub 0 match (bình thường), đếm *REDACTED* sẽ = 0 nên không chứng minh được gì.
#   Thứ chứng minh pipeline chạy là các trường *_lc đã được tạo (từng cặp phải bằng nhau và > 0):
for F in statement statement_lc SearchFilter SearchFilter_lc ScriptBlockText ScriptBlockText_lc; do
  echo -n "$F: "; curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=_exists_:winlog.event_data.$F"; echo
done
# (Tham khảo) nếu dataset có literal thì 2 lệnh dưới > 0; = 0 là bình thường khi không có literal:
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=winlog.event_data.statement:*REDACTED*"; echo
```
Nếu cặp `*_lc` nào = 0 thì luật V4 / `EP-PS-4104` tương ứng sẽ ra 0 cảnh báo — kiểm lại 4.1/4.2 trước khi sang mục 5.

**Bẫy `ignore_above` với `ScriptBlockText_lc` (bắt buộc kiểm cho EP-PS-4104):** `ScriptBlockText` của script tấn công SC1/SC2 dài ~1.600–2.500 ký tự. Nếu `ScriptBlockText_lc` bị ánh xạ là `keyword` với `ignore_above` mặc định (~1024) thì các giá trị dài **không được index** → `_exists_:ScriptBlockText_lc` sẽ **nhỏ hơn** `_exists_:ScriptBlockText` (không phải chỉ khi = 0), và `EP-PS-4104` bỏ lọt. Kiểm mapping thực tế rồi sửa nếu cần:
```bash
# So 2 số: ScriptBlockText vs ScriptBlockText_lc (phải bằng nhau; _lc nhỏ hơn = bị ignore_above cắt)
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_mapping/field/winlog.event_data.ScriptBlockText_lc?pretty" | grep -A3 ignore_above
```
Nếu `_lc` nhỏ hơn: tức là index template `wildcard` ở **mục 2** chưa được áp trước khi nạp doc đầu tiên (mapping đã bị suy ra `keyword` + `ignore_above`). Cách sửa đúng là làm lại mục 2 (đặt lại index template kiểu `wildcard` cho `ScriptBlockText_lc`/`statement_lc`/`SearchFilter_lc`) rồi **xóa index replay và nạp lại từ đầu** — không đổi sang `text`/`keyword` (sẽ làm truy vấn wildcard KQL hoạt động khác đi, lệch với luật V4/EP đã viết cho `wildcard`). Giá trị `param1` của 33205 cũng theo nguyên lý này (xem Phụ lục B) — đó là lý do tách trường ở 4.1.

Regex CCCD trên `message` chỉ chạy với 33205 vì mẫu này khớp nhầm Logon GUID toàn số 0 của 4624 (Phụ lục B). Hai trường đã tách là `statement` (33205) và `SearchFilter` (1644) thì chạy riêng, không bị lỗi này.

### 4.3. Điền tên tài khoản cho Event 4104 (sau 4.2, trước khi xuất CSV)
4104 chỉ ghi SID. Máy phân tích ngoài miền không đổi được SID ra tên, nên `winlog.user.name` trống và bộ lọc tài khoản dịch vụ của `EP-PS-4104` không có tác dụng. Pipeline dưới điền tên từ bảng xuất ở guide §8, chỉ điền chỗ còn trống nên chạy lại không sao:
```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
export SEED=../seed_1               # seed đánh giá: ../seed_2
python3 -I build_sid_enrich_pipeline.py $SEED/sid_samaccountname_map.csv \
| curl -s -X PUT "localhost:9200/_ingest/pipeline/clinic-sid-enrich" -H 'Content-Type: application/json' --data-binary @-
curl -s -X POST "localhost:9200/winlogbeat-clinic-replay-*/_update_by_query?pipeline=clinic-sid-enrich&conflicts=proceed&refresh=true&q=event.code:4104"
# Kiểm: số thứ hai phải > 0 và gần bằng số thứ nhất (tài khoản máy và SYSTEM không có trong bảng)
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=event.code:4104"; echo
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=event.code:4104%20AND%20_exists_:winlog.user.name"; echo
```
Số thứ hai bằng 0: kiểm hai cột `SID,SamAccountName` của bảng, và bảng phải xuất từ đúng lần dựng lab đó (SID đổi sau mỗi lần dựng lại miền).

### 4.4. Đếm sự kiện theo nguồn log (sau 4.1, 4.2)
```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
mkdir -p ../seed_1
python3 -I count_events_by_source.py --out ../seed_1/event_counts.csv
```
Script chỉ đọc (`_count` API). Danh sách câu đếm ở `event_count_queries.csv` (Lucene, sửa được). Trường không có trong index thì in `THIEU_TRUONG`. Tổng **9 nguồn** (`bang=nguon_log`) phải bằng tổng index (script tự in số nguồn thực tế). File biến thể SC3 không nằm trong index chính (mục 2) nên không có trong phép đếm này.

## 5. Chạy V1→V4, xuất cảnh báo ra CSV
Trước khi xuất, lưu phiên bản luật của lần chạy (luật phải commit trước; import lại saved query nếu `.ndjson` đổi):
```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
python3 -I save_rule_version.py ../seed_1
python3 -I save_rule_version.py ../seed_2 --compare ../seed_1   # seed 2: báo lỗi nếu luật khác seed 1
```
1. Kibana → Stack Management → **Advanced Settings**: `dateFormat:tz` = `UTC`, `dateFormat` = `YYYY-MM-DDTHH:mm:ss.SSSZ` (cột `@timestamp` trong CSV là ISO UTC, khớp ground truth).
2. Stack Management → **Data Views** → tạo `winlogbeat-clinic-replay-*` (time field `@timestamp`).
3. Stack Management → **Saved Objects** → Import `kql_queries/elastic_kibana_saved_queries.ndjson`.
4. Discover → data view trên → khoảng thời gian phủ hết dataset → thêm cột:
   `event.code`, `winlog.computer_name`, `source.ip`, `winlog.user.name`, `winlog.event_data.SubjectUserName`, `winlog.event_data.TargetUserName`, `winlog.event_data.ServiceName`, `winlog.event_data.TicketEncryptionType`, `process.command_line`, `winlog.event_data.ScriptBlockText`, `message`, `winlog.event_data.SearchFilter`, `winlog.event_data.action_id`, `winlog.event_data.object_name`, `winlog.event_data.statement`, `winlog.event_data.server_principal_name`.
   (`ScriptBlockText` + `winlog.user.name` cho `EP-PS-4104`; `server_principal_name`/`action_id`/`object_name` cho SC3.) Kibana chỉ xuất CSV các cột đã chọn, thiếu cột thì script báo lỗi.
5. Mở lần lượt **13 saved query** → ghi số hit → Share → **CSV Reports** → tải về, đặt tên trong `../seed_1/alerts_exported_csv/`:
   - 12 luật V1–V4: `alerts_v{1..4}_sc{1..3}.csv`.
   - `EP_PS_ScriptBlock_Recon_Kerberoast_4104`: `alerts_ep_ps_4104.csv`.
6. **Kiểm cắt cụt CSV:** Kibana CSV Reports mặc định giới hạn `xpack.reporting.csv.maxSizeBytes` (10 MB) và cắt im lặng. Với mỗi file (đặc biệt V2 cố tình bùng nổ FP, kèm cột `message`/`ScriptBlockText`/`statement`), đối chiếu **số bản ghi CSV** phải bằng **số hit trên Discover**. Không dùng `wc -l`: các cột `message`/`ScriptBlockText`/`statement` chứa ký tự xuống dòng `\n` trong 1 ô nên `wc -l` đếm dòng vật lý ≠ số bản ghi (sẽ vọt cao giả). Dùng trình đọc CSV đúng chuẩn:
   ```bash
   for f in ../seed_1/alerts_exported_csv/*.csv; do echo -n "$f: "; \
     python3 -I -c "import sys,pandas as pd; print(len(pd.read_csv(sys.argv[1])))" "$f"; done
   ```
   Nếu lệch (CSV ít hơn hit) → bị cắt: tăng `maxSizeBytes` trong `kibana.yml` rồi xuất lại, hoặc thu hẹp khoảng thời gian/bớt cột `message`.
7. **V3:** saved query V3 chỉ lọc nền; ngưỡng áp trong script ở mục 6 (`--threshold/--window/--group-col`). Không dùng Elastic Threshold rule vì Alerting cần bật security, và rule chỉ chạy trên dữ liệu "now", không quét log replay quá khứ.

## 6. Gán nhãn + tính số + vẽ

### 6.1. Môi trường Python
Các script `.py` cần `pandas` và `matplotlib`. Trên Ubuntu/Debian mới (PEP 668), tạo venv một lần:
```bash
cd ~/HUST-DATN-20261-AD-Clinic-Detection
sudo apt install -y python3-venv   # hoặc python3.<bản>-venv
python3 -m venv .venv
source .venv/bin/activate           # chạy lại mỗi khi mở terminal mới
pip install pandas matplotlib
```

### 6.2. Chuyển đổi ground truth + gán nhãn V1/V2/V4
```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
export SEED=../seed_1               # đổi thành ../seed_2 khi chạy seed đánh giá (xem 6.5)
# Mỗi seed có ground truth riêng (mốc tấn công khác nhau) -> để trong $SEED/, không dùng chung
# ../evtx_master_datasets/ (nếu dùng chung, seed_2 sẽ bị chấm bằng mốc của seed_1 -> 0% TP / 100% FP).
# ground_truth.csv (WS01) có header (timestamp,scenario,phase) -> label_alerts tự nhận (có fallback cho file cũ không header).
# ground_truth_sql.log (đầu ra sqlcmd, encoding UTF-8/UTF-16, có/không BOM tùy Windows) -> convert bằng script, không sửa tay:
python3 -I convert_sqlcmd_gt_log.py $SEED/ground_truth_sql.log $SEED/ground_truth_sql.csv
GT="$SEED/ground_truth.csv $SEED/ground_truth_sql.csv"
# --collapse-window: gom event-level -> alert-level cho V1/V2/V4 (đồng nhất đơn vị đo với V3, và Precision
#   không bị số vòng lặp trong script tấn công thao túng). Cửa sổ 5min chọn trước khi xem số. Gom chạy sau
#   khi gán nhãn (label-first): sự kiện nền đầu cửa sổ không kéo cả pha tấn công thành FP.
#   Cột nhóm khác nhau theo kịch bản (33205/1644 không có source.ip -> nhóm theo định danh của nguồn tương ứng).
#   Giữ cột n_events để đối chiếu cách đếm event.
for V in v1 v2 v4; do for S in 1 2 3; do
  # --attack-ip: chỉ tính TP khi vé/truy vấn đến từ WS01 (loại nhiễu nền từ DC01/SRV02 rơi trùng cửa sổ).
  #   SC1-V1 là Sysmon (không có source.ip) nên bỏ qua; SC1 (V2/V4) và SC2 (đều dựa 4769 có source.ip) thì áp.
  IP=""; GRP=""
  if   [ $S = 1 ] && [ $V != v1 ]; then IP="--attack-ip 172.31.10.30";
  elif [ $S = 2 ];                 then IP="--attack-ip 172.31.10.30"; fi
  # Cột gom nhóm theo kịch bản (nhiều cột cách nhau bởi dấu phẩy): SC2 theo TargetUserName (tránh trộn SVC_HIS_Sync
  # với tài khoản bị chiếm); SC1 V2/V4 theo SubjectUserName + source.ip (chỉ source.ip sẽ gộp 1644 hợp lệ của
  # SVC_HIS_Sync và IT_Admin cùng từ WS01 -> làm FP thấp hơn thật); SC3 theo server_principal_name (33205 không có
  # source.ip); SC1-V1 Sysmon không có source.ip -> để trống, script chỉ gom theo label+matched_scenario (mặc định của script cũng là rỗng).
  # SC3-V1 là Sysmon trên SRV02, không có server_principal_name -> cũng để trống. 15457 cũng không có trường này nên ở
  # SC3-V2/V4 các sự kiện 15457 rơi vào một nhóm rỗng, vẫn tách theo nhãn và pha.
  if   [ $S = 2 ]; then GRP="winlog.event_data.TargetUserName";
  elif [ $S != 2 ] && [ $V = v1 ]; then GRP="";
  elif [ $S = 3 ]; then GRP="winlog.event_data.server_principal_name";
  elif [ $S = 1 ]; then GRP="winlog.event_data.SubjectUserName,source.ip"; fi
  python3 -I label_alerts_from_ground_truth.py $IP --alerts $SEED/alerts_exported_csv/alerts_${V}_sc${S}.csv \
    --force-version ${V^^} --scenario SC${S} --match-scenario --pad 5s --ground-truth $GT \
    --collapse-window 5min --collapse-group "$GRP" \
    --out $SEED/alerts_${V}_sc${S}_labeled.csv
done; done
# Lớp bổ trợ endpoint EP-PS-4104: bắt recon/kerberoast qua PowerShell ScriptBlock trên WS01
# -> chấm với ground truth WS01 (SC1+SC2), không --match-scenario vì lớp này phủ cả SC1 lẫn SC2. Cần làm mục 4.3 trước.
# File đặt tên không có "_sc" nên không lọt vào ma trận V1-V4 ở 6.4; báo cáo riêng như lớp phụ trợ.
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_ep_ps_4104.csv \
  --force-version EP --pad 5s --ground-truth $SEED/ground_truth.csv \
  --collapse-window 5min --collapse-group winlog.user.name \
  --out $SEED/ep_ps_4104_labeled.csv
# Precision/Recall cho lớp EP-PS-4104 (báo cáo riêng, không trộn vào ma trận V1-V4).
# --skip-phases SC2-2C: EP phủ cả SC1+SC2; seed_1 không chạy 2C nên loại khỏi mẫu số (seed_2 bỏ cờ này, như 6.4).
# Không truyền --by-scenario-out cho EP: ep_ps_4104_labeled.csv không có cột 'scenario' (lớp endpoint báo cáo
# như một lớp, phủ cả SC1+SC2) -> script sẽ báo bỏ qua. Chỉ lấy bảng tổng hợp + ma trận theo pha.
python3 -I calculate_confusion_matrix.py --labeled $SEED/ep_ps_4104_labeled.csv \
  --scenario-list SC1 SC2 --versions EP --skip-phases SC2-2C --out $SEED/metrics_ep_ps_4104.csv \
  --by-phase-out $SEED/ep_by_phase.csv
```
> Giới hạn của gán nhãn theo cửa sổ thời gian (nhiễu hợp lệ từ chính WS01 rơi vào lúc tấn công vẫn bị tính TP): `docs/METHODOLOGY.md` mục 8.

### 6.3. V3 (ngưỡng trượt trong script)
Quy tắc chọn ngưỡng (áp cho cả SC1/SC2/SC3): **N = max baseline + 1** (nhỏ nhất mà nền không sinh cảnh báo). `--threshold auto` tự tính N này ở **seed hiệu chỉnh (seed_1)**. Nếu N làm mất kịch bản (`phat_hien_kich_ban = '-'`) thì đó là kết quả thật, ghi nhận — không hạ N cho đẹp số.

> Baseline là các sự kiện trước mốc `BASELINE,MARK` trong `ground_truth.csv` (guide §6.1). Thiếu mốc thì script dừng và báo lỗi. Seed_2 không chạy lại `auto` mà truyền N của seed_1 (mục 6.5).
```bash
# Bước 1 — khảo sát ngưỡng (chỉ in bảng baseline + N, không ghi file):
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_v3_sc1.csv \
  --scenario SC1 --match-scenario --pad 5s --window 1min --group-col source.ip \
  --attack-ip 172.31.10.30 --exclude-source-ip 172.31.10.10,127.0.0.0/8,::1,fe80::/10 --ground-truth $GT --sweep 1-60
# Bước 2 — chạy với ngưỡng auto (in luôn N chọn được):
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_v3_sc1.csv \
  --force-version V3 --scenario SC1 --match-scenario --pad 5s --threshold auto --window 1min \
  --group-col source.ip --attack-ip 172.31.10.30 --exclude-source-ip 172.31.10.10,127.0.0.0/8,::1,fe80::/10 \
  --ground-truth $GT --out $SEED/v3_sc1_labeled.csv
# SC2-V3 = value_count: đếm số SPN riêng biệt (ServiceName) mỗi client (TargetUserName) xin -> bắt kerberoast sweep (SC2-2D).
# --attack-ip 172.31.10.30: chỉ tính TP khi vé đến từ WS01 (nhất quán với SC2-V2/V4 ở 6.2; loại 4769 nền từ DC/SRV02 rơi trùng cửa sổ).
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_v3_sc2.csv \
  --force-version V3 --scenario SC2 --match-scenario --pad 5s --threshold auto --window 10min \
  --group-col winlog.event_data.TargetUserName --distinct-col winlog.event_data.ServiceName \
  --attack-ip 172.31.10.30 --ground-truth $GT --out $SEED/v3_sc2_labeled.csv
# SC3-V3 = kỹ thuật trích xuất lặp từng hồ sơ (pha SC3-P4C).
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_v3_sc3.csv \
  --force-version V3 --scenario SC3 --match-scenario --pad 5s --threshold auto --window 1min \
  --group-col winlog.event_data.server_principal_name --ground-truth $GT --out $SEED/v3_sc3_labeled.csv
```
Ghi chú thiết kế V3 (để ở đây, không nhồi vào comment lệnh):
- **DC01 (SC1):** luật SC1-V3 không áp cho Domain Controller (DC tự truy vấn LDAP nội bộ rất nhiều, không thuộc mối đe dọa "máy trạm quét LDAP"). DC01 tự truy vấn qua IP riêng, `::1` và địa chỉ link-local `fe80::`, có dòng không có IP. Luật, KQL và `--exclude-source-ip` cùng loại các nguồn này và dòng không có `source.ip`, nên DC01 bị loại như nhau ở luật và ở bước gán nhãn.
- **Low-and-slow (SC3):** trích xuất chậm (~10 hồ sơ/phút) nằm dưới ngưỡng cửa sổ 1 phút → ghi vào mục Giới hạn, ngoài phạm vi cửa sổ.
- **Đọc cả bảng bằng một câu:** chỉ sinh 1 sự kiện nên V3 không thấy, SC3-V4 bắt.

### 6.4. Ma trận nhầm lẫn + đồ thị
```bash
# Glob *_sc*_labeled.csv lấy đúng 12 file version×scenario; bỏ qua ep_ps_4104 và v4_variant (tên không có "_sc").
# --combine V3 V4: thêm hàng đánh giá tổ hợp chạy song song (khuyến nghị vận hành trong Playbook).
# seed_1 không chạy SC2-2C -> thêm "--skip-phases SC2-2C" để không tính 2C là bỏ lọt (seed_2 bỏ cờ này).
python3 -I calculate_confusion_matrix.py --labeled $SEED/*_sc*_labeled.csv \
  --scenario-list SC1 SC2 SC3 --versions V1 V2 V3 V4 --combine V3 V4 --skip-phases SC2-2C \
  --out $SEED/metrics_summary.csv \
  --by-scenario-out $SEED/metrics_by_scenario.csv --by-phase-out $SEED/metrics_by_phase.csv
python3 -I plot_precision_recall_tradeoff.py --metrics $SEED/metrics_summary.csv --outdir $SEED/figures
```
`calculate_confusion_matrix.py` xuất 3 file (phải truyền đủ `--out`, `--by-scenario-out`, `--by-phase-out` vào `$SEED/`, nếu không 2 file sau rơi vào thư mục mã nguồn và bị ghi đè giữa các seed): `metrics_summary.csv`, `metrics_by_scenario.csv`, `metrics_by_phase.csv`. Sau khi gom alert-level ở 6.2, **Precision đếm theo cảnh báo (alert-level, đồng nhất cả V1-V4)**; Detection Rate đếm theo kịch bản (`DR_T` bản thường, `DR_LT` bản lẩn tránh); **trục X biểu đồ PR = `phase_recall_lt_rate`** (tỉ lệ pha lẩn tránh bắt được, mịn hơn `DR_LT`). Ngoài `precision` (alert-level) còn có `precision_event`/`TP_events`/`FP_events` (event-level, để không che bùng nổ FP của V2). Hàng `V3+V4` khử trùng TP theo pha (pha bị cả hai bắt chỉ giữ TP của phiên bản có nhiều cảnh báo hơn ở pha đó, hàng này chỉ là ước lượng: `docs/METHODOLOGY.md` mục 1; cột `TP_overlap_removed` = số TP trùng bị loại), FP giữ hợp. `$SEED/metrics_summary.csv` + ảnh trong `$SEED/figures/` là số liệu thật (Chương Kết quả).

### 6.5. Chạy nhiều seed (tránh ghi đè, giữ seed độc lập)
- Mỗi seed: một index sạch (xóa index theo pattern, mục 2), `.evtx`/ground truth/CSV để riêng trong `seed_1/`, `seed_2/`. Ground truth (`ground_truth.csv`, `ground_truth_sql.log`) của mỗi seed phải nằm trong `$SEED/` (mục 6.2 đã trỏ `$SEED/`). Toàn bộ mục 6 ghi vào `$SEED/` nên **đổi `export SEED=../seed_2` là đủ**, không ghi đè seed_1.
- **SC2-2C chỉ chạy ở seed_2:** seed_1 thêm `--skip-phases SC2-2C` (mục 6.4); seed_2 bỏ cờ đó. Bảng theo pha ghi rõ 2C lấy từ seed_2.
- **Ngưỡng V3:** seed_1 dùng `--threshold auto`, ghi lại N in ra. **Seed_2 dùng đúng N đó: thay `--threshold auto` bằng `--threshold <N>`** — không chạy `auto` lại trên tập test (tránh rò rỉ dữ liệu).
- **Không sửa `gte` trong file luật V3 giữa 2 seed** (nếu sửa, `save_rule_version.py --compare` ở seed_2 báo lệch hash và dừng). Giữ `gte` là placeholder; ngưỡng thực thi do `--threshold` quyết định (script không đọc `gte` từ yml). Ghi N đã chốt vào **ghi chú seed của bạn** (ví dụ `seed_1/README_seed.md`) — **không ghi tay vào `RULE_VERSION.txt`** (file checksum do `save_rule_version.py` tự sinh/đọc; gõ nhầm dấu cách có thể hỏng parser `--compare`).

Các thông báo lỗi thường gặp của `label_alerts_from_ground_truth.py`:
- `END <= START`: mốc ground truth của pha đó hỏng → pha bị bỏ qua; sửa script tấn công rồi thu lại, không sửa tay CSV.
- `Khong co cot ...`: đổi `--group-col` theo danh sách cột script in ra.

## 6b. Biến thể SC3 "tắt audit trước" (đánh giá riêng, không trộn vào tập chính)
Mục đích: chứng minh dù kẻ tấn công tắt audit trước thì chính lệnh tắt audit vẫn sinh 33205 CRITICAL và V4 vẫn bắt. Báo cáo định tính (không cộng vào mẫu số DR chính).

Chạy đầy đủ như một dataset con (vào **index riêng**), gồm cả bước tách trường và ẩn danh:
```bash
# 1) Nạp srv02_application_variant_audit_first.evtx vào index riêng. Bẫy template: winlogbeat_evtx_replay.yml chỉ
#    gắn index template cho pattern winlogbeat-clinic-replay-*. Nếu nạp vào index tên khác (ví dụ winlogbeat-clinic-variant-*)
#    thì mapping Winlogbeat không tự áp -> dùng lại pattern winlogbeat-clinic-replay-variant-* (vẫn khớp template),
#    hoặc copy index template sang pattern mới trước khi nạp. Đặt EVTX_FILE + index qua -E khi chạy winlogbeat (mục 2).
# 2) Chạy lại 4.1 (clinic-classic-fields) và 4.2 (emr-anonymize-postingest, kèm q= 1644/33205/4104) trên index riêng đó
#    -> thiếu 4.1 thì không có action_id/statement; thiếu 4.2 thì không có statement_lc -> SC3_V4 ra 0 hit.
# 3) Kibana → Data Views: tạo data view mới cho index riêng (ví dụ winlogbeat-clinic-replay-variant-*, time field @timestamp),
#    rồi chạy saved query SC3_V4 trên data view đó -> xuất alerts_v4_variant.csv vào seed hiện tại.
cd 04_evaluation_and_datasets/notebooks_and_scripts
# convert --variant giữ 2 pha con: SC3-VAR-P2 (thêm role) và SC3-VAR-AUDITOFF (tắt audit), cách nhau 20s
# (> 2*pad) để cửa sổ ±5s không chồng -> cảnh báo tắt audit không bị gán nhầm sang pha thêm role.
python3 -I convert_sqlcmd_gt_log.py $SEED/ground_truth_variant.log $SEED/ground_truth_variant.csv --variant
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_v4_variant.csv \
  --force-version V4 --scenario SC3 --match-scenario --pad 5s \
  --ground-truth $SEED/ground_truth_variant.csv \
  --out $SEED/v4_variant_labeled.csv
```
**Khẳng định:** mở `$SEED/v4_variant_labeled.csv`, phải có ≥1 dòng `label=TP` với `matched_scenario = SC3-VAR-AUDITOFF` → chính lệnh tắt audit sinh cảnh báo, không phải nhờ lệnh thêm-role ở `SC3-VAR-P2` (2 pha đã tách mốc 20s).

## 7. Giải phóng RAM
```powershell
wsl --shutdown
```

---

## Phụ lục A. Khử nhận dạng ngay khi nạp (chỉ dùng khi nạp log trực tiếp từ DC/SQL Server thật)
Dành cho triển khai thật ở phòng khám (Winlogbeat chạy ngay trên DC/SRV02, `message` có sẵn). Không áp dụng cho dataset replay trên máy phân tích — bước ẩn danh của đồ án là mục 4.2. Nếu dùng ở đây: PUT `clinic-classic-fields` (lệnh ở mục 4.1) rồi PUT `emr-anonymize` (bỏ các khóa `_comment_*`), rồi trong `winlogbeat_evtx_replay.yml` đổi dòng `pipeline:` sang `"emr-anonymize"`. `emr-anonymize` gọi `clinic-classic-fields` trước để có `statement`, `SearchFilter`, `single_record_lookup`, và gọi `winlogbeat-8.12.2-routing` ở cuối để giữ trường ECS.
```bash
cd 03_siem_rules_v1_to_v4/elk_docker_wsl2
python3 -I -c "import json,sys;d=json.load(open(sys.argv[1]));[d.pop(k) for k in list(d) if k.startswith('_comment')];print(json.dumps(d))" \
  emr_anonymize_ingest_pipeline.json \
| curl -X PUT "http://localhost:9200/_ingest/pipeline/emr-anonymize" -H 'Content-Type: application/json' --data-binary @-
```

## Phụ lục B. Ghi chú kỹ thuật (giải thích cơ chế, phục vụ bảo vệ)
- **`param1` của 33205 không index được:** do giới hạn `ignore_above` của trường kiểu `keyword` trong mapping mặc định của Winlogbeat/Elasticsearch — chuỗi dài hơn mốc (≈1024 ký tự với cấu hình mặc định) bị bỏ qua khi index, nên phải tách thành trường riêng ở 4.1.
- **Logon GUID khớp nhầm regex CCCD:** pattern `\b0\d{11}\b` khớp trúng nhóm 12 ký tự cuối của GUID `{00000000-0000-0000-0000-000000000000}` vì `-` và `}` là ranh giới từ `\b`; vì vậy pipeline giới hạn `if event.code == 33205` (xem 4.2).
- **Cơ chế cửa sổ của V3 (`apply_threshold`):** cửa sổ **trượt-nhảy-cóc sau khi kích hoạt** — khi một nhóm chạm ngưỡng trong `[t0, t0+window]` thì sinh 1 cảnh báo rồi nhảy qua hết cửa sổ (`i = j`), mốc cảnh báo là sự kiện làm chạm ngưỡng (không phải `t0`). Khác với Elastic Threshold Rule chạy định kỳ theo lịch; nêu rõ điểm này khi so sánh thực nghiệm offline với triển khai thật.
