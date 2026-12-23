-- Configure_SQL_Server_Audit_33205.sql
-- Bật SQL Server Audit đẩy vào Application Log (Event ID 33205), phục vụ giám sát TT13.
-- Database Audit Specification cần SQL 2016 SP1+ (xem keep.md). Tham khảo: SQL Server Audit Records (Microsoft Learn).
-- xem docs/customized_goad_light/keep.md

USE [master];
GO

-- 1. Xóa Server Audit cũ nếu tồn tại để đảm bảo tính tất định (Idempotent)
IF EXISTS (SELECT 1 FROM sys.server_audit_specifications WHERE name = N'Audit_Server_Tamper_Spec')
BEGIN
    ALTER SERVER AUDIT SPECIFICATION [Audit_Server_Tamper_Spec] WITH (STATE = OFF);
    DROP SERVER AUDIT SPECIFICATION [Audit_Server_Tamper_Spec];
END
GO

IF EXISTS (SELECT 1 FROM sys.server_audits WHERE name = N'Audit_BaoVeDuLieuBenhAn_TT13')
BEGIN
    ALTER SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13] WITH (STATE = OFF);
    DROP SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13];
END
GO

-- 2. Khởi tạo Server Audit đẩy sự kiện vào Windows Application Log (Sinh Event ID 33205)
-- Đánh đổi thiết kế (ghi vào quyển): với phòng khám, dịch vụ khám chữa bệnh phải LIÊN TỤC.
--   ON_FAILURE = SHUTDOWN (dừng SQL khi không ghi được audit) đảm bảo toàn vẹn kiểm toán nhưng
--   làm TÊ LIỆT khám bệnh khi đầy đĩa/sự cố -> không chấp nhận được về mặt an toàn người bệnh.
--   Nên chọn ON_FAILURE = CONTINUE (ưu tiên sẵn sàng dịch vụ), chấp nhận rủi ro rớt vài bản ghi audit
--   khi quá tải; bù lại phải giám sát riêng dung lượng Application Log (wevtutil /ms đã nâng ở guide).
-- QUEUE_DELAY = 1000 (ms): ghi audit theo lô ~1 giây để giảm chi phí I/O đồng bộ trên máy lab 8GB RAM;
--   độ trễ này nhỏ hơn nhiều so với khoảng cách giữa các pha tấn công nên không ảnh hưởng ground truth.
CREATE SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13]
TO APPLICATION_LOG
WITH (
    QUEUE_DELAY = 1000,
    ON_FAILURE = CONTINUE
);
GO

ALTER SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13] WITH (STATE = ON);
GO

-- 3. Giám sát tắt/sửa Audit (AUDIT_CHANGE_GROUP) và đổi role (sysadmin/db_owner).
--    Thiếu 2 group role-change này thì bước leo thang của Kịch bản 3 không sinh 33205 -> V4 không bắt được.
--    BACKUP_RESTORE_GROUP: ghi log backup/restore cho nhiễu backup đêm (thành công+lỗi r chạy lại)
CREATE SERVER AUDIT SPECIFICATION [Audit_Server_Tamper_Spec]
FOR SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13]
    ADD (AUDIT_CHANGE_GROUP),
    ADD (SERVER_ROLE_MEMBER_CHANGE_GROUP),
    ADD (DATABASE_ROLE_MEMBER_CHANGE_GROUP),
    ADD (BACKUP_RESTORE_GROUP)
WITH (STATE = ON);
GO

-- 4. Giám sát mọi thao tác SELECT, INSERT, UPDATE, DELETE trên bảng dbo.HoSoBenhAn
USE [HIS_ClinicDB];
GO

IF EXISTS (SELECT 1 FROM sys.database_audit_specifications WHERE name = N'Audit_BangHoSoBenhAn_Spec')
BEGIN
    ALTER DATABASE AUDIT SPECIFICATION [Audit_BangHoSoBenhAn_Spec] WITH (STATE = OFF);
    DROP DATABASE AUDIT SPECIFICATION [Audit_BangHoSoBenhAn_Spec];
END
GO

CREATE DATABASE AUDIT SPECIFICATION [Audit_BangHoSoBenhAn_Spec]
FOR SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13]
    ADD (SELECT, INSERT, UPDATE, DELETE ON OBJECT::[dbo].[HoSoBenhAn] BY [public]),
    ADD (SCHEMA_OBJECT_CHANGE_GROUP),
    ADD (AUDIT_CHANGE_GROUP)
WITH (STATE = ON);
GO

PRINT N'[+] Đã kích hoạt thành công Server Audit [Audit_BaoVeDuLieuBenhAn_TT13] -> Sinh Event ID 33205 trong Application Log!';
GO
