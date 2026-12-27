# Kịch bản 3: Leo thang đặc quyền và thao túng CSDL bệnh án (đặc tả thiết kế)

Đây là kịch bản trọng tâm của đồ án: chuỗi leo thang đặc quyền đi qua AD, hệ điều hành rồi tới CSDL và kết thúc bằng xóa bệnh án.

Đồ án làm về detection engineering, nên trọng tâm là luật phát hiện và telemetry. Script tấn công chỉ dùng để sinh log.

MITRE ATT&CK (chuỗi xuyên tầng): T1558.003 (P1) -> T1078/T1098 (P2) -> T1059.003 (P3) -> T1005+T1485 (P4) -> T1685 (P5; trước ATT&CK v19 là T1562.001).

## 1. Tiền đề (cấu hình sai làm điểm tựa)

Điểm tựa không phải mật khẩu `sa` yếu mà là cấp quyền dư. Giả định của lab: tài khoản dịch vụ HIS được nhà cung cấp cấu hình làm **local administrator trên chính máy chủ CSDL** (trong lab là `SVC_HIS_Database` thuộc nhóm Administrators của SRV02, đã set ở `04_SRV02_Stage2_SetupHIS_SQL_SMB.ps1`).

## 2. Chuỗi tấn công xuyên tầng (ground truth, ghi timestamp từng pha)

| Pha | Tầng | Hành vi (hiện thực từ nguồn công khai) | Dấu vết để bắt |
| --- | --- | --- | --- |
| P1 | AD | Kerberoast `SVC_HIS_Database` lấy hash, crack offline (Kịch bản 2) | 4769 (0x12) |
| P2 | OS -> DB | Từ quyền local admin trên SRV02, leo lên SQL `sysadmin` | 33205 role-change |
| P3 | DB | Bật `xp_cmdshell` qua `sp_configure` | 15457 + Sysmon 1 (sqlservr.exe -> cmd) |
| P4 | DB | Đọc hàng loạt + xóa bệnh án đã ký số (vượt DENY DELETE) | 33205 SELECT/DELETE |
| P4C | DB | (Lẩn tránh whitelist của SC3-V4) Đọc lặp ~80 hồ sơ dưới `SVC_HIS_Report` bị chiếm | cụm 33205 SL (SC3-V3 bắt, SC3-V4 miễn trừ) |
| P5 | DB | Tắt SQL Server Audit để xóa dấu vết | 33205 `AL` trên server audit |

Thứ tự: P2 -> P3 -> P4C -> P4 (đọc/xóa) -> P5 (tắt audit sau cùng).
Nếu tắt audit trước P4 thì DELETE không còn sinh 33205, mất ground truth.

**Hai tài khoản bị chiếm:** P1–P5 dùng `SVC_HIS_Database`, riêng P4C dùng `SVC_HIS_Report`. Lý do và cách V3, V4 xử lý: `docs/METHODOLOGY.md` mục 9.

## 3. Pha P2 (leo thang)
Vấn đề cốt lõi: `SVC_HIS_Database` chỉ có `db_datareader/writer` + DENY DELETE, không phải sysadmin. Mà tắt audit / bật xp_cmdshell / vượt DENY DELETE đều cần sysadmin. Đồ án leo thang bằng một kỹ thuật dùng công cụ sẵn có của Windows/SQL:

- **Local admin -> sysadmin qua single-user mode.** Local admin của
  máy chủ SQL có thể đưa SQL về single-user mode; ở chế độ đó thành viên nhóm Administrators cục
  bộ kết nối được với quyền sysadmin, rồi tự thêm mình vào server role `sysadmin` vĩnh viễn.
  Sinh sự kiện 33205 role-change (chính là cái V4 bắt). Chỉ dùng công cụ sẵn có của Windows/SQL.
  Nguồn gốc để hiện thực và trích dẫn:
  Microsoft Learn, "Connect to SQL Server When System Administrators Are Locked Out"
  https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/connect-to-sql-server-when-system-administrators-are-locked-out


### 3.1. Các bước thực hiện thật (chạy trên SRV02, bằng quyền local admin của SVC_HIS_Database)

