# Ánh xạ Sigma (`.yml`) ↔ KQL (`elastic_kibana_saved_queries.ndjson`)

File `.ndjson` này chứa 13 saved query: 12 query cho ma trận (3 kịch bản × 4 phiên bản) và 1 query endpoint 4104 báo cáo riêng. Mỗi query là bản dịch
thủ công từ file Sigma tương ứng cho lược đồ Winlogbeat 8.12.2 của lab, không biên dịch bằng `sigma-cli`/pySigma. File Sigma đóng vai trò đặc tả chuẩn hóa để
đọc và đối chiếu; `id` là UUID đúng cú pháp nhưng đặt tay theo mã kịch bản, không sinh ngẫu nhiên. Sửa luật thì phải sửa cả 2 nơi. Import vào Kibana: **Stack Management -> Saved Objects -> Import**.

| Saved query (title) | Dịch từ file Sigma | Ghi chú |
| --- | --- | --- |
| `SC1_V1_Default_SharpHound_CLI` | `v1_default_ootb/sc1_v1_bloodhound_sharphound.yml` | Sysmon 1; cả hai nhánh kế thừa SigmaHQ (setspn: `1eeed653-dbc8-4187-ad0c-eeebb20e6599`, DRL-1.1) |
| `SC1_V2_Widened_All_1644` | `v2_widened_evasion/sc1_v2_ldap_1644_all_queries.yml` | bắt hết 1644 |
| `SC1_V3_Threshold_1644_PerSource` | `v3_threshold_sliding_window/sc1_v3_ldap_1644_threshold_50_per_min.yml` | xem mục ngưỡng ở dưới |
| `SC1_V4_Tuned_LDAP_1644_Clinic` | `v4_contextual_clinic_tuned/sc1_v4_ldap_sensitive_filter_whitelist.yml` | whitelist danh tính+IP |
| `SC2_V1_Default_Kerberoast_RC4_0x17` | `v1_default_ootb/sc2_v1_kerberoast_rc4_0x17.yml` | chỉ 0x17 |
| `SC2_V2_Widened_RC4_and_AES` | `v2_widened_evasion/sc2_v2_kerberoast_rc4_and_aes_0x12.yml` | 0x17 + 0x12 |
| `SC2_V3_SlidingWindow_TGS_PerUser` | `v3_threshold_sliding_window/sc2_v3_tgs_sliding_window.yml` | xem mục ngưỡng |
| `SC2_V4_Tuned_Kerberoast_OpSec_Clinic` | `v4_contextual_clinic_tuned/sc2_v4_kerberoast_clinic_context.yml` | whitelist danh tính HIS |
| `SC3_V1_Default_Sqlservr_Spawns_Shell` | `v1_default_ootb/sc3_v1_sql_process_creation.yml` | Sysmon 1 |
| `SC3_V2_Widened_All_DB` | `v2_widened_evasion/sc3_v2_all_his_db_access.yml` | 33205 + 15457 |
| `SC3_V3_Threshold_Repeated_EMR_Read` | `v3_threshold_sliding_window/sc3_v3_repeated_emr_read_threshold.yml` | ngưỡng 33205 SELECT/phút/principal — kỹ thuật trích xuất lặp từng hồ sơ (né V4). Xem mục ngưỡng |
| `SC3_V4_Tuned_HIS_EMR_Tampering_TT13` | `v4_contextual_clinic_tuned/sc3_v4_his_emr_tampering_critical_tt13.yml` | mức critical; 33205 neo theo `action_id`/`class_type` |
| `EP_PS_ScriptBlock_Recon_Kerberoast_4104` | `endpoint_powershell_4104/ps_scriptblock_recon_4104.yml` | lớp endpoint 4104 bổ trợ SC1/SC2 (không phải biến thể V) |

## Về phiên bản V3 (ngưỡng / cửa sổ trượt)

Saved query của Kibana (bộ lọc Discover) **không tự đếm theo cửa sổ thời gian** được. Với V3, query trong `.ndjson` chỉ **lọc nền** (ví dụ mọi 1644, mọi 4769 0x17/0x12). Ngưỡng thật ra được áp theo 1 trong 2 cách:

1. **Elastic Threshold rule** (Security -> Rules -> Create -> Threshold): dùng chính KQL base làm query, đặt `Group by = source.ip` (hoặc `TargetUserName`), `Threshold = N`, `Window = T` -> cách "chạy thật" tương đương Sigma Correlation.
2. **Trong script đánh giá** (`04_evaluation_and_datasets/notebooks_and_scripts/`): đếm số sự kiện/cửa sổ khi gán nhãn -> cho việc lập bảng TP/FP.

Ngưỡng `N`, `T` trong file V3 là **placeholder** — phải tune từ baseline 7 ngày (xem `Clinic_IT_Morning_Review_Playbook.md`). Trong đồ án N = max baseline + 1 của seed_1 (`docs/METHODOLOGY.md` mục 4).

