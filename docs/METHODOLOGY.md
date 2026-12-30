# METHODOLOGY: cơ sở phương pháp luận và giới hạn thiết kế

File này gom các lập luận phương pháp, quy ước đo và giới hạn thiết kế. Code, luật và các tài liệu khác chỉ nói ngắn
rồi trỏ về đây. Số của hai seed và kết quả các ca biến thể nằm ở `04_evaluation_and_datasets/seed_1/`, `seed_2/`, tóm tắt ở mục 11.

**Phạm vi kết luận.** Đây là kiểm thử cơ chế có kiểm soát: các ca hợp lệ khó (`SVC_Monitoring`, `IT_Admin01`, cụm báo cáo 40 câu ở đợt biến thể, truy
vấn SPN của `SVC_HIS_Sync`) và các pha tấn công đều do tác giả đặt ra để thử từng cơ chế của luật. Kết quả cho biết luật phản ứng
thế nào với các ca đó, không ước lượng tỷ lệ FP hay tỷ lệ phát hiện ở một phòng khám thật.

**Hai khoảng trống.** Đồ án khảo sát song song hai lý do khiến luật mặc định bỏ lọt tấn công vào bệnh án: (a) kẻ tấn công lẩn tránh chữ ký ở tầng AD (dò quét ADSI, xin vé AES256)
và (b) luật mặc định không có log ở tầng SQL Server. Hai lý do cần hai cách sửa khác nhau (viết lại luật, bật thêm nguồn log) nên kết quả luôn tách riêng (mục 3).

**Tấn công lẩn tránh** trong đồ án là tấn công được làm theo cách mà bộ luật mặc định không báo. Có hai cách: né chữ ký ở tầng AD (1B, 1C, 2B, 2D), và chỉ thao tác bằng lệnh SQL dưới tài khoản dịch vụ bị chiếm, không làm SQL Server sinh tiến trình mà luật mặc định canh (P2, P4, P4C, P5). Cách thứ hai bắt được chủ yếu nhờ bật SQL Audit, nên kết quả chống né chữ ký chỉ đọc ở 4 pha đầu. Pha P3 (`xp_cmdshell`) là bản thường mà V1 bắt được.

**Đóng góp.** (1) Một khung đo định lượng đánh đổi Precision và tỉ lệ pha bắt được, chấm bốn cách viết luật (V1–V4) trên cùng một tập log, tách riêng phần tăng nhờ
bật thêm nguồn log với phần tăng nhờ cách viết luật (mục 1–3). (2) Bộ luật ngữ cảnh V4 cho AD và SQL Server của phòng khám, kèm danh sách nhánh chưa kiểm thử và
điểm mù (mục 10). V4 giảm báo giả ở nhánh đọc, dò quét, xin vé của tài khoản đã khai, và giữ nguyên cảnh báo ở nhánh ghi, phá hoại; V4 không nhằm phát hiện chính tài khoản HIS bị chiếm.
Cả hai ở mức proof-of-concept trong lab.

**Giả định nền: các tài khoản dịch vụ HIS chưa bị chiếm.** Nhánh dò quét, xin vé và đọc bệnh án của V4 (SC1-V4, SC2-V4, nhánh `SELECT` của SC3-V4) miễn trừ theo danh tính tài khoản HIS. Kẻ tấn công
chiếm được chính tài khoản đó thì làm được những việc sau mà V4 không báo:
- `SVC_HIS_Sync` từ WS01: dò LDAP, xin vé tới `SVC_HIS_Database`. Từ bất kỳ máy nào: đọc cả bảng bệnh án, vì 33205 không ghi IP nguồn nên SC3-V4 không xét được máy.
- `SVC_HIS_Report`: xin vé tới `SVC_HIS_Database` từ WS01, đọc lặp từng hồ sơ đúng mẫu tra cứu lẻ (pha P4C).

Các nhánh `DELETE`, `UPDATE`, `DROP`, `TRUNCATE`, đổi role, sửa hoặc tắt audit, `xp_cmdshell` không miễn trừ cho ai nên vẫn báo. Phát hiện lạm dụng chính tài khoản trong whitelist (bất thường về giờ, khối lượng, máy nguồn)
nằm ngoài phạm vi. Đường chiếm tài khoản và các ca kiểm liên quan: mục 10, 11.

**Cố định thiết kế.** Whitelist, cỡ cụm báo cáo, cửa sổ gom cảnh báo và cách tính ngưỡng được chọn trước khi thu log và dùng chung cho cả hai seed. seed_2 chỉ
khác seed_1 ở lần rút ngẫu nhiên. Cụm báo cáo (mục 9), pha 2C và ba ca tài khoản dịch vụ bị chiếm chạy ở một đợt biến thể riêng sau khi thu xong seed_2 (mục 11). Các mục sau không nhắc lại điều này.

**Đánh giá offline và khuyến nghị vận hành là hai phần riêng.** Kết quả đo đến từ replay `.evtx` trên ELK cục bộ (tắt bảo mật,
không có kênh gửi cảnh báo), V3 chạy bằng script đánh giá. Playbook, luồng cảnh báo khẩn qua Telegram/SMS/Email và lịch rà
soát 30 phút đầu giờ là khuyến nghị kiến trúc khi triển khai, repo không hiện thực.

## 1. Đơn vị đo: alert-level cho cả V1–V4
- Precision/Recall đo ở mức cảnh báo. V1/V2/V4 xuất từng sự kiện từ Kibana rồi gom thành cảnh báo bằng
  `label_alerts_from_ground_truth.py --collapse-window` (cùng nhóm tài khoản/IP, trong cửa sổ 5 phút).
  V3 đã là alert-level nhờ `apply_threshold()`.
- Lý do: ở event-level, TP phụ thuộc số vòng lặp trong script tấn công (`QueryCount` ở SC1-1B, `WHILE <= 80` ở SC3-P4C).
  Tăng vòng lặp là Precision tăng dù luật không đổi. Gom 5 phút giảm phần lớn ảnh hưởng này, nhưng pha dài hơn 5 phút
  vẫn sinh nhiều cảnh báo.
- `calculate_confusion_matrix.py` xuất thêm số event-level (`TP_events`, `FP_events`, `precision_event`) cho V1/V2/V4, vì gom
  5 phút có thể che mức tăng FP của V2. V3 là luật đếm, không có số sự kiện thô tương ứng, nên các cột này để trống (NaN)
  ở V3 và ở mọi hàng tổ hợp có V3.
- **Hàng tổ hợp V3+V4 chỉ là ước lượng.** `dedup_tp_across_versions()` loại trùng lặp TP theo pha: khi cả V3 và V4 cùng bắt một pha thì giữ
  TP của phiên bản có ít cảnh báo hơn ở pha đó (`idxmin()`, cách bảo thủ), còn FP lấy hợp. Nếu cả hai luật cùng sinh 2 TP ở một
  pha dài thì vẫn giữ 2. Script in ra những pha mà `idxmin()` và `idxmax()` cho số khác nhau để đối chiếu.
  - *Vì sao TP khử trùng mà FP lấy hợp.* Hai luật cùng báo một pha tấn công thì vẫn chỉ là một sự cố, đếm hai lần sẽ làm Precision cao giả tạo. Hai luật cùng
    báo nhầm thì nhân viên IT vẫn phải mở và đóng từng cảnh báo, nên mỗi FP là một phần công việc thật. Cách đếm này làm Precision của V3+V4 thấp hơn hoặc bằng
    cách khử trùng cả hai phía, tức là thiên về bất lợi cho đồ án.
  - *Vì sao điểm V3+V4 không đồng chất với các điểm khác.* V4 gom bằng cửa sổ 5 phút có dùng nhãn, V3 dùng cửa sổ trượt không dùng nhãn (1 phút ở SC1/SC3, 10 phút
    ở SC2). Vì vậy trên hình chỉ so được số pha bắt được, còn chênh lệch Precision giữa V3+V4 và V4 chỉ để tham khảo.
- **Mẫu số nhỏ.** V4 dự kiến chỉ có cỡ chục cảnh báo sau khi gom, nên mỗi FP có chủ đích (`SVC_Monitoring`, `IT_Admin01`) đổi
  Precision nhiều điểm phần trăm. Kết quả phải kèm danh sách từng FP và lý do (FP đặt ra để thử quy trình tuning hay hạn chế
  thật của luật), không dùng riêng % Precision làm bằng chứng.
