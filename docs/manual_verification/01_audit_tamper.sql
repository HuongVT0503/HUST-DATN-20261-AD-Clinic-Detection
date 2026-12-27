-- 01_audit_tamper.sql: lenh sua/tat audit bi tu choi hay duoc ghi ra sao (METHODOLOGY muc 9).
-- Chay tren container moi, bang sa. Audit ghi ra file de doc lai bang sys.fn_get_audit_file.
SET NOCOUNT ON;
SELECT CAST(SERVERPROPERTY('ProductVersion') AS varchar(30)) AS version, CAST(SERVERPROPERTY('Edition') AS varchar(60)) AS edition;
GO
CREATE DATABASE KiemThu1;
GO
CREATE SERVER AUDIT KT1 TO FILE (FILEPATH = '/var/opt/mssql/data/') WITH (QUEUE_DELAY = 0, ON_FAILURE = CONTINUE);
ALTER SERVER AUDIT KT1 WITH (STATE = ON);
CREATE SERVER AUDIT SPECIFICATION KT1_Srv FOR SERVER AUDIT KT1 ADD (AUDIT_CHANGE_GROUP), ADD (SERVER_ROLE_MEMBER_CHANGE_GROUP) WITH (STATE = ON);
GO
USE KiemThu1;
CREATE DATABASE AUDIT SPECIFICATION KT1_Db FOR SERVER AUDIT KT1 ADD (SCHEMA_OBJECT_CHANGE_GROUP), ADD (AUDIT_CHANGE_GROUP) WITH (STATE = ON);
GO
USE master;
GO
PRINT '--- 1. Audit dang bat: doi dich ghi, ON_FAILURE, WHERE, ten, DROP (du kien Msg 33071)';
GO
ALTER SERVER AUDIT KT1 TO FILE (FILEPATH = '/tmp/');
GO
ALTER SERVER AUDIT KT1 WITH (ON_FAILURE = SHUTDOWN);
GO
ALTER SERVER AUDIT KT1 WHERE server_principal_name <> 'x';
GO
ALTER SERVER AUDIT KT1 MODIFY NAME = KT1_moi;
GO
DROP SERVER AUDIT KT1;
GO
PRINT '--- 2. Specification dang bat: bo nhom su kien, DROP (du kien Msg 33229)';
GO
ALTER SERVER AUDIT SPECIFICATION KT1_Srv DROP (SERVER_ROLE_MEMBER_CHANGE_GROUP);
GO
DROP SERVER AUDIT SPECIFICATION KT1_Srv;
GO
PRINT '--- 3. Lenh viet khac chuoi "ALTER SERVER AUDIT", va lenh tren database audit specification';
GO
ALTER /* x */ SERVER AUDIT KT1 WITH (STATE = OFF);
GO
ALTER SERVER AUDIT KT1 WITH (STATE = ON);
GO
ALTER  SERVER   AUDIT KT1 WITH (STATE = OFF);
GO
ALTER SERVER AUDIT KT1 WITH (STATE = ON);
GO
USE KiemThu1;
GO
ALTER DATABASE AUDIT SPECIFICATION KT1_Db WITH (STATE = OFF);
GO
DROP DATABASE AUDIT SPECIFICATION KT1_Db;
GO
USE master;
GO
ALTER SERVER AUDIT KT1 WITH (STATE = OFF);
GO
PRINT '--- 4. Su kien audit da ghi';
GO
SELECT RTRIM(action_id) AS action_id, RTRIM(class_type) AS class_type, succeeded, CAST(object_name AS varchar(8)) AS object_name,
       CAST(REPLACE(statement, CHAR(10), ' ') AS varchar(85)) AS statement
FROM sys.fn_get_audit_file('/var/opt/mssql/data/KT1_*', DEFAULT, DEFAULT) ORDER BY event_time, sequence_number;
GO
