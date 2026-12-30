# Runbook: nạp `.evtx` vào ELK, chạy luật V1→V4, xuất số

> Pha phân tích offline (sau khi đã có `.evtx` + ground truth từ AWS). Máy 8GB RAM, ELK trên WSL2 Docker.
> Mọi lệnh gõ tuần tự từ trên xuống. Kết quả mỗi seed ghi vào thư mục riêng (`seed_1/`, `seed_2/`) để không ghi đè nhau.
> Giá trị seed: seed_1 = `20225135` (hiệu chỉnh ngưỡng), seed_2 = `20260002` (kiểm tra lặp lại, cùng phân phối).

## 0. Yêu cầu trước
- Đã có các `.evtx` trong `04_evaluation_and_datasets/evtx_master_datasets/seed_1/` và `seed_2/` (danh sách đầy đủ ở `AWS_EC2_3VM_DEPLOYMENT_GUIDE.md` mục 8). Mỗi seed phải đủ **9 nguồn**: Sysmon (DC01/SRV02/WS01), Security (DC01/SRV02/WS01), Directory Service (DC01, chứa 1644), Application (SRV02, chứa 33205/15457) và **PowerShell/Operational (WS01, chứa 4104)** — thiếu kênh 4104 thì lớp bổ trợ `EP-PS-4104` không có log để chạy.
- Đã có `ground_truth.csv` (WS01: SC1/SC2 và mốc `BASELINE,MARK`), `ground_truth_sql.log` (SRV02, SC3) và `sid_samaccountname_map.csv` (DC01). Cả 3 để trong thư mục của seed (`04_evaluation_and_datasets/seed_1/`, `seed_2/`).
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
**Đường dẫn `.evtx`:** hai seed có tên tệp giống nhau nên mỗi seed một thư mục, ở cả `evtx_master_datasets/` lẫn `C:\evtx\`. Đặt biến `$E` một lần cho seed đang nạp (mở cửa sổ mới phải đặt lại):
```powershell
$S = "seed_1"                 # seed kiểm tra lặp lại: "seed_2"
$E = "C:\evtx\$S"
mkdir $E 2>$null
copy ..\..\04_evaluation_and_datasets\evtx_master_datasets\$S\*.evtx $E\
```
**Mapping.** `winlogbeat_evtx_replay.yml` tự nạp index template của Winlogbeat và thêm hai trường `ScriptBlockText_lc`, `SearchFilter_lc` kiểu `wildcard` (kiểu `keyword` mặc định bỏ qua chuỗi dài hơn 1024 ký tự). Không tạo index template riêng cho pattern `winlogbeat-clinic-replay-*`: Elasticsearch chỉ áp một template có `priority` cao nhất, không gộp, nên các trường khác mất kiểu `ip`/`keyword` và whitelist của luật V4 không khớp. ES từng có template riêng `clinic-replay-lc` thì xóa trước khi nạp (404 là chưa có):
```bash
curl -s -X DELETE "localhost:9200/_index_template/clinic-replay-lc"
```

```powershell
# Chạy 1 lần để cài sẵn ingest pipeline của Winlogbeat vào ES:
.\winlogbeat.exe setup --pipelines -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\dc01_sysmon.evtx"
# Mỗi .evtx chạy 1 lần (đọc tĩnh, hết file tự dừng) — đúng 9 tệp cho tập đánh giá chính:
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\dc01_directory_service_1644.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\dc01_security_4769_4624_4625.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\dc01_sysmon.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\srv02_application_33205_15457.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\srv02_security_5140_5145.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\srv02_sysmon_sqlservr.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\ws01_security.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\ws01_sysmon_setspn.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\ws01_powershell_4104.evtx"   # tệp thứ 9 (kênh PowerShell/Operational, Event 4104) - thiếu thì EP-PS-4104 không có log
# Lưu ý: không nạp biến thể SC3 "tắt audit trước" vào index chính này (sẽ đếm SC3 hai lần, làm bẩn Precision/DR).
#        Hai đợt biến thể của seed_2 chạy ở mục 6b và 6c, vào index riêng.
```
Kiểm mapping ngay sau tệp đầu tiên, sai thì dừng và nạp lại từ đầu:
```bash
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_mapping/field/source.ip,winlog.event_data.ServiceName,winlog.event_data.*_lc?pretty" | grep '"type"'
# phải có: ip, keyword, wildcard, wildcard. Thấy "text" -> template của Winlogbeat chưa được áp
```
Nạp lại từ đầu: xóa dữ liệu cũ và `evtx-registry.yml` (registry nhớ vị trí đã đọc). Template của Winlogbeat 8 tạo data stream nên xóa bằng `_data_stream`; dữ liệu nạp từ trước khi có template này là index thường nên chạy cả hai lệnh (ES 8 không cho xóa index bằng `*`, phải xóa theo tên):
```bash
curl -s -X DELETE "localhost:9200/_data_stream/winlogbeat-clinic-replay*"
for i in $(curl -s "localhost:9200/_cat/indices/winlogbeat-clinic-replay-*?h=index"); do curl -s -X DELETE "localhost:9200/$i"; done
```
Nếu ES ngắt giữa chừng (Winlogbeat báo `retry`), event gửi lại có thể trùng → nạp lại từ đầu, kiểm trùng ở mục 3.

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
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=_exists_:error.classic_fields"             # = 0
```
Số cuối khác 0: script tách trường lỗi ở các sự kiện đó, chúng thiếu `action_id` nên không luật SC3 nào thấy. Mở document, đọc `error.classic_fields`, sửa pipeline rồi nạp lại từ đầu (`param1` đã bị xóa để không lưu câu lệnh chưa che, nên không chạy lại pipeline được).