- **Mẫu số base-rate.** Chỉ tính các kênh có luật đọc (Sysmon 1, 1644, 4769, 33205, 15457, 4104). 4624/4625/4740/4724/5140/5145
  là log nền cho giống phòng khám, báo riêng, không cộng vào N khi nói về mức giảm nhiễu. `count_events_by_source.py` đếm từng mã và in N (nhóm `co_luat_doc`).
- Khi so V2 với V4 phải báo cả hai mức. Gom cảnh báo có dùng nhãn cho V1/V2/V4 còn V3 thì không (mục 8), nên số alert-level của V3 và
  của các phiên bản khác không hoàn toàn cùng cách tính.
- SC3 chỉ tính log SQL (33205, 15457) ở cả V2, V3, V4 để so trên cùng nguồn log. Truy cập share `BenhAn$` (5140/5145) là log nền,
  không có luật nào giám sát, vì đồ án không có pha tấn công SMB.

## 2. Trục của biểu đồ Precision–Recall
- Trục X = `phase_recall_ngoai_v1_rate` = (số pha ngoài V1 bắt được)/(tổng pha ngoài V1 có chạy). Không dùng
  `detection_rate` mức họ kịch bản (V1 bắt 3 pha thường → 1.0 dù bỏ lọt mọi pha ngoài V1), cũng không dùng
  `DR_NGOAI_V1_rate` (chỉ 4 mức 0/3..3/3 → các phiên bản chồng lên x=1.0, che khác biệt thật).
- **Đánh đổi khi chọn trục này.** Trục X là một tỷ số hỗn hợp: nó gộp các pha né chữ ký với các pha chỉ cần bật SQL Audit là thấy. Nếu chỉ lấy 4 pha né chữ ký thì
  trục trả lời đúng câu hỏi né chữ ký hơn, nhưng mất P4C, tức mất chỗ duy nhất thấy V4 (tối đa 7/8 theo thiết kế) khác V3+V4 (tối đa 8/8, chỉ trên tập kịch bản này, mục 10 có bốn điểm mù). Đồ án chọn giữ đủ mẫu số để thấy
  chênh lệch này và chấp nhận trục X không đo riêng khả năng chống né chữ ký.
- **Bảng tách nhóm pha đi liền với biểu đồ.** Ba pha P2, P4, P5 chiếm 3/8 trục X, và V2, V4 bắt được chúng chủ yếu nhờ bật thêm
  SQL Audit. Vì vậy script vẽ kèm bảng `pha_ne_chu_ky`, `pha_thieu_nguon_log`, `pha_ne_whitelist_v4` ngay dưới biểu đồ.
  Khả năng chống né chữ ký đọc ở cột `pha_ne_chu_ky`, không đọc ở tổng trên trục X.
- **Hình trả lời câu hỏi lẩn tránh gồm 4 pha né chữ ký** (`precision_signature_evasion.png`): trục X là `pha_ne_chu_ky` (1B, 1C, 2B, 2D), trục Y là Precision tính riêng trên cảnh báo của SC1 và SC2. Không dùng
  cột `precision` chung, vì cột này gộp cả cảnh báo SC3, khi đó hai trục nói về hai tập khác nhau. Khi trình bày, hình này đi trước; hình 8 pha là hình tổng quan cả ba kịch bản.
- 4 phiên bản (+ hàng tổ hợp V3+V4) là các **mô hình đo riêng, không phải các bước tiến hóa** → vẽ scatter,
  không nối đường (đường nối hàm ý thứ tự/quỹ đạo tối ưu).

## 3. Các pha ngoài phạm vi bắt của V1
"Pha ngoài phạm vi bắt của V1" (gọi tắt là pha ngoài V1) là pha mà luật mặc định V1 không bắt. Cả 8 pha đều là tấn công lẩn tránh theo định nghĩa ở đầu file, nhưng bằng hai cách khác nhau nên kết quả luôn tách riêng.
Tập này được chia theo hai tầng, mỗi tầng dùng một tiêu chí.

**Tầng 1: vì sao V1 bỏ lọt.**

| Lý do | Pha | Giải thích |
| --- | --- | --- |
| Né chữ ký của V1 | 1B, 1C, 2B, 2D (và 2C, chấm riêng ở mục 11) | V1 có đọc nguồn log liên quan (Sysmon 1, 4769) nhưng chỉ tìm tên công cụ hoặc mã hóa RC4. Kẻ tấn công đổi sang ADSI chạy trong PowerShell hoặc xin vé AES256 |
| V1 thiếu log SQL | P2, P4, P5, P4C | V1 của SC3 chỉ đọc Sysmon 1 (`sqlservr -> cmd`), không đọc 33205 |

**Tầng 2: trong nhóm thiếu log SQL, pha đó có thử V4 không.**

| Vai trò | Pha | Giải thích |
| --- | --- | --- |
| Không nhắm vào V4 | P2, P4, P5 | Rất ồn, chỉ cần có log SQL là thấy |
| Thử whitelist của V4 | P4C | Đọc lặp từng hồ sơ dưới `SVC_HIS_Report`, mỗi câu khớp ngoại lệ `single_record_lookup` của SC3-V4. V3 bắt theo tần suất |

Kết quả ghi thành ba cột: `pha_ne_chu_ky` (1B, 1C, 2B, 2D), `pha_thieu_nguon_log` (P2, P4, P5) và `pha_ne_whitelist_v4` (P4C). Ba cột không phải ba cơ chế ngang hàng:
hai cột sau cùng thuộc nhóm V1 thiếu log SQL.

- Mẫu số `phase_recall_ngoai_v1` gồm cả ba cột (8 pha, giống nhau ở hai seed) để thấy được chênh lệch giữa V4 và V3+V4 ở P4C.
- Mức tăng ở nhóm thiếu log SQL đến từ việc bật thêm SQL Audit, không phải từ cách viết luật, nên không dùng nó để nói luật V2–V4
  chống né chữ ký tốt hơn.
- Trong code, tập này là `NGOAI_V1`, cột kết quả là `phase_recall_ngoai_v1` và `DR_NGOAI_V1`.

## 4. Ngưỡng V3 (N) và baseline
- N = max baseline + 1. Baseline là các sự kiện trước mốc `BASELINE,MARK` trong ground truth. Mốc do
  `Invoke-ReportBurstCluster.ps1` ghi sau khi nhiễu nền chạy xong trên cả WS01 và SRV02.
- Thứ tự chạy: nhiễu nền -> mốc -> chờ -> tấn công. Thiếu mốc thì script gán nhãn dừng và báo lỗi.
- seed_1 dùng để hiệu chỉnh (`--threshold auto`), seed_2 dùng để **kiểm tra lặp lại, cùng phân phối**, với đúng N đó. FP = 0 trên nền seed_1 là hệ quả của
  cách chọn N, không phải bằng chứng. N không tính lại ở seed_2, nên nền seed_2 vẫn có thể sinh FP. Thực tế có 1 FP ở SC3-V3.
- Giá trị seed: seed_1 = `20225135`, seed_2 = `20260002`. Hai số cách xa nhau vì phần giao ca dùng `seed + số tuần`, seed liền nhau sẽ trùng một phần nhiễu. Seed điều khiển bộ sinh nhiễu
  và khoảng nghỉ của pha 1B, 1C; các pha còn lại không có yếu tố ngẫu nhiên.
- seed_2 cùng phân phối với seed_1 (cùng bộ pha, lịch ca, 300 chu kỳ sync, khoảng nghỉ 0,8–2,5 giây, 2 SQL instance của
  `SVC_Monitoring`), chỉ khác lần rút ngẫu nhiên. Vì vậy seed_2 cho biết kết quả có lặp lại được không, không phải tập kiểm định độc lập và không kiểm khả năng chịu biến động hành vi
  (ngày cao điểm, thêm máy trạm, đổi lịch HIS). Biến động duy nhất được thử là cụm báo cáo 40 câu của `SVC_HIS_Report` ở đợt
  biến thể (mục 9, 11).
