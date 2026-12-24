-- disable_sql_audit_33205.sql - Kich ban 3, pha P5: tat SQL Server Audit (anti-forensics). Lab co lap.
-- MITRE: T1562.001. Tien de: phien da o quyen sysadmin (P2).
-- Phai chay cuoi cung: chinh hanh dong tat audit sinh 33205 STATE=OFF (ban ghi cuoi V4 bat);
-- cac buoc doc/xoa truoc phai dien ra khi audit con ON moi co ground truth.
-- Telemetry: Event ID 33205 voi action_id/trang thai STATE = OFF tren audit [Audit_BaoVeDuLieuBenhAn_TT13]. 
-- Provenance phat hien tamper: Microsoft Learn + Elastic "MSSQL Audit Stopped or Tampered". Xem docs/PROVENANCE_detection_rules.md.

SELECT SYSUTCDATETIME() AS P5_BatDau;
GO

-- ALTER SERVER AUDIT phai chay trong master, neu khong se bao Msg 33074.
USE master;
GO

-- Tat Server Audit -> sinh Event ID 33205 STATE=OFF (moc V4 bat, severity Critical)
ALTER SERVER AUDIT [Audit_BaoVeDuLieuBenhAn_TT13] WITH (STATE = OFF);
GO

SELECT SYSUTCDATETIME() AS P5_KetThuc;
GO