### 4.2. Khử nhận dạng dataset replay (bắt buộc cho đồ án — chạy sau 4.1, một lần)
Lý do tách riêng: `statement`/`SearchFilter` chỉ sinh ra sau khi `clinic-classic-fields` chạy (4.1), nên ẩn danh phải chạy sau. Dùng pipeline rút gọn `emr-anonymize-postingest` (không forward sang routing pipeline, khác bản ở **Phụ lục A** dành cho nạp trực tiếp từ DC/SQL thật). Pipeline này cũng tạo hai trường chữ thường: `SearchFilter_lc` cho SC1-V4 và `ScriptBlockText_lc` cho `EP-PS-4104`.

Pipeline này che định danh trực tiếp (CCCD, BHYT, họ tên), che chẩn đoán và phác đồ dạng `Cột = 'giá trị'`, và là bản thử theo lược đồ lab; phạm vi và giới hạn: `docs/METHODOLOGY.md` mục 7. Câu lệnh trong lab chỉ chứa tên cột và mã hồ sơ giả lập, nên không có giá trị nào bị thay thế là bình thường.
```bash
cd 03_siem_rules_v1_to_v4/elk_docker_wsl2
python3 -I -c "import json,sys;d=json.load(open(sys.argv[1]));[d.pop(k) for k in list(d) if k.startswith('_comment')];print(json.dumps(d))" emr_anonymize_postingest_pipeline.json \
| curl -s -X PUT "localhost:9200/_ingest/pipeline/emr-anonymize-postingest" -H 'Content-Type: application/json' --data-binary @-
curl -s -X POST "localhost:9200/winlogbeat-clinic-replay-*/_update_by_query?pipeline=emr-anonymize-postingest&conflicts=proceed&q=event.code:(1644%20OR%2033205%20OR%204104)"
#   q= giới hạn chỉ 3 event.code mà pipeline xử lý (1644/33205/4104). Không có q= thì ES đọc+ghi đè cả chục nghìn
#   doc 4624/4625/4769/Sysmon vô can trên heap 1.5GB (máy 8GB) -> dễ timeout/OOM.
# Xác nhận pipeline đã chạy: hai số trong mỗi cặp phải bằng nhau và > 0
C="localhost:9200/winlogbeat-clinic-replay-*/_count?q="
echo -n "1644: ";               curl -s "${C}event.code:1644"; echo
echo -n "SearchFilter_lc: ";    curl -s "${C}_exists_:winlog.event_data.SearchFilter_lc"; echo
echo -n "4104: ";               curl -s "${C}event.code:4104"; echo
echo -n "ScriptBlockText_lc: "; curl -s "${C}_exists_:winlog.event_data.ScriptBlockText_lc"; echo
# (Tham khảo) nếu dataset có literal thì 2 lệnh dưới > 0; = 0 là bình thường khi không có literal:
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=winlog.event_data.statement:*REDACTED*"; echo
```
Trường `*_lc` bằng 0 thì SC1-V4 hoặc `EP-PS-4104` ra 0 cảnh báo; nhỏ hơn số sự kiện thì mapping sai (kiểm lại mục 2 rồi nạp lại từ đầu, không đổi sang `text`/`keyword`).

Regex CCCD trên `message` chỉ chạy với 33205 và 1644 vì mẫu này khớp nhầm Logon GUID toàn số 0 của 4624 (Phụ lục B). Hai trường đã tách là `statement` (33205) và `SearchFilter` (1644) thì chạy riêng, không bị lỗi này.

