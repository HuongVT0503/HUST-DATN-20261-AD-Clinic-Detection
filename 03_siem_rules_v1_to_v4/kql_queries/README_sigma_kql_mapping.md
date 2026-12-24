# Ánh xạ Sigma (`.yml`) ↔ KQL (`elastic_kibana_saved_queries.ndjson`)

File `.ndjson` này chứa 12 saved query (3 kịch bản × 4 phiên bản). Mỗi query là bản dịch
trực tiếp từ file Sigma tương ứng, sửa luật thì phải sửa cả 2 nơi. Import vao Kibana: **Stack Management -> Saved Objects -> Import**.

| Saved query (title) | Dịch từ file Sigma | Ghi chú |
| --- | --- | --- |
| `SC1_V1_Default_SharpHound_CLI` | `v1_default_ootb/sc1_v1_bloodhound_sharphound.yml` | Sysmon 1; nhánh setspn: đồ án tự thêm |
| `SC1_V2_Widened_All_1644` | `v2_widened_evasion/sc1_v2_ldap_1644_all_queries.yml` | bắt hết 1644 |
| `SC1_V3_Threshold_1644_PerSource` | `v3_threshold_sliding_window/sc1_v3_ldap_1644_threshold_50_per_min.yml` | xem mục NGƯỠNG ở dưới |
| `SC1_V4_Tuned_LDAP_1644_Clinic` | `v4_contextual_clinic_tuned/sc1_v4_ldap_sensitive_filter_whitelist.yml` | whitelist danh tính+IP |
| `SC2_V1_Default_Kerberoast_RC4_0x17` | `v1_default_ootb/sc2_v1_kerberoast_rc4_0x17.yml` | chỉ 0x17 |
| `SC2_V2_Widened_RC4_and_AES` | `v2_widened_evasion/sc2_v2_kerberoast_rc4_and_aes_0x12.yml` | 0x17 + 0x12 |
| `SC2_V3_SlidingWindow_TGS_PerUser` | `v3_threshold_sliding_window/sc2_v3_tgs_sliding_window.yml` | xem mục NGƯỠNG |
| `SC2_V4_Tuned_Kerberoast_OpSec_Clinic` | `v4_contextual_clinic_tuned/sc2_v4_kerberoast_clinic_context.yml` | whitelist danh tính HIS |
| `SC3_V1_Default_Sqlservr_Spawns_Shell` | `v1_default_ootb/sc3_v1_sql_process_creation.yml` | Sysmon 1 |
| `SC3_V2_Widened_All_DB_SMB` | `v2_widened_evasion/sc3_v2_all_his_db_smb_access.yml` | 33205+15457+SMB |
| `SC3_V3_Threshold_Repeated_EMR_Read` | `v3_threshold_sliding_window/sc3_v3_repeated_emr_read_threshold.yml` | ngưỡng 33205 SELECT/phút/principal — kỹ thuật trích xuất LẶP từng hồ sơ (né V4). xem mục NGƯỠNG |
| `SC3_V4_Tuned_HIS_EMR_Tampering_TT13` | `v4_contextual_clinic_tuned/sc3_v4_his_emr_tampering_critical_tt13.yml` | chốt chặn critical |
| `EP_PS_ScriptBlock_Recon_Kerberoast_4104` | `endpoint_powershell_4104/ps_scriptblock_recon_4104.yml` | lớp endpoint 4104 bổ trợ SC1/SC2 (không phải biến thể V) |

## Về phiên bản V3 (ngưỡng / cửa sổ trượt)

1 **saved query** của Kibana (bộ lọc Discover) **không tự đếm theo cửa sổ thời gian** được. Với V3, query trong `.ndjson` chỉ **lọc nền** (ví dụ mọi 1644, mọi 4769 0x17/0x12). Ngưỡng thật ra được áp theo 1 trong 2 cách:

1. **Elastic Threshold rule** (Security -> Rules -> Create -> Threshold): dùng chính KQL base làm query, đặt `Group by = source.ip` (hoặc `TargetUserName`), `Threshold = N`, `Window = T`.-> cách "chạy thật" tương đương Sigma Correlation.
2. **Trong script đánh giá** (`04_evaluation_and_datasets/notebooks_and_scripts/`): đếm số sự kiện/cửa sổ khi gán nhãn.-> cho việc lập bảng TP/FP.

Ngưỡng `N`, `T` trong file V3 là **placeholder** — phải tune từ baseline 7 ngày (xem `Clinic_IT_Morning_Review_Playbook.md`); ghi rõ số được chọn và lý do vào quyển.

