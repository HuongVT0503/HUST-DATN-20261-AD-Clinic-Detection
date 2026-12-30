# Phát triển giải pháp phát hiện tấn công lẩn tránh nhằm vào CSDL bệnh án trong môi trường Active Directory tại các phòng khám vừa và nhỏ



> **Đồ án Tốt nghiệp Hệ Cử nhân - Kỳ 2026.1**  
> **Trường Công nghệ Thông tin và Truyền thông - Đại học Bách khoa Hà Nội**

---

## Thông tin chung

| Thông tin | Chi tiết |
| :--- | :--- |
| **Sinh viên thực hiện** | Vũ Thúy Hường - MSSV: `20225135` |
| **Lớp / Khóa** | Kỹ thuật máy tính 01 - K67 |
| **Email liên hệ** | `Huong.VT225135@sis.hust.edu.vn` |
| **Giảng viên hướng dẫn** | PGS. TS. Nguyễn Thị Hoàng Lan |
| **Lĩnh vực đề tài** | An toàn không gian số; Phần mềm doanh nghiệp |

---

## Đặt vấn đề

### 1. Hoàn cảnh thực tiễn
Để triển khai Hồ sơ bệnh án điện tử (EMR) với hạn cuối là ngày 31/12/2026 theo **Thông tư 13/2025/TT-BYT**, và tuân thủ quy định bảo vệ dữ liệu sức khỏe theo **Luật Bảo vệ dữ liệu cá nhân số 91/2025/QH15** và **Nghị định 356/2025/NĐ-CP** (hiệu lực từ 01/01/2026), các phòng khám quy mô vừa và nhỏ (~200 nhân sự) thường sử dụng **Microsoft Active Directory (AD)** để quản lý tập trung định danh y bác sĩ và kiểm soát quyền truy cập vào cơ sở dữ liệu bệnh án (HIS/EMR).

Các phòng khám này có vấn đề bảo mật sau:
* **Nhân sự CNTT quá ít:** Thường chỉ có 2–3 nhân viên IT kiêm nhiệm, làm việc theo giờ hành chính, không có đội ngũ trực giám sát an ninh mạng (SOC) 24/7.
* **Khoảng trống 1, lẩn tránh chữ ký ở tầng AD:** Các bộ luật giám sát mặc định (Out-of-the-Box) thường chỉ tìm chữ ký công cụ tĩnh. Kẻ tấn công qua mặt các luật này bằng cách dò quét qua ADSI thay cho công cụ có chữ ký, hoặc xin vé Kerberos mã hóa AES256 (0x12) thay cho RC4 (0x17) mà luật mặc định tìm.
* **Khoảng trống 2, thiếu log ở tầng CSDL:** Luật mặc định trong đồ án không đọc log SQL Server. Kẻ tấn công dùng lệnh SQL thông thường dưới tài khoản dịch vụ bị chiếm là đọc hoặc xóa được bệnh án mà luật mặc định không báo.
* **Quá tải cảnh báo giả (Alert Fatigue):** Nếu chỉ nới lỏng luật để bắt các hành vi trên, hệ thống sẽ báo nhầm cả hoạt động hợp lệ: HIS xin vé Kerberos, truy vấn LDAP và đọc bệnh án để xuất XML bảo hiểm y tế, giám sát SQL định kỳ, IT rà soát tài khoản. Hai, ba người IT phải xem quá nhiều cảnh báo giả thì dễ bỏ sót tấn công thật.

### 2. Giải pháp của Đồ án
**Tấn công lẩn tránh** trong đồ án là tấn công được làm theo cách mà bộ luật mặc định không báo. Có hai cách: né chữ ký ở tầng AD (1B, 1C, 2B, 2D), và chỉ thao tác bằng lệnh SQL dưới tài khoản dịch vụ bị chiếm, không làm SQL Server sinh tiến trình mà luật mặc định canh (P2, P4, P4C, P5). Cách thứ hai bắt được chủ yếu nhờ bật SQL Audit, nên kết quả chống né chữ ký chỉ đọc ở 4 pha đầu.

