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
* **Không phát hiện tấn công lẩn tránh (Evasion):** Các bộ luật giám sát mặc định (Out-of-the-Box) thường chỉ tìm chữ ký công cụ tĩnh. Kẻ tấn công qua mặt các luật này bằng cách dò quét qua ADSI thay cho công cụ có chữ ký, hoặc xin vé Kerberos mã hóa AES256 (0x12) thay cho RC4 (0x17) mà luật mặc định tìm.
* **Thiếu log ở tầng CSDL:** Luật mặc định trong đồ án không đọc log SQL Server. Khi kẻ tấn công dùng lệnh SQL thông thường để đọc hoặc xóa bệnh án thì không cần lẩn tránh cũng không bị phát hiện. Đây là khoảng trống về nguồn log, khác với lẩn tránh chữ ký ở trên.
* **Quá tải cảnh báo giả (Alert Fatigue):** Khi nhân sự IT nới lỏng điều kiện bắt của luật giám sát để phát hiện các hành vi nói trên một cách thô sơ, hệ thống sẽ bắt nhầm các hoạt động hợp lệ (phần mềm HIS tự động xin vé Kerberos, truy vấn LDAP và đọc bệnh án để xuất tệp XML bảo hiểm y tế, giám sát SQL định kỳ, IT rà soát tài khoản...). Chính những nhân sự IT đó sẽ phải xử lý rất nhiều cảnh báo giả, làm giảm khả năng rà soát, có thể dẫn đến bỏ sót các cuộc tấn công thật sự.

### 2. Giải pháp của Đồ án
Đồ án thiết kế và kiểm chứng có kiểm soát (proof-of-concept) các cơ chế luật phát hiện. Câu hỏi chính là đánh đổi giữa **khả năng phát hiện các pha mà luật mặc định bỏ lọt (Detection Rate, tỉ lệ pha bắt được)** và **độ chính xác của cảnh báo (Precision)**.

**Cách làm**
- Kiểm thử tất định (Deterministic Log Replay) trên tập nhật ký tĩnh `.evtx`.
- So sánh 4 mô hình luật, mỗi mô hình đo riêng: **V1** (mặc định), **V2** (nới lỏng), **V3** (ngưỡng tần suất), **V4** (ngữ cảnh).
- Giám sát cả Active Directory và SQL Server. Mỗi tầng có luật riêng, việc đối chiếu hai tầng làm thủ công theo Playbook.
- Đóng góp chính là khung đo định lượng đánh đổi Precision và tỉ lệ pha bắt được giữa bốn cách viết luật trên cùng một tập log, kèm bộ luật ngữ cảnh V4 và danh sách điểm mù của nó, ở mức proof-of-concept.
- Mục tiêu vận hành: nhân sự IT phòng khám rà soát hết cảnh báo trong khoảng 30 phút đầu giờ.