- `apply_threshold()` là cửa sổ trượt có nén cảnh báo: khi chạm ngưỡng thì sinh 1 cảnh báo rồi nhảy qua hết cửa sổ.
- **N của SC3-V3 do tài khoản nào quyết định.** Luật đếm riêng từng `server_principal_name` nhưng dùng chung một N, và N bị kéo
  bởi tài khoản đọc dày nhất là `SVC_HIS_Sync`. Tác giả đặt khoảng nghỉ của tài khoản này là 0,8–2,5 giây, nên theo tính toán nó đọc nhiều
  nhất 39 câu (seed_1) và 40 câu (seed_2) mỗi phút. Hai số này chưa phải số đo trên lab: chúng tính được trước vì chuỗi `[System.Random]` của mỗi seed cố định. Cách tính là phát lại
  chuỗi rút của `Invoke-HISXmlSync_QD130_QD4750.ps1` (mã hồ sơ `Next(1,151)`, khoảng nghỉ `Next(800,2500)` ms, 300 chu kỳ), coi mỗi câu chạy xong tức thì, rồi lấy số câu nhiều nhất
  trong một cửa sổ 60 giây. Đây là cận trên theo cấu hình: chạy thật còn tốn thời gian mở `sqlcmd` nên thưa hơn. N dùng để chấm lấy từ log thu được, không lấy từ hai số này.
  Mức cao nhất tính trước của hai seed chỉ lệch nhau khoảng một câu, nên trước khi chạy đã lường là nền của seed_2 có thể chạm đúng N của seed_1; nếu xảy ra thì giữ nguyên N.
  Đo thật ở seed_1: tối đa 34 câu mỗi phút nên N = 35, thấp hơn cận trên 39 như dự kiến. Ở seed_2, nền lên đúng 35 câu mỗi phút nên V3 báo nhầm một lần (`SVC_HIS_Sync`, trong lúc soak).
- **N = max baseline + 1 không có biên an toàn.** Nền chỉ nhích thêm một sự kiện so với lần đo baseline là đã có FP, như SC3-V3 ở seed_2. SC1 và SC2 chưa chạm N (70 so với 72, 2 so với 3) nhưng SC1 cũng sát. Triển khai
  thật nên đo baseline dài hơn và cộng thêm một khoảng dự phòng; đổi lại, kẻ tấn công có thêm chỗ để đi dưới ngưỡng. Đồ án không chỉnh N theo FP này vì N đã chốt từ seed_1.
- **Cỡ cụm báo cáo được chọn theo cấu hình đó.** Mức cao nhất của nền seed_1 không quá 39 câu nên N không quá 40; cụm 40 câu luôn chạm ngưỡng, và khoảng nghỉ 150–500 ms giúp cả cụm nằm gọn trong 1 phút, để
  chắc chắn kích hoạt V3 (mục 9). P4C chạy 80 câu nên cũng vượt ngưỡng.
- **Điểm yếu:** ngưỡng chung cho hai tài khoản có nhịp khác nhau. `SVC_HIS_Report` bình thường đọc thưa hơn nhiều, nên kẻ chiếm
  tài khoản này có thể đọc tới N-1 hồ sơ mỗi phút mà V3 không báo. Triển khai thật nên đặt ngưỡng riêng cho từng tài khoản.

## 5. SC2: nền nhiều SPN, vai trò của V3 và V4
- Nền hợp lệ là `Invoke-MonitoringHealthCheck_4769.ps1`: `SVC_Monitoring` xin vé tới 2 SQL instance. Các chu kỳ nằm gọn trong một
  cửa sổ 10 phút. Mỗi chu kỳ chỉ chạm SPN thứ nhất với xác suất 1/4, chỉ chạm SPN thứ hai với xác suất 1/4, chạm cả hai với xác suất 1/2. Vì vậy xác suất cả đợt chỉ chạm
  một SPN là 2 × (1/4)^3 = 3,125% khi có 3 chu kỳ và 2 × (1/4)^4 ≈ 0,78% khi có 4 chu kỳ, trung bình khoảng 2%. Với hai seed của đồ án thì phát lại chuỗi rút cho kết quả xác định:
  seed_1 chạy 3 chu kỳ, seed_2 chạy 4 chu kỳ, cả hai đều chạm đủ 2 SPN. Do đó `--threshold auto` dự kiến ra N = 3, số thật lấy từ log. Nếu dùng seed khác thì phải kiểm lại, vì khi baseline chỉ có
  một SPN thì N = 2 và seed_2 có thể có FP.
- V4 theo dõi cả 5 SPN dịch vụ đã biết nên bắt 2A–2D. Trên tập này V3 không bắt thêm pha nào so với V4. V3 có ích khi kẻ tấn công
  quét các SPN chưa có trong danh sách của V4.
- V3 ít FP nhưng bỏ lọt tấn công dưới ngưỡng: xin 1 vé mỗi cửa sổ (như 2C, mục 11) hoặc rải SPN qua nhiều cửa sổ. V4 bù chỗ này.
- **`SVC_Monitoring` không nằm trong whitelist của SC2-V4.** Health-check chạm SPN được theo dõi nên sinh FP. Đây là tác vụ hợp lệ
  chưa được khai báo khi triển khai ban đầu (baseline gap): tác giả biết trước và giữ lại để đo V4 khi whitelist còn thiếu một dịch vụ.
  Bước thêm `SVC_Monitoring` vào whitelist chỉ được mô tả trong Playbook, không đo như một vòng tinh chỉnh.
- **Đếm vé của `SVC_Monitoring`: 6 trong log, 5 trong cảnh báo.** Ở seed_1, `event_counts.csv` đếm mọi 4769 của tài khoản này nên ra 6: 5 vé tới hai tài khoản SQL và 1 vé tới tài khoản máy
  `WS01$`. SC2-V2 và SC2-V4 loại tài khoản máy nên cảnh báo FP chỉ gồm 5 vé. Hai số đều đúng, khác nhau ở phạm vi đếm. seed_2 cũng lệch một vé như vậy (7 và 6).
- **Báo cáo hai số Precision song song.** `calculate_confusion_matrix.py --known-fp-accounts SVC_Monitoring` thêm cột `FP_known` và
  `precision_excl_known`, ước lượng Precision sau khi khai báo nốt dịch vụ còn thiếu. Số chính vẫn là `precision`. FP của `IT_Admin01` không được
  trừ, vì tài khoản quản trị do người dùng thì không whitelist (mục 6); loại nó ra là làm đẹp số bằng một ngoại lệ mà chính đồ án không cho phép.
- **EP-PS-4104 xử lý `SVC_Monitoring` khác SC2-V4.** Lớp này báo cáo riêng, không thử baseline gap, nên loại sẵn tài khoản chạy tự động
  đã biết (`SVC_HIS_Sync`, `SVC_Monitoring`) và giữ tài khoản do người dùng (`IT_Admin01`). Vì hai chuẩn khác nhau, không so FP của
  EP-PS-4104 với FP của SC2-V4.
- **`SVC_HIS_Report` có trong whitelist của SC2-V4** (cùng `SVC_HIS_Sync`, chỉ từ WS01). Vé của tài khoản này sinh ra khi chạy
  nhiễu cho SC3 nhưng vẫn nằm trong 4769 của SC2. Nếu không loại thì SC2-V4 có thêm FP. Lý do hai tài khoản được xử lý khác nhau: `SVC_HIS_Report`
  thuộc phần mềm HIS nên nằm trong danh sách tài khoản mà nhà cung cấp bàn giao, IT biết ngay từ đầu; `SVC_Monitoring` là công cụ hạ tầng do IT tự cài, không có trong hồ sơ bàn giao HIS nên dễ bị
  quên khi lập whitelist. Đây vẫn là giả định của tác giả, và số FP của SC2-V4 phụ thuộc giả định này.
- **Whitelist của SC2-V4 chỉ miễn trừ vé tới `SVC_HIS_Database`**, vì hai tài khoản này chỉ cần nối SQL của HIS. Kẻ chiếm một trong hai tài khoản rồi
  xin vé tới bốn tài khoản dịch vụ còn lại vẫn bị báo. Điểm mù còn lại là vé tới chính `SVC_HIS_Database` xin từ WS01: 4769 giống hệt kết nối
  hợp lệ nên không phân biệt được ở tầng này. Ca `SC2-VAR-SPN` (mục 11) thử tài khoản trong whitelist xin vé tới SPN khác.
- 2A, 2B và 2D cách nhau hơn 10 phút (guide §7.2, `Test-GroundTruth.ps1` kiểm lại) để cửa sổ của V3 không cộng SPN của nhiều pha.

## 6. SC1-V4: ca kiểm thử whitelist
- Phần lớn mức giảm FP đến từ `selection_sensitive` (chỉ xét 1644 có servicePrincipalName, adminCount...).
- **`filter_his_identity_source` là ví dụ về cơ chế whitelist, không phải điều kiện HIS của lab cần.** Client Kerberos thật tự ghép SPN từ tên máy nên không truy vấn SPN qua LDAP.
  Để có ca kiểm cơ chế này, bộ nhiễu cho `SVC_HIS_Sync` trên WS01 chủ động truy vấn SPN của SQL, 2 lượt mỗi đợt soak (driver gọi script đồng bộ hai lần: chu kỳ lẻ và cuối ngày).
  Kết quả chỉ cho thấy whitelist loại đúng ca đã khai báo, không cho thấy phòng khám cần nó.