Đồ án xử lý song song hai khoảng trống: viết lại luật để bắt được kỹ thuật lẩn tránh ở tầng AD, và bật SQL Server Audit kèm luật để thấy được tầng CSDL. Các cơ chế luật được thiết kế và kiểm chứng có kiểm soát (proof-of-concept). Câu hỏi chính là đánh đổi giữa **khả năng phát hiện các pha mà luật mặc định bỏ lọt (Detection Rate, tỉ lệ pha bắt được)** và **độ chính xác của cảnh báo (Precision)**.

**Cách làm**
- Kiểm thử tất định (Deterministic Log Replay) trên tập nhật ký tĩnh `.evtx`.
- Báo cáo riêng phần tăng nhờ cách viết luật và phần tăng nhờ bật thêm log SQL.
- So sánh 4 mô hình luật, mỗi mô hình đo riêng: **V1** (mặc định), **V2** (nới lỏng), **V3** (ngưỡng tần suất), **V4** (ngữ cảnh).
- Dò quét AD có hai luật với hai vai trò khác nhau: **EP-PS-4104** (log PowerShell trên máy trạm) là luật giám sát hằng ngày; **SC1-V4** (log LDAP 1644) dùng để so sánh bốn mô hình trên cùng nguồn log và cho các đợt săn tìm ngắn hạn, không bật thường trực. EP-PS-4104 được báo cáo riêng, không gộp vào V4.
- Giám sát cả Active Directory và SQL Server. Mỗi tầng có luật riêng, việc đối chiếu hai tầng làm thủ công theo Playbook.
- Đóng góp chính là khung đo định lượng đánh đổi Precision và tỉ lệ pha bắt được giữa bốn cách viết luật trên cùng một tập log, kèm bộ luật ngữ cảnh V4 và danh sách điểm mù của nó, ở mức proof-of-concept.
- V4 giảm báo giả ở nhánh đọc, dò quét, xin vé của tài khoản đã khai, và giữ nguyên cảnh báo ở nhánh ghi, phá hoại. V4 không nhằm phát hiện chính tài khoản HIS bị chiếm.
- Mục tiêu vận hành: nhân sự IT phòng khám rà soát hết cảnh báo trong khoảng 30 phút đầu giờ (chưa đo).

**Giới hạn**
- **Giả định nền: các tài khoản dịch vụ HIS chưa bị chiếm.** V4 miễn trừ theo danh tính `SVC_HIS_Sync` và `SVC_HIS_Report` trong phạm vi đã khai, nên kẻ chiếm được chính tài khoản đó có thể dò quét và đọc trộm bệnh án mà V4 không báo. Các nhánh xóa, sửa bệnh án, đổi role, tắt audit và `xp_cmdshell` không miễn trừ cho ai nên vẫn báo. Phạm vi từng tài khoản và ca kiểm: `docs/METHODOLOGY.md` phần đầu, mục 10, 11.
- Đánh giá offline trên log replay. V3 chạy bằng script Python, chưa phải luật trên ELK; không có luật tương quan tự động AD–SQL.
- Ngưỡng LDAP 1644 = 1 sinh quá nhiều log, chỉ dùng được trong lab hoặc đợt săn tìm ngắn hạn.
- Các ca hợp lệ khó do tác giả đặt ra và V4 chỉ có cỡ chục cảnh báo, nên kết quả trình bày theo từng cảnh báo kèm nguyên nhân từng FP, không dùng riêng % Precision.
- Playbook và luồng cảnh báo khẩn là khuyến nghị khi triển khai, repo không hiện thực.

Lập luận đầy đủ: `docs/METHODOLOGY.md`.

---

## Sơ đồ Kiến trúc Tổng thể

Sơ đồ minh họa luồng liên kết giữa **3 phần** của đồ án:

