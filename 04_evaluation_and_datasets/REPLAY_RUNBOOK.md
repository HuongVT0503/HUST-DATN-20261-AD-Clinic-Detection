# Runbook: nạp `.evtx` vào ELK, chạy luật V1->V4, xuất số

> Pha phân tích offline (sau khi đã có `.evtx` + ground truth từ AWS). Máy 8GB RAM, ELK trên WSL2 Docker.

## 0. Yêu cầu trước
- Đã có các `.evtx` trong `04_evaluation_and_datasets/evtx_master_datasets/` (xem danh sách đầy đủ trong `AWS_EC2_3VM_DEPLOYMENT_GUIDE.md` mục 8 — phải đủ Sysmon + Security + Application + Directory Service).
- Đã có `ground_truth.csv` (WS01) và `ground_truth_sql.log` (SRV02).
- `winlogbeat.exe` (bản 8.12.x khớp `.env`): tải tại https://www.elastic.co/downloads/beats/winlogbeat

**Quy ước git cho thư mục này:** `.evtx`, `ground_truth*.csv/log` (raw dataset — có thể chứa PII literal ở log kết quả truy vấn, không phải chỉ câu lệnh) **KHÔNG push lên git**, phát hành sau qua GitHub Release riêng. `alerts_exported_csv/*.csv` (kết quả export, đã qua pipeline ẩn danh ở mục 4c) và các file `*_labeled.csv`, `metrics_summary.csv`, `figures/*.png` **PUSH bình thường** — đây là kết quả phân tích, không phải raw dataset.

## 1. Bật ELK
```bash
cd 03_siem_rules_v1_to_v4/elk_docker_wsl2
mkdir -p esdata && sudo chown -R 1000:0 esdata   # ES chạy uid 1000; thiếu bước này -> AccessDeniedException node.lock
docker compose up -d
# đợi ~1 phút: http://localhost:9200 (JSON) và http://localhost:5601 (Kibana)
```
Máy 8GB: WSL2 mặc định chỉ được ~50% RAM, ES (heap 1.5GB) + Kibana dễ bị OOM (`docker ps -a` thấy `Exited (137)`). Cách xử lý:
- Tạo `%UserProfile%\.wslconfig` với `[wsl2]` / `memory=5GB` / `swap=4GB`, rồi `wsl --shutdown`.
- Khi nạp `.evtx` (mục 3) thì `docker compose stop kibana`; nạp xong mới `docker compose start kibana`.

## 2. (Chỉ dùng khi nạp log TRỰC TIẾP từ DC/SQL Server thật, có `message`) Ẩn danh ngay khi nạp
Dành cho triển khai thật ở phòng khám (Winlogbeat chạy ngay trên DC/SRV02, `message` có sẵn), KHÔNG áp dụng cho dataset replay trên máy phân tích (xem mục 4c — đó mới là bước ẩn danh dùng trong đồ án này). Nếu bật ở đây: PUT pipeline `emr-anonymize` (bỏ các khóa `_comment_*`), rồi trong `winlogbeat_evtx_replay.yml` đổi dòng `pipeline:` sang `"emr-anonymize"`. Pipeline này gọi tiếp `winlogbeat-8.12.2-routing` ở cuối nên vẫn giữ trường ECS.
```bash
python3 -c "import json,sys;d=json.load(open(sys.argv[1]));[d.pop(k) for k in list(d) if k.startswith('_comment')];print(json.dumps(d))" \
  elk_docker_wsl2/emr_anonymize_ingest_pipeline.json \
| curl -X PUT "http://localhost:9200/_ingest/pipeline/emr-anonymize" -H 'Content-Type: application/json' --data-binary @-
```

## 3. Nạp từng `.evtx` (deterministic replay)
Winlogbeat đọc `.evtx` qua Windows Event Log API nên **chạy `winlogbeat.exe` trên Windows** (ES trong WSL2 vẫn gọi được qua `localhost:9200`). Config dùng routing pipeline `winlogbeat-%{[agent.version]}-routing` (bắt buộc, thiếu thì không có `process.command_line`/`process.parent.name` → luật Sysmon 0 hit).

