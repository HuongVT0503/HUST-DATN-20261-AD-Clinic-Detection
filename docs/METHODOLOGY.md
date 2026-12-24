# METHODOLOGY — cơ sở phương pháp luận & giới hạn thiết kế

Tài liệu DUY NHẤT gom các lập luận phương pháp luận, quy ước đo lường và giới hạn thiết kế của đồ án.
Mục đích: comment trong code/luật chỉ giải thích NGẮN logic của đoạn đó rồi dẫn về đây, tránh lặp lại
cùng một đoạn giải thích ở nhiều file. (Số liệu cụ thể TP/FP/Precision/Recall là placeholder tới khi chạy replay thật.)

## 1. Đơn vị đo: alert-level (đồng nhất V1–V4)
- Precision/Recall đo ở **mức cảnh báo (alert-level)** cho CẢ V1/V2/V4 lẫn V3. V1/V2/V4 xuất event-level từ Kibana
  Discover rồi được **gom thành cảnh báo** bằng `label_alerts_from_ground_truth.py --collapse-window` (cùng luật,
  cùng nhóm source.ip/tài khoản, trong một cửa sổ cố định CHỌN TRƯỚC khi xem số). V3 vốn đã alert-level qua `apply_threshold()`.
- Lý do: nếu để event-level, `TP` (và Precision) bị **số vòng lặp trong script tấn công** thao túng (ví dụ `QueryCount`
  ở SC1-1B, `WHILE <= 80` ở SC3-P4C): tăng vòng lặp làm Precision tăng ảo mà chất lượng luật không đổi. Gom alert-level
  làm nhẹ hẳn lỗ này (nó bỏ phụ thuộc vào số vòng lặp *bên trong* một cửa sổ) — không tuyệt đối: một pha kéo dài quá
  cửa sổ 5 phút vẫn sinh nhiều cảnh báo, nên con số alert-level vẫn hơi phụ thuộc độ dài pha, chỉ không còn bị số vòng
  lặp thao túng trực tiếp.
- **Báo cáo song song cả event-level.** `calculate_confusion_matrix.py` xuất thêm `TP_events`/`FP_events`/`precision_event`
  (cộng cột `n_events`; V3 không có `n_events` → mỗi cảnh báo tính 1 sự kiện, chỉ có nghĩa ở alert-level). Lý do: alert-level
  gom 5 phút có thể **che bùng nổ FP của V2** (nền HIS đẩy nhiều sự kiện nhưng gom lại còn ít cảnh báo); lập luận "FP của V2
  tăng mạnh" chỉ thấy rõ ở event-level. Số headline trong quyển là alert-level; event-level đi kèm để đối chiếu cách đếm.

## 2. Trục của biểu đồ Precision–Recall
- Trục X = `phase_recall_lt_rate` = (số PHA lẩn tránh bắt được)/(tổng pha lẩn tránh có chạy). KHÔNG dùng
  `detection_rate` mức họ kịch bản (V1 bắt 3 pha thường → 1.0 dù bỏ lọt mọi pha lẩn tránh), cũng KHÔNG dùng
  `DR_LT_rate` (chỉ 4 mức 0/3..3/3 → các phiên bản chồng lên x=1.0, che khác biệt thật).
- 4 phiên bản (+ hàng tổ hợp V3+V4) là các **mô hình đo RIÊNG, không phải tiến hóa đơn điệu** → vẽ scatter,
  KHÔNG nối đường (đường nối hàm ý thứ tự/quỹ đạo tối ưu).

## 3. Thuật ngữ "pha lẩn tránh" (V1-evasive)
- "Lẩn tránh" ở đây (giữ nguyên vì nằm trong tên đề tài) = **vượt qua luật mặc định V1**, KHÔNG có nghĩa là kín đáo/stealth.
  Nhiều pha rất ồn ào (SC3-P2 dừng SQL về single-user, SC3-P4 DELETE, SC3-P5 tắt audit) nhưng V1 (chỉ canh
  `sqlservr->cmd` / chữ ký SharpHound) không bắt. Định nghĩa đầy đủ ở quyển C3 §3.4.

## 4. Ngưỡng V3 (N) và baseline
- N = max baseline + 1. **Baseline chỉ lấy trên cửa sổ soak THUẦN TRƯỚC pha tấn công đầu tiên** (không dùng nhãn
  ground truth xuyên suốt cả tập → tránh bị quy data leakage). `--threshold auto` tính N ở seed_1; seed_2 dùng đúng N đó.
