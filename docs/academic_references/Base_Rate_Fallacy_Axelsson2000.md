# Base-Rate Fallacy và bài toán báo động giả trong phát hiện xâm nhập

> Phần nền lý thuyết cho lập luận "tại sao phải tinh chỉnh luật cho chặt thay vì cứ nới rộng để bắt cho hết".
> File này là nơi duy nhất giữ ký hiệu minh họa (TP/FP/FN dạng placeholder, chưa phải số thật). Các file khác khi cần nhắc tới thì trỏ về đây, không chép lại, tránh lặp ở nhiều chỗ.
> Số thật sẽ thay vào sau khi chạy replay và đếm TP/FP/FN.

## 1. Nguồn gốc và cách trích dẫn

Có hai bản của cùng một công trình, hay bị trích nhầm năm:

- Bản hội nghị (1999): S. Axelsson, "The Base-Rate Fallacy and its Implications for the Difficulty of Intrusion Detection", Proc. 6th ACM Conf. on Computer and Communications Security (CCS '99), 1999, pp. 1-7.
- Bản tạp chí mở rộng (2000): S. Axelsson, "The Base-Rate Fallacy and the Difficulty of Intrusion Detection", ACM Transactions on Information and System Security (TISSEC), vol. 3, no. 3, 2000, pp. 186-205. DOI: 10.1145/357830.357849.

Trong quyển nên cite bản TISSEC 2000 vì nó đầy đủ và có DOI.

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

Điểm mấu chốt: vì P(không I) rất lớn, chỉ cần FPR nhỉnh lên một chút là FP sẽ nhiều hơn TP vô cùng nhiều, khiến Precision rất thấp. Đó là lý do nới luật để tăng Recall gần như luôn phải trả giá bằng Precision.

## 4. Khung bảng kết quả (chưa có số, điền sau khi replay)
Số thật sẽ đếm từ `04_evaluation_and_datasets/seed_1/` và `seed_2/` sau khi replay .evtx qua từng phiên bản luật. Ở đây chỉ dựng sẵn khung và công thức.

Ký hiệu khớp với cột của `calculate_confusion_matrix.py` (không tự chế số):
- N: tổng số sự kiện của các kênh có luật đọc (mẫu số base-rate, `docs/METHODOLOGY.md` mục 1).
- TP, FP: số cảnh báo đúng / nhầm ở mức alert-level; `TP_events`, `FP_events`: mức sự kiện (chỉ V1/V2/V4).
- precision = TP / (TP + FP).
- `DR_T`, `DR_LT`: Detection Rate theo kịch bản cho bản thường / bản lẩn tránh.
- `phase_recall_lt_rate`: số pha vượt luật V1 bắt được / tổng pha vượt luật V1 có chạy (trục X của biểu đồ).
- GiamFP = (FP_V2 - FP_Vi) / FP_V2 * 100%: phần trăm FP giảm so với V2.

| Phiên bản | TP | FP | FP_events | precision | DR_T / DR_LT | phase_recall_lt_rate | Kỳ vọng định tính |
| --- | --- | --- | --- | --- | --- | --- | --- |
| V1 mặc định | | | | | | | Bắt bản thường, bỏ lọt pha vượt luật V1 |
| V2 nới lỏng | | | | | | | DR cao, FP cao nhất (nhiều cảnh báo nhất) |
| V3 ngưỡng   | | | (không có) | | | | FP giảm nhờ ngưỡng / cửa sổ trượt |
| V4 ngữ cảnh | | | | | | | FP thấp nhờ whitelist, mẫu số nhỏ |
| V3+V4       | | | (không có) | | | | Ước lượng, xem METHODOLOGY mục 1 |

Giả thuyết cần kiểm chứng bằng số thật: nới luật để tăng Detection Rate (V2) thì Precision tụt mạnh do FP tăng (base-rate); V3, V4 kéo FP xuống để Precision tăng mà Detection Rate giữ gần nguyên.

## 5. Đọc thêm

- Axelsson, TISSEC 2000 (bản gốc, bắt buộc có trong lit review).
- R. Sommer and V. Paxson, "Outside the Closed World: On Using Machine Learning for Network Intrusion Detection", IEEE S&P 2010. DOI: 10.1109/SP.2010.25. Link: https://www.icir.org/robin/papers/oakland10-ml.pdf
