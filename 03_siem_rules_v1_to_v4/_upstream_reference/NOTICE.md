# NOTICE — attribution cho rule gốc

Các file trong thư mục này thuộc về tác giả/nguồn gốc dưới đây, giữ nguyên license của họ.

## proc_creation_win_hktl_bloodhound_sharphound.yml
- Dự án: SigmaHQ (https://github.com/SigmaHQ/sigma)
- Tác giả: Florian Roth (Nextron Systems)
- id: f376c8a7-a2d0-4ddc-aa0c-16c17236d962
- License: Detection Rule License (DRL) 1.1 — https://github.com/SigmaHQ/Detection-Rule-License

## win_security_susp_rc4_kerberos.yml
- Dự án: SigmaHQ
- Tác giả: Florian Roth (Nextron Systems), 2017-02-06
- id: 496a0e47-0a33-4dca-b009-9e6ca3591f39
- License: DRL 1.1

## proc_creation_win_setspn_spn_enumeration.yml
- Dự án: SigmaHQ
- Tác giả: Markus Neis, keepwatch, 2018-11-14 (modified 2023-10-23)
- id: 1eeed653-dbc8-4187-ad0c-eeebb20e6599
- License: DRL 1.1
- Dùng cho nhánh `setspn -Q` của sc1_v1, là rule riêng, không thuộc rule BloodHound ở trên.
  https://github.com/SigmaHQ/sigma/blob/master/rules/windows/process_creation/proc_creation_win_setspn_spn_enumeration.yml

## windows_sqlservr_spawning_shell.yml
- Dự án: Splunk security_content (https://github.com/splunk/security_content)
- Tác giả: Michael Haag, Splunk (Splunk Threat Research Team)
- id: d33aac9f-030c-4830-8701-0c2dd75bb6cb
- License: Apache License 2.0

## Không kèm trong repo (chỉ tham chiếu)
- Elastic "Execution via MSSQL xp_cmdshell Stored Procedure"
  - https://www.elastic.co/guide/en/security/current/execution-via-mssql-xp-cmdshell-stored-procedure.html
  - License: Elastic License v2 — không được redistribute, chỉ dẫn link.

- Luật EP-PS-4104 (PowerShell Script Block Logging): tự viết, dựa trên SigmaHQ category `ps_script` và các từ khóa phát hiện recon/kerberoast phổ biến (DRL-1.1). Không sao chép nguyên văn rule upstream nào.