- FP = 0 trên CHÍNH nền seed_1 là **hiển nhiên theo định nghĩa** (N = max nền + 1), KHÔNG chứng minh gì. Bằng chứng
  "tách bạch" chỉ có ở seed_2 dùng N của seed_1 trên một lần rút độc lập.
- `apply_threshold()` là cửa sổ trượt CÓ NÉN CẢNH BÁO (khi đạt ngưỡng thì nhảy qua hết cửa sổ, `i=j` — suppression/cooldown),
  nêu rõ định nghĩa thuật toán trong quyển, không gọi trần là "sliding window".

## 5. SC2 — nền đa-SPN & vai trò V3 vs V4
- Nền hợp lệ: `Invoke-MonitoringHealthCheck_4769.ps1` (SVC_Monitoring) xin vé cho các SQL instance. **Các chu kỳ
  health-check nằm gọn trong MỘT cửa sổ 10 phút** (GapSeconds=5), nên `value_count` đếm **hợp (union)** ServiceName
  qua cả cửa sổ: trần cấu trúc số SPN riêng biệt của nền = số SQL instance (= 2), và vì cả 2 instance gần như luôn
  bị chạm ít nhất một lần qua 3–4 chu kỳ, **distinct-SPN/cửa sổ ≈ 2 một cách ổn định → `--threshold auto` ra N = 3**.
  `-Seed` biến thiên số chu kỳ và nhịp, nhưng do cơ chế union này nó **không** làm N dao động mạnh như thể hiện tưởng
  — nói thẳng điều đó, không bọc bằng ngôn từ thống kê. Ca biên duy nhất cho N = 2 là khi MỌI chu kỳ đều rút đúng 1
  SPN giống nhau (xác suất ~3% với 3–4 chu kỳ); nếu seed_1 rơi vào ca này thì N = 2 bị **khóa** cho seed_2 và seed_2
  có thể nổ FP — thừa nhận thẳng. Đây là **kịch bản kiểm chứng cơ chế `value_count`**, không phải tuyên bố thống kê.
- V4 canh cả 5 service-SPN đã biết nên bắt 2A–2D; **V3 không thêm pha so với V4 trên tập này**. Vai trò riêng của V3
  (chiều khác, không trùng V4): phát hiện theo **tần suất/số SPN riêng biệt** → bắt sweep cả **SPN LẠ ngoài 5 cái**
  (tài khoản dịch vụ mới whitelist V4 chưa liệt kê). Đây là lập luận phòng thủ đa tầng V3 ∥ V4.
- **Đánh đổi của V3 (ghi thẳng, không giấu):** ngưỡng tần suất `value_count ≥ N` giúp V3 **ít FP** (chỉ nổ khi một
  client chạm nhiều SPN riêng biệt trong cửa sổ, nên nền health-check 1-SPN không kích hoạt) — nhưng cái giá là **bỏ
  lọt tấn công low-and-slow nằm DƯỚI ngưỡng**: kẻ tấn công chỉ xin 1 vé mỗi cửa sổ (pha 2C) hoặc rải các SPN qua nhiều
  cửa sổ thì không bao giờ chạm N → V3 không bắt. Đây đúng là chỗ V4 (whitelist ngữ cảnh, bắt từng vé) bù cho V3; không
  luật nào một mình đủ, nên quyển trình bày V3 và V4 là hai tầng bù trừ chứ không phải V3 trội hơn V2 về mọi mặt.
- **Vì sao SC2-V4 KHÔNG whitelist sẵn SVC_Monitoring (trong khi EP-PS-4104 thì có) — không phải tiêu chuẩn kép:** health-check
  của SVC_Monitoring xin vé hợp lệ tới 2 SQL instance nên khớp một phần luật SC2-V4 (dò Kerberoast theo loại mã hóa + SPN đích)
  → nổ FP. Đây là **FP CÓ CHỦ ĐÍCH** để minh họa vòng tinh chỉnh vận hành: quyển trình bày bước analyst "nhận diện FP hợp lệ
  rồi thêm danh tính vào whitelist" trong Morning Review (Playbook), tức whitelist V4 lớn dần qua vận hành chứ không bất biến —
  nếu whitelist sẵn mọi thứ thì mất chính phần minh họa này. Ngược lại, EP-PS-4104 là **lớp endpoint báo cáo RIÊNG** (không vào
  ma trận V1–V4); SVC_Monitoring gọi `KerberosRequestorSecurityToken` trong script health-check là nền đã biết chắc từ đầu nên
  whitelist sẵn cho lớp phụ trợ này gọn hơn. Hai cách xử lý khác nhau vì mục đích trình bày khác nhau (V4: minh họa quá trình
  tinh chỉnh; EP: lớp bổ trợ tối giản nhiễu), được nói rõ như vậy để tránh bị coi là thiếu nhất quán.
