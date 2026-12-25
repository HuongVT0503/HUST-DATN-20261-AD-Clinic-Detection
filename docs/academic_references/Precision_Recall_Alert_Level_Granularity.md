# Precision, Recall, đơn vị đếm ở mức cảnh báo (Alert-Level Granularity)

> Chốt cách định nghĩa và đếm TP/FP/FN xuyên suốt 4 phiên bản luật, giải thích vì sao đếm ở mức cảnh báo chứ không phải mức log thô. Các con số minh họa cụ thể: xem bảng ở Base_Rate_Fallacy_Axelsson2000.md (không chép lại số ở đây).

## 1. Ba đơn vị đếm

| Đơn vị | Đếm cái gì | Dùng cho |
| --- | --- | --- |
| Sự kiện (event) | Từng dòng log khớp điều kiện luật | `precision_event`, chỉ có ở V1, V2, V4 |
| Cảnh báo (alert) | Số cảnh báo sau khi gom nhóm sự kiện theo cửa sổ thời gian | TP, FP, Precision của cả V1–V4 |
| Pha tấn công (phase) | Pha có ít nhất 1 cảnh báo đúng | Trục X của biểu đồ và Detection Rate |

Precision dùng đơn vị cảnh báo vì đây là số việc mà nhân sự IT phòng khám phải xử lý mỗi sáng. Tỉ lệ phát hiện dùng đơn vị pha, không dùng số cảnh báo, để một pha
dài sinh nhiều cảnh báo không được tính là phát hiện tốt hơn. Vì hai chỉ số dùng hai đơn vị khác nhau nên không tính F1 hay F-beta từ chúng.

## 2. Chỉ số và công thức

- TP: số cảnh báo đúng. FP: số cảnh báo nhầm sinh ra từ lưu lượng nghiệp vụ hợp lệ. FN: số pha không có cảnh báo đúng nào. TN: số sự kiện hợp lệ được bỏ qua chính xác.

      Precision              = TP / (TP + FP)                                        (đơn vị cảnh báo, trục Y)
      phase_recall_ngoai_v1  = số pha ngoài V1 bắt được / số pha ngoài V1 đã chạy    (đơn vị pha, trục X)
      DR_T, DR_NGOAI_V1      = số kịch bản có ít nhất 1 pha thường / pha ngoài V1 bắt được / 3   (bảng phụ)
      Giảm FP so với V2 (%)  = (FP_V2 - FP_Vi) / FP_V2 * 100

- Trục X dùng `phase_recall_ngoai_v1` vì Detection Rate theo kịch bản chỉ có 4 mức (0/3 đến 3/3), nhiều phiên bản luật sẽ trùng điểm nhau.
- Không lấy số pha hay số kịch bản làm TP trong Precision, vì khi đó tử số và mẫu số khác đơn vị.
- Danh sách pha ngoài V1, cách gom có dùng nhãn và giới hạn: `docs/METHODOLOGY.md` mục 1, 2, 3, 8.

TN được định nghĩa cho đủ 4 ô của ma trận nhầm lẫn, nhưng không đưa vào công thức Precision/Detection Rate. Lý do nằm ở nghịch lý Base-Rate (xem file Base_Rate_Fallacy): TN trong SOC là con số khổng lồ, nếu đưa vào các độ đo như Accuracy sẽ làm sai lệch hoàn toàn bức tranh, nên vận hành SOC chỉ dùng TP, FP, FN.

## 3. Vì sao dùng mặt phẳng Precision–Recall chứ không dùng ROC

Với dữ liệu cực kỳ mất cân bằng (tấn công hiếm, nền hợp lệ áp đảo), đường ROC dễ gây hiểu nhầm vì FPR được chia cho mẫu số TN khổng lồ. Đường Precision-Recall phản ánh đúng hơn vì Precision dựa trên tỉ lệ TP trong số cảnh báo đẩy ra. Vì vậy 4 phiên bản luật lên cùng mặt phẳng Precision–Recall. Mỗi phiên bản chỉ có một điểm nên biểu đồ là scatter, không phải đường PR. Nguồn:

- J. Davis and M. Goadrich, "The Relationship Between Precision-Recall and ROC Curves", ICML 2006, pp. 233-240. DOI: 10.1145/1143844.1143874. Link PDF: https://www.biostat.wisc.edu/~page/rocpr.pdf
- T. Saito and M. Rehmsmeier, "The Precision-Recall Plot Is More Informative than the ROC Plot When Evaluating Binary Classifiers on Imbalanced Datasets", PLOS ONE 10(3): e0118432, 2015. DOI: 10.1371/journal.pone.0118432. Link: https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0118432

Trong SOC thường ưu tiên Recall hơn Precision (bỏ lọt tấn công nguy hiểm hơn báo thừa), nên khi đọc biểu đồ phải xem số pha bắt được trước, rồi mới so Precision.

## 4. Lý thuyết ma trận nhầm lẫn và bối cảnh SOC

- Confusion Matrix, Precision, Recall: định nghĩa gốc theo tài liệu scikit-learn Model evaluation (https://scikit-learn.org/stable/modules/model_evaluation.html).
- Alert fatigue và lọc cảnh báo: W. U. Hassan et al., "NoDoze: Combatting Threat Alert Fatigue with Automated Provenance Triage", NDSS 2019. Link: https://www.ndss-symposium.org/ndss-paper/nodoze-combatting-threat-alert-fatigue-with-automated-provenance-triage/
- Lọc cảnh báo qua nhiều tầng: J. Atkinson, "Introducing the Funnel of Fidelity", SpecterOps Blog, 20/11/2019. https://specterops.io/blog/2019/11/20/introducing-the-funnel-of-fidelity/
- Quản lý luật phát hiện như mã nguồn: A. Chuvakin, "Can We Have 'Detection as Code'?", 21/09/2020. https://securityboulevard.com/2020/09/can-we-have-detection-as-code/
