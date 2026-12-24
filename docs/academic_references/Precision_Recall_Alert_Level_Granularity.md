# Precision, Recall, đơn vị đếm ở mức cảnh báo (Alert-Level Granularity)

> Chốt cách định nghĩa và đếm TP/FP/FN xuyên suốt 4 phiên bản luật, giải thích vì sao đếm ở mức cảnh báo chứ không phải mức log thô. Các con số minh họa cụ thể: xem bảng ở Base_Rate_Fallacy_Axelsson2000.md (không chép lại số ở đây).

## 1. Hai mức đếm: event-level và alert-level

Khi đánh giá trên một tập log lớn (tổng số sự kiện thật sẽ điền sau khi chạy replay, không ghi số ước lượng trước), có hai cách đếm:

- Event-level: đếm từng dòng log khớp điều kiện.
- Alert-level (gộp nhóm): đếm số cảnh báo đẩy lên dashboard sau khi SIEM đã gom nhóm sự kiện theo cửa sổ thời gian (event aggregation).

Đồ án chuẩn hóa theo alert-level cho cả V1 đến V4, vì đây là con số mà nhân sự IT phòng khám thật sự phải xử lý mỗi sáng. Đây là lựa chọn có chủ đích, không phải mặc định: TP, FP đếm theo số lượng cảnh báo (alerts), còn tỉ lệ phát hiện đếm theo kịch bản.

## 2. Hai chỉ số và công thức

- Mức cảnh báo: TP = số cảnh báo đúng, FP = số cảnh báo nhầm sinh ra từ lưu lượng nghiệp vụ hợp lệ.
- Mức kịch bản: Detection Rate (DR) = số kịch bản có ít nhất 1 cảnh báo đúng / tổng số kịch bản (3). Tách DR_T (bản thường) và DR_NGOAI_V1 (pha ngoài phạm vi bắt của V1).
- TN: số sự kiện hợp lệ được bỏ qua chính xác.

Công thức:

    Precision      = TP / (TP + FP)
    Detection Rate = số kịch bản phát hiện được / 3
    Giảm FP so với V2 (%) = (FP_V2 - FP_Vi) / FP_V2 * 100

Không lấy số kịch bản làm TP trong Precision: tử số đếm kịch bản còn mẫu số đếm cảnh báo là trộn 2 đơn vị.

Bổ sung khi chấm: trục X của biểu đồ là `phase_recall_ngoai_v1_rate` (tỷ lệ pha ngoài phạm vi bắt của V1 mà luật bắt được) thay cho DR mức kịch bản, và có thêm
số event-level (`precision_event`) cho V1/V2/V4. Quy ước chi tiết, cách gom có dùng nhãn và giới hạn: `docs/METHODOLOGY.md` mục 1, 2, 8.

TN được định nghĩa cho đủ 4 ô của ma trận nhầm lẫn, nhưng không đưa vào công thức Precision/Detection Rate. Lý do nằm ở nghịch lý Base-Rate (xem file Base_Rate_Fallacy): TN trong SOC là con số khổng lồ, nếu đưa vào các độ đo như Accuracy sẽ làm sai lệch hoàn toàn bức tranh, nên vận hành SOC chỉ dùng TP, FP, FN.

## 3. Vì sao dùng mặt phẳng Precision–Recall chứ không dùng ROC

Với dữ liệu cực kỳ mất cân bằng (tấn công hiếm, nền hợp lệ áp đảo), đường ROC dễ gây hiểu nhầm vì FPR được chia cho mẫu số TN khổng lồ. Đường Precision-Recall phản ánh đúng hơn vì Precision dựa trên tỉ lệ TP trong số cảnh báo đẩy ra. Vì vậy 4 phiên bản luật lên cùng mặt phẳng Precision–Recall. Mỗi phiên bản chỉ có một điểm nên biểu đồ là scatter, không phải đường PR. Nguồn:

- J. Davis and M. Goadrich, "The Relationship Between Precision-Recall and ROC Curves", ICML 2006, pp. 233-240. DOI: 10.1145/1143844.1143874. Link PDF: https://www.biostat.wisc.edu/~page/rocpr.pdf
- T. Saito and M. Rehmsmeier, "The Precision-Recall Plot Is More Informative than the ROC Plot When Evaluating Binary Classifiers on Imbalanced Datasets", PLOS ONE 10(3): e0118432, 2015. DOI: 10.1371/journal.pone.0118432. Link: https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0118432

Trong SOC thường ưu tiên Recall hơn Precision (bỏ lọt tấn công nguy hiểm hơn báo thừa), nên khi tổng hợp có thể cân nhắc F-beta với beta > 1 thay vì F1.

## 4. Lý thuyết ma trận nhầm lẫn và bối cảnh SOC

- Confusion Matrix, Precision, Recall: định nghĩa gốc theo tài liệu scikit-learn Model evaluation (https://scikit-learn.org/stable/modules/model_evaluation.html).
- Alert fatigue và lọc cảnh báo: W. U. Hassan et al., "NoDoze: Combatting Threat Alert Fatigue with Automated Provenance Triage", NDSS 2019. Link: https://www.ndss-symposium.org/ndss-paper/nodoze-combatting-threat-alert-fatigue-with-automated-provenance-triage/
- Lọc cảnh báo qua nhiều tầng: J. Atkinson, "Introducing the Funnel of Fidelity", SpecterOps Blog, 20/11/2019. https://specterops.io/blog/2019/11/20/introducing-the-funnel-of-fidelity/
- Quản lý luật phát hiện như mã nguồn: A. Chuvakin, "Can We Have 'Detection as Code'?", 21/09/2020. https://securityboulevard.com/2020/09/can-we-have-detection-as-code/