- **`SVC_HIS_Report` được WHITELIST trong SC2-V4 (khác với FP có chủ đích của `SVC_Monitoring`):** nhiễu tra cứu lẻ của
  `SVC_HIS_Report` (phần SC3) kết nối SQL từ WS01 tới SRV02 qua **Kerberos**, nên xin vé 4769 với `ServiceName = SVC_HIS_Database`
  (SPN `MSSQLSvc/SRV02:1433`) và `TargetUserName = SVC_HIS_Report`. Vì đây là **vé hợp lệ của một dịch vụ HIS đã biết chắc từ
  đầu** (giống `SVC_HIS_Sync`), SC2-V4 **loại `SVC_HIS_Report@` từ WS01 ngay trong luật** (`filter_his_identity_source` nhận cả
  `SVC_HIS_Sync@` lẫn `SVC_HIS_Report@`). **Vì sao whitelist thẳng (không để thành FP như `SVC_Monitoring`):** đây là quyết định
  **TRƯỚC khi chạy lab** — chốt một lần, giữ nguyên cho cả seed_1 (hiệu chỉnh) và seed_2 (đánh giá), nên KHÔNG phải tinh chỉnh
  hậu nghiệm và `save_rule_version.py --compare` vẫn khớp giữa 2 seed (luật không đổi giữa chừng). Khác với `SVC_Monitoring`:
  `SVC_Monitoring` cố ý **để nguyên làm FP** nhằm minh họa vòng Morning Review (analyst thêm whitelist khi vận hành); còn
  `SVC_HIS_Report` chỉ là nhiễu phụ phát sinh từ thiết kế SC3, không muốn nó làm nhiễu phép đo SC2 nên whitelist luôn. **Lưu ý
  blind spot (nêu trong quyển):** whitelist theo danh tính nên nếu kẻ tấn công chiếm `SVC_HIS_Report` rồi Kerberoast từ WS01 thì
  SC2-V4 bỏ qua — cùng loại đánh đổi với `SVC_HIS_Sync`; nhưng pha lạm dụng `SVC_HIS_Report` trong đồ án (P4C) là **đọc trộm CSDL
  (33205/SC3)**, không phải roast, nên blind spot này không che pha tấn công đang đo. `SVC_HIS_Report` vẫn nằm trong danh sách
  `ServiceName` bị canh (là **target** bị roast): ai khác roast `SVC_HIS_Report` vẫn bị bắt.

## 6. SC1-V4 — ca kiểm thử whitelist (functional verification)
- Phần lớn mức giảm FP của SC1-V4 đến từ `selection_sensitive` (chỉ 1644 chứa servicePrincipalName/adminCount…).
  Khối whitelist `filter_his_identity_source` được kiểm chứng **chức năng** bằng 1 ca kiểm thử CHỦ ĐỘNG (HIS phân giải
  SPN dưới SVC_HIS_Sync@WS01). Client Kerberos thật thường tự ghép SPN từ tên máy, không truy vấn LDAP tìm SPN →
  đây là test case chủ đích, KHÔNG trộn vào "mức giảm FP thực nghiệm". CHƯA chạy lab → chờ số thực nghiệm.
- **FP có chủ đích của IT_Admin** (`Invoke-ITAdminActivity_1644_4724.ps1`): 1644 nhạy cảm do IT_Admin chạy KHỚP
  `selection_sensitive` nhưng KHÔNG khớp whitelist danh tính (chỉ neo SVC_HIS_Sync@WS01) → V4 nổ FP. Đây là FP CHỦ ĐÍCH
  thể hiện đánh đổi Precision–Recall của whitelist neo-danh-tính: whitelist không nuốt mọi hoạt động quản trị hợp lệ, và
  việc mở rộng nó là quyết định vận hành (quy trình tinh chỉnh whitelist — xem bảng ký hiệu README; use-case tương ứng là
  dò quét AD, số hiệu UC do quyển chốt). Whitelist neo theo DANH TÍNH + IP (không theo nội dung filter) nên thỏa Kerckhoffs
  — lập luận đầy đủ ở `docs/PROVENANCE_detection_rules.md` mục 5.