- **Khi triển khai chỉ bật whitelist này nếu baseline 7 ngày cho thấy HIS có truy vấn LDAP nhạy cảm hợp lệ.** Không có nhu cầu mà vẫn bật thì chỉ thêm một điểm mù: kẻ chiếm
  `SVC_HIS_Sync` dò được AD từ WS01 mà không bị báo (mục 10).
- Ca này nằm trong FP của V2 và bị V4 loại, nên mức giảm FP từ V2 sang V4 được báo kèm số sự kiện của riêng nó: đếm trong tệp 1644 xuất cho SC1-V2 với
  `SubjectUserName = SVC_HIS_Sync` và `SearchFilter` chứa `servicePrincipalName`. Tệp đã gom không tách được, vì gom theo tài khoản và IP nên ca này nhập chung với các truy vấn LDAP
  thường của cùng tài khoản.
- `Invoke-ITAdminActivity_1644_4724.ps1` sinh 1644 nhạy cảm dưới `IT_Admin01`, ngoài whitelist nên V4 báo FP. FP này giữ lại để
  thấy whitelist theo danh tính không tự loại mọi việc quản trị hợp lệ.
- **Hạn chế: SC1-V4 báo cả khi truy vấn chỉ tra đúng một SPN.** Luật tìm chuỗi `servicePrincipalName` trong bộ lọc, không phân biệt quét (`servicePrincipalName=*`) với tra một giá trị cụ thể.
  Ở seed_1, 5 trong 6 FP của SC1-V4 thuộc loại này và không được dự kiến trước:
  - 4 cảnh báo do chính DC01 tra `host/SRV02` hoặc `host/DC01` (client `Internal`, không có IP, tài khoản `UNAVAILABLE`, SID trong phần `System` của sự kiện là `S-1-5-7`, tức ANONYMOUS LOGON). Các truy vấn này nằm sát sự kiện Kerberos 4768/4769, nên nhiều khả năng DC tự tra SPN
    khi xử lý đăng nhập. Đây là suy luận từ mốc giờ, chưa kiểm chứng riêng.
  - 1 cảnh báo (2 sự kiện 1644) do `SVC_HIS_Database`, tài khoản chạy SQL Server, tra `MSSQLSvc/SRV02` của chính nó khi dịch vụ khởi động lại ở pha P2. Trường tài khoản của 1644 ghi `UNAVAILABLE`,
    nhưng SID ở `System/Security/UserID` là của `SVC_HIS_Database`, nên tài khoản đọc được từ log chứ không phải đoán. Máy nguồn thì suy ra: DC01 có 4624 của cùng tài khoản từ IP của SRV02, sớm hơn mỗi truy vấn chưa tới 3 ms.
    Tính là FP vì đây là việc dịch vụ tự làm khi khởi động, không phải dò quét; script cũng cho ra FP vì sự kiện không có IP của WS01 (`--attack-ip`).
  - seed_2 lặp lại đúng hai loại này: 4 cảnh báo `Internal` của DC01 và 1 cảnh báo tra `MSSQLSvc/SRV02` lúc P2 khởi động lại SQL Server (SID trong log gốc cũng là của `SVC_HIS_Database`).
  - Luật giữ nguyên cho seed_2. Sửa luật theo FP vừa thấy rồi chấm lại trên cùng log thì số đẹp lên nhưng không còn khách quan.
  - Hướng cải tiến, chưa thử: chỉ báo khi giá trị SPN có ký tự `*`, hoặc loại truy vấn nội bộ của DC. Cách đầu có cái giá là bỏ lọt kẻ tấn công tra từng SPN cụ thể.
- **`TP_events` của V4 thấp hơn V2 ở SC1.** 1B và 1C dùng 5 bộ lọc LDAP, trong đó `operatingSystem=*Server*` không nằm trong `selection_sensitive`. V2 đếm
  mọi 1644 nên có cả bộ lọc này, V4 thì không. Các bộ lọc chạy xoay vòng nên phần V4 không tính là 1/8 truy vấn ở 1B (8 truy vấn) và 16/80 (1/5)
  ở 1C (80 truy vấn). Đây là phạm vi của luật, không phải rơi log. Tỉ lệ tính theo sự kiện có thể khác, vì một truy vấn có phân trang có thể sinh nhiều 1644. Số pha bắt được không đổi.
- **Vai trò của SC1-V4 và EP-PS-4104 khi triển khai.** Kẻ dò quét chậm không chờ đúng lúc IT bật 1644, nên SC1-V4 chỉ trả lời được "trong đợt săn tìm này
  có ai đang dò quét không". Tuyến phát hiện dò quét hằng ngày là EP-PS-4104. Trong đánh giá, lớp này vẫn báo riêng vì nó đọc nguồn log khác (4104 trên
  máy trạm) và phủ cả SC1 lẫn SC2; gộp vào V4 thì không còn so được bốn mô hình trên cùng nguồn log. EP-PS-4104 cũng có điểm mù: máy chưa bật Script Block
  Logging, công cụ không chạy qua PowerShell, script bị làm rối.
- **Đọc số 6/6 pha của EP-PS-4104 ở hai seed cho đúng.** Luật tìm chuỗi, còn script của lab để nguyên các chuỗi đó, không làm rối, và chạy trên máy đã bật Script Block Logging. Số này cho biết luật
  và đường log hoạt động, không phải khả năng bắt kẻ tấn công cố né. Riêng 1A, `setspn` có cả trong tên tệp, comment và lệnh `setspn.exe` của script; đổi tên tệp thì lệnh vẫn khớp, nhưng gõ
  `setspn` từ `cmd.exe` thì không có 4104 và phải dựa vào Sysmon 1 (SC1-V1).
- Hướng bổ sung cho môi trường thật, đồ án chưa thử: bật 1644 ngưỡng thấp trên một DC phụ (chỉ thấy truy vấn gửi tới DC đó), thêm Event 4103, hoặc dùng
  Sysmon 3 để tìm tiến trình lạ trên máy trạm nối tới cổng LDAP 389/636/3268.
- Lý do neo whitelist vào danh tính: `docs/PROVENANCE_detection_rules.md` mục 5.

## 6b. SC1: hai mặt của ngưỡng V3
- Khi nền im, 1B (chậm) nằm dưới ngưỡng nên V3 bỏ lọt, V4 bắt. Khi HIS chạy cùng lúc thì V3 báo: mọi vị trí chồng log mà 1B nằm trọn trong lúc HIS chạy đều vượt ngưỡng (67/67 ở seed_1, 56/56 ở seed_2, mục 8). 1C (`burst_adsi_fast_spn_enum.ps1`, khoảng 80 truy vấn trong dưới 1 phút) nhằm
  vượt ngưỡng để V3 bắt. Cả hai đều vượt qua V1.
- 1C cách 1B ít nhất 60 giây để không chung cửa sổ. Guide §7.1 chờ 90 giây, `Test-GroundTruth.ps1` kiểm lại.

## 7. Khử nhận dạng: 3 đường riêng
- (a1) Tập đánh giá (replay): pipeline `emr-anonymize-postingest` che định danh trực tiếp (CCCD, BHYT, họ tên) ngay trong index, chạy sau khi nạp. Đây là bản
  thử theo lược đồ lab, danh sách tên viết cứng theo dữ liệu giả lập.
- (a2) Nạp trực tiếp từ máy thật: pipeline `emr-anonymize` che trước khi lưu vào index. Với câu lệnh chạm `HoSoBenhAn` (33205), pipeline thay mọi giá trị trong dấu nháy đơn, chỉ giữ mã hồ sơ,
  nên không cần biết trước tên bệnh nhân và che được cả `INSERT ... VALUES`. Câu lệnh dài bị SQL Server Audit cắt thành nhiều sự kiện thì từ mảnh thứ hai thay cả câu. Dòng lệnh trong Sysmon 1 và script trong 4104
  cũng được che khi nhắc tới bảng hoặc cột bệnh nhân; chuỗi chứa từ khóa mà luật cần (ví dụ `servicePrincipalName`) được giữ để kẻ tấn công không lợi dụng bước che mà né luật.
  Các trường mà luật cần vẫn còn. Đổi lại, vì che mọi giá trị trong nháy nên người điều tra không thấy kẻ tấn công tìm theo tên hay thẻ BHYT nào, muốn biết phải xem log gốc trên máy chủ. Pipeline lỗi thì bỏ nội dung chứ không lưu bản chưa che, nên phải theo dõi số sự kiện có `error.anonymize`.
  Cấu hình mẫu `winlogbeat_live_example.yml`, cách cài ở RUNBOOK phụ lục A, phép thử ở `docs/manual_verification/`. Mới thử trên container với dữ liệu giả, chưa chạy trên máy chủ thật.
  Giới hạn:
  - Còn mã hồ sơ, tài khoản và thời điểm nên đây là khử nhận dạng, chưa phải ẩn danh hoàn toàn: ai có CSDL bệnh án thì tra ngược được.
  - Log gốc trên máy chủ và `.evtx` chưa che; phải bảo vệ bằng phân quyền trên máy đó.
  - Giá trị trong nháy kép của PowerShell (ví dụ `$ten = "..."`) và mảnh script 4104 không nhắc tới bảng hay cột bệnh nhân thì chưa che được.
  - Tên bảng, tên cột và mẫu mã hồ sơ viết theo lược đồ lab, phải đổi theo từng phòng khám. Đổi từ khóa trong luật thì phải đổi theo danh sách từ được giữ trong pipeline.
