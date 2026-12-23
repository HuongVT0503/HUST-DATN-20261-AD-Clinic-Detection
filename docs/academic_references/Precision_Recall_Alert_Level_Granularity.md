# Precision, Recall, đơn vị đếm ở mức cảnh báo (Alert-Level Granularity)

> Chốt cách định nghĩa và đếm TP/FP/FN xuyên suốt 4 phiên bản luật, giải thích vì sao đếm ở mức cảnh báo chứ không phải mức log thô. Các con số minh họa cụ thể: xem bảng ở Base_Rate_Fallacy_Axelsson1999.md (không chép lại số ở đây).

## 1. Hai mức đếm: event-level và alert-level

Khi đánh giá trên một tập log lớn (tổng số sự kiện thật sẽ điền sau khi chạy replay, không ghi số ước lượng trước), có hai cách đếm:

- Event-level: đếm từng dòng log khớp điều kiện.
- Alert-level (gộp nhóm): đếm số cảnh báo đẩy lên dashboard sau khi SIEM đã gom nhóm sự kiện theo cửa sổ thời gian (event aggregation).

Trong đồ án này tôi chuẩn hóa theo alert-level cho cả V1 đến V4, vì đây là con số mà nhân sự IT phòng khám thật sự phải xử lý mỗi sáng. Đây là lựa chọn có chủ đích, không phải mặc định.
[Trong quyển phải chú thích: "TP, FP đếm theo số lượng cảnh báo (alerts); tỉ lệ phát hiện đếm theo kịch bản".]

## 2. Hai chỉ số và công thức

- Mức cảnh báo: TP = số cảnh báo đúng, FP = số cảnh báo nhầm sinh ra từ lưu lượng nghiệp vụ hợp lệ.
- Mức kịch bản: Detection Rate (DR) = số kịch bản có ít nhất 1 cảnh báo đúng / tổng số kịch bản (3). Tách DR_T (bản thường) và DR_LT (bản lẩn tránh).
- TN: số sự kiện hợp lệ được bỏ qua chính xác.

Công thức:

    Precision      = TP / (TP + FP)
    Detection Rate = số kịch bản phát hiện được / 3
    Giam FP so voi V2 (%) = (FP_V2 - FP_Vi) / FP_V2 * 100

Không lấy số kịch bản làm TP trong Precision: tử số đếm kịch bản còn mẫu số đếm cảnh báo là trộn 2 đơn vị.

TN được định nghĩa cho đủ 4 ô của ma trận nhầm lẫn, nhưng không đưa vào công thức Precision/Detection Rate. Lý do nằm ở nghịch lý Base-Rate (xem file Base_Rate_Fallacy): TN trong SOC là con số khổng lồ, nếu đưa vào các độ đo như Accuracy sẽ làm sai lệch hoàn toàn bức tranh, nên vận hành SOC chỉ dùng TP, FP, FN.

## 3. Vì sao dùng PR curve chứ không ROC

Với dữ liệu cực kì mất cân bằng (tấn công hiếm, nền hợp lệ áp đảo), đường ROC dễ gây hiểu nhầm vì FPR được chia cho mẫu số TN khổng lồ. Đường Precision-Recall phản ánh đúng hơn vì Precision dựa trên tỉ lệ TP trong số cảnh báo đẩy ra. Đây là lý do tôi trình bày sự dịch chuyển V1 đến V4 trên không gian PR. Source:

- J. Davis and M. Goadrich, "The Relationship Between Precision-Recall and ROC Curves", ICML 2006, pp. 233-240. DOI: 10.1145/1143844.1143874. Link PDF: https://www.biostat.wisc.edu/~page/rocpr.pdf
- T. Saito and M. Rehmsmeier, "The Precision-Recall Plot Is More Informative than the ROC Plot When Evaluating Binary Classifiers on Imbalanced Datasets", PLOS ONE 10(3): e0118432, 2015. DOI: 10.1371/journal.pone.0118432. Link: https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0118432

[trong SOC thường ưu tiên Recall hơn Precision (bỏ lọt tấn công nguy hiểm hơn báo thừa), nên có thể cân nhắc F-beta với beta > 1 thay vì F1 khi tổng hợp. Note khi có số thật.]

## 4. lý thuyết ma trận nhầm lẫn và bối cảnh SOC

- Confusion Matrix, Precision, Recall: bất kỳ giáo trình học máy nào, hoặc tài liệu scikit-learn (https://scikit-learn.org/stable/modules/model_evaluation.html) đủ để trích định nghĩa gốc.
- Alert fatigue và lọc cảnh báo: W. U. Hassan et al., "NoDoze: Combatting Threat Alert Fatigue with Automated Provenance Triage", NDSS 2019. Link: https://www.ndss-symposium.org/ndss-paper/nodoze-combatting-threat-alert-fatigue-with-automated-provenance-triage/
- Góc Detection Engineering thực tiễn: SpecterOps "Funnel of Fidelity" (Jared Atkinson) và blog Anton Chuvakin về "Detection as Code" và đo lường SOC metrics.