## 6b. SC1 — cặp 1B/1C cho hai mặt của ngưỡng V3
- Thiết kế cũ chỉ có 1A (loud, V1 bắt theo chữ ký) và 1B (low-and-slow). Khi đó SC1-V3 (ngưỡng tần suất 1644, cửa sổ
  1 phút, N auto từ baseline HIS sync) **không bắt được pha SC1 nào**: 1A caught bởi chữ ký chứ không bởi tần suất; 1B
  low-and-slow nằm DƯỚI ngưỡng. SC1-V3 ra 0 TP / 0 FP (Precision = NaN) — V3 không có pha nào thể hiện được giá trị,
  khác SC2 (pha 2D) và SC3 (pha P4C).
- **Đã bổ sung pha 1C (`burst_adsi_fast_spn_enum.ps1`):** cùng kỹ thuật `[adsisearcher]` như 1B (không chữ ký → vượt V1),
  nhưng chạy BURST ~80 truy vấn trong < 1 phút → VƯỢT ngưỡng tần suất của SC1-V3. Nhờ vậy cặp 1B/1C trình bày trọn
  **hai mặt của ngưỡng V3**: 1B (dưới ngưỡng) là điểm mù low-and-slow mà chỉ V4 ngữ cảnh bắt; 1C (trên ngưỡng) là ca
  V3 bắt được theo tần suất. Cả hai đều thuộc băng lẩn tránh (đều vượt V1). 1C phải cách 1B ≥ 60s (một cửa sổ V3) để
  burst đứng riêng — `Test-GroundTruth.ps1` kiểm điều này; guide §7.1 đặt `Start-Sleep 90` giữa 1B và 1C (đủ cho cửa sổ 1 phút).

## 7. Khử nhận dạng — 2 làn tách bạch
- (a) Đường nạp ELK: Ingest Pipeline `emr-anonymize-postingest` redact **định danh trực tiếp** (CCCD/BHYT/họ tên literal)
  ngay trong index — PoC theo lược đồ lab (regex tên hard-code cho dữ liệu giả lập; thật cần tên cột/NER).
- (b) `anonymize_sensitive_emr_logs.py` (`REGEX_CLINICAL`, giả danh hóa/pseudonymization): **chỉ** che giá trị ở dạng
  `Cột='giá trị'` trong TEXT câu lệnh (INSERT/UPDATE, ví dụ `ChanDoanICD10=N'...'`). **KHÔNG** xử lý được đầu ra DẠNG BẢNG
  của SELECT trong `ground_truth_sql.log` (ví dụ dòng `BA2026_0001  J20.9  Khang sinh 7 ngay`) → KHÔNG dựa vào script này để làm sạch `.log` đó.
- **Chính sách phát hành:** CHỈ phát hành `ground_truth_sql.csv` (timestamp,scenario,phase — không chứa kết quả lâm sàng),
  KHÔNG phát hành `ground_truth_sql.log` thô.
- Trường lâm sàng (ChanDoanICD10/PhacDoDieuTri) là KẾT QUẢ SELECT, không nằm trong `statement` đã index (statement chỉ là
  TEXT câu lệnh) → KHÔNG thêm regex ICD vào pipeline live vì sẽ cắt nhầm mã hồ sơ
  (ví dụ `BA2026` chứa chuỗi khớp mẫu ICD) và hỏng token phát hiện.

## 8. Threats to Validity (đưa thành mục riêng trong quyển)
- **Nén thời gian:** soak nén 6 ca + 80 chu kỳ vào ~30–45' (HIS nghỉ 0.8–2.5s) → phóng đại mật độ nền
  1644/4769/33205 hàng chục lần so với thật; tấn công chạy tốc độ thật. Ngưỡng N từ tập nén chỉ có nghĩa NỘI BỘ lab.
- **klist purge mỗi chu kỳ** (HIS sync): buộc 4769 mới mỗi chu kỳ để nền SC2 có mật độ đo được, nhưng cũng **thổi FP
  của SC2-V2** → tỉ lệ giảm FP của V4 so với V2 trông đẹp hơn thật. Artifact đo-đạc, HIS thật thì cache vé.
- **Gán nhãn theo cửa sổ:** `--attack-ip` loại nhiễu từ máy khác, nhưng nhiễu hợp lệ phát từ chính WS01 rơi vào
  cửa sổ tấn công vẫn bị tính TP (phồng Precision của V2). Giới hạn cố hữu của static labeling theo thời gian.