File config `winlogbeat_evtx_replay.yml` nằm ở `02_telemetry_and_scenarios/telemetry_configs/`, KHÔNG phải trong `elk_docker_wsl2/`. Copy `winlogbeat.exe` tải về + file config này vào CÙNG 1 thư mục (ví dụ `03_siem_rules_v1_to_v4/elk_docker_wsl2/`) trước khi chạy, để khỏi gõ đường dẫn dài mỗi lệnh:
```powershell
copy ..\..\02_telemetry_and_scenarios\telemetry_configs\winlogbeat_evtx_replay.yml .
```
```powershell
# Chạy 1 lần để cài sẵn ingest pipeline của Winlogbeat vào ES:
.\winlogbeat.exe setup --pipelines -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\dc01_sysmon.evtx"
# Mỗi .evtx chạy 1 lần (đọc tĩnh, hết file tự dừng):
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\dc01_directory_service_1644.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\dc01_security_4769_4624_4625.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\dc01_sysmon.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\srv02_application_33205_15457.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\srv02_security_5140_5145.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\srv02_sysmon_sqlservr.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\ws01_security.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\ws01_sysmon_setspn.evtx"
.\winlogbeat.exe -e -c winlogbeat_evtx_replay.yml -E EVTX_FILE="C:\evtx\ws01_powershell_4104.evtx"   # tệp thứ 9 (lớp endpoint 4104) - thiếu thì EP-PS-4104 không có log để chạy
# LƯU Ý: KHÔNG nạp biến thể SC3 "tắt audit trước" vào index chính này (sẽ đếm SC3 hai lần, làm bẩn Precision/DR).
#        Biến thể chạy ở bước 6b, vào index RIÊNG. Đúng 9 tệp .evtx ở trên cho tập đánh giá chính.
```
Nạp lại từ đầu: `curl -X DELETE "localhost:9200/_data_stream/winlogbeat-clinic-replay-*"` + xóa file `evtx-registry.yml` (registry nhớ vị trí đã đọc). Nếu ES bị ngắt giữa chừng (Winlogbeat báo `retry`), các event gửi lại có thể bị trùng -> nạp lại từ đầu, kiểm trùng ở mục 4.

## 4. Xác nhận log đã vào index
```bash
curl "http://localhost:9200/winlogbeat-clinic-replay-*/_count"
for c in 1 1644 4769 4624 4625 5140 5145 33205 15457; do
  echo -n "$c: "; curl -s "http://localhost:9200/winlogbeat-clinic-replay-*/_count?q=event.code:$c"; echo
done
curl -s "http://localhost:9200/winlogbeat-clinic-replay-*/_count?q=_exists_:process.command_line"   # >0 = routing pipeline chạy đúng
```
Nếu một `event.code` kỳ vọng = 0 -> đã xuất thiếu `.evtx` đó (quay lại mục 8 guide).

## 4b. Tách trường cho event "classic" (1644, 33205)
Máy phân tích không phải DC/SQL Server nên Winlogbeat không dịch được mô tả của 1644/33205: không có `message`, dữ liệu chỉ nằm ở `param1..param17` (33205 `param1` dài >1024 ký tự, không index được). Pipeline `clinic-classic-fields` (đồ án tự viết) đổi sang tên trường theo Sigma: 1644 -> `SearchFilter`, `SubjectUserName`, `IpAddress` + `source.ip`; 33205 -> `statement`, `action_id`, `object_name`, `server_principal_name`...
```bash
cd 03_siem_rules_v1_to_v4/elk_docker_wsl2
python3 -c "import json,sys;d=json.load(open(sys.argv[1]));[d.pop(k) for k in list(d) if k.startswith('_comment')];print(json.dumps(d))" clinic_classic_fields_pipeline.json \
| curl -s -X PUT "localhost:9200/_ingest/pipeline/clinic-classic-fields" -H 'Content-Type: application/json' --data-binary @-
curl -s -X POST "localhost:9200/winlogbeat-clinic-replay-*/_update_by_query?pipeline=clinic-classic-fields&conflicts=proceed&q=event.code:(1644%20OR%2033205)"
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=_exists_:winlog.event_data.SearchFilter"   # = số 1644
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=_exists_:winlog.event_data.action_id"      # = số 33205
```

## 4c. Ẩn danh dataset replay (bắt buộc cho đồ án — chạy SAU mục 4b, 1 lần)
Lý do tách riêng bước này: `message` và `winlog.event_data.statement` chưa tồn tại lúc nạp thô (mục 2 không có tác dụng ở đây) — chỉ sinh ra SAU khi `clinic-classic-fields` chạy (mục 4b). Vì vậy ẩn danh phải chạy SAU 4b, nhắm vào `statement`/`SearchFilter`/`message` đã tách xong. Dùng pipeline rút gọn `emr-anonymize-postingest` (không forward sang routing pipeline, khác bản ở mục 2 dành cho nạp trực tiếp từ DC/SQL thật).