```text
+======================================================================================+
|       PHẦN 1: MÔI TRƯỜNG MÔ PHỎNG PHÒNG KHÁM & SINH NHIỄU (01_clinic_lab_and_noise)  |
+======================================================================================+
|                                                                                      |
|  [ Hạ tầng GOAD-Light tùy biến (3 nút) ]        [ Bộ script sinh nhiễu y tế (PowerShell) ]  |
|  + DC01 : Quản lý 205 định danh          <===>  + Giao ca (Sáng/Chiều/Đêm) -> ID 4624 |
|  + SRV02: Máy chủ HIS (MSSQL + BenhAn$)         + Đồng bộ XML BHYT (QĐ 130/4750)     |
|  + WS01 : Máy trạm phòng khám (Client)          + HIS tra lẻ (SQL), BS mở share (SMB) |
|                                                 + SVC_Monitoring health-check (4769)  |
|                                                 + IT_Admin rà soát AD (1644, 4724)    |
|                                                 + Backup đêm (SRV02)                  |
|                                                                                      |
+======================================================================================+
                                           |
                                           | (Soak lưu lượng nền -> ghi mốc BASELINE; baseline V3 chỉ tính trước mốc này)
                                           | (Chỉ seed_2: thu xong thì chạy thêm hai đợt biến thể, log riêng)
                                           v
+======================================================================================+
|      PHẦN 2: KỊCH BẢN TẤN CÔNG & THU THẬP LOG (02_telemetry_and_scenarios)           |
+======================================================================================+
|                                                                                      |
|  [ 3 kịch bản tấn công (chạy trên WS01/SRV02) ] [ Thu thập nhật ký ]                 |
|  1. ADSI: 1A loud, 1B chậm, 1C burst     ====>  + Windows Security (4624, 4625, 4769)|
|  2. Kerberoast: 2A RC4, 2B AES, 2C 1 vé,        + Directory Service (1644) & Sysmon  |
|     2D sweep nhiều SPN                          + SQL Server Audit (33205, 15457)    |
|  3. SQL: P2 leo quyền, P3 xp_cmdshell,          + PowerShell 4104 (WS01)             |
|     P4C đọc lặp, P4 đọc/xóa, P5 tắt audit       + Mốc thời gian tấn công (nhãn)      |
|                                                                                      |
+======================================================================================+
                                           |
                                           | (Trích xuất Master Dataset tĩnh: *.evtx)
                                           v
+======================================================================================+
|       PHẦN 3: TINH CHỈNH LUẬT SIEM V1-V4 & ĐÁNH GIÁ (03_siem_rules & 04_evaluation)  |
+======================================================================================+
|                                                                                      |
|  [ ELK Stack Offline (WSL2 Docker) ]            [ Đo lường & viết tài liệu hướng dẫn vận hành ]     |
|  • V1 (Mặc định) : Chỉ bắt chữ ký        ====>  + Che PII trong index trước khi xuất |
|                                                 + TP/FP, Precision, tỉ lệ pha bắt    |
|  • V2 (Nới lỏng) : FP tăng mạnh                 + Vẽ scatter Precision-Recall        |
|  • V3 (Threshold): Lọc cửa sổ trượt             + Phân tích từng FP của V2/V4        |
|  • V4 (Ngữ cảnh) : Whitelist HIS + TT13         + Playbook rà soát 30 phút đầu giờ   |
|                                                                                      |
+======================================================================================+
```
WSL2 chỉ dùng cho Phần 3 (ELK offline). Tấn công chạy native trên WS01/SRV02.
Atomic Red Team chỉ là mẫu lệnh tham chiếu để ánh xạ T-code, không phải công cụ chạy tấn công.

> **Lưu ý triển khai hạ tầng (quan trọng):** Luồng chính của đồ án là dựng **3 máy EC2 Windows
> riêng biệt trên AWS** (DC01, SRV02, WS01) rồi dựng miền `clinic.local` từ đầu bằng các script trong
> `01_clinic_lab_and_noise/iac_goad_light_custom/aws_powershell_bootstrap/` (xem `AWS_EC2_3VM_DEPLOYMENT_GUIDE.md`).
> Lý do: máy cá nhân chỉ 8GB RAM không dựng nổi 3 VM cùng lúc, và AWS cho phép bật/tắt theo giờ để tiết kiệm chi phí.
> `Vagrantfile` + `provisioning_clinic.yml` chỉ là **đường phụ để dựng lab bằng VirtualBox trên máy
> mạnh (>=16GB RAM)**, không phải luồng chính. Đường này mới viết để tham khảo, chưa chạy thử từ đầu đến cuối; số liệu đánh giá đều lấy từ lab trên AWS. AD được dựng mới chứ không deploy nguyên GOAD-Light rồi
> xóa; phần đối chiếu cái gì kế thừa từ GOAD-Light xem `docs/customized_goad_light/`.

---

## Cấu trúc mã nguồn (Repository Structure)