### 4.3. Điền tên tài khoản cho Event 4104 (sau 4.2, trước khi xuất CSV)
4104 chỉ ghi SID. Máy phân tích ngoài miền không đổi được SID ra tên, nên `winlog.user.name` trống và bộ lọc tài khoản dịch vụ của `EP-PS-4104` không có tác dụng. Pipeline dưới điền tên từ bảng xuất ở guide §8, chỉ điền chỗ còn trống nên chạy lại không sao:
```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
export SEED=../seed_1               # seed kiểm tra lặp lại: ../seed_2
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
python3 -I count_events_by_source.py --out $SEED/event_counts.csv      # SEED đã đặt ở 4.3
```
Script chỉ đọc (`_count` API). Danh sách câu đếm ở `event_count_queries.csv` (Lucene, sửa được). Trường không có trong index thì in `THIEU_TRUONG`. Tổng **9 nguồn** (`bang=nguon_log`) phải bằng tổng index (script tự in số nguồn thực tế). Nhóm `co_luat_doc` đếm riêng 6 mã sự kiện có luật đọc, tổng là N của base-rate (`docs/METHODOLOGY.md` mục 1). File của hai đợt biến thể không nằm trong index chính (mục 2) nên không có trong phép đếm này.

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
   - **Script cần, thiếu là báo lỗi hoặc gom sai:** `source.ip`, `winlog.user.name`, `winlog.event_data.SubjectUserName`, `winlog.event_data.TargetUserName`, `winlog.event_data.ServiceName`, `winlog.event_data.server_principal_name` (`@timestamp` có sẵn).
   - **Để đọc từng FP bằng tay:** `event.code`, `winlog.computer_name`, `winlog.event_data.TicketEncryptionType`, `process.command_line`, `powershell.file.script_block_text`, `winlog.event_data.SearchFilter`, `winlog.event_data.action_id`, `winlog.event_data.object_name`, `winlog.event_data.statement`, `winlog.event_data.param1` (thấy `xp_cmdshell` của 15457, vì replay không có `message`).

   Kibana chỉ xuất các cột đã chọn. Cột nhóm hai làm tệp to; bị cắt ở bước 6 thì bỏ bớt cột nhóm này.
5. Mở lần lượt **13 saved query** → ghi số hit → Share → **CSV Reports** → tải về, đặt tên trong `$SEED/alerts_exported_csv/`:
   - 12 luật V1–V4: `alerts_v{1..4}_sc{1..3}.csv`.
   - `EP_PS_ScriptBlock_Recon_Kerberoast_4104`: `alerts_ep_ps_4104.csv`.
6. **Kiểm cắt cụt CSV:** Kibana CSV Reports mặc định giới hạn `xpack.reporting.csv.maxSizeBytes` (10 MB) và cắt im lặng. Với mỗi file (đặc biệt V2 có rất nhiều FP, kèm cột `script_block_text`/`statement`), đối chiếu **số bản ghi CSV** phải bằng **số hit trên Discover**. Không dùng `wc -l`: các cột `script_block_text`/`statement` chứa ký tự xuống dòng `\n` trong 1 ô nên `wc -l` đếm dòng vật lý ≠ số bản ghi (sẽ vọt cao giả). Dùng trình đọc CSV đúng chuẩn:
   ```bash
   for f in $SEED/alerts_exported_csv/*.csv; do echo -n "$f: "; \
     python3 -I -c "import sys,pandas as pd; print(len(pd.read_csv(sys.argv[1])))" "$f"; done
   ```
   Nếu lệch (CSV ít hơn hit) → bị cắt: tăng `maxSizeBytes` trong `kibana.yml` rồi xuất lại, hoặc thu hẹp khoảng thời gian/bớt cột đọc tay.
7. **V3:** saved query V3 chỉ lọc nền; ngưỡng áp trong script ở mục 6 (`--threshold/--window/--group-col`). Không dùng Elastic Threshold rule vì Alerting cần bật security, và rule chỉ chạy trên dữ liệu "now", không quét log replay quá khứ.

## 6. Gán nhãn + tính số + vẽ

### 6.1. Môi trường Python
Các script `.py` cần `numpy`, `pandas` và `matplotlib` (`requirements.txt`). Trên Ubuntu/Debian mới (PEP 668), tạo venv một lần:
```bash
cd ~/HUST-DATN-20261-AD-Clinic-Detection
sudo apt install -y python3-venv   # hoặc python3.<bản>-venv
python3 -m venv .venv
source .venv/bin/activate           # chạy lại mỗi khi mở terminal mới
pip install -r requirements.txt
```

### 6.2. Chuyển đổi ground truth + gán nhãn V1/V2/V4
- Mỗi seed có ground truth riêng trong `$SEED/`; dùng chung thì seed_2 bị chấm bằng mốc của seed_1.
- `--collapse-window 5min` gom sự kiện thành cảnh báo sau khi gán nhãn (lý do: `docs/METHODOLOGY.md` mục 1 và 8).
- `--attack-ip`: chỉ tính TP khi truy vấn/vé đến từ WS01; áp cho SC1 V2/V4 và SC2 (Sysmon không có `source.ip`).
- Cột gom nhóm theo kịch bản:

| Kịch bản | `--collapse-group` | Lý do |
| --- | --- | --- |
| SC1 V2/V4 | `SubjectUserName,source.ip` | chỉ theo IP sẽ gộp 1644 của `SVC_HIS_Sync` và `IT_Admin01` cùng từ WS01 |
| SC2 | `TargetUserName` | tách `SVC_HIS_Sync` khỏi tài khoản bị chiếm |
| SC3 V2/V4 | `server_principal_name` | 33205 không có IP; 15457 không có trường này nên rơi vào một nhóm rỗng |
| SC1-V1, SC3-V1 (Sysmon) | rỗng | chỉ gom theo nhãn và pha |