## Lưu ý trường (field) có thể lệch khi Winlogbeat phân tích
- `winlog.event_data.SubjectUserName` / `TargetUserName` / `ServiceName` / `TicketEncryptionType`: kiểm tra Discover một document mẫu để chắc tên field đúng (một số sự kiện đẩy nội dung vào `message`).
- `source.ip`: với 4769 Winlogbeat map từ `IpAddress` (bỏ tiền tố `::ffff:`); với **1644** lấy từ pipeline `clinic-classic-fields` (mục dưới).
- `TargetUserName` của 4769 ghi dạng UPN (`SVC_HIS_Sync@CLINIC.LOCAL`), nên whitelist SC2-V4 so khớp tiền tố `SVC_HIS_Sync@*`, không so bằng tuyệt đối.
- Whitelist SC1-V4/SC2-V4 neo danh tính `SVC_HIS_Sync` + IP máy trạm chạy HIS client (WS01 `172.31.10.30`). Danh tính là điều kiện tách chính vì tấn công cũng xuất phát từ WS01.

## Chỗ KQL viết khác Sigma nhưng cùng ý nghĩa
- SC1_V1: `-c All` có khoảng trắng nên KQL so theo `process.args` thay vì chuỗi `process.command_line`.
- SC3_V2: gộp 2 rule Sigma (SQL audit ở Application log, SMB ở Security log) vào 1 query.
- SC3_V4 (ĐỒNG BỘ với luật thực tế — không mô tả bản cũ):
  - Nhánh **đọc rộng NEO DANH TÍNH** trong `elastic_kibana_saved_queries.ndjson`: `action_id: "SL"` và `object_name: *HoSoBenhAn*`, miễn trừ **hai danh tính**: (1) `not server_principal_name: *SVC_HIS_Sync*` (đọc rộng hợp lệ); (2) `not (server_principal_name: *SVC_HIS_Report* and statement_lc: *mabenhan*=*'ba*)` (dịch vụ báo cáo tra cứu lẻ). Ngoại lệ **neo theo DANH TÍNH + hình dạng, không chỉ theo nội dung** (thỏa Kerckhoffs) → đọc rộng của `SVC_HIS_Report` hay `WHERE 1=1` từ principal khác vẫn bị bắt. Điểm mù có chủ đích: `SVC_HIS_Report` bị chiếm lặp tra cứu lẻ hàng loạt (pha P4C) → V4 bỏ qua, để **SC3-V3 (ngưỡng tần suất)** bắt (V3 bù recall, chắc chắn); còn cụm tra cứu lẻ hợp lệ của `SVC_HIS_Report` (tách NGOÀI baseline, chạy sau mốc `BASELINE,MARK`) nếu vượt ngưỡng thì làm **V3 báo FP** còn V4 thì không → V4 ăn precision; nếu không vượt thì V3 vẫn 0 FP (xem METHODOLOGY §9, không khẳng định trước khi replay). Sigma (`sc3_v4_his_emr_tampering_critical_tt13.yml`) có đúng 2 ngoại lệ `filter_report_identity` + `filter_lookup_single`.
  - GIỚI HẠN còn lại (ghi rõ trong quyển, đã nêu ở `falsepositives`/limitation của luật): loại trừ single-record vẫn bị lách bởi `WHERE MaBenhAn >= 'BA'`, `<> 'BA'`, hoặc chèn `... OR 1=1` vào câu giống tra cứu lẻ. KHÔNG dựa vào có/không chữ WHERE: `WHERE 1=1`/`LIKE '%'` từ tài khoản ≠ SVC_HIS_Sync vẫn bị bắt vì neo theo DANH TÍNH + `action_id='SL'`.
  - Nhánh thao túng (DELETE/DROP/TRUNCATE, `ALTER SERVER AUDIT ... STATE=OFF`, ALTER ROLE) KHÔNG có ngoại lệ danh tính. Các từ khóa audit-off/role-change được tách token (xem luật), không dùng `*off*` trần (tránh khớp `offset`/`office`).
- SC1_V4, SC3_V4: Sigma không phân biệt hoa thường, wildcard KQL trên trường `keyword` thì có. Vì vậy KQL so theo bản chữ thường `SearchFilter_lc`, `statement_lc` (tạo ở REPLAY_RUNBOOK mục 4c), nên phải chạy 4c trước.

## Trường thật sau khi replay (kiểm 10/12/2026)
- 1644 và 33205 không có `message` khi replay trên máy không phải DC/SQL. Chạy pipeline `clinic-classic-fields` (REPLAY_RUNBOOK mục 4b) để có `SearchFilter`/`SubjectUserName`/`source.ip` (1644) và `statement`/`action_id`/`object_name` (33205).
- Vì vậy query SC1_V4, SC3_V2 (SMB dùng `ShareName`), SC3_V3 (group-by `server_principal_name`), SC3_V4 (hai luật V4 dùng bản `_lc`) dùng các trường này thay cho `message`. Wildcard viết không khoảng trắng (ví dụ `*state*=*off*`) vì KQL không cho khoảng trắng trong wildcard.