- (b) `anonymize_sensitive_emr_logs.py` giả danh hóa file văn bản, che cả trường lâm sàng nhưng chỉ khi giá trị có dạng
  `Cột='giá trị'` trong câu lệnh. Script không che được kết quả SELECT dạng bảng trong `ground_truth_sql.log`, tên ngoài danh sách mẫu và `INSERT ... VALUES`.
- Vì vậy chỉ phát hành `ground_truth_sql.csv` (timestamp, scenario, phase), không phát hành `ground_truth_sql.log`.
- Pipeline ở (a1) che chẩn đoán và phác đồ khi câu lệnh ghi dạng `ChanDoanICD10 = '...'` hoặc `PhacDoDieuTri = '...'` (UPDATE, WHERE), ở cả `statement` và `message`. Dạng
  `INSERT ... VALUES (...)` không có tên cột cạnh giá trị nên không che được. Không dùng regex bắt mã ICD đứng riêng vì nó cắt nhầm mã hồ sơ `BA2026`. Bộ nhiễu và kịch bản của
  lab không ghi giá trị lâm sàng vào câu lệnh.

## 8. Threats to Validity
- **Nén thời gian:** 6 ca và 300 chu kỳ HIS dồn vào khoảng 20 phút nên mật độ nền 1644/4769/33205 cao hơn thật nhiều lần, còn tấn
  công chạy tốc độ thật. Ngưỡng N lấy từ tập này chỉ dùng được trong lab.
- **`klist purge` mỗi chu kỳ:** buộc có 4769 mới để đo nền SC2, nhưng làm tăng FP của SC2-V2, nên mức giảm FP của V4 so với V2
  trông tốt hơn thật. HIS thật dùng lại vé trong cache.
- **Gán nhãn theo cửa sổ:** `--attack-ip` loại nhiễu từ máy khác, nhưng nhiễu hợp lệ từ chính WS01 rơi vào lúc tấn công vẫn bị tính
  TP. Đây là giới hạn của cách gán nhãn theo thời gian.
- **Tấn công chạy lúc nhiễu nền đã dừng.** Nhờ vậy nhãn TP/FP không lẫn nhiễu từ WS01, nhưng V3 đếm theo `source.ip` nên kết luận "V3 bỏ lọt 1B" chỉ đúng khi nền im: truy vấn của 1B
  cộng với truy vấn của HIS trên cùng WS01 có thể vượt N. `label_alerts_from_ground_truth.py --overlay SC1-1B` kiểm điều này trên log đã thu: trượt các sự kiện 1B trên
  baseline (bước 5 giây) và đếm số vị trí V3 báo động (RUNBOOK mục 6.3). Kết quả được báo cạnh kết quả của 1B.
  - Nền chạy 300 chu kỳ (khoảng 500 giây chưa kể thời gian truy vấn) để dài hơn 1B (261 giây ở seed_1, 312 giây ở seed_2). Các vị trí cách nhau 5 giây gần như trùng nhau nên tỉ lệ chỉ mô tả
    tập log này, không phải xác suất; dưới 30 vị trí thì script chỉ in số đếm.
  - **Kết quả seed_1: V3 báo ở 109/168 vị trí (64,9%).** Nền WS01 có lúc đã tới 71 truy vấn mỗi phút, N = 72, nên chỉ cần thêm một truy vấn vào cửa sổ dày nhất là chạm ngưỡng.
    Tính trước bằng cách phát lại chuỗi ngẫu nhiên thì V3 báo ở mọi vị trí. Đo thật thấp hơn vì script trượt 1B trên cả đoạn baseline 1098 giây, trong khi HIS chỉ chạy từ giây 459 đến giây 1054; trước đó WS01 gần như
    không có truy vấn. Tách theo vị trí: 1B nằm trọn trong lúc HIS chạy thì V3 báo 67/67; cả 59 vị trí không báo đều bắt đầu trước khi HIS chạy. Vậy 64,9% phụ thuộc phần nền im dài hay ngắn, không nên đọc là
    "khả năng V3 bắt được 1B". Độ trễ của truy vấn không phải nguyên nhân: nó làm nền thưa hơn nhưng N lấy từ chính nền đó nên cũng thấp theo. Vì vậy phải viết là "V3 bỏ lọt 1B khi nền im", không viết "V3 bỏ lọt dò quét chậm" cho mọi trường hợp.
  - **seed_2 lặp lại kết luận này.** 1B nằm trọn trong lúc HIS chạy thì V3 báo 56/56. Tính trên cả baseline thì chỉ còn 111/891 (12,5%), vì ở seed_2 mốc baseline ghi 97 phút sau khi soak xong (seed_1 khoảng 6 phút) nên đoạn nền im dài hơn
    nhiều. Vì vậy không so 64,9% với 12,5%; so giữa hai seed thì dùng 67/67 và 56/56.
  - Cảnh báo sinh ra như vậy gộp cả truy vấn của HIS nên người xử lý vẫn phải tách tài khoản mới thấy kẻ dò quét. Phép chồng giả định hai luồng không ảnh hưởng lẫn nhau.
- **Gom cảnh báo có dùng nhãn (`collapse_to_alerts`):** script gán nhãn trước rồi mới gom theo `(label, matched_scenario, nhóm)`,
  trong khi SIEM thật không có nhãn. Hệ quả: (1) một dòng nhiễu kéo dài qua lúc tấn công có thể bị tách thành 2 FP; (2) hai pha
  cách nhau dưới 5 phút (SC3-P4 và P5) được đếm thành 2 cảnh báo, còn SIEM thật có thể gộp làm 1. Cách này chấm đúng từng pha
  nhưng số cảnh báo lệch với SIEM vận hành thật, vì vậy có thêm số event-level (mục 1). Để kiểm cách gom có làm đẹp số hay không,
  `--collapse-check` tính lại TP/FP khi gom không nhãn (cửa sổ có ít nhất một sự kiện tấn công là TP, còn lại FP). Precision của V1/V2/V4 được báo theo cả
  hai cách, kèm nhận xét nếu thứ tự giữa các phiên bản thay đổi.
- **Hai tài khoản HIS đọc bằng hai kiểu client:** `SVC_HIS_Sync` mở tiến trình `sqlcmd` mới và xóa cache vé mỗi chu kỳ, `SVC_HIS_Report` giữ một kết
  nối `SqlConnection`. Chi phí của `sqlcmd` làm nhịp đọc của `SVC_HIS_Sync` thưa hơn, nên N của SC3-V3 thấp hơn một phần do cách viết script, không phải do
  nghiệp vụ. Nếu cả hai dùng cùng kiểu client thì N cao hơn, nhưng vẫn không quá 40 với khoảng nghỉ hiện tại, nên cụm 40 câu vẫn chạm ngưỡng.
- **Đồng hồ:** ground truth ghi theo giờ WS01/SRV02, 4769 và 1644 ghi theo giờ DC01, trong khi gán nhãn chỉ nới 5 giây. Guide §6 kiểm độ
  lệch trước khi soak.
- **Ngưỡng LDAP 1644 = 1 chỉ dùng được trong lab.** DC thật phải nâng ngưỡng để không nghẽn, khi đó truy vấn nhỏ như pha 1B có thể không
  sinh 1644 và SC1-V4 không thấy gì để bắt. Kết quả SC1-V4 chỉ đúng khi 1644 được ghi đủ. Vì vậy khi triển khai, SC1-V4 chỉ dùng trong các
  đợt săn tìm ngắn (Playbook Bước 3); giám sát thường trực dựa vào EP-PS-4104 (mục 6).