- **Rò rỉ oracle khi gom cảnh báo (`collapse_to_alerts`):** việc gán nhãn TRƯỚC rồi mới gom theo `(label,
  matched_scenario, gcols)` dùng ground truth để quyết ranh giới cửa sổ — thứ mà SIEM thật KHÔNG có. Hệ quả cần thừa
  nhận thẳng: (1) một dòng nhiễu FP liên tục bắc qua thời điểm tấn công có thể bị **chẻ đôi thành 2 FP** (trước/sau pha);
  (2) hai pha tấn công sát nhau (ví dụ SC2-2A→2B, SC3-P4→P5 cách nhau ~15s) mà một SIEM gom thuần theo (nguồn, luật)
  trong 5 phút sẽ gộp thành 1 cảnh báo, thì ở đây bị **tách cứng thành 2 cảnh báo TP riêng** vì gom theo `matched_scenario`.
  Nói cách khác, cách gom này ưu tiên **chấm đúng từng pha** (không để nhiễu đầu cửa sổ nuốt pha, không trộn hai pha),
  đổi lại **số đếm cảnh báo lệch với SIEM vận hành thật** theo cả hai chiều trên. Số alert-level trong quyển phải đọc kèm
  giới hạn này; đây là lý do báo cáo song song event-level (§1) để người đọc thấy cả hai cách đếm.

## 9. Threat Model (SC3)
- Giả định kẻ tấn công đã có **local admin trên SRV02** (foothold Windows-auth qua tài khoản bị chiếm, KHÔNG phải
  sa yếu — `sa` đặt mật khẩu mạnh, không kịch bản nào dùng). Giả định kẻ tấn công **chưa phá agent/kênh thu thập log
  cấp OS** (Winlogbeat/Windows Event Log còn nguyên) — nêu rõ giới hạn này trong quyển.
- **Hai đường lạm dụng tài khoản dịch vụ, có chủ đích:** (a) chuỗi phá hoại P1–P5 dùng `SVC_HIS_Database` (tài khoản
  over-privileged làm local admin SRV02 → leo sysadmin qua single-user mode) để đổi quyền/tắt audit/xóa bệnh án; (b) pha
  **P4C** dùng chính `SVC_HIS_Report` **bị chiếm** — dịch vụ báo cáo được SC3-V4 miễn trừ cho *tra cứu lẻ* — để đọc trộm
  hàng loạt bằng cách lặp tra cứu lẻ. P4C cố ý dùng danh tính được-tin-cậy để cho thấy **điểm mù của whitelist (V4)** và
  **vai trò bù recall của V3 theo tần suất**. Hai danh tính khác nhau là có chủ đích: thao tác phá hoại cần sysadmin nên qua
  `SVC_HIS_Database`; còn minh họa blind spot cần một danh tính đọc được-whitelist (`SVC_HIS_Report`, chỉ db_datareader).
- **Vì sao SC3 có thể là nơi V4 ăn PRECISION còn V3 kém hơn (có điều kiện, không khẳng định trước khi replay):** dịch vụ
  báo cáo `SVC_HIS_Report` có **nhiễu tra cứu lẻ hợp lệ** (`Invoke-HISReportLookup_33205.ps1`). Cụm báo cáo (chu kỳ báo cáo)
  được **TÁCH ra NGOÀI baseline**: nhịp thường chạy trong soak (vào baseline), còn CỤM chạy SAU mốc `BASELINE,MARK`
  bằng `Invoke-ReportBurstCluster.ps1` (thứ tự: soak → mốc → chờ >1 phút → cụm → chờ >1 phút → tấn công). Vì sao phải tách:
  `label_alerts_from_ground_truth.py` tính ngưỡng V3 auto (= max baseline + 1) CHỈ trên sự kiện TRƯỚC mốc; nếu để cụm trong
  baseline thì N tự cao hơn cụm → V3 **không bao giờ** FP ở cụm. Đặt cụm sau mốc thì: **nếu** cụm (cỡ chốt trước khi chạy,
  mặc định 40/phút) vượt ngưỡng → **SC3-V3 báo FP**, **SC3-V4 miễn trừ theo danh tính nên không FP** → `filter_lookup_single`
  có **giá trị giảm FP thật**; **nếu** cụm không vượt ngưỡng → **SC3-V3 vẫn 0 FP** và báo cáo đúng như vậy (không ép). Ngoại lệ
  neo theo DANH TÍNH + hình dạng (không chỉ theo nội dung) nên vẫn thỏa Kerckhoffs: `SVC_HIS_Report` đọc rộng (không phải tra
  cứu lẻ) vẫn bị V4 bắt. Tổng kết SC3: V3 recall (P4C) **chắc chắn**; V4 precision cao hơn V3 **khi** cụm đủ lớn vượt ngưỡng.