Lưu ý đã kiểm tra: `enable_xp_cmdshell_15457.sql`, `abuse_svc_his_read_delete_emr.sql`, `Invoke-HISXmlSync_QD130_QD4750.ps1` chỉ ghi lại TÊN CỘT (`SoCCCD`, `HoTen`...) và mã hồ sơ tổng hợp (`BA2026_0001`) trong `statement`, KHÔNG có giá trị CCCD/BHYT/họ tên thật dạng literal trong các audit log đã thu — nên `gsub` chạy xong có thể ra 0 lần thay thế, đó là bình thường (khớp với cách SQL Server Audit chỉ ghi câu lệnh, không ghi kết quả truy vấn). Bước này vẫn PHẢI chạy: (1) đúng tinh thần Luật BVDLCN 91/2025/QH15 — ẩn danh trước khi dùng số liệu cho đồ án/công khai, không phải "vì có PII mới làm"; (2) phòng trường hợp phát sinh literal value (vd nếu sau này đổi câu truy vấn có tham số).
```bash
cd 03_siem_rules_v1_to_v4/elk_docker_wsl2
python3 -c "import json,sys;d=json.load(open(sys.argv[1]));[d.pop(k) for k in list(d) if k.startswith('_comment')];print(json.dumps(d))" emr_anonymize_postingest_pipeline.json \
| curl -s -X PUT "localhost:9200/_ingest/pipeline/emr-anonymize-postingest" -H 'Content-Type: application/json' --data-binary @-
curl -s -X POST "localhost:9200/winlogbeat-clinic-replay-*/_update_by_query?pipeline=emr-anonymize-postingest&conflicts=proceed"
# Kiểm đã chạy (đếm số doc có field đổi, không phản ánh số lần thay thế — gsub có thể 0 match mà vẫn chạy qua):
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=winlog.event_data.statement:*REDACTED*"
curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=message:*REDACTED*"
# Trường chữ thường cho SC1_V4, SC3_V4 (cùng pipeline này tạo ra). Từng cặp phải bằng nhau và > 0; bằng 0 thì V4 sẽ ra 0 cảnh báo:
for F in statement statement_lc SearchFilter SearchFilter_lc; do
  echo -n "$F: "; curl -s "localhost:9200/winlogbeat-clinic-replay-*/_count?q=_exists_:winlog.event_data.$F"; echo
done
```
Chạy xong mới sang mục 5 (Kibana/export CSV) — mọi số liệu V1→V4, Confusion Matrix sau đó đều lấy từ index ĐÃ ẩn danh.

**Dương tính giả của regex khử nhận dạng (đã xử lý trong `emr_anonymize_postingest_pipeline.json`):** nếu gsub CCCD trên `message` KHÔNG giới hạn `"if": "ctx.event?.code == '33205'"`, nó chạy trên MỌI loại event — và Logon GUID toàn số 0 (`{00000000-0000-0000-0000-000000000000}`, cực phổ biến ở sự kiện 4624 logon SYSTEM) tình cờ khớp đúng pattern "12 chữ số bắt đầu bằng 0" → bị redact nhầm hàng nghìn dòng không liên quan PII. Pipeline hiện tại đã thêm điều kiện `if` giới hạn chỉ chạy trên `event.code == 33205`. Nếu đã lỡ chạy bản cũ (không có `if`) → xóa data stream, nạp lại từ đầu (mục 3) với pipeline bản mới, không chạy `_update_by_query` ẩn danh trên index đã bị redact nhầm (sẽ không tự sửa lại được vì giá trị gốc đã mất).

## 4d. Đếm sự kiện theo nguồn log (chạy SAU 4b, 4c)
```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
mkdir -p ../seed_1
python3 count_events_by_source.py --out ../seed_1/event_counts.csv
```
Script chỉ đọc, dùng `_count` API. Danh sách câu đếm ở `event_count_queries.csv` (cú pháp Lucene, sửa được). Trường không có trong index thì in `THIEU_TRUONG` thay vì số 0. Tổng 8 nguồn phải bằng tổng index.
Nếu index có cả file biến thể SC3 thì số `SRV02 Application` gồm cả file đó; dòng "phần từ file biến thể SC3" cho biết cần trừ bao nhiêu.