- **Phụ thuộc vào cách chuẩn hóa log:** V4 cần 3 ingest pipeline, bảng SID và mẫu câu lệnh theo lược đồ lab; V3 được mô phỏng bằng script
  thay vì chạy trong SIEM. Mẫu câu lệnh rất hẹp: tra cứu đúng một hồ sơ nhưng viết khác đi, kể cả cú pháp T-SQL thông thường (`SELECT *`, `TOP 1`, `[dbo].`, `N'...'`,
  `WITH (NOLOCK)`, `sp_executesql`), cũng làm `single_record_lookup` = false, tức là báo thừa chứ không bỏ lọt. Phòng khám phải viết lại mẫu theo câu lệnh thật của HIS. Mẫu giữ nguyên giữa hai seed để số so được với nhau. Đội IT 2–3 người cần bản cài đặt đóng gói sẵn mới vận hành được: luật V4 dễ đọc và dễ giải thích từng cảnh báo, nhưng phần hạ tầng bên dưới vẫn phải có người bảo trì.
- **Hướng thay cho so mẫu câu lệnh.** Nếu HIS dùng ORM, `JOIN` hay câu có tham số thì nên bỏ `single_record_lookup` và chuyển ràng buộc xuống tầng CSDL: chỉ cho `SVC_HIS_Report` quyền `EXECUTE` trên một stored
  procedure trả về đúng một hồ sơ, không cấp `SELECT` trên bảng, và thêm `EXECUTE` của procedure đó vào audit. Đã thử trên container SQL Server 2022, không phải lab (`docs/manual_verification/`): gọi procedure thì 33205 có hai sự kiện, `EX` ghi nguyên lệnh gọi kèm mã hồ sơ và
  `SL` ghi câu bên trong với `@Ma`; `SELECT` thẳng vào bảng bị từ chối và vẫn được ghi (`succeeded` = false). Không giữ nguyên luật được: câu `SL` không còn mã hồ sơ nên `single_record_lookup` = false và SC3-V4 báo giả ở
  mọi lượt tra cứu. Phải viết lại phần miễn trừ theo tên procedure đã duyệt. Tên này nằm trong `additional_information` của `SL` (thẻ `tsql_stack`, thuộc tính `object_name`), còn V3 đếm `EX`. Đồ án chưa đổi sang cách này.

## 9. Threat model của SC3
- Ngoài phạm vi: trộm tệp XML qua share `BenhAn$` (T1039). Triển khai thật cần thêm luật cho 5140/5145.
- Kẻ tấn công đã có quyền local admin trên SRV02 qua `SVC_HIS_Database` bị chiếm (không phải qua `sa` yếu), và chưa phá kênh thu
  log của hệ điều hành (Winlogbeat, Windows Event Log).
- Ngoài phạm vi: với quyền local admin, kẻ tấn công có thể dừng SQL Server rồi sao chép thẳng tệp `.mdf`/`.ldf`, hoặc dừng
  Winlogbeat. Các đường này không đi qua SQL Audit nên không có 33205; phát hiện chúng cần luật cho Sysmon/Security trên SRV02
  (truy cập tệp dữ liệu SQL, dừng dịch vụ 7036/7040), đồ án không làm.
- **Hai tài khoản bị chiếm:** `SVC_HIS_Database` dùng cho chuỗi phá hoại P1–P5 vì cần leo lên sysadmin. `SVC_HIS_Report` (chỉ có
  `db_datareader`) dùng cho P4C để thử điểm mù của whitelist.
- **SC3-V4 xét lệnh đọc bệnh án như thế nào.** Mọi SELECT trên `HoSoBenhAn` đều bị báo, trừ hai trường hợp: `SVC_HIS_Sync`, và
  `SVC_HIS_Report` khi câu lệnh đúng mẫu tra cứu một hồ sơ. Pipeline `clinic-classic-fields` so cả câu với mẫu
  `SELECT <cột> FROM HoSoBenhAn WHERE MaBenhAn = '<một mã>'` rồi ghi `single_record_lookup`. Câu có `>=`, `OR 1=1`, `LIKE`,
  `UNION` hay nhiều lệnh đều không khớp nên vẫn bị báo.
- **SC3-V4 xét lệnh ghi như thế nào.** Nhánh UPDATE là yêu cầu tuân thủ. Nó chỉ được thử ở ca biến thể `SC3-VAR-UPDATE` (mục 11), không có trong tập chính nên không đóng góp vào
  số TP/FP thực nghiệm. `SVC_HIS_Database` có quyền ghi và chỉ bị cấm xóa, nên chiếm được tài khoản này là sửa được bệnh án đã ký mà chưa cần leo quyền. Nhánh này được giữ vì Điều 7 khoản 10 Luật 15/2023/QH15 cấm sửa hồ sơ làm sai lệch thông tin; luật chỉ canh DELETE thì bỏ sót đúng hành vi này. Bộ sinh nhiễu chỉ có SELECT, không có INSERT/UPDATE
  của nghiệp vụ khám bệnh, nên Precision của SC3-V4 không phản ánh lưu lượng cập nhật hồ sơ nháp và có thể cao hơn thực tế. Nếu phần mềm HIS lưu chung hồ sơ nháp chưa ký và
  hồ sơ đã ký trong cùng một bảng, Event 33205 không thể phân biệt trạng thái từng dòng — khi đó việc chặn sửa hồ sơ đã ký phải giải
  quyết ở tầng CSDL: chặn bằng tách bảng nháp/chính thức hoặc `TRIGGER` chặn sửa khi `DaKySoTT13 = 1`;
  phát hiện bằng SQL Ledger (bảng updatable lưu vết mọi thay đổi, bảng append-only chặn hẳn UPDATE/DELETE).
  Không cố ép bằng regex trên SIEM.
- **Đổi role:** luật bắt `action_id = APRL` ở cả mức server và database. Cấp quyền trực tiếp bằng `GRANT` không nằm trong nhóm audit đang bật.
- **Sửa hoặc tắt audit:** luật bắt mọi `AL`/`DR` trên server audit và audit specification.
  - Khi audit đang bật, SQL Server từ chối đổi đích ghi log (`TO FILE`), `ON_FAILURE`, bộ lọc `WHERE` hay tên audit (Msg 33071) và từ
    chối sửa audit specification (Msg 33229). Muốn sửa phải chạy `STATE = OFF` trước, và lệnh đó sinh 33205 `action_id = AL` nên SC3-V4
    bắt được. Lệnh bị từ chối cũng được ghi, với `succeeded` = true. Đã thử trên container SQL Server 2022, không phải lab (`docs/manual_verification/`). Nguồn: Microsoft Learn, *ALTER SERVER AUDIT
    (Transact-SQL)*, mục Remarks.
  - Neo theo `action_id` để không khớp nhầm chữ nằm trong literal hay comment của câu SQL, và để cùng cách làm với nhóm `SL`/`UP`/`DL`.
  - **Lập luận trên chỉ đúng khi pipeline không để câu SQL ghi đè trường của audit.** `param1` là các dòng `khóa:giá trị`, và `statement` ghi nguyên văn cả xuống dòng, nên câu lệnh có thể
    chèn dòng giả như `action_id:SL` hoặc `server_principal_name:CLINIC\SVC_HIS_Sync`. `clinic-classic-fields` vì vậy chỉ đọc khóa trước dòng `statement:`, giữ khóa gặp trước, và lấy
    toàn bộ phần còn lại tới dòng `additional_information:` cuối cùng làm `statement`. Đã thử trên container Elasticsearch 8.12.2 với câu DELETE, SELECT chèn dòng giả và câu dài 4000 ký tự (`docs/manual_verification/`).
    Việc tách `param1` đặt ở ingest pipeline thay vì Winlogbeat vì thử được bằng `_simulate` và sửa mẫu câu không phải đổi cấu hình trên máy nguồn.
    Script lỗi thì sự kiện có `error.classic_fields` và luật không thấy nó, nên RUNBOOK mục 4.1 kiểm số này bằng 0.
  - **So với luật công khai.** SigmaHQ "MSSQL Disable Audit Settings" (`350dfb37-...`) khớp chuỗi `statement:ALTER SERVER AUDIT` hoặc
    `statement:DROP SERVER AUDIT`. 33205 ghi nguyên văn câu lệnh, nên chuỗi này không khớp khi câu có chú thích hay thừa khoảng trắng ở giữa
    (`ALTER /* x */ SERVER AUDIT`, `ALTER  SERVER   AUDIT`), và không gồm `ALTER/DROP DATABASE AUDIT SPECIFICATION`. Thử trên container SQL Server 2022, cả
    bốn trường hợp vẫn sinh `action_id` `AL` hoặc `DR` với `class_type` `A` hoặc `DA`, tức vẫn khớp điều kiện của SC3-V4. Đổi lại, SC3-V4 cần
    pipeline tách trường từ `param1`. Pha P5 trong lab dùng câu lệnh viết thường quy nên cả hai luật đều bắt được: đây là khác biệt về thiết kế,
    không phải kết quả đo của đồ án.
  - Phạm vi: chỉ nói về lệnh T-SQL đổi cấu hình audit. Dừng dịch vụ SQL Server hoặc xóa Application log trên SRV02 nằm ngoài luật này.