Thư mục mã nguồn gồm 4 thư mục thực thi và 1 thư mục tài liệu:

```text
HUST-DATN-20261-AD-Clinic-Detection/
├── 01_clinic_lab_and_noise/                  # [PHẦN 1] Hạ tầng phòng khám 205 định danh (198 nhân sự + 7 tài khoản dịch vụ), HIS DB & script sinh nhiễu
│   ├── iac_goad_light_custom/                # Cấu hình IaC triển khai 3 máy ảo: DC01, SRV02 (HIS/MSSQL), WS01
│   ├── ad_identity_200_users/                # Danh sách CSV & script khởi tạo 205 định danh
│   ├── his_mssql_database/                   # Schema CSDL bệnh án, SMB Share và cấu hình SQL Audit (Event 33205)
│   ├── business_noise_generators/            # Script PowerShell giả lập giao ca trực & đồng bộ XML BHYT định kỳ
│   └── log_anonymizer/                       # Script Python giả danh hóa file log/dataset trước khi công khai (không phải đường nạp SIEM)
│
├── 02_telemetry_and_scenarios/               # [PHẦN 2] Cấu hình thu thập log & 3 kịch bản tấn công (pha mặc định và pha ngoài V1)
│   ├── telemetry_configs/                    # Cấu hình Sysmon, Registry bật LDAP 1644, Winlogbeat replay và mẫu nạp trực tiếp
│   ├── scenario_01_adsi_slow_recon/          # Kịch bản 1: setspn mặc định (tùy chọn SharpHound) vs Dò quét chậm qua ADSI
│   ├── scenario_02_kerberoast_opsec/         # Kịch bản 2: Kerberoasting vé RC4 0x17 (tài khoản legacy chỉ-RC4) vs OpSec AES256 (0x12)
│   └── scenario_03_his_db_tampering/         # Kịch bản 3: Chiếm quyền SVC đọc/xóa bệnh án, bật xp_cmdshell, tắt Audit
│
├── 03_siem_rules_v1_to_v4/                   # [PHẦN 3A] SIEM Offline & Bộ luật Sigma/KQL từ V1 đến V4 & Playbook
│   ├── elk_docker_wsl2/                      # Docker Compose ELK Single-node
│   ├── v1_default_ootb/                      # Luật V1: Mặc định (Out-of-the-Box) dựa trên chữ ký tĩnh
│   ├── v2_widened_evasion/                   # Luật V2: Nới lỏng điều kiện để bắt kỹ thuật lẩn tránh
│   ├── v3_threshold_sliding_window/          # Luật V3: Tinh chỉnh ngưỡng thời gian (Sliding Window) & tần suất
│   ├── v4_contextual_clinic_tuned/           # Luật V4: Bộ lọc ngữ cảnh phòng khám & ràng buộc bảo vệ bệnh án
│   ├── endpoint_powershell_4104/             # Lớp endpoint bổ trợ: luật 4104 (PowerShell Script Block) cho recon/kerberoast in-process
│   ├── _upstream_reference/                  # Bản gốc 4 luật kế thừa (SigmaHQ/Splunk) + NOTICE, phục vụ đối chiếu & attribution
│   ├── kql_queries/                          # Các saved query KQL đóng gói sẵn (.ndjson) để import vào Kibana
│   └── tuning_playbook/                      # Hướng dẫn vận hành & kiểm tra cảnh báo 30 phút đầu giờ cho IT phòng khám
│
├── 04_evaluation_and_datasets/               # [PHẦN 3B] Tập dữ liệu .evtx chuẩn & công cụ đo lường thực nghiệm
│   ├── evtx_master_datasets/                 # Log gốc .evtx của seed_1/, seed_2/ (dữ liệu giả lập, phân phối qua GitHub Release, xem README_DATASET_MANIFEST.md)
│   ├── seed_1/, seed_2/                      # Dữ liệu từng lần thu: ground truth, alerts_exported_csv/, metrics (tạo khi replay)
│   ├── notebooks_and_scripts/                # Script Python tính Precision, tỉ lệ pha bắt được & vẽ biểu đồ
│   └── figures/                              # Ảnh chọn từ $SEED/figures (tạo khi replay)
│
└── docs/                                     # Tài liệu căn cứ pháp lý (2025-2026), trích dẫn học thuật & Playbook
    ├── legal_compliance_2025_2026/           # Tóm tắt yêu cầu kỹ thuật từ luật BVDLCN 2025, NĐ 356, TT 13/2025/TT-BYT
    ├── academic_references/                  # Cơ sở lý thuyết: Base-Rate Fallacy (Axelsson), GHOSTS/ATLASv2/HIKARI (sinh nhiễu)
    ├── manual_verification/                  # Phép thử trên container SQL Server 2022, Elasticsearch 8.12.2 (script + output), không phải số đo của lab
    └── customized_goad_light/                # Đối chiếu GOAD-Light gốc: giữ/sửa/bỏ gì (keep.md, discard.md)

```