## 5. Chạy V1->V4, xuất cảnh báo ra CSV
Trước khi xuất, lưu phiên bản luật của lần chạy (luật phải commit trước, và import lại saved query nếu file `.ndjson` có đổi):
```bash
python3 save_rule_version.py ../seed_1
python3 save_rule_version.py ../seed_2 --compare ../seed_1   # seed 2: báo lỗi nếu luật khác seed 1
```
1. Kibana -> Stack Management -> **Advanced Settings**: `dateFormat:tz` = `UTC`, `dateFormat` = `YYYY-MM-DDTHH:mm:ss.SSSZ` (để cột `@timestamp` trong CSV là ISO UTC, khớp ground truth).
2. Stack Management -> **Data Views** -> tạo `winlogbeat-clinic-replay-*` (time field `@timestamp`).
3. Stack Management -> **Saved Objects** -> Import `kql_queries/elastic_kibana_saved_queries.ndjson`.
4. Discover -> data view trên -> khoảng thời gian phủ hết dataset -> thêm cột: `event.code`, `winlog.computer_name`, `source.ip`, `winlog.event_data.SubjectUserName`, `winlog.event_data.TargetUserName`, `winlog.event_data.ServiceName`, `winlog.event_data.TicketEncryptionType`, `process.command_line`, `message`, `winlog.event_data.SearchFilter`, `winlog.event_data.action_id`, `winlog.event_data.object_name`, `winlog.event_data.statement`, `winlog.event_data.server_principal_name` (bắt buộc đủ cho SC3: `server_principal_name` để group-by V3 trích xuất lặp + neo danh tính V4; `action_id`/`object_name` để lọc 33205 SELECT trên HoSoBenhAn). Kibana chỉ xuất CSV các cột đã chọn, thiếu cột thì script báo lỗi.
5. Mở lần lượt 13 saved query (12 luật V1–V4 cho SC1/SC2/SC3 + 1 lớp endpoint `EP_PS_ScriptBlock_Recon_Kerberoast_4104`) -> ghi số hit -> Share -> **CSV Reports** -> tải về, đặt tên `alerts_v{1..4}_sc{1..3}.csv` trong `alerts_exported_csv/`. Mỗi dòng = 1 cảnh báo (V1/V2/V4). Nhớ nạp cả `ws01_powershell_4104.evtx` (kênh PowerShell/Operational) qua winlogbeat như các evtx khác.
6. **V3:** saved query V3 chỉ lọc nền; ngưỡng áp trong script ở mục 6 (`--threshold/--window/--group-col`). Không dùng Elastic Threshold rule vì Alerting cần bật security, và rule chỉ chạy trên dữ liệu "now", không quét log replay quá khứ.