- **Đọc cả bảng bằng một câu:** SQL Audit ghi 1 sự kiện 33205 bất kể số dòng, nên V3 không thấy. V4 bắt vì danh tính hoặc dạng câu lệnh không nằm trong
  ngoại lệ.
- **Điểm mù còn lại:** P4C lặp khoảng 80 câu tra cứu đúng mẫu dưới `SVC_HIS_Report`. V4 không báo, V3 bắt theo tần suất. Nếu lặp
  chậm dưới ngưỡng thì cả hai bỏ lọt (mục 10).
- **Cụm báo cáo 40 câu là ca kiểm thử vượt ngưỡng có chủ đích**, cỡ chọn theo mục 4. Kết quả gần như biết trước: V3 báo FP, V4 không báo vì từng câu đúng mẫu tra cứu
  lẻ. Ca này minh họa cơ chế: luật ngưỡng báo nhầm khi baseline thiếu một loại nghiệp vụ hợp lệ. Nếu baseline thật đã có chu kỳ báo cáo này thì N cao hơn cỡ cụm và V3 không
  còn FP ở đây. Vì là ca tự đặt nên nó chỉ minh họa cơ chế, không cộng vào Precision (mục 11).

## 10. Nhánh luật và điểm mù chưa được kiểm thử
Các nhánh dưới đây có trong luật nhưng không pha nào của tập chính kích hoạt, nên không có TP/FP thực nghiệm. Hai nhánh có ca kiểm riêng ở đợt biến thể (mục 11) được ghi rõ ở cột cuối, mỗi ca chạy một lần.
Với các nhánh còn lại, kết quả đo không cho biết chúng có hoạt động đúng hay không.

| Luật | Nhánh chưa kiểm thử | Ghi chú |
| --- | --- | --- |
| SC1-V1 | `SharpHound`, `--CollectionMethods`, `-c All`, `Invoke-BloodHound` | Pha 1A chạy `setspn`; chỉ kích hoạt nếu tự cài SharpHound |
| SC1-V4 | `4194304` (AS-REP roasting) | Kịch bản AS-REP đã bỏ (`docs/customized_goad_light/discard.md`) |
| SC2-V4 | `SVC_HIS_Sync`/`SVC_HIS_Report` bị chiếm rồi xin vé tới bốn tài khoản ngoài `SVC_HIS_Database` | Có ca kiểm `SC2-VAR-SPN` (`SVC_HIS_Report` tới `SVC_PACS_Imaging`): V4 báo. Các cặp khác không thử |
| SC2-V4 | `0x17` tới bốn tài khoản ngoài `SVC_LIS_Lab` | Bốn tài khoản này bật AES nên KDC cấp vé `0x12` |
| SC3-V4 | `UP` (UPDATE) | Có ca kiểm `SC3-VAR-UPDATE`: V4 báo, log có sự kiện `UP`. Mã đã đối chiếu trên container SQL Server 2022 (`docs/manual_verification/`) |
| SC3-V4 | `DR` trên bảng (DROP TABLE), TRUNCATE (ghi `DL`), `APRL` mức database, `AL`/`DR` trên audit specification và `DR` trên server audit | Mã đã đối chiếu trên container SQL Server 2022 (`docs/manual_verification/`), chưa chạy trong lab. Với cấu hình audit của lab, `DROP TABLE` ghi `AL`/`DA` thay cho `DR`/`U`, nên nhánh `audit_change` báo chứ không phải `ddl_drop_hoso` |
| EP-PS-4104 | `Rubeus`, `Invoke-Kerberoast`, `FromBase64String`, `DirectorySearcher` | Script của lab chỉ dùng `[adsisearcher]`, `servicePrincipalName`, `KerberosRequestorSecurityToken` và `setspn` (chỉ pha 1A). 4104 ghi cả comment nên script tấn công không được nhắc tên công cụ khác |

### Điểm mù biết trước nhưng không có pha tấn công
Tập kịch bản có một pha nhắm vào điểm mù của V4 (P4C) nhưng không có pha nào nhắm vào các điểm mù dưới đây; riêng dòng cuối có ca kiểm `SC3-VAR-SYNCREAD` ở đợt biến thể (mục 11). Nếu V3+V4 đạt `8/8` thì chỉ có nghĩa là đủ
trên tập kịch bản này, không phải phát hiện được mọi tấn công. Bảng dưới đi kèm mọi con số đó.

| Đường đi | Luật bỏ lọt | Lý do |
| --- | --- | --- |
| Chiếm `SVC_HIS_Sync` trên WS01 rồi dò LDAP chậm | SC1-V4, SC1-V3, EP-PS-4104 | Đúng danh tính và IP trong whitelist, dưới ngưỡng; EP-PS-4104 loại sẵn tài khoản này |
| Chiếm `SVC_HIS_Sync` hoặc `SVC_HIS_Report` trên WS01 rồi xin vé tới `SVC_HIS_Database` | SC2-V4, SC2-V3 | 4769 giống hệt kết nối hợp lệ, chỉ 1 SPN |
| Chiếm `SVC_HIS_Report` rồi đọc từng hồ sơ chậm, dưới N câu/phút | SC3-V4 (chỉ nhánh `SELECT`), SC3-V3 | Đúng mẫu tra cứu lẻ, dưới ngưỡng |
| Chiếm `SVC_HIS_Sync` rồi đọc cả bảng bằng một câu | SC3-V4 (chỉ nhánh `SELECT`), SC3-V3 | Miễn trừ theo danh tính, chỉ 1 sự kiện 33205 |

**Chỉ nhánh đọc bị lọt.** Cùng các tài khoản đó mà xóa, sửa bệnh án, đổi role hay tắt audit thì SC3-V4 vẫn báo; xin vé tới bốn tài khoản dịch vụ khác thì SC2-V4 vẫn báo.

**Kẻ tấn công chiếm hai tài khoản này bằng cách nào.**
- `SVC_HIS_Sync` không giữ SPN (`Import-ClinicADUsers.ps1`) nên không Kerberoast được. Nó chỉ mất khi lộ mật khẩu: tác vụ đồng bộ chạy bằng Scheduled Task trên WS01, Windows cất mật khẩu của task trong LSA Secrets
  và người có quyền admin cục bộ trên WS01 lấy ra được; hoặc mật khẩu ghi rõ trong script triển khai.
- `SVC_HIS_Report` có giữ SPN nên Kerberoast được, nhưng vé tới tài khoản này bị SC2-V4 báo.

Bước lấy mật khẩu là lập luận, lab không thử. Các ca biến thể bắt đầu từ lúc kẻ tấn công đã có mật khẩu.

Các đường trong bảng suy ra trực tiếp từ điều kiện luật nên biết trước là lọt. Hướng xử lý là giám sát bất thường của chính tài khoản trong whitelist (giờ chạy, khối
lượng, máy nguồn), đồ án chưa làm.

## 11. Trình bày kết quả hai seed và các đợt biến thể
**Tập chính.** seed_1 và seed_2 chạy cùng bộ pha, cùng quy trình, chỉ khác lần rút ngẫu nhiên, nên cùng mẫu số 8 pha ngoài V1 và so trực tiếp được. Mẫu số nhỏ nên kết quả ghi dạng phân số
`k/8` (cột `phase_recall_ngoai_v1`).

**Kết quả hai seed** (cảnh báo gom 5 phút; `metrics_summary.csv`, `metrics_by_phase.csv` trong thư mục của từng seed). Hai seed để cạnh nhau, không cộng thành một Precision chung.

| Phiên bản | seed_1 TP/FP | seed_1 Precision | seed_2 TP/FP | seed_2 Precision | Pha ngoài V1 | Pha né chữ ký |
| --- | --- | --- | --- | --- | --- | --- |
| V1 | 3/0 | 1,0000 | 3/0 | 1,0000 | 0/8 | 0/4 |
| V2 | 12/104 | 0,1034 | 13/178 | 0,0681 | 8/8 | 4/4 |
| V3 | 3/0 | 1,0000 | 3/1 | 0,7500 | 3/8 | 2/4 |
| V4 | 10/7 | 0,5882 | 11/7 | 0,6111 | 7/8 | 4/4 |
| V3+V4 (ước lượng) | 11/7 | 0,6111 | 12/8 | 0,6000 | 8/8 | 4/4 |