**Giới hạn**
- Đánh giá offline trên log replay. V3 chạy bằng script Python, chưa phải luật trên ELK; không có luật tương quan tự động AD–SQL.
- Ngưỡng LDAP 1644 = 1 chỉ dùng được trong lab, nên SC1-V4 không chạy thường trực ở phòng khám thật.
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
|  [ 3 kịch bản tấn công (chạy trên WS01/SRV02) ] [ Thu thập & khử nhận dạng nhật ký ]      |
|  1. ADSI: 1A loud, 1B chậm, 1C burst     ====>  + Windows Security (4624, 4625, 4769)|
|  2. Kerberoast: 2A RC4, 2B AES, 2C 1 vé,        + Directory Service (1644) & Sysmon  |
|     2D sweep nhiều SPN                          + SQL Server Audit (33205, 15457)    |
|  3. SQL: P2 leo quyền, P3 xp_cmdshell,          + PowerShell 4104 (WS01)             |
|     P4C đọc lặp, P4 đọc/xóa, P5 tắt audit       + Khử nhận dạng (Luật BVDLCN 2025)   |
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
|  • V1 (Mặc định) : Chỉ bắt chữ ký        ====>  + Tính Confusion Matrix (TP, FP, FN) |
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
> mạnh (>=16GB RAM)**, không phải luồng chính. AD được dựng mới chứ không deploy nguyên GOAD-Light rồi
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
│   ├── telemetry_configs/                    # Cấu hình Sysmon, Registry bật LDAP 1644 và Winlogbeat replay
│   ├── scenario_01_adsi_slow_recon/          # Kịch bản 1: setspn mặc định (tùy chọn SharpHound) vs Dò quét chậm qua ADSI
│   ├── scenario_02_kerberoast_opsec/         # Kịch bản 2: Kerberoasting vé RC4 0x17 (tài khoản legacy chỉ-RC4) vs OpSec AES256 (0x12)
│   └── scenario_03_his_db_tampering/         # Kịch bản 3: Chiếm quyền SVC đọc/xóa bệnh án, bật xp_cmdshell, tắt Audit
│
├── 03_siem_rules_v1_to_v4/                   # [PHẦN 3A] SIEM Offline & Bộ luật Sigma/KQL từ V1 đến V4 & Playbook
│   ├── elk_docker_wsl2/                      # Docker Compose ELK Single-node
│   ├── v1_default_ootb/                      # Luật V1: Mặc định (Out-of-the-Box) dựa trên chữ ký tĩnh
│   ├── v2_widened_evasion/                   # Luật V2: Nới lỏng điều kiện để bắt kỹ thuật lẩn tránh
│   ├── v3_threshold_sliding_window/          # Luật V3: Tinh chỉnh ngưỡng thời gian (Sliding Window) & tần suất
│   ├── v4_contextual_clinic_tuned/           # Luật V4: Tối ưu ngữ cảnh y tế & ràng buộc bảo vệ bệnh án
│   ├── endpoint_powershell_4104/             # Lớp endpoint bổ trợ: luật 4104 (PowerShell Script Block) cho recon/kerberoast in-process
│   ├── _upstream_reference/                  # Bản gốc 4 luật kế thừa (SigmaHQ/Splunk) + NOTICE, phục vụ đối chiếu & attribution
│   ├── kql_queries/                          # Các saved query KQL đóng gói sẵn (.ndjson) để import vào Kibana
│   └── tuning_playbook/                      # Hướng dẫn vận hành & kiểm tra cảnh báo 30 phút đầu giờ cho IT phòng khám
│
├── 04_evaluation_and_datasets/               # [PHẦN 3B] Tập dữ liệu .evtx chuẩn & công cụ đo lường thực nghiệm
│   ├── evtx_master_datasets/                 # Các tệp log mẫu (.evtx) đã gán nhãn thời gian và khử nhận dạng (phân phối qua GitHub Release, xem README_DATASET_MANIFEST.md)
│   ├── seed_1/, seed_2/                      # Dữ liệu từng lần thu: ground truth, alerts_exported_csv/, metrics (tạo khi replay)
│   ├── notebooks_and_scripts/                # Script Python tính Confusion Matrix & vẽ đồ thị Precision–Recall mức pha
│   └── figures/                              # Ảnh chọn từ $SEED/figures (tạo khi replay)
│
└── docs/                                     # Tài liệu căn cứ pháp lý (2025-2026), trích dẫn học thuật & Playbook
    ├── legal_compliance_2025_2026/           # Tóm tắt yêu cầu kỹ thuật từ luật BVDLCN 2025, NĐ 356, TT 13/2025/TT-BYT
    ├── academic_references/                  # Cơ sở lý thuyết: Base-Rate Fallacy (Axelsson), GHOSTS/ATLASv2/HIKARI (sinh nhiễu)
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
| Thu log và replay | Chạy lab hai seed, nạp `.evtx` vào ELK | Chưa làm |
| 3B. Kết quả | Bảng TP/FP, Precision, Detection Rate và biểu đồ | Script xong, chưa có số |
| Demo | Luồng demo 15 phút trên Kibana | Chưa làm |

`clinic_200_staff_identities.csv` do `Import-ClinicADUsers.ps1` sinh tại chỗ và nằm trong `.gitignore`.

---

## Tách pha

Quy trình thực nghiệm tách pha thu thập dữ liệu và pha phân tích:

1. **Khi chỉ làm việc với mã nguồn và chạy script tạo biểu đồ Python:**
   ```bash
   cd ~/HUST-DATN-20261-AD-Clinic-Detection
   python3 -m venv .venv && source .venv/bin/activate
   pip install pandas matplotlib
   # Cần metrics_summary.csv từ pha phân tích (calculate_confusion_matrix.py) trước; trỏ --metrics tới đúng file:
   python3 04_evaluation_and_datasets/notebooks_and_scripts/plot_precision_recall_tradeoff.py \
     --metrics 04_evaluation_and_datasets/seed_1/metrics_summary.csv \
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

1. **Quốc hội (2025)**, *Luật Bảo vệ dữ liệu cá nhân số 91/2025/QH15*, thông qua ngày 26/06/2025, có hiệu lực từ ngày 01/01/2026.
2. **Chính phủ (2025)**, *Nghị định số 356/2025/NĐ-CP quy định chi tiết một số điều và biện pháp thi hành Luật Bảo vệ dữ liệu cá nhân*, ban hành ngày 31/12/2025.
3. **Bộ Y tế (2025)**, *Thông tư số 13/2025/TT-BYT hướng dẫn triển khai hồ sơ bệnh án điện tử*, ban hành ngày 06/06/2025 (Quy định lộ trình hoàn thành triển khai bệnh án điện tử chậm nhất ngày 31/12/2026).
4. **Quốc hội (2023)**, *Luật Khám bệnh, chữa bệnh số 15/2023/QH15*, thông qua ngày 09/01/2023, có hiệu lực từ ngày 01/01/2024.
5. **Bộ Y tế (2023)**, *Quyết định số 130/QĐ-BYT và Quyết định số 4750/QĐ-BYT quy định chuẩn và định dạng dữ liệu đầu ra (XML) phục vụ quản lý, giám định và thanh toán chi phí khám chữa bệnh BHYT*.
6. **Bộ Y tế (2024, 2026)**, *Quyết định số 3176/QĐ-BYT* ngày 29/10/2024 (sửa đổi Quyết định 4750) và *Quyết định số 1931/QĐ-BYT* ngày 29/06/2026 (sửa đổi Quyết định 3176).
7. **Bộ Y tế (2025)**, *Thông tư số 33/2025/TT-BYT quy định thời hạn lưu trữ hồ sơ, tài liệu ngành y tế*, ban hành và có hiệu lực ngày 01/07/2025.
8. **Chính phủ (2026)**, *Nghị định số 330/2026/NĐ-CP quy định xử phạt vi phạm hành chính trong lĩnh vực an ninh mạng và bảo vệ dữ liệu cá nhân*, ngày 19/08/2026.
9. **Axelsson, S. (2000)**, *"The Base-Rate Fallacy and the Difficulty of Intrusion Detection"*, ACM Transactions on Information and System Security (TISSEC), vol. 3, no. 3, pp. 186–205, 2000 (bản hội nghị: ACM CCS 1999).
10. **SigmaHQ**, *Sigma Specification*. https://github.com/SigmaHQ/sigma-specification
11. **Orange Cyberdefense**, *Game of Active Directory (GOAD)*. https://github.com/Orange-Cyberdefense/GOAD
12. **Updyke, D. et al. (2018)**, *"GHOSTS in the Machine: A Framework for Cyber-Warfare Exercise NPC Simulation"*, Technical Report CMU/SEI-2018-TR-005, Software Engineering Institute, Carnegie Mellon University. DOI 10.1184/R1/12363029.v1 (cơ sở phương pháp luận cho bộ sinh nhiễu).
13. **Riddle, A., Westfall, K., Bates, A. (2024)**, *"ATLASv2: ATLAS Attack Engagements, Version 2"*, arXiv:2401.01341 (dataset benign + attack gán nhãn theo thời gian).
14. **Ferriyan, A. et al. (2021)**, *"Generating Network Intrusion Detection Dataset Based on Real and Encrypted Synthetic Attack Traffic"*, Applied Sciences, 11(17), 7868. DOI 10.3390/app11177868.
15. **CISA (2020)**, *#StopRansomware: Healthcare and Public Health (HPH) Sector* (Advisory AA20-302A). https://www.cisa.gov/stopransomware/healthcare-and-public-health-sector
16. **Davis, J., Goadrich, M. (2006)**, *"The Relationship Between Precision-Recall and ROC Curves"*, ICML 2006, pp. 233–240. DOI 10.1145/1143844.1143874.
17. **Saito, T., Rehmsmeier, M. (2015)**, *"The Precision-Recall Plot Is More Informative than the ROC Plot When Evaluating Binary Classifiers on Imbalanced Datasets"*, PLOS ONE 10(3): e0118432. DOI 10.1371/journal.pone.0118432.
18. **Sommer, R., Paxson, V. (2010)**, *"Outside the Closed World: On Using Machine Learning for Network Intrusion Detection"*, IEEE Symposium on Security and Privacy. DOI 10.1109/SP.2010.25.
19. **Hassan, W. U. et al. (2019)**, *"NoDoze: Combatting Threat Alert Fatigue with Automated Provenance Triage"*, NDSS 2019.
20. **Atkinson, J. (2019)**, *"Introducing the Funnel of Fidelity"*, SpecterOps Blog, 20/11/2019. https://specterops.io/blog/2019/11/20/introducing-the-funnel-of-fidelity/
21. **Chuvakin, A. (2020)**, *"Can We Have 'Detection as Code'?"*, 21/09/2020. https://securityboulevard.com/2020/09/can-we-have-detection-as-code/

## Thuật ngữ viết tắt nội bộ

Bảng đối chiếu các ký hiệu dùng trong repo.

| Ký hiệu | Nghĩa |
| --- | --- |
| **DR_T / DR_NGOAI_V1** | Detection Rate cho pha thường / pha ngoài V1 (định nghĩa ở `calculate_confusion_matrix.py`). |
| **SCx / Px / Vx** | Kịch bản x / pha x / phiên bản luật x (V1 mặc định → V4 ngữ cảnh). |
| **V1 / V2 / V3 / V4** | Luật mặc định (OOTB) / nới lỏng / ngưỡng cửa sổ trượt / ngữ cảnh phòng khám. |
| **OOTB** | Out-of-the-Box: luật có sẵn, chưa tinh chỉnh. |
| **EP-PS-4104** | Lớp endpoint bổ trợ, luật trên PowerShell Script Block Logging (Event 4104). |
| **1A / 1B / 1C** | Dò SPN: `setspn` mặc định / ADSI chậm dưới ngưỡng V3 / ADSI dồn dập khoảng 80 truy vấn. |
| **2A / 2B / 2C / 2D** | Kerberoast: RC4 `0x17` tới tài khoản legacy / AES `0x12` / một vé AES (chỉ ở đợt biến thể, chấm riêng) / quét nhiều SPN. |
| **P2 / P3 / P4C / P4 / P5** | SQL: leo quyền sysadmin / `xp_cmdshell` / đọc lặp từng hồ sơ dưới `SVC_HIS_Report` / đọc và xóa bệnh án / tắt audit. |
| **pha ngoài V1** | Pha nằm ngoài phạm vi bắt của V1, vì né chữ ký của V1 hoặc vì V1 thiếu log SQL; trong nhóm sau, P4C tách riêng để thử whitelist của V4 (`docs/METHODOLOGY.md` mục 3; cột `phase_recall_ngoai_v1_rate`). |
| **EMR / HIS** | Bệnh án điện tử / phần mềm quản lý phòng khám dùng CSDL bệnh án. |
| **SPN / TGS** | Service Principal Name / vé dịch vụ Kerberos (Event 4769). |
| **ADSI** | Active Directory Service Interfaces, dùng truy vấn LDAP từ PowerShell. |
| **TT13** | Thông tư 13/2025/TT-BYT về bệnh án điện tử. |
| **BVDLCN** | Bảo vệ dữ liệu cá nhân (Luật 91/2025/QH15, Nghị định 356/2025/NĐ-CP). |

Lập luận phương pháp và giới hạn: `docs/METHODOLOGY.md`. Nguồn của từng luật: `docs/PROVENANCE_detection_rules.md`.