## 6. Gán nhãn + tính số + vẽ
Các script `.py` trong `notebooks_and_scripts/` cần `pandas` và `matplotlib`. Trên Ubuntu/Debian mới (PEP 668, lỗi `externally-managed-environment` khi `pip install` thẳng), tạo venv 1 lần:
```bash
cd ~/HUST-DATN-20261-AD-Clinic-Detection
sudo apt install -y python3-venv   # hoặc python3.<bản>-venv nếu lệnh này không có gói
python3 -m venv .venv
source .venv/bin/activate   # phải chạy lại mỗi khi mở terminal mới trước khi chạy script .py
pip install pandas matplotlib
```
```bash
cd 04_evaluation_and_datasets/notebooks_and_scripts
# ground_truth.csv (WS01) không có header -> script tự nhận.
# ground_truth_sql.log / ground_truth_variant.log (output sqlcmd qua Tee-Object hoặc redirect `>`, encoding không cố định — có thể UTF-8+BOM hoặc UTF-16+BOM tùy cách Windows ghi) -> convert bằng script có sẵn, không chuyển tay:
python3 convert_sqlcmd_gt_log.py ../evtx_master_datasets/ground_truth_sql.log ../evtx_master_datasets/ground_truth_sql.csv
# Biến thể SC3 "tắt audit trước": KHÔNG gộp vào GT chính (đánh giá riêng ở bước 6b để tránh đếm SC3 hai lần).
GT="../evtx_master_datasets/ground_truth.csv ../evtx_master_datasets/ground_truth_sql.csv"
for V in v1 v2 v4; do for S in 1 2 3; do
  # Luật SC1 dựa trên 1644: chỉ tính TP khi truy vấn đến từ WS01 (V1 dùng Sysmon, không có source.ip)
  IP=""; if [ $S = 1 ] && [ $V != v1 ]; then IP="--attack-ip 172.31.10.30"; fi
  python3 -I label_alerts_from_ground_truth.py $IP --alerts ../alerts_exported_csv/alerts_${V}_sc${S}.csv \
    --force-version ${V^^} --scenario SC${S} --match-scenario --pad 5s --ground-truth $GT \
    --out ../alerts_exported_csv/${V}_sc${S}_labeled.csv
done; done
# V3 bước 1: chọn ngưỡng: --sweep in "max sự kiện baseline/1 cửa sổ/1 nhóm" + bảng N -> alerts/TP/FP (không ghi file).
#   Quy tắc chọn N (cố định trước): N = max baseline + 1 (nhỏ nhất mà nền KHÔNG sinh cảnh báo).
#   Nếu ngưỡng đó làm mất kịch bản (cột phat_hien_kich_ban = '-') thì đó là kết quả thật của V3, ghi nhận, không hạ N cho đẹp số.
python3 -I label_alerts_from_ground_truth.py --alerts ../alerts_exported_csv/alerts_v3_sc1.csv --scenario SC1 --match-scenario --pad 5s \
  --window 1min --group-col source.ip --attack-ip 172.31.10.30 --baseline-exclude-ip 172.31.10.10 --ground-truth $GT --sweep 1-60
# V3 bước 2 — chạy với ngưỡng auto (= max baseline + 1, in luôn N chọn được):
python3 -I label_alerts_from_ground_truth.py --alerts ../alerts_exported_csv/alerts_v3_sc1.csv --force-version V3 --scenario SC1 --match-scenario --pad 5s \
  --threshold auto --window 1min --group-col source.ip --attack-ip 172.31.10.30 --baseline-exclude-ip 172.31.10.10 --ground-truth $GT --out ../alerts_exported_csv/v3_sc1_labeled.csv
# SC2-V3 = value_count: dem SO SPN RIENG BIET (ServiceName) moi client (TargetUserName) xin -> bat kerberoast SWEEP (SC2-2D).
#   HIS chi xin 1 SPN nen so rieng biet = 1 (duoi nguong); sweep xin nhieu SPN -> vuot nguong.
#   NGUONG tu BASELINE: dung `--threshold auto` o seed_1, ghi lai N auto in ra (= max SPN rieng biet/client o nen + 1). Seed_2 dung `--threshold <N_seed1>`. KHONG chot so tay truoc khi chay.
#   LUU N DAU: ghi N da chot vao <seed_dir>/RULE_VERSION.txt (hoac ghi chu seed), KHONG sua `gte` trong file luat V3. Nguong thuc thi do `--threshold` quyet dinh (script khong doc `gte` tu yml); giu `gte` placeholder de hash luat KHONG doi giua 2 seed (save_rule_version --compare moi khong bao lech).
python3 -I label_alerts_from_ground_truth.py --alerts ../alerts_exported_csv/alerts_v3_sc2.csv --force-version V3 --scenario SC2 --match-scenario --pad 5s \
  --threshold auto --window 10min --group-col winlog.event_data.TargetUserName --distinct-col winlog.event_data.ServiceName --ground-truth $GT --out ../alerts_exported_csv/v3_sc2_labeled.csv
python3 -I label_alerts_from_ground_truth.py --alerts ../alerts_exported_csv/alerts_v3_sc3.csv --force-version V3 --scenario SC3 --match-scenario --pad 5s \
  --threshold auto --window 1min --group-col winlog.event_data.server_principal_name --ground-truth $GT --out ../alerts_exported_csv/v3_sc3_labeled.csv
#   V3-SC3 bat ky thuat TRICH XUAT LAP tung ho so (pha SC3-P4C). Dump 1 cau (WHERE 1=1) KHONG phai viec cua V3 -> do SC3-V4 neo danh tinh.
#   LOW-AND-SLOW: lap cham (~10 ho so/phut) nam duoi nguong 1 phut -> ghi vao muc Gioi han, khong co trong pham vi cua so 1 phut.
#   DOC LAP SEED: `--threshold auto` chi dung o seed_1 (hieu chinh) cho ca SC1/SC2/SC3. Sang seed_2 (danh gia) PHAI thay bang `--threshold <N_seed1>` (so da chot o seed_1), KHONG auto tren tap test (tranh ro ri du lieu).
#   Nếu cột group không đúng (lỗi [!] Khong co cot ...) -> đổi tên theo danh sách cột script in ra.
python3 -I calculate_confusion_matrix.py --labeled ../alerts_exported_csv/v*_sc*_labeled.csv \
  --scenario-list SC1 SC2 SC3 --versions V1 V2 V3 V4 --out metrics_summary.csv
python3 -I plot_precision_recall_tradeoff.py --metrics metrics_summary.csv --outdir ../figures
```
`--pad 5s`: nới mỗi khoảng ±5 giây vì nhiều pha chỉ dài <1 giây, trong khi event ghi ở máy khác (DC01/SRV02) có thể lệch đồng hồ/độ trễ vài giây.
`--match-scenario`: cảnh báo của luật SC1 chỉ được tính TP nếu rơi vào khoảng SC1 (tránh ăn may vào khoảng SC2/SC3).
`--attack-ip`: DC01 tự truy vấn LDAP liên tục, các 1644 đó rơi trùng khoảng tấn công thì vẫn là nhiễu, không phải TP.
Precision đếm theo cảnh báo; Detection Rate đếm theo kịch bản, tách `DR_T` (bản thường) và `DR_LT` (bản lẩn tránh). Định nghĩa ở đầu `calculate_confusion_matrix.py`.
Script báo `END <= START` -> mốc ground truth của pha đó hỏng, pha đó bị bỏ qua: sửa script tấn công rồi thu lại, không sửa tay file CSV.
Chạy nhiều seed: mỗi seed 1 index sạch (xóa data stream, mục 3) và để riêng `.evtx`, ground truth, CSV trong `seed_1/`, `seed_2/` (cùng cấp với `alerts_exported_csv/`).
Ngưỡng V3 (cả SC1/SC2/SC3): seed 1 dùng `--threshold auto`, ghi lại N in ra; seed 2 dùng đúng N đó (`--threshold <N>`), không chạy `auto` lại, vì `auto` tính lại N theo nền của seed 2 thì 2 seed không còn cùng luật V3. **KHÔNG sửa `gte` trong file luật V3 giữa 2 seed** — nếu sửa thì `save_rule_version.py --compare` ở seed 2 sẽ báo lệch hash và dừng. Giữ `gte` placeholder, ghi N đã chốt vào `RULE_VERSION.txt`/ghi chú seed; ngưỡng thực thi do `--threshold` quyết định chứ script không đọc `gte` từ yml. (Riêng SC1-V3 thêm `--baseline-exclude-ip 172.31.10.10` để loại DC01 — máy tự truy vấn LDAP rất nhiều — khỏi nền khi tính ngưỡng cho máy trạm.)
`metrics_summary.csv` + 2 ảnh trong `figures/` là số liệu thật (Chương Kết quả).