---

## Trạng thái

| Phần | Nội dung | Trạng thái |
| --- | --- | --- |
| Pháp lý | Tóm tắt Luật 91/2025, NĐ 356/2025, TT 13/2025, QĐ 130 và 4750 (`docs/legal_compliance_2025_2026/`) | Xong |
| 1. Lab và nhiễu nền | Script dựng 3 máy, 205 định danh, CSDL bệnh án, SQL Audit, bộ sinh nhiễu, script khử nhận dạng | Xong phần code |
| 2. Kịch bản và telemetry | 3 kịch bản (bảng ký hiệu ở cuối file), cấu hình Sysmon, LDAP 1644, Winlogbeat replay | Xong phần code |
| 3A. Luật | 12 luật V1–V4, 1 luật endpoint 4104, saved query KQL, Playbook | Xong phần code |
| Thu log và replay | Chạy lab hai seed (`20225135`, `20260002`), nạp `.evtx` vào ELK | Xong cả hai seed và các ca biến thể |
| 3B. Kết quả | Bảng TP/FP, Precision, Detection Rate và biểu đồ | Có số của hai seed (`04_evaluation_and_datasets/seed_1/`, `seed_2/`, tóm tắt ở `docs/METHODOLOGY.md` mục 11) |
| Demo | Luồng demo 15 phút trên Kibana | Chưa làm |

`clinic_200_staff_identities.csv` do `Import-ClinicADUsers.ps1` sinh tại chỗ và nằm trong `.gitignore`.

---

## Tách pha

Quy trình thực nghiệm tách pha thu thập dữ liệu và pha phân tích:

1. **Khi chỉ làm việc với mã nguồn và chạy script tạo biểu đồ Python:**
   ```bash
   cd ~/HUST-DATN-20261-AD-Clinic-Detection
   python3 -m venv .venv && source .venv/bin/activate
   pip install -r requirements.txt
   # Cần metrics_summary.csv và metrics_by_scenario.csv từ pha phân tích (calculate_confusion_matrix.py) trước:
   python3 04_evaluation_and_datasets/notebooks_and_scripts/plot_precision_recall_tradeoff.py \
     --metrics 04_evaluation_and_datasets/seed_1/metrics_summary.csv \
     --by-scenario 04_evaluation_and_datasets/seed_1/metrics_by_scenario.csv \
     --outdir 04_evaluation_and_datasets/seed_1/figures
   ```
   Mỗi seed xuất vào `$SEED/figures` để không ghi đè nhau (`REPLAY_RUNBOOK.md` §6.4).
2. **Khi bật Elastic Stack (SIEM) trên WSL2 để nạp file `.evtx` và demo luật V1–V4:**
   ```bash
   cd ~/HUST-DATN-20261-AD-Clinic-Detection/03_siem_rules_v1_to_v4/elk_docker_wsl2
   docker compose up -d
   ```
3. **Giải phóng toàn bộ RAM (trên Windows PowerShell):**
   ```powershell
   wsl --shutdown
   ```

---

## Tài liệu Tham khảo & Căn cứ Pháp lý