## Lưu ý trường (field) có thể lệch khi Winlogbeat phân tích
- `winlog.event_data.SubjectUserName` / `TargetUserName` / `ServiceName` / `TicketEncryptionType`: kiểm tra Discover một document mẫu để chắc tên field đúng (một số sự kiện đẩy nội dung vào `message`).
- `source.ip`: với 4769 Winlogbeat map từ `IpAddress` (bỏ tiền tố `::ffff:`); với **1644** lấy từ pipeline `clinic-classic-fields` (mục dưới).
- `TargetUserName` của 4769 ghi dạng UPN (`SVC_HIS_Sync@CLINIC.LOCAL`), nên whitelist SC2-V4 so khớp tiền tố `SVC_HIS_Sync@*`, không so bằng tuyệt đối.
- Whitelist SC1-V4/SC2-V4 neo danh tính `SVC_HIS_Sync` + IP máy trạm chạy HIS client (WS01 `172.31.10.30`). Danh tính là điều kiện tách chính vì tấn công cũng xuất phát từ WS01.

## Chỗ KQL viết khác Sigma
- SC1_V1: `-c All` có khoảng trắng nên KQL so theo `process.args` (`-c` và `All` đều có mặt) thay vì chuỗi `process.command_line`.
  Bản KQL không kiểm hai tham số đứng liền nhau nên rộng hơn Sigma một chút (vd `-c Session ... All` cũng khớp).
- SC1_V1, SC3_V1: Sigma chỉ khai `category: process_creation`, KQL ghi rõ `event.code: "1"` (Sysmon) vì lab không thu 4688.
- SC1_V3: Sigma loại thêm `null` và `'Internal'`; KQL chỉ cần `source.ip: *` vì hai giá trị này không đổi được sang kiểu IP.
- SC1_V3: Sigma dùng `IpAddress|cidr: '127.0.0.0/8'` và `startswith: 'fe80:'`, KQL dùng dải `127.0.0.0/8`, `fe80::/10` trên `source.ip`; cùng phạm vi.
- SC3_V4: tên bảng so chính xác (`object_name: "HoSoBenhAn"`, như SC3_V3); `endswith` của Sigma viết thành wildcard đầu
  (`server_principal_name: *SVC_HIS_Sync`).
- SC3_V4:
  - Nhánh đọc bắt mọi SELECT trên `HoSoBenhAn`, trừ `SVC_HIS_Sync` và `SVC_HIS_Report` khi `single_record_lookup: true`. Trường này do
    pipeline `clinic-classic-fields` gắn, vì wildcard KQL không kiểm được cả câu lệnh. Sigma và KQL dùng chung trường nên khớp nhau.
    Chưa chạy pipeline thì trường không tồn tại và mọi tra cứu của `SVC_HIS_Report` đều bị báo.
  - Điểm mù còn lại (P4C) và vai trò của V3: `docs/METHODOLOGY.md` mục 9.
  - Nhánh thao túng (UPDATE/DELETE/DROP/TRUNCATE, sửa/tắt/xóa audit, thêm thành viên vào role) không có ngoại lệ danh tính và chỉ dùng `action_id`, `class_type`, `object_name` (bảng mã: guide §8.5).
- Hoa thường: Sigma không phân biệt, còn wildcard KQL trên trường `keyword`/`wildcard` thì có.
  - Nội dung do người dùng gõ (bộ lọc LDAP, script) có thể viết hoa thường tùy ý, nên KQL dùng bản chữ thường
    `SearchFilter_lc`, `ScriptBlockText_lc` (tạo ở REPLAY_RUNBOOK mục 4.2).
  - Tên tài khoản, tên bảng (`SVC_HIS_Sync`, `HoSoBenhAn`) và các chuỗi dòng lệnh của SC1_V1 được so nguyên dạng. Tên tài khoản, tên bảng do AD/SQL Server ghi theo
    tên đã khai báo; khi áp cho hệ thống khác phải kiểm lại cách viết trong log. Với SC1_V1, `setspn -q`, `sharphound`, `--collectionmethods` hay `invoke-bloodhound` viết khác hoa thường sẽ không khớp bản KQL (`-Q`, `*SharpHound*`, `*--CollectionMethods*`, `*Invoke-BloodHound*`), trong khi Sigma vẫn khớp. Đây là điểm yếu sẵn có của luật chữ ký V1, lab chạy `setspn -Q` nên không ảnh hưởng số đo.

## Trường thật sau khi replay (kiểm 10/12/2026)
- 1644 và 33205 không có `message` khi replay trên máy không phải DC/SQL. Chạy pipeline `clinic-classic-fields` (REPLAY_RUNBOOK mục 4.1) để có `SearchFilter`/`SubjectUserName`/`source.ip` (1644) và `statement`/`action_id`/`object_name` (33205).
- Vì vậy query SC1_V4, SC3_V3 (group-by `server_principal_name`), SC3_V4 (SC1_V4 dùng bản `_lc`) dùng các trường này thay cho `message`.
