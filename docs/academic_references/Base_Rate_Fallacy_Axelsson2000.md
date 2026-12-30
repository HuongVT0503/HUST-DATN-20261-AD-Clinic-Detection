# Base-Rate Fallacy và bài toán báo động giả trong phát hiện xâm nhập

> Phần nền lý thuyết cho lập luận "tại sao phải tinh chỉnh luật cho chặt thay vì cứ nới rộng để bắt cho hết".
> Bảng ở mục 4 là số của seed_1 và seed_2.

## 1. Nguồn gốc và cách trích dẫn

Có hai bản của cùng một công trình, hay bị trích nhầm năm:

- Bản hội nghị (1999): S. Axelsson, "The Base-Rate Fallacy and its Implications for the Difficulty of Intrusion Detection", Proc. 6th ACM Conf. on Computer and Communications Security (CCS '99), 1999, pp. 1-7.
- Bản tạp chí mở rộng (2000): S. Axelsson, "The Base-Rate Fallacy and the Difficulty of Intrusion Detection", ACM Transactions on Information and System Security (TISSEC), vol. 3, no. 3, 2000, pp. 186-205. DOI: 10.1145/357830.357849.

Đồ án trích bản TISSEC 2000 vì nó đầy đủ và có DOI.

Link đọc:
- Bản tạp chí: https://doi.org/10.1145/357830.357849
- Một bản PDF công khai: https://www.profsandhu.com/cs6393_s20/p186-axelsson.pdf

## 2. Ý chính của Axelsson

Axelsson chỉ ra rằng với một hệ phát hiện xâm nhập, yếu tố quyết định tính khả dụng không phải là tỉ lệ bắt trúng (detection rate) mà là tỉ lệ báo động giả (false alarm rate).
Lý do nằm ở định lý Bayes: trong một hệ thống thực, số sự kiện hợp lệ áp đảo hoàn toàn số sự kiện tấn công, nên xác suất một cảnh báo thực sự là tấn công, tức P(tấn công | cảnh báo), bị kéo xuống rất thấp ngay cả khi luật có độ nhạy cao.

Kết quả đáng nhớ: Axelsson lập luận rằng để P(tấn công | cảnh báo) đạt mức chấp nhận được, tỉ lệ báo động giả phải xuống cỡ 1/100000 hoặc thấp hơn. Đây chính là "base-rate fallacy": con người có xu hướng bỏ qua tỉ lệ nền (base rate) khi ước lượng xác suất.

## 3. Áp vào môi trường phòng khám

Trong phòng khám ~200 nhân sự, lưu lượng hợp lệ B (bác sĩ đăng nhập đổi ca, HIS đồng bộ XML BHYT, tra cứu bệnh án) chiếm gần như toàn bộ tập log, còn sự kiện tấn công I rất hiếm.

Gọi:
- P(I) là tỉ lệ nền của hành vi tấn công trong tổng log.
- P(A|I) = Recall: xác suất sinh cảnh báo khi có tấn công.
- P(A|không I) = FPR: xác suất báo nhầm trên một sự kiện hợp lệ.

Theo Bayes, độ chính xác của cảnh báo đẩy lên màn hình SOC chính là Precision:

    Precision = P(I | A)
              = [ P(I) * P(A|I) ] / [ P(I) * P(A|I) + P(không I) * P(A|không I) ]
              = TP / (TP + FP)

Điểm mấu chốt: vì P(không I) rất lớn, chỉ cần FPR nhỉnh lên một chút là FP sẽ áp đảo TP, khiến Precision rất thấp. Đó là lý do nới luật để tăng Recall gần như luôn phải trả giá bằng Precision.

## 4. Bảng kết quả hai seed
Số lấy từ `metrics_summary.csv` trong `04_evaluation_and_datasets/seed_1/` và `seed_2/`, sau khi replay .evtx qua từng phiên bản luật.

Ký hiệu khớp với cột của `calculate_confusion_matrix.py` (không tự chế số):
- N: tổng số sự kiện của các kênh có luật đọc (mẫu số base-rate, `docs/METHODOLOGY.md` mục 1).
- TP, FP: số cảnh báo đúng / nhầm ở mức alert-level; `TP_events`, `FP_events`: mức sự kiện (chỉ V1/V2/V4).
- precision = TP / (TP + FP). `FP_known`, `precision_excl_known`: FP của `SVC_Monitoring` và Precision sau khi bỏ nó, báo song song (`docs/METHODOLOGY.md` mục 5).
- `DR_T`, `DR_NGOAI_V1`: Detection Rate theo kịch bản cho pha thường / pha ngoài V1 (`docs/METHODOLOGY.md` mục 3).
- `phase_recall_ngoai_v1_rate`: số pha ngoài V1 bắt được / tổng pha ngoài V1 có chạy (trục X của biểu đồ).
- GiamFP = (FP_V2 - FP_Vi) / FP_V2 * 100%: phần trăm FP giảm so với V2.

**seed_1** (N = 5058)

| Phiên bản | TP | FP | FP_events | precision | FP_known | precision_excl_known | DR_T / DR_NGOAI_V1 | phase_recall_ngoai_v1 | Kỳ vọng định tính |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| V1 mặc định | 3 | 0 | 0 | 1,0000 | 0 | 1,0000 | 3/3, 0/3 | 0/8 | Bắt bản thường, bỏ lọt pha ngoài V1 |
| V2 nới lỏng | 12 | 104 | 2906 | 0,1034 | 1 | 0,1043 | 3/3, 3/3 | 8/8 | DR cao, FP cao nhất (nhiều cảnh báo nhất) |
| V3 ngưỡng   | 3 | 0 | (không có) | 1,0000 | 0 | 1,0000 | 0/3, 3/3 | 3/8 | FP giảm nhờ ngưỡng / cửa sổ trượt |
| V4 ngữ cảnh | 10 | 7 | 32 | 0,5882 | 1 | 0,6250 | 3/3, 3/3 | 7/8 | FP thấp nhờ whitelist, mẫu số nhỏ |
| V3+V4       | 11 | 7 | (không có) | 0,6111 | 1 | 0,6471 | 3/3, 3/3 | 8/8 | Ước lượng, xem METHODOLOGY mục 1 |

**seed_2** (N = 6698, ngưỡng V3 lấy từ seed_1)

| Phiên bản | TP | FP | FP_events | precision | FP_known | precision_excl_known | DR_T / DR_NGOAI_V1 | phase_recall_ngoai_v1 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| V1 mặc định | 3 | 0 | 0 | 1,0000 | 0 | 1,0000 | 3/3, 0/3 | 0/8 |
| V2 nới lỏng | 13 | 178 | 4321 | 0,0681 | 1 | 0,0684 | 3/3, 3/3 | 8/8 |
| V3 ngưỡng   | 3 | 1 | (không có) | 0,7500 | 0 | 0,7500 | 0/3, 3/3 | 3/8 |
| V4 ngữ cảnh | 11 | 7 | 34 | 0,6111 | 1 | 0,6471 | 3/3, 3/3 | 7/8 |
| V3+V4       | 12 | 8 | (không có) | 0,6000 | 1 | 0,6316 | 3/3, 3/3 | 8/8 |

Đối chiếu với giả thuyết ban đầu, trên seed_1: nới luật (V2) bắt đủ 8/8 pha ngoài V1 nhưng Precision tụt còn 0,1034, đúng như bài toán base-rate. V4 giảm FP từ 104 xuống 7 (93,3%) và còn giữ 7/8 pha. V3 không có FP nhưng chỉ bắt 3/8 pha, nên không giữ được Detection Rate theo pha như giả thuyết. FP = 0 của V3 là hệ quả của cách chọn N (`docs/METHODOLOGY.md` mục 4).

seed_2 cho cùng chiều: V2 bắt đủ 8/8 pha với Precision 0,0681; V4 giảm FP từ 178 xuống 7 (96,1%) và giữ 7/8 pha. V3 có 1 FP khi dùng N của seed_1. V2 ở seed_2 nhiều FP hơn vì khoảng chờ trước mốc baseline dài hơn (`docs/METHODOLOGY.md` mục 11), nên không so trực tiếp hai mức giảm 93,3% và 96,1%.

## 5. Đọc thêm

- Axelsson, TISSEC 2000.
- R. Sommer and V. Paxson, "Outside the Closed World: On Using Machine Learning for Network Intrusion Detection", IEEE S&P 2010. DOI: 10.1109/SP.2010.25. Link: https://www.icir.org/robin/papers/oakland10-ml.pdf