```text
[1] Quốc hội, "Luật Bảo vệ dữ liệu cá nhân," Luật số 91/2025/QH15, Hà Nội, Việt Nam, ngày 26/06/2025, hiệu lực 01/01/2026.
[2] Chính phủ, "Nghị định quy định chi tiết một số điều và biện pháp thi hành Luật Bảo vệ dữ liệu cá nhân," Nghị định số 356/2025/NĐ-CP, Hà Nội, Việt Nam, ngày 31/12/2025.
[3] Bộ Y tế, "Thông tư hướng dẫn triển khai hồ sơ bệnh án điện tử," Thông tư số 13/2025/TT-BYT, Hà Nội, Việt Nam, ngày 06/06/2025, hiệu lực 21/07/2025.
[4] Quốc hội, "Luật Khám bệnh, chữa bệnh," Luật số 15/2023/QH15, Hà Nội, Việt Nam, ngày 09/01/2023, hiệu lực 01/01/2024.
[5] Bộ Y tế, "Quyết định quy định chuẩn và định dạng dữ liệu đầu ra phục vụ việc quản lý, giám định, thanh toán chi phí khám bệnh, chữa bệnh và giải quyết các chế độ liên quan," Quyết định số 130/QĐ-BYT, Hà Nội, Việt Nam, ngày 18/01/2023.
[6] Bộ Y tế, "Quyết định sửa đổi, bổ sung một số điều của Quyết định số 130/QĐ-BYT," Quyết định số 4750/QĐ-BYT, Hà Nội, Việt Nam, ngày 29/12/2023.
[7] Bộ Y tế, "Quyết định sửa đổi, bổ sung Quyết định số 4750/QĐ-BYT," Quyết định số 3176/QĐ-BYT, Hà Nội, Việt Nam, ngày 29/10/2024.
[8] Bộ Y tế, "Quyết định sửa đổi, bổ sung quy định chuẩn dữ liệu khám chữa bệnh (sửa đổi Quyết định số 3176/QĐ-BYT)," Quyết định số 1931/QĐ-BYT, Hà Nội, Việt Nam, ngày 29/06/2026.
[9] Bộ Y tế, "Thông tư quy định thời hạn lưu trữ hồ sơ, tài liệu ngành y tế," Thông tư số 33/2025/TT-BYT, Hà Nội, Việt Nam, ngày 01/07/2025, hiệu lực 01/07/2025.
[10] Chính phủ, "Nghị định quy định xử phạt vi phạm hành chính trong lĩnh vực an ninh mạng và bảo vệ dữ liệu cá nhân," Nghị định số 330/2026/NĐ-CP, Hà Nội, Việt Nam, ngày 19/08/2026.
[11] S. Axelsson, "The Base-Rate Fallacy and the Difficulty of Intrusion Detection," ACM Trans. Inf. Syst. Secur., vol. 3, no. 3, pp. 186-205, 2000, doi: 10.1145/357830.357849.
[12] J. Davis and M. Goadrich, "The Relationship Between Precision-Recall and ROC Curves," in Proc. ICML, 2006, pp. 233-240, doi: 10.1145/1143844.1143874.
[13] T. Saito and M. Rehmsmeier, "The Precision-Recall Plot Is More Informative than the ROC Plot When Evaluating Binary Classifiers on Imbalanced Datasets," PLOS ONE, vol. 10, no. 3, e0118432, 2015, doi: 10.1371/journal.pone.0118432.
[14] R. Sommer and V. Paxson, "Outside the Closed World: On Using Machine Learning for Network Intrusion Detection," in Proc. IEEE Symp. Security and Privacy, 2010, doi: 10.1109/SP.2010.25.
[15] W. U. Hassan et al., "NoDoze: Combatting Threat Alert Fatigue with Automated Provenance Triage," in Proc. NDSS, 2019.
[16] D. Updyke et al., "GHOSTS in the Machine: A Framework for Cyber-Warfare Exercise NPC Simulation," Software Engineering Institute, Carnegie Mellon Univ., Tech. Rep. CMU/SEI-2018-TR-005, 2018, doi: 10.1184/R1/12363029.v1.
[17] A. Riddle, K. Westfall, and A. Bates, "ATLASv2: ATLAS Attack Engagements, Version 2," arXiv:2401.01341, 2024.
[18] A. Ferriyan et al., "Generating Network Intrusion Detection Dataset Based on Real and Encrypted Synthetic Attack Traffic," Applied Sciences, vol. 11, no. 17, art. 7868, 2021, doi: 10.3390/app11177868.
[19] CISA, "#StopRansomware: Healthcare and Public Health Sector (Advisory AA20-302A)," 2020. [Online]. Available: https://www.cisa.gov/stopransomware/healthcare-and-public-health-sector
[20] SigmaHQ, "Sigma Specification." [Online]. Available: https://github.com/SigmaHQ/sigma-specification
[21] Orange Cyberdefense, "Game of Active Directory (GOAD)." [Online]. Available: https://github.com/Orange-Cyberdefense/GOAD
[22] J. Atkinson, "Introducing the Funnel of Fidelity," SpecterOps Blog, Nov. 20, 2019. [Online]. Available: https://specterops.io/blog/2019/11/20/introducing-the-funnel-of-fidelity/
[23] A. Chuvakin, "Can We Have 'Detection as Code'?," Sep. 21, 2020. [Online]. Available: https://securityboulevard.com/2020/09/can-we-have-detection-as-code/
[24] Microsoft, "SQL Server Audit Records," Microsoft Learn. [Online]. Available: https://learn.microsoft.com/en-us/sql/relational-databases/security/auditing/sql-server-audit-records
[25] Microsoft, "Connect to SQL Server When System Administrators Are Locked Out," Microsoft Learn. [Online]. Available: https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/connect-to-sql-server-when-system-administrators-are-locked-out
[26] Microsoft, "Use Event1644Reader.ps1 to Analyze LDAP Query Performance," Microsoft Learn. [Online]. Available: https://learn.microsoft.com/en-us/troubleshoot/windows-server/active-directory/event1644reader-analyze-ldap-query-performance
[27] NetSPI, "SQL Server Detective Control Cheat Sheet," PowerUpSQL Wiki. [Online]. Available: https://github.com/NetSPI/PowerUpSQL/wiki/SQL-Server-Detective-Control-Cheat-Sheet
```