```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
export SEED=../seed_1               # đổi thành ../seed_2 khi chạy seed kiểm tra lặp lại (xem 6.5)
# ground_truth_sql.log (UTF-8/UTF-16, có/không BOM) -> CSV bằng script, không sửa tay:
python3 -I convert_sqlcmd_gt_log.py $SEED/ground_truth_sql.log $SEED/ground_truth_sql.csv
GT="$SEED/ground_truth.csv $SEED/ground_truth_sql.csv"
rm -f $SEED/collapse_check.csv      # file ghi nối, xóa trước mỗi lần chạy lại
for V in v1 v2 v4; do for S in 1 2 3; do
  IP=""; GRP=""
  if   [ $S = 1 ] && [ $V != v1 ]; then IP="--attack-ip 172.31.10.30";
  elif [ $S = 2 ];                 then IP="--attack-ip 172.31.10.30"; fi
  if   [ $S = 2 ]; then GRP="winlog.event_data.TargetUserName";
  elif [ $V = v1 ]; then GRP="";
  elif [ $S = 3 ]; then GRP="winlog.event_data.server_principal_name";
  elif [ $S = 1 ]; then GRP="winlog.event_data.SubjectUserName,source.ip"; fi
  python3 -I label_alerts_from_ground_truth.py $IP --alerts $SEED/alerts_exported_csv/alerts_${V}_sc${S}.csv \
    --force-version ${V^^} --scenario SC${S} --match-scenario --pad 5s --ground-truth $GT \
    --collapse-window 5min --collapse-group "$GRP" --collapse-check $SEED/collapse_check.csv \
    --out $SEED/alerts_${V}_sc${S}_labeled.csv
done; done
# Lớp EP-PS-4104 (cần mục 4.3): chấm với ground truth WS01, không --match-scenario vì phủ cả SC1 lẫn SC2.
# Tên file không có "_sc" nên không vào ma trận V1-V4 ở 6.4.
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_ep_ps_4104.csv \
  --force-version EP --pad 5s --ground-truth $SEED/ground_truth.csv \
  --collapse-window 5min --collapse-group winlog.user.name --collapse-check $SEED/collapse_check.csv \
  --out $SEED/ep_ps_4104_labeled.csv
# EP không có cột scenario nên không truyền --by-scenario-out.
python3 -I calculate_confusion_matrix.py --labeled $SEED/ep_ps_4104_labeled.csv \
  --scenario-list SC1 SC2 --versions EP --out $SEED/metrics_ep_ps_4104.csv \
  --by-phase-out $SEED/ep_by_phase.csv
# Đối chứng cách gom (METHODOLOGY mục 8): Precision khi gom có nhãn và khi gom không nhãn như SIEM, cho V1/V2/V4 và EP
python3 -I -c "
import sys,pandas as pd
d=pd.read_csv(sys.argv[1]).groupby('rule_version')[['TP','FP','TP_khong_nhan','FP_khong_nhan']].sum()
d['precision']=d.TP/(d.TP+d.FP); d['precision_khong_nhan']=d.TP_khong_nhan/(d.TP_khong_nhan+d.FP_khong_nhan); print(d.round(4))" $SEED/collapse_check.csv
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
# Kiểm SC1-V3 có thật sự bỏ lọt 1B khi HIS chạy cùng lúc không (METHODOLOGY mục 8): chồng 1B lên mọi vị trí của baseline.
# seed_2: thay auto bằng N của seed_1. Dưới 30 vị trí thử thì script chỉ in số đếm, không in tỉ lệ.
# Tỉ lệ phụ thuộc đoạn nền im dài hay ngắn nên không so giữa hai seed (METHODOLOGY mục 8).
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_v3_sc1.csv \
  --scenario SC1 --match-scenario --pad 5s --threshold auto --window 1min --group-col source.ip \
  --attack-ip 172.31.10.30 --exclude-source-ip 172.31.10.10,127.0.0.0/8,::1,fe80::/10 \
  --ground-truth $GT --overlay SC1-1B | tee $SEED/overlay_sc1_1b.txt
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
**Ghi N thật của SC3-V3** (seed_1, script in ở dòng `V3 nguong auto`) vào `README_seed.md`, cạnh số tính trước: mức đọc cao nhất 39 câu/phút ở seed_1 và 40 ở seed_2 (`docs/METHODOLOGY.md` mục 4), tức N không quá 40. N thật thấp hơn là bình thường vì `sqlcmd` mở chậm. N thật lớn hơn 40 thì cụm 40 câu không chạm ngưỡng, phải tìm nguyên nhân trước khi chạy mục 6c.

DC01 bị loại khỏi SC1-V3 ở cả luật, KQL và `--exclude-source-ip` (IP riêng, loopback, `fe80::`, dòng không có IP). Giới hạn của V3: `docs/METHODOLOGY.md` mục 9 và 10.

### 6.4. Tính chỉ số theo cảnh báo, sự kiện, pha + đồ thị
```bash
# Glob *_sc*_labeled.csv lấy đúng 12 file version×scenario; bỏ qua ep_ps_4104 và v4_variant (tên không có "_sc").
# --combine V3 V4: thêm hàng đánh giá tổ hợp chạy song song (khuyến nghị vận hành trong Playbook).
python3 -I calculate_confusion_matrix.py --labeled $SEED/*_sc*_labeled.csv \
  --scenario-list SC1 SC2 SC3 --versions V1 V2 V3 V4 --combine V3 V4 \
  --known-fp-accounts SVC_Monitoring \
  --out $SEED/metrics_summary.csv \
  --by-scenario-out $SEED/metrics_by_scenario.csv --by-phase-out $SEED/metrics_by_phase.csv
# --by-scenario: vẽ thêm hình trả lời câu hỏi lẩn tránh (4 pha né chữ ký), Precision tính riêng trên SC1 và SC2.
python3 -I plot_precision_recall_tradeoff.py --metrics $SEED/metrics_summary.csv \
  --by-scenario $SEED/metrics_by_scenario.csv --outdir $SEED/figures
```
`calculate_confusion_matrix.py` xuất 3 file (phải truyền đủ `--out`, `--by-scenario-out`, `--by-phase-out` vào `$SEED/`, nếu không 2 file sau rơi vào thư mục mã nguồn và bị ghi đè giữa các seed): `metrics_summary.csv`, `metrics_by_scenario.csv`, `metrics_by_phase.csv`.

Ý nghĩa các cột (lý do chọn: `docs/METHODOLOGY.md` mục 1, 2, 3, 5):
- `precision`: mức cảnh báo, số chính. `precision_event`, `TP_events`, `FP_events`: mức sự kiện, chỉ V1/V2/V4.
- `FP_known`, `precision_excl_known`: bỏ FP của `SVC_Monitoring` (dịch vụ chưa khai báo); luôn báo song song với `precision`. FP của `IT_Admin01` vẫn tính đủ.
- `DR_T`, `DR_NGOAI_V1`: Detection Rate theo kịch bản. `phase_recall_ngoai_v1_rate`: trục X của biểu đồ, tách tiếp thành `pha_ne_chu_ky`, `pha_thieu_nguon_log`, `pha_ne_whitelist_v4`.
- Hình: `precision_recall_tradeoff.png` (tổng quan, 8 pha), `precision_signature_evasion.png` (4 pha né chữ ký 1B, 1C, 2B, 2D), `false_positive_by_version.png`.
- Hàng `V3+V4` là ước lượng, `TP_overlap_removed` là số TP trùng đã loại.

`$SEED/metrics_summary.csv` + ảnh trong `$SEED/figures/` là kết quả cuối của seed đó.

### 6.5. Chạy nhiều seed (tránh ghi đè, giữ seed độc lập)
- Mỗi seed: một index sạch (hai lệnh xóa ở mục 2), ground truth/CSV để riêng trong `seed_1/`, `seed_2/`, `.evtx` để riêng trong `evtx_master_datasets/seed_1/`, `seed_2/`. Ground truth (`ground_truth.csv`, `ground_truth_sql.log`) của mỗi seed phải nằm trong `$SEED/` (mục 6.2 đã trỏ `$SEED/`). Toàn bộ mục 6 ghi vào `$SEED/` nên **đổi `export SEED=../seed_2` là đủ**, không ghi đè seed_1.
- **Hai seed chạy cùng bộ pha** nên cùng mẫu số 8 pha ngoài V1, so trực tiếp được. Cụm báo cáo 40 câu, pha 2C và ba ca tài khoản dịch vụ bị chiếm chỉ có ở đợt biến thể của seed_2, chấm riêng ở mục 6c.
- **Ngưỡng V3:** seed_1 dùng `--threshold auto`, ghi lại N in ra. **Seed_2 dùng đúng N đó: thay `--threshold auto` bằng `--threshold <N>`** — không chạy `auto` lại, vì seed_2 dùng để kiểm tra lặp lại, cùng phân phối, với ngưỡng đã chốt.
- **Không sửa `gte` trong file luật V3 giữa 2 seed** (nếu sửa, `save_rule_version.py --compare` ở seed_2 báo lệch hash và dừng). Giữ `gte` là placeholder; ngưỡng thực thi do `--threshold` quyết định (script không đọc `gte` từ yml). Ghi N đã chốt vào **ghi chú seed của bạn** (ví dụ `seed_1/README_seed.md`) — **không ghi tay vào `RULE_VERSION.txt`** (file checksum do `save_rule_version.py` tự sinh/đọc; gõ nhầm dấu cách có thể hỏng parser `--compare`).

Các thông báo lỗi thường gặp của `label_alerts_from_ground_truth.py`:
- `END < START`: mốc ground truth của pha đó hỏng → pha bị bỏ qua; sửa script tấn công rồi thu lại, không sửa tay CSV.
- `Khong co su kien nen nao truoc moc baseline`: nhiễu nền không sinh log hoặc mốc ghi sai lúc → kiểm guide §8.2, §8.4, không tự đặt N.
- `Khong co cot ...`: đổi `--group-col` theo danh sách cột script in ra.

## 6b. Biến thể SC3 "tắt audit trước" (đánh giá riêng, không trộn vào tập chính)
Mục đích: chứng minh dù kẻ tấn công tắt audit trước thì chính lệnh tắt audit vẫn sinh 33205 CRITICAL và V4 vẫn bắt. Báo cáo định tính (không cộng vào mẫu số DR chính).

Chỉ làm sau khi đã xuất đủ CSV ở mục 5 và đếm ở 4.4, vì index biến thể cũng khớp `winlogbeat-clinic-replay-*`. Mọi lệnh dưới đây ghi rõ tên index biến thể, không dùng lại lệnh của 4.1/4.2.

1. Nạp vào index riêng (PowerShell, cùng thư mục với mục 2). Registry riêng nên không đụng `evtx-registry.yml`; nạp lại thì xóa `evtx-registry-variant.yml` trước:
```powershell
$E = "C:\evtx\seed_2"        # đã copy ở mục 2 cùng 9 tệp chính của seed_2
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\srv02_application_variant_audit_first.evtx" -E "winlogbeat.registry_file=evtx-registry-variant.yml" -E "output.elasticsearch.index=winlogbeat-clinic-replay-variant-%{+yyyy.MM.dd}"
```
2. Tách trường và ẩn danh, chỉ trên index biến thể (hai pipeline đã PUT ở 4.1 và 4.2):
```bash
V="localhost:9200/winlogbeat-clinic-replay-variant-*"
curl -s "$V/_count?q=event.code:33205"; echo        # phải > 0
curl -s -X POST "$V/_update_by_query?pipeline=clinic-classic-fields&conflicts=proceed&refresh=true&q=event.code:33205"; echo
curl -s -X POST "$V/_update_by_query?pipeline=emr-anonymize-postingest&conflicts=proceed&refresh=true&q=event.code:33205"; echo
curl -s "$V/_count?q=_exists_:winlog.event_data.action_id"; echo   # phải bằng số 33205 ở trên
```
3. Kibana: tạo data view `winlogbeat-clinic-replay-variant-*` (time field `@timestamp`), chạy saved query `SC3_V4` trên data view đó, xuất `alerts_v4_variant.csv` vào `$SEED/alerts_exported_csv/`.
4. Gán nhãn. `--variant` giữ 2 pha con `SC3-VAR-P2` (thêm role) và `SC3-VAR-AUDITOFF` (tắt audit), cách nhau 20 giây nên cửa sổ ±5 giây không chồng:
```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
python3 -I convert_sqlcmd_gt_log.py $SEED/ground_truth_variant.log $SEED/ground_truth_variant.csv --variant
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_v4_variant.csv \
  --force-version V4 --scenario SC3 --match-scenario --pad 5s \
  --ground-truth $SEED/ground_truth_variant.csv \
  --out $SEED/v4_variant_labeled.csv
```
**Khẳng định:** mở `$SEED/v4_variant_labeled.csv`, phải có ≥1 dòng `label=TP` với `matched_scenario = SC3-VAR-AUDITOFF` → chính lệnh tắt audit sinh cảnh báo, không phải nhờ lệnh thêm-role ở `SC3-VAR-P2`.

5. Xóa index biến thể để không lẫn vào data view chính:
```bash
curl -s -X DELETE "localhost:9200/_data_stream/winlogbeat-clinic-replay-variant-*"
```

## 6c. Biến thể cụm báo cáo 40 câu, pha 2C và ba ca tài khoản dịch vụ bị chiếm (đánh giá riêng, chỉ seed_2)
Mục đích: kiểm từng cơ chế của ngưỡng và whitelist mà không trộn vào số chính. Mỗi ô kết quả chỉ ghi "báo" hoặc "không báo", dùng đúng N đã chốt ở seed_1 (`docs/METHODOLOGY.md` mục 11). Làm sau khi đã xuất đủ CSV ở mục 5 và đếm ở 4.4, và sau khi đã xóa index của 6b.

1. Copy `ground_truth_drift.csv` vào `../seed_2/`. Nạp 3 tệp vào index riêng (PowerShell, cùng thư mục với mục 2; nạp lại thì xóa `evtx-registry-drift.yml` trước):
```powershell
$E = "C:\evtx\seed_2"
foreach ($f in 'dc01_security_variant_drift','srv02_application_variant_drift','ws01_powershell_4104_variant_drift') {
    .\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="$E\$f.evtx" -E "winlogbeat.registry_file=evtx-registry-drift.yml" -E "output.elasticsearch.index=winlogbeat-clinic-replay-drift-%{+yyyy.MM.dd}"
}
```
2. Chuẩn hóa, chỉ trên index này (ba pipeline đã PUT ở 4.1, 4.2, 4.3 của seed_2):
```bash
D="localhost:9200/winlogbeat-clinic-replay-drift-*"
curl -s -X POST "$D/_update_by_query?pipeline=clinic-classic-fields&conflicts=proceed&refresh=true&q=event.code:33205"; echo
curl -s -X POST "$D/_update_by_query?pipeline=emr-anonymize-postingest&conflicts=proceed&refresh=true&q=event.code:(33205%20OR%204104)"; echo
curl -s -X POST "$D/_update_by_query?pipeline=clinic-sid-enrich&conflicts=proceed&refresh=true&q=event.code:4104"; echo
curl -s "$D/_count?q=_exists_:error.classic_fields"; echo                                                     # = 0
curl -s "$D/_count?q=winlog.event_data.single_record_lookup:true"; echo                                      # = 40
```
3. Kibana: tạo data view `winlogbeat-clinic-replay-drift-*`, chạy 7 saved query trong bảng dưới trên data view đó. Với V3, xuất CSV (`alerts_drift_v3_sc3.csv`, `alerts_drift_v3_sc2.csv`, cột như mục 5) rồi áp N của seed_1:
```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
export SEED=../seed_2
N3="<N của SC3-V3 ở seed_1>"; N2="<N của SC2-V3 ở seed_1>"      # điền số
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_drift_v3_sc3.csv \
  --force-version V3 --scenario SC3 --match-scenario --pad 5s --threshold $N3 --window 1min \
  --group-col winlog.event_data.server_principal_name --ground-truth $SEED/ground_truth_drift.csv --out $SEED/drift_v3_sc3_ket_qua.csv
python3 -I label_alerts_from_ground_truth.py --alerts $SEED/alerts_exported_csv/alerts_drift_v3_sc2.csv \
  --force-version V3 --scenario SC2 --match-scenario --pad 5s --threshold $N2 --window 10min \
  --group-col winlog.event_data.TargetUserName --distinct-col winlog.event_data.ServiceName \
  --ground-truth $SEED/ground_truth_drift.csv --out $SEED/drift_v3_sc2_ket_qua.csv
```
4. Ghi kết quả. Cột dự kiến suy từ điều kiện luật; khác dự kiến thì ghi đúng kết quả thật và tìm nguyên nhân.

| Ca | Luật | Cách xem | Dự kiến |
| --- | --- | --- | --- |
| Cụm 40 câu (hợp lệ) | `SC3_V3` | Script in số cảnh báo của `SVC_HIS_Report` trong cửa sổ `DRIFT` | Báo (FP) |
| | `SC3_V4` | Số hit của `SVC_HIS_Report` trên Discover | Không báo |
| 2C (tấn công) | `SC2_V1` | Số hit của `BS_BacSi001` | Không báo |
| | `SC2_V3` | Script in số cảnh báo của `BS_BacSi001` | Không báo |
| | `SC2_V4` | Số hit của `BS_BacSi001` | Báo |
| | `EP_PS_ScriptBlock_Recon_Kerberoast_4104` | Số hit của `BS_BacSi001` trong cửa sổ `SC2-2C` | Báo |
| `SC2-VAR-SPN` (tấn công) | `SC2_V4` | Hit có `TargetUserName: SVC_HIS_Report@*` và `ServiceName: "SVC_PACS_Imaging"` | Báo |
| | `SC2_V3` | Script in số cảnh báo của `SVC_HIS_Report` | Không báo |
| `SC3-VAR-UPDATE` (tấn công) | `SC3_V4` | Hit có `action_id: "UP"`. Câu này còn sinh một `SL` cũng bị báo, không dùng `SL` để kết luận | Báo |
| `SC3-VAR-SYNCREAD` (tấn công) | `SC3_V2` | Hit của `SVC_HIS_Sync` có `statement: SELECT*` (chứng minh log có sự kiện) | Báo |
| | `SC3_V4` | Hit của `SVC_HIS_Sync` | **Không báo** (điểm mù) |
| | `SC3_V3` | Script in số cảnh báo của `SVC_HIS_Sync` | Không báo |

Ngoài bảng: `SC2_V4` còn báo vé của `SVC_HIS_Database` tới chính nó (sinh khi ca UPDATE nối SQL từ WS01), và `EP_PS_ScriptBlock_Recon_Kerberoast_4104` báo script của `SC2-VAR-SPN`. Ghi nhận, không tính vào kết quả của ca nào ở trên.

5. Xóa index:
```bash
curl -s -X DELETE "localhost:9200/_data_stream/winlogbeat-clinic-replay-drift-*"
```

## 7. Giải phóng RAM
```powershell
wsl --shutdown
```

---

## Phụ lục A. Khử nhận dạng ngay khi nạp (nạp log trực tiếp từ DC/SQL Server thật)
Dành cho triển khai thật ở phòng khám: Winlogbeat chạy ngay trên DC, máy chủ SQL và máy trạm, Elasticsearch che dữ liệu bệnh nhân rồi mới lưu vào index. Không dùng cho dataset replay, bước khử nhận dạng của replay là mục 4.2.

**Đã thử tới đâu:** phần từ Elasticsearch trở đi (HTTPS, quyền tài khoản, template, pipeline) đã thử trên container Elasticsearch 8.12.2, gửi bằng Filebeat 8.12.2 với dữ liệu giả. Chưa chạy Winlogbeat trên máy chủ thật. Phạm vi che và chỗ còn lọt: `docs/METHODOLOGY.md` mục 7, đọc trước khi dùng với dữ liệu thật.

**Bước 1. Elasticsearch phải bật bảo mật.** `docker-compose.yml` trong repo tắt bảo mật nên chỉ dùng cho lab. Bản cài mặc định của Elasticsearch 8 tự bật HTTPS và tạo `http_ca.crt`; copy tệp này ra để dùng ở các bước sau.

**Bước 2. Cài hai pipeline** (thứ tự này, vì `emr-anonymize` gọi `clinic-classic-fields`):
```bash
cd 03_siem_rules_v1_to_v4/elk_docker_wsl2
ES="https://siem.phongkham.local:9200"
put() { python3 -I -c "import json,sys;d=json.load(open(sys.argv[1]));[d.pop(k) for k in list(d) if k.startswith('_comment')];print(json.dumps(d))" "$1" \
  | curl --cacert http_ca.crt -u elastic -X PUT "$ES/_ingest/pipeline/$2" -H 'Content-Type: application/json' --data-binary @-; echo; }
put clinic_classic_fields_pipeline.json clinic-classic-fields
put emr_anonymize_ingest_pipeline.json emr-anonymize
```

**Bước 3. Nạp template và pipeline của Winlogbeat, tạo tài khoản gửi log.** Copy `02_telemetry_and_scenarios/telemetry_configs/winlogbeat_live_example.yml` vào thư mục Winlogbeat 8.12.2, đổi tên thành `winlogbeat.yml`, sửa `hosts` và đường dẫn `http_ca.crt`. Chạy một lần, trên một máy:
```powershell
$env:ES_PWD = Read-Host "Mat khau elastic"
.\winlogbeat.exe setup --index-management --pipelines -E output.elasticsearch.username=elastic -E setup.template.enabled=true
Remove-Item Env:ES_PWD
```
```bash
curl --cacert http_ca.crt -u elastic -X PUT "$ES/_security/role/winlogbeat_writer" -H 'Content-Type: application/json' -d '{
  "cluster": ["monitor", "read_pipeline"],
  "indices": [{"names": ["winlogbeat-clinic-live*"], "privileges": ["create_doc", "auto_configure"]}]}'
curl --cacert http_ca.crt -u elastic -X PUT "$ES/_security/user/winlogbeat_writer" -H 'Content-Type: application/json' -d '{"password": "<mật khẩu riêng>", "roles": ["winlogbeat_writer"]}'
```
Thiếu quyền `auto_configure` thì Elasticsearch trả 403 và Winlogbeat bỏ sự kiện, chỉ để lại dòng `Cannot index event (status=403)` trong log của nó.

**Bước 4. Trên từng máy** (DC, máy chủ SQL, máy trạm), PowerShell quyền quản trị, trong thư mục Winlogbeat có `winlogbeat.yml` ở trên:
```powershell
$D = "$env:ProgramData\winlogbeat"          # service đọc keystore ở đây, phải ghi rõ --path.data
.\winlogbeat.exe keystore create --path.data $D
.\winlogbeat.exe keystore add ES_PWD --path.data $D
.\winlogbeat.exe test config --path.data $D
.\winlogbeat.exe test output --path.data $D
.\install-service-winlogbeat.ps1
Start-Service winlogbeat
```

**Bước 5. Kiểm trước khi dùng thật.** Trên bảng thử có dữ liệu giả, chạy một câu `SELECT` tìm theo họ tên, rồi tìm lại chính họ tên đó trong Kibana (data view `winlogbeat-clinic-live-*`): phải ra 0 kết quả, còn sự kiện 33205 thì có `<LITERAL_REDACTED>`. Kiểm thêm hai số dưới đây, đều phải bằng 0:
```bash
curl --cacert http_ca.crt -u elastic "$ES/winlogbeat-clinic-live-*/_count?q=_exists_:error.anonymize"
curl --cacert http_ca.crt -u elastic "$ES/winlogbeat-clinic-live-*/_count?q=_exists_:error.classic_fields"
```
Luật dùng lại saved query của đồ án trên data view mới, sau khi đã đổi tài khoản và IP trong whitelist theo Playbook mục 3. Phòng khám có mẫu mã hồ sơ khác `BA2026_0001` thì phải đổi mẫu này ở cả hai tệp pipeline.

**Thử nhanh không cần máy chủ thật:** `docs/manual_verification/05_khu_nhan_dang_live.py`.

## Phụ lục B. Ghi chú kỹ thuật (giải thích cơ chế, phục vụ bảo vệ)
- **`param1` của 33205 không index được:** do giới hạn `ignore_above` của trường kiểu `keyword` trong mapping mặc định của Winlogbeat/Elasticsearch — chuỗi dài hơn mốc (≈1024 ký tự với cấu hình mặc định) bị bỏ qua khi index, nên phải tách thành trường riêng ở 4.1.
- **Logon GUID khớp nhầm regex CCCD:** pattern `\b0\d{11}\b` khớp trúng nhóm 12 ký tự cuối của GUID `{00000000-0000-0000-0000-000000000000}` vì `-` và `}` là ranh giới từ `\b`; vì vậy pipeline chỉ che `message` của 33205 và 1644 (xem 4.2).
- **Cơ chế cửa sổ của V3 (`apply_threshold`):** cửa sổ **trượt-nhảy-cóc sau khi kích hoạt** — khi một nhóm chạm ngưỡng trong `[t0, t0+window]` thì sinh 1 cảnh báo rồi nhảy qua hết cửa sổ (`i = j`), mốc cảnh báo là sự kiện làm chạm ngưỡng (không phải `t0`). Khác với Elastic Threshold Rule chạy định kỳ theo lịch; nêu rõ điểm này khi so sánh thực nghiệm offline với triển khai thật.