Tiền đề: đã crack được mật khẩu `SVC_HIS_Database` ở Kịch bản 2. Vì tài khoản này nằm trong nhóm local Administrators của SRV02 (đặt ở `04_SRV02_Stage2`), nên có thể đưa SQL về single-user mode.

1. Mở PowerShell với danh tính `SVC_HIS_Database` **và nâng quyền (UAC)** — xem các bước chi tiết B1→B3 ở `AWS_EC2_3VM_DEPLOYMENT_GUIDE.md` §7.3 (runas chỉ cho token medium, phải `Start-Process -Verb RunAs`).
2. Đưa SQL về chế độ single-user (chỉ 1 kết nối, local admin = sysadmin tạm thời):
      `net stop MSSQLSERVER ; net start MSSQLSERVER /mSQLCMD`
3. Kết nối và tự ghi quyền vĩnh viễn (chính bước này sinh 33205 role-change mà V4 bắt):
      `sqlcmd -S localhost -E -C -Q "ALTER SERVER ROLE sysadmin ADD MEMBER [CLINIC\SVC_HIS_Database];"`
4. Đưa SQL về multi-user:
      `net stop MSSQLSERVER ; net start MSSQLSERVER`
5. Từ đây phiên của `SVC_HIS_Database` đã là sysadmin thật → chạy P3, P4, P5 theo đúng thứ tự (P4C chạy giữa P3 và P4, ở phiên khác).

Nguồn quy trình single-user mode: Microsoft Learn "Connect to SQL Server When System Administrators Are Locked Out" (đã cite ở PROVENANCE mục 4).


## 4. Pha P3/P4/P5: nguồn công khai

- P3 bật xp_cmdshell: `sp_configure 'xp_cmdshell', 1` sinh Event ID 15457. Nguồn Event 15457: NetSPI PowerUpSQL wiki và Microsoft Learn (sp_configure). Dùng Atomic Red Team T1059.003 làm mẫu lệnh: https://github.com/redcanaryco/atomic-red-team (atomics/T1059.003).
- P4 đọc hàng loạt + DELETE bệnh án đã ký (`DaKySoTT13 = 1`): `SELECT`/`DELETE` chuẩn trên `dbo.HoSoBenhAn`. Database Audit Specification đã bật ở `Configure_SQL_Server_Audit_33205.sql` sẽ ghi 33205 cho các thao tác này (khi audit còn ON).
- P5 tắt audit: `ALTER SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13] WITH (STATE = OFF)`. Nguồn Event 33205 + phát hiện tamper: Microsoft Learn "SQL Server Audit Records" và SigmaHQ "MSSQL Disable Audit Settings". Xem docs/PROVENANCE_detection_rules.md.

Mỗi pha, ghi lại mốc thời gian bắt đầu/kết thúc (dùng `SELECT SYSUTCDATETIME();` trước và sau — phải là UTC để khớp `.evtx` và bước convert cộng `+00:00`/`Z`; không dùng `SYSDATETIME()` giờ địa phương) để gán nhãn tĩnh cho .evtx.

## 5. Biến thể: lạm dụng tài khoản dịch vụ, không leo quyền

`variant_service_account_abuse.ps1` chạy từ WS01 ở đợt biến thể của seed_2 (guide §8.6a), không thuộc chuỗi P1–P5.

| Ca | Tài khoản bị chiếm | Hành vi | Dự kiến với SC3-V4 |
| --- | --- | --- | --- |
| `SC3-VAR-UPDATE` | `SVC_HIS_Database`, chưa là sysadmin | `UPDATE` mọi bệnh án đã ký | Báo (`action_id` `UP`) |
| `SC3-VAR-SYNCREAD` | `SVC_HIS_Sync` | `SELECT *` cả bảng bằng một câu | Không báo: tài khoản được miễn trừ theo danh tính |

`SVC_HIS_Database` có `db_datawriter` và chỉ bị `DENY DELETE`, nên chiếm được tài khoản này là sửa được bệnh án đã ký mà không cần P2. Cách ghi kết quả: `docs/METHODOLOGY.md` mục 11.

## 6. Lưu ý

Các script giả định SQL là default instance trên cổng 1433 (lý do và cách cài: `docs/customized_goad_light/keep.md`, phần "Ghi chú SQL Server Edition & Audit").