## Thuật ngữ viết tắt nội bộ

Bảng đối chiếu các ký hiệu dùng trong repo.

| Ký hiệu | Nghĩa |
| --- | --- |
| **DR_T / DR_NGOAI_V1** | Detection Rate cho pha thường / pha ngoài V1 (định nghĩa ở `calculate_confusion_matrix.py`). |
| **SCx / Px / Vx** | Kịch bản x / pha x / phiên bản luật x (V1 mặc định → V4 ngữ cảnh). |
| **V1 / V2 / V3 / V4** | Luật mặc định (OOTB) / nới lỏng / ngưỡng cửa sổ trượt / ngữ cảnh phòng khám. |
| **OOTB** | Out-of-the-Box: luật có sẵn, chưa tinh chỉnh. |
| **EP-PS-4104** | Lớp endpoint bổ trợ, luật trên PowerShell Script Block Logging (Event 4104). |
| **1A / 1B / 1C** | Dò SPN: `setspn` mặc định / ADSI chậm, dưới ngưỡng V3 khi nền im / ADSI dồn dập khoảng 80 truy vấn. |
| **2A / 2B / 2C / 2D** | Kerberoast: RC4 `0x17` tới tài khoản legacy / AES `0x12` / một vé AES (chỉ ở đợt biến thể, chấm riêng) / quét nhiều SPN. |
| **P2 / P3 / P4C / P4 / P5** | SQL: leo quyền sysadmin / `xp_cmdshell` / đọc lặp từng hồ sơ dưới `SVC_HIS_Report` / đọc và xóa bệnh án / tắt audit. |
| **pha ngoài V1** | Pha nằm ngoài phạm vi bắt của V1, vì né chữ ký của V1 hoặc vì V1 thiếu log SQL; trong nhóm sau, P4C tách riêng để thử whitelist của V4 (`docs/METHODOLOGY.md` mục 3; cột `phase_recall_ngoai_v1_rate`). |
| **EMR / HIS** | Bệnh án điện tử / phần mềm quản lý phòng khám dùng CSDL bệnh án. |
| **SPN / TGS** | Service Principal Name / vé dịch vụ Kerberos (Event 4769). |
| **ADSI** | Active Directory Service Interfaces, dùng truy vấn LDAP từ PowerShell. |
| **TT13** | Thông tư 13/2025/TT-BYT về bệnh án điện tử. |
| **BVDLCN** | Bảo vệ dữ liệu cá nhân (Luật 91/2025/QH15, Nghị định 356/2025/NĐ-CP). |

Lập luận phương pháp và giới hạn: `docs/METHODOLOGY.md`. Nguồn của từng luật: `docs/PROVENANCE_detection_rules.md`.
