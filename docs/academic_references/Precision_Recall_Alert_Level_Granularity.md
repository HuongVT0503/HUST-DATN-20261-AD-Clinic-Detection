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

**Cơ sở lý thuyết.** Ma trận nhầm lẫn 2x2 xếp mỗi quan sát vào đúng một ô, nên cả bốn ô phải dùng chung một đơn vị. Lấy đơn vị là sự kiện log:

| | Luật báo | Luật không báo |
| --- | --- | --- |
| Sự kiện thuộc tấn công | TP | FN |
| Sự kiện hợp lệ | FP | TN |

Từ đó: Precision = TP / (TP + FP), Recall = TP / (TP + FN).

**Chuyển sang thực nghiệm.** Bảng trên không dùng nguyên cho kết quả của đồ án vì hai lý do. Người vận hành SIEM xử lý cảnh báo đã gom chứ không xử lý từng sự kiện, và một pha tấn công chỉ cần một cảnh báo đúng là đã
bị phát hiện. Sự kiện hợp lệ lại chiếm gần hết log (base-rate) nên TN lấn át mọi chỉ số có dùng nó. Vì vậy phần thực nghiệm dùng bộ chỉ số đa mức: Precision ở mức cảnh báo, tỉ lệ phát hiện ở mức pha và kịch bản.
Bảng kết quả **không phải ma trận 2x2**:

- TP: số cảnh báo đúng. FP: số cảnh báo nhầm từ nghiệp vụ hợp lệ. Hai số này cùng đơn vị cảnh báo, dùng cho Precision.
- Pha bỏ lọt: số pha đã chạy mà không có cảnh báo đúng nào. Số này không cộng với TP ở trên.
- TN không đếm: với luật SIEM, "sự kiện hợp lệ được bỏ qua" gần bằng toàn bộ log nên Accuracy luôn sát 100% và không nói lên gì (`Base_Rate_Fallacy_Axelsson2000.md`).

      Precision              = TP / (TP + FP)                                        (đơn vị cảnh báo, trục Y)
      phase_recall_ngoai_v1  = số pha ngoài V1 bắt được / số pha ngoài V1 đã chạy    (đơn vị pha, trục X)
      DR_T, DR_NGOAI_V1      = số kịch bản có ít nhất 1 pha thường / pha ngoài V1 bắt được / 3   (bảng phụ)
      Giảm FP so với V2 (%)  = (FP_V2 - FP_Vi) / FP_V2 * 100

- Trục X dùng `phase_recall_ngoai_v1` vì Detection Rate theo kịch bản chỉ có 4 mức (0/3 đến 3/3), nhiều phiên bản luật sẽ trùng điểm nhau.
- Không lấy số pha hay số kịch bản làm TP trong Precision, vì khi đó tử số và mẫu số khác đơn vị.
- Danh sách pha ngoài V1, cách gom có dùng nhãn và giới hạn: `docs/METHODOLOGY.md` mục 1, 2, 3, 8.

Tên `calculate_confusion_matrix.py` lấy theo khái niệm gốc; đầu ra của script là bảng chỉ số ở trên.

## 3. Vì sao dùng mặt phẳng Precision–Recall chứ không dùng ROC

Với dữ liệu cực kỳ mất cân bằng (tấn công hiếm, nền hợp lệ áp đảo), đường ROC dễ gây hiểu nhầm vì FPR được chia cho mẫu số TN rất lớn. Đường Precision-Recall phản ánh đúng hơn vì Precision dựa trên tỉ lệ TP trong số cảnh báo đẩy ra. Vì vậy 4 phiên bản luật lên cùng mặt phẳng Precision–Recall. Mỗi phiên bản chỉ có một điểm nên biểu đồ là scatter, không phải đường PR. Nguồn:

- J. Davis and M. Goadrich, "The Relationship Between Precision-Recall and ROC Curves", ICML 2006, pp. 233-240. DOI: 10.1145/1143844.1143874. Link PDF: https://www.biostat.wisc.edu/~page/rocpr.pdf
- T. Saito and M. Rehmsmeier, "The Precision-Recall Plot Is More Informative than the ROC Plot When Evaluating Binary Classifiers on Imbalanced Datasets", PLOS ONE 10(3): e0118432, 2015. DOI: 10.1371/journal.pone.0118432. Link: https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0118432

Trong SOC thường ưu tiên Recall hơn Precision (bỏ lọt tấn công nguy hiểm hơn báo thừa), nên khi đọc biểu đồ phải xem số pha bắt được trước, rồi mới so Precision.

## 4. Nguồn định nghĩa và bối cảnh SOC

- Confusion Matrix, Precision, Recall: định nghĩa gốc theo tài liệu scikit-learn Model evaluation (https://scikit-learn.org/stable/modules/model_evaluation.html).
- Alert fatigue và lọc cảnh báo: W. U. Hassan et al., "NoDoze: Combatting Threat Alert Fatigue with Automated Provenance Triage", NDSS 2019. Link: https://www.ndss-symposium.org/ndss-paper/nodoze-combatting-threat-alert-fatigue-with-automated-provenance-triage/
- Lọc cảnh báo qua nhiều tầng: J. Atkinson, "Introducing the Funnel of Fidelity", SpecterOps Blog, 20/11/2019. https://specterops.io/blog/2019/11/20/introducing-the-funnel-of-fidelity/
- Quản lý luật phát hiện như mã nguồn: A. Chuvakin, "Can We Have 'Detection as Code'?", 21/09/2020. https://securityboulevard.com/2020/09/can-we-have-detection-as-code/