## 6b. Biến thể SC3 "tắt audit trước" (đánh giá RIÊNG, không trộn vào tập chính)
Mục đích: chứng minh dù kẻ tấn công tắt audit TRƯỚC thì chính lệnh tắt audit vẫn sinh 33205 CRITICAL và V4 vẫn bắt. Đây là demo tính bất biến, báo cáo định tính (không cộng vào mẫu số DR chính).
```bash
# Nạp srv02_application_variant_audit_first.evtx vào INDEX RIÊNG (xóa/đổi data stream trước, xem mục 3), rồi:
# convert --variant giờ giữ 2 pha con: SC3-VAR-P2 (thêm role) và SC3-VAR-AUDITOFF (tắt audit).
python3 convert_sqlcmd_gt_log.py ../evtx_master_datasets/ground_truth_variant.log ../evtx_master_datasets/ground_truth_variant.csv --variant
python3 -I label_alerts_from_ground_truth.py --alerts ../alerts_exported_csv/alerts_v4_variant.csv \
  --force-version V4 --scenario SC3 --match-scenario --pad 5s \
  --ground-truth ../evtx_master_datasets/ground_truth_variant.csv \
  --out ../alerts_exported_csv/v4_variant_labeled.csv
# KHANG DINH: mo v4_variant_labeled.csv, phai co >=1 dong label=TP voi matched_scenario = SC3-VAR-AUDITOFF
#   -> chinh lenh TAT AUDIT sinh canh bao, khong phai nho lenh them-role o SC3-VAR-P2 (2 pha da tach moc).
```

## 7. Giải phóng RAM
```powershell
wsl --shutdown
```
