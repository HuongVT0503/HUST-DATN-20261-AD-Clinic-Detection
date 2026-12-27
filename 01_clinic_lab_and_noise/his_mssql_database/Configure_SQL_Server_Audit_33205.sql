-- Configure_SQL_Server_Audit_33205.sql
-- Bật SQL Server Audit đẩy vào Application Log (Event ID 33205), phục vụ giám sát TT13.
-- Database Audit Specification cần SQL 2016 SP1+ (docs/customized_goad_light/keep.md). Tham khảo: SQL Server Audit Records (Microsoft Learn).

USE [master];
GO

-- 1. Xóa Server Audit cũ nếu tồn tại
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
-- ON_FAILURE = CONTINUE: ưu tiên dịch vụ khám bệnh không bị dừng, chấp nhận có thể mất vài bản ghi audit khi đầy đĩa hoặc quá tải.
-- QUEUE_DELAY = 1000 (ms): ghi audit theo lô, trễ khoảng 1 giây.
CREATE SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13]
TO APPLICATION_LOG
WITH (
    QUEUE_DELAY = 1000,
    ON_FAILURE = CONTINUE
);
GO

ALTER SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13] WITH (STATE = ON);
GO

-- 3. Giám sát tắt/sửa Audit (AUDIT_CHANGE_GROUP), đổi role (server và database) và backup/restore (cho nhiễu backup đêm).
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

PRINT N'[+] Da kich hoat thanh cong Server Audit [Audit_BaoVeDuLieuBenhAn_TT13] -> Sinh Event ID 33205 trong Application Log!';
GO