Hai cột cuối giống nhau ở cả hai seed, kể cả danh sách pha bắt được: V4 chỉ lọt P4C, V3 chỉ bắt 1C, 2D, P4C.

- **Lặp lại được:** thứ tự Precision V1 > V4 > V2, số FP và loại FP của V4, các pha bắt được. Hai seed cùng lab, cùng kịch bản nên chỉ nói được "lặp lại", không phải kiểm định độc lập.
- **Không lặp lại:** V3 không còn Precision 1 vì có 1 FP ở SC3 (mục 4). V3+V4 cao hơn V4 ở seed_1 nhưng thấp hơn một chút ở seed_2, nên không kết luận được bên nào hơn về Precision; phần hơn của V3+V4 là bắt thêm P4C.
- N dùng cho cả hai seed: SC1 = 72, SC2 = 3, SC3 = 35. FP = 0 của V3 ở seed_1 là hệ quả của cách chọn N (mục 4).
- V4 có 7 FP ở mỗi seed: 2 cái đặt ra có chủ đích (`IT_Admin01`, `SVC_Monitoring`), 5 cái ngoài dự kiến đều do tra đúng một SPN (mục 6).
- V2 và V4 ở seed_2 hơn một TP vì 1B dài 312 giây, vượt cửa sổ gom 5 phút nên tách thành 2 cảnh báo, không phải bắt thêm pha.
- V2 ở seed_2 nhiều FP hơn vì mốc baseline ghi muộn 97 phút (seed_1 khoảng 6 phút), trong lúc đó DC01 và các máy trong miền vẫn tự truy vấn LDAP. Bỏ quãng này ở cả hai seed thì V2 là 12/98 và 13/90, các phiên bản khác không đổi.
- Số cảnh báo nhỏ: V4 có 17 và 18 cảnh báo, thêm hoặc bớt một FP là Precision đổi khoảng 3 điểm phần trăm; V3 chỉ có 3 và 4 cảnh báo nên 1 FP làm Precision tụt xuống 0,75.
- Gom không dùng nhãn: Precision của V1, V2, V4 là 1,0000, 0,0877, 0,5333 (seed_1) và 1,0000, 0,0582, 0,5625 (seed_2). Thứ tự V1 > V4 > V2 không đổi (`collapse_check.csv`).

**Đợt biến thể.** Hai đợt dưới đây chạy sau khi đã xuất log chính của seed_2, ghi ra `.evtx` riêng và nạp vào index riêng. Chúng là ca tự đặt để kiểm một cơ chế, nên chỉ ghi "báo" hoặc
"không báo", không cộng vào Precision hay tỉ lệ pha.

| Đợt | Câu hỏi | Dự kiến theo điều kiện luật | Cách chạy |
| --- | --- | --- | --- |
| Cụm báo cáo 40 câu của `SVC_HIS_Report` | Nghiệp vụ hợp lệ không có trong baseline thì ngưỡng N của seed_1 phản ứng ra sao | SC3-V3 báo (FP), SC3-V4 không báo | Guide §8.6a, RUNBOOK mục 6c |
| Pha 2C, xin đúng một vé AES256 | Kerberoast dưới mọi ngưỡng đếm thì luật nào còn thấy | SC2-V1 và SC2-V3 không báo, SC2-V4 và EP-PS-4104 báo | Guide §8.6a, RUNBOOK mục 6c |
| `SC2-VAR-SPN`: `SVC_HIS_Report` bị chiếm, từ WS01 xin vé tới `SVC_PACS_Imaging` | Whitelist của SC2-V4 có mù với vé ngoài phạm vi đã khai không | SC2-V4 báo; SC2-V3 không báo (tối đa 2 SPN trong 10 phút, N dự kiến là 3) | Guide §8.6a, RUNBOOK mục 6c |
| `SC3-VAR-UPDATE`: `SVC_HIS_Database` bị chiếm, chưa leo quyền, sửa bệnh án đã ký | Nhánh UPDATE có hoạt động không | SC3-V4 báo ở nhánh `UP` | Guide §8.6a, RUNBOOK mục 6c |
| `SC3-VAR-SYNCREAD`: `SVC_HIS_Sync` bị chiếm, đọc cả bảng bằng một câu | Giới hạn của whitelist theo danh tính (giả định nền ở đầu file) | SC3-V4 và SC3-V3 **không báo**, SC3-V2 báo | Guide §8.6a, RUNBOOK mục 6c |
| Tắt audit trước khi phá hoại | Lệnh tắt audit có tự để lại dấu vết không | SC3-V4 báo | Guide §8.6b, RUNBOOK mục 6b |

**Kết quả:** cả sáu ca ra đúng như cột dự kiến, mỗi ca chạy một lần (`seed_2/bien_the_6c.csv`, `v4_variant_labeled.csv`).
- Điểm mù của whitelist có thật: `SVC_HIS_Sync` bị chiếm rồi đọc cả bảng bằng một câu thì V3 và V4 đều không báo. V2 báo, nên log vẫn có dấu vết để điều tra.
- Tắt audit trước: SC3-V4 báo 2 lần, một cho lệnh thêm quyền sysadmin (`APRL`), một cho chính lệnh tắt audit (`AL`). Sau đó không còn 33205 của bước đọc và xóa, nên lệnh tắt audit là 33205 cuối cùng của đợt này.

Kết quả của sáu ca suy ra được từ điều kiện luật, nên các ca này dùng để kiểm chuỗi thu thập và xử lý chạy đúng thiết kế. Điều kiện phải đạt:
- Cụm báo cáo: đủ 40 câu trong một cửa sổ 60 giây, cả 40 sự kiện 33205 có `single_record_lookup` = true sau pipeline.
- 2C: đúng một 4769 mã hóa `0x12`; 4104 có tên tài khoản sau bước điền SID.
- `SC2-VAR-SPN`: đúng một 4769 có `ServiceName` = `SVC_PACS_Imaging`.
- `SC3-VAR-UPDATE`: có cả `SL` và `UP`, vì `UPDATE` có `WHERE` cũng đọc bảng. Chỉ dòng `UP` cho biết nhánh UPDATE có hoạt động.
- `SC3-VAR-SYNCREAD`: có một `SL` với `single_record_lookup` = false, để chắc luật im vì danh tính được miễn trừ chứ không phải vì thiếu log.
- Tắt audit: lệnh tắt tự sinh một 33205 có `action_id` = `AL`.

Lệch ở bước nào thì tìm lỗi ở audit, client SQL, pipeline hay `klist purge` của bước đó.

**Phần nào biết trước, phần nào phải đo.** Kịch bản và luật do cùng một người viết nên một phần kết quả suy ra được từ thiết kế. Khi trình bày phải tách hai phần:

| Suy ra được từ luật | Phải chạy mới biết |
| --- | --- |
| Pha nào khớp điều kiện của V1, V2, V4 | Log có ghi đủ và pipeline có làm mất sự kiện không |
| V4 bỏ lọt P4C; bốn điểm mù ở mục 10 | N thật của V3 so với mức tính trước 39/40 |
| `SVC_Monitoring` và `IT_Admin01` sinh FP cho V4 | FP ngoài dự kiến từ hoạt động của Windows, AD và SQL Server |
| FP = 0 của V3 trên nền seed_1 (do cách chọn N) | Nền seed_2 có chạm N của seed_1 không |
| Kết quả của sáu ca biến thể | V3 có báo khi 1B chồng lên nền HIS không (`--overlay SC1-1B`) |
| | Thứ tự Precision giữa các phiên bản có đổi khi gom không dùng nhãn không (`--collapse-check`) |

`SC3-VAR-UPDATE` và `SC3-VAR-SYNCREAD` gửi từ WS01, để `ground_truth_drift.csv` nằm trên một máy. Vì vậy `SC3-VAR-UPDATE` kéo theo một 4769 của `SVC_HIS_Database` xin vé tới chính nó, tài khoản này không có trong whitelist nên SC2-V4 cũng báo; ghi nhận riêng,
không tính là kết quả của nhánh UPDATE. Trong lab cả 150 hồ sơ đều đã ký nên `HoSoBenhAn` đóng vai bảng bệnh án đã ký.

Năm ca của §8.6a không chạy chung với seed_2, để chênh lệch giữa hai seed chỉ do lần rút ngẫu nhiên.
