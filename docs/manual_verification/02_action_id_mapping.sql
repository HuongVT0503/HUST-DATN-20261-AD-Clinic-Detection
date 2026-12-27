-- 02_action_id_mapping.sql: moi thao tac tren bang benh an ghi action_id/class_type nao (guide muc 8.5, METHODOLOGY muc 9, 10).
-- Login SQL thay cho login Windows cua lab, quyen dat giong Init_HIS_EMR_Schema.sql muc 4. Chay tren container, bang sa.
SET NOCOUNT ON;
CREATE DATABASE KiemThu2;
GO
CREATE LOGIN svc_database WITH PASSWORD = 'KiemThu#2026a';
CREATE LOGIN svc_sync     WITH PASSWORD = 'KiemThu#2026b';
CREATE LOGIN nguoi_thu    WITH PASSWORD = 'KiemThu#2026c';
GO
USE KiemThu2;
GO
CREATE TABLE dbo.HoSoBenhAn (MaBenhAn varchar(20) PRIMARY KEY, BacSiDieuTri varchar(50), DaKySoTT13 bit);
INSERT dbo.HoSoBenhAn VALUES ('BA2026_0001', 'BS1', 1), ('BA2026_0002', 'BS2', 1);
CREATE USER svc_database FOR LOGIN svc_database;
ALTER ROLE db_datareader ADD MEMBER svc_database;
ALTER ROLE db_datawriter ADD MEMBER svc_database;
DENY DELETE ON dbo.HoSoBenhAn TO svc_database;
CREATE USER svc_sync FOR LOGIN svc_sync;
ALTER ROLE db_datareader ADD MEMBER svc_sync;
CREATE USER nguoi_thu FOR LOGIN nguoi_thu;
GO
USE master;
CREATE SERVER AUDIT KT2 TO FILE (FILEPATH = '/var/opt/mssql/data/') WITH (QUEUE_DELAY = 0);
ALTER SERVER AUDIT KT2 WITH (STATE = ON);
CREATE SERVER AUDIT SPECIFICATION KT2_Srv FOR SERVER AUDIT KT2 ADD (AUDIT_CHANGE_GROUP), ADD (SERVER_ROLE_MEMBER_CHANGE_GROUP), ADD (DATABASE_ROLE_MEMBER_CHANGE_GROUP) WITH (STATE = ON);
GO
USE KiemThu2;
CREATE DATABASE AUDIT SPECIFICATION KT2_Db FOR SERVER AUDIT KT2
    ADD (SELECT, INSERT, UPDATE, DELETE ON OBJECT::dbo.HoSoBenhAn BY public), ADD (SCHEMA_OBJECT_CHANGE_GROUP), ADD (AUDIT_CHANGE_GROUP) WITH (STATE = ON);
GO
PRINT '--- 1. svc_database (khong sysadmin): sua ho so da ky, roi thu xoa (du kien Msg 229)';
GO
EXECUTE AS LOGIN = 'svc_database';
SELECT IS_SRVROLEMEMBER('sysadmin') AS la_sysadmin;
UPDATE dbo.HoSoBenhAn SET BacSiDieuTri = 'BS9' WHERE DaKySoTT13 = 1;
SELECT @@ROWCOUNT AS so_ho_so_bi_sua;
GO
DELETE FROM dbo.HoSoBenhAn WHERE DaKySoTT13 = 1;
GO
REVERT;
GO
PRINT '--- 2. svc_sync: doc ca bang bang mot cau';
GO
EXECUTE AS LOGIN = 'svc_sync';
SELECT * FROM dbo.HoSoBenhAn;
GO
REVERT;
GO
PRINT '--- 3. sa: doi role, DELETE, TRUNCATE, DROP TABLE';
GO
ALTER SERVER ROLE sysadmin ADD MEMBER nguoi_thu;
GO
ALTER ROLE db_owner ADD MEMBER nguoi_thu;
GO
DELETE FROM dbo.HoSoBenhAn WHERE MaBenhAn = 'BA2026_0001';
GO
TRUNCATE TABLE dbo.HoSoBenhAn;
GO
DROP TABLE dbo.HoSoBenhAn;
GO
USE master;
GO
ALTER SERVER AUDIT KT2 WITH (STATE = OFF);
GO
PRINT '--- 4. Su kien audit da ghi';
GO
SELECT RTRIM(action_id) AS action_id, RTRIM(class_type) AS class_type, succeeded, CAST(server_principal_name AS varchar(14)) AS nguoi_chay,
       CAST(object_name AS varchar(12)) AS object_name, CAST(REPLACE(statement, CHAR(10), ' ') AS varchar(80)) AS statement
FROM sys.fn_get_audit_file('/var/opt/mssql/data/KT2_*', DEFAULT, DEFAULT) ORDER BY event_time, sequence_number;
GO
PRINT '--- 5. Bang ma co san cua SQL Server (cau lenh cua guide muc 8.5)';
GO
SELECT DISTINCT RTRIM(action_id) AS action_id, name, class_desc FROM sys.dm_audit_actions WHERE action_in_log = 1 AND ((name IN (N'SELECT',N'UPDATE',N'DELETE') AND class_desc='OBJECT') OR containing_group_name IN (N'SERVER_ROLE_MEMBER_CHANGE_GROUP',N'DATABASE_ROLE_MEMBER_CHANGE_GROUP',N'AUDIT_CHANGE_GROUP')) ORDER BY action_id;
GO
