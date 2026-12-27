-- 03_stored_procedure.sql: tra cuu qua stored procedure thi audit ghi gi (METHODOLOGY muc 8, huong thay cho so mau cau lenh).
-- Chay tren container, bang sa.
SET NOCOUNT ON;
CREATE DATABASE KiemThu3;
GO
CREATE LOGIN svc_report WITH PASSWORD = 'KiemThu#2026d';
CREATE SERVER AUDIT KT3 TO FILE (FILEPATH = '/var/opt/mssql/data/') WITH (QUEUE_DELAY = 0);
ALTER SERVER AUDIT KT3 WITH (STATE = ON);
GO
USE KiemThu3;
GO
CREATE TABLE dbo.HoSoBenhAn (MaBenhAn varchar(20) PRIMARY KEY, HoTen nvarchar(50));
INSERT dbo.HoSoBenhAn VALUES ('BA2026_0001', N'A'), ('BA2026_0002', N'B');
GO
CREATE PROCEDURE dbo.TraCuuMotHoSo @Ma varchar(20) AS SELECT MaBenhAn, HoTen FROM dbo.HoSoBenhAn WHERE MaBenhAn = @Ma;
GO
CREATE USER svc_report FOR LOGIN svc_report;
GRANT EXECUTE ON dbo.TraCuuMotHoSo TO svc_report;      -- khong cap SELECT tren bang
CREATE DATABASE AUDIT SPECIFICATION KT3_Db FOR SERVER AUDIT KT3
    ADD (SELECT ON dbo.HoSoBenhAn BY public), ADD (EXECUTE ON dbo.TraCuuMotHoSo BY public) WITH (STATE = ON);
GO
PRINT '--- 1. Goi procedure';
GO
EXECUTE AS LOGIN = 'svc_report';
EXEC dbo.TraCuuMotHoSo @Ma = 'BA2026_0001';
GO
PRINT '--- 2. SELECT thang vao bang (du kien Msg 229)';
GO
SELECT * FROM dbo.HoSoBenhAn;
GO
REVERT;
GO
USE master;
ALTER SERVER AUDIT KT3 WITH (STATE = OFF);
GO
PRINT '--- 3. Su kien audit da ghi';
GO
SELECT RTRIM(action_id) AS action_id, succeeded, CAST(object_name AS varchar(14)) AS object_name, CAST(statement AS varchar(85)) AS statement,
       CAST(additional_information AS varchar(240)) AS additional_information
FROM sys.fn_get_audit_file('/var/opt/mssql/data/KT3_*', DEFAULT, DEFAULT) ORDER BY event_time, sequence_number;
GO
