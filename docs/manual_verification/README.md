# Phép thử thủ công trên container

Các phép thử nhỏ để đối chiếu những điều `docs/METHODOLOGY.md` mục 8, 9, 10 và guide §8.5 nói về SQL Server Audit và ingest pipeline. Script và output thật đặt cạnh nhau để chạy lại được.

**Không phải số đo của lab.** SQL Server ở đây chạy trên Linux container, lab chạy SQL Server 2022 Express trên Windows Server 2022. Không có AD, không có Winlogbeat, dữ liệu là vài dòng giả. Không kết quả nào ở đây được tính vào TP, FP hay Precision.

## Môi trường (chạy ngày 27/12/2026, riêng `05` ngày 29/12/2026)

| Thành phần | Image | Phiên bản |
| --- | --- | --- |
| SQL Server | `mcr.microsoft.com/mssql/server:2022-latest`, digest `sha256:aa8b3d8c1fcfbc2613c30c9f47df4cdb83cca7d1af3793809be23d9268dc8aff` | 16.0.4335.5, Express Edition |
| Elasticsearch | `elasticsearch:8.12.2`, digest `sha256:1d183abc10a89d49a9a7c8c9aeebc32bbd9de91782b4b3d39a1318469f5ad8c3` | 8.12.2 |

## Cách chạy lại
```bash
cd docs/manual_verification
export SA_PW='<mật khẩu tạm, đủ mạnh>'
docker run -d --name kt-sql --hostname kt-sql -e ACCEPT_EULA=Y -e MSSQL_PID=Express -e MSSQL_SA_PASSWORD="$SA_PW" mcr.microsoft.com/mssql/server:2022-latest
docker run -d --name kt-es -p 9200:9200 -e discovery.type=single-node -e xpack.security.enabled=false elasticsearch:8.12.2
# chờ khoảng 30-60 giây cho hai container sẵn sàng
for f in 01_audit_tamper 02_action_id_mapping 03_stored_procedure; do
  docker exec -i kt-sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "$SA_PW" -C -W -s '|' < $f.sql
done
python3 -I 04_pipeline_simulate.py
# 05 cần thêm pipeline winlogbeat-8.12.2-routing: chạy trên ES của RUNBOOK, sau khi đã nạp ít nhất một .evtx bằng Winlogbeat
python3 -I 05_khu_nhan_dang_live.py
docker rm -f kt-sql kt-es
```

## Kết quả

| Script | Điều cần kiểm | Kết quả (`output/`) |
| --- | --- | --- |
| `01_audit_tamper.sql` | Audit đang bật có đổi được cấu hình không; `action_id` bắt được những lệnh sửa audit nào | `ALTER`/`DROP SERVER AUDIT` khi đang bật bị từ chối (Msg 33071), bỏ nhóm sự kiện khỏi specification đang bật bị từ chối (Msg 33229). Lệnh bị từ chối vẫn được ghi. Lệnh chèn chú thích, thừa khoảng trắng và `ALTER/DROP DATABASE AUDIT SPECIFICATION` đều ghi `AL` hoặc `DR` |
| `02_action_id_mapping.sql` | `action_id` và `class_type` của từng thao tác trên bảng bệnh án | `UPDATE`, `DELETE` có `WHERE` ghi cả `SL` lẫn `UP`/`DL`. `TRUNCATE` ghi `DL`. Thêm thành viên role ghi `APRL` với `SG`/`RL`. Tài khoản chỉ có quyền ghi, không phải sysadmin, sửa được hồ sơ đã ký |
| | `DROP TABLE` khi bảng có tên trong database audit specification | Ghi `AL`/`DA` (SQL Server tự sửa specification), **không** có `DR`/`U`. SC3-V4 vẫn báo, qua nhánh `audit_change`. Bảng tạo lại cùng tên không được audit nữa |
| `03_stored_procedure.sql` | Đọc bệnh án qua stored procedure để lại dấu vết gì | Có `EX` của procedure kèm mã hồ sơ và `SL` trên `HoSoBenhAn` với tham số `@Ma`. `SELECT` thẳng vào bảng bị từ chối nhưng vẫn được ghi (`succeeded` = 0) |
| `04_pipeline_simulate.py` | Pipeline `clinic-classic-fields` có bị dòng giả trong câu lệnh đánh lừa không; mẫu CCCD có che nhầm GUID không | Dòng giả không ghi đè trường thật. `single_record_lookup` = true chỉ khi đúng mẫu tra một hồ sơ. Câu dài 4000 ký tự tách được. GUID toàn số 0 không bị che nhầm |
| `05_khu_nhan_dang_live.py` | Đường nạp trực tiếp: dữ liệu bệnh nhân giả có bị che trước khi lưu không, SC3-V4 còn báo đúng không | Đạt cả 7 ca (33205, Sysmon 1, 4104): không còn CCCD, mã thẻ BHYT, họ tên, chẩn đoán; tra cứu một hồ sơ không báo, đọc và sửa trái phép vẫn báo, EP-PS-4104 vẫn báo khi có dò SPN |

## Giới hạn
- Chỉ kiểm cách SQL Server ghi audit và cách pipeline tách trường. Đường đi đầy đủ (audit ra Application log, xuất `.evtx`, nạp bằng Winlogbeat) phải xem ở lab.
- `01`, `02`, `03` ghi audit ra tệp để đọc lại bằng `sys.fn_get_audit_file`; lab ghi ra Application log (Event 33205).
- `04` dùng chuỗi `param1` tự dựng theo mẫu của 33205, không phải log xuất từ lab.
- `05` cũng dùng sự kiện tự dựng, chưa qua Winlogbeat trên máy chủ thật. Các chỗ pipeline chưa che: `docs/METHODOLOGY.md` mục 7.
