# Credits & Attribution

Đồ án này kế thừa/điều chỉnh từ nhiều nguồn mở. Mỗi nguồn giữ license riêng. Bảng dưới liệt kê
thành phần, nguồn gốc, và license của chúng.

## Hạ tầng lab
| Thành phần | Nguồn | License |
| --- | --- | --- |
| Kiến trúc GOAD-Light (ý tưởng forest/OU, service account có SPN, MSSQL, SMB lỏng) | Orange Cyberdefense — https://github.com/Orange-Cyberdefense/GOAD (tác giả Mayfly / mayfly277) | GPLv3 (repo gốc). Lab này viết lại từ việc đọc config, không copy mã |
| Phương pháp DetectionLab (AD + log forwarding) | https://github.com/clong/DetectionLab | MIT |

## Luật phát hiện (03_siem_rules_v1_to_v4/)
| Luật | Nguồn gốc | id | License |
| --- | --- | --- | --- |
| SC1-V1 (SharpHound/BloodHound) | SigmaHQ `proc_creation_win_hktl_bloodhound_sharphound.yml`, Florian Roth | `f376c8a7-a2d0-4ddc-aa0c-16c17236d962` | DRL-1.1 |
| SC1-V1 (nhánh setspn) | SigmaHQ `proc_creation_win_setspn_spn_enumeration.yml` ("Potential SPN Enumeration Via Setspn.EXE"), Markus Neis, keepwatch — gộp chung vào SC1-V1 | `1eeed653-dbc8-4187-ad0c-eeebb20e6599` (SigmaHQ) | DRL-1.1 |
| SC2-V1 (Kerberoast RC4 0x17) | SigmaHQ `win_security_susp_rc4_kerberos.yml`, Florian Roth | `496a0e47-0a33-4dca-b009-9e6ca3591f39` | DRL-1.1 |
| SC3-V1 (sqlservr->shell / xp_cmdshell) | Splunk `Windows Sqlservr Spawning Shell` | `d33aac9f-030c-4830-8701-0c2dd75bb6cb` | Apache-2.0 (splunk/security_content) |
| SC3-V1 (tham chiếu) | Elastic `Execution via MSSQL xp_cmdshell Stored Procedure` | — | Elastic License v2 (chỉ tham chiếu) |
| V2/V3/V4 | Tự viết (widen/threshold/context) dựa trên các nguồn trên + Sigma Correlation spec | — | SC2-V2 và SC2-V4: DRL-1.1, kèm attribution, vì kế thừa khung `selection` và `reduction` của rule SigmaHQ `496a0e47-...`. Các luật còn lại tự viết: MIT (SC2-V3 chỉ tham chiếu SC2-V2 qua id; SC3-V4 dẫn hai luật SigmaHQ `350dfb37-...`, `d08dd86f-...` làm công trình liên quan, không chép `detection`) |

Bản gốc 4 rule baseline nằm ở 03_siem_rules_v1_to_v4/_upstream_reference/

## Telemetry
| Thành phần | Nguồn | License |
| --- | --- | --- |
| Sysmon config (cắt gọn) | SwiftOnSecurity `sysmon-config`; Olaf Hartong `sysmon-modular` | SwiftOnSecurity: không có giấy phép OSS chính thức (chỉ ghi công, tham chiếu); Olaf Hartong: MIT. (Khớp với file LICENSE.) |
| Event 1644 registry | Microsoft TechCommunity | Microsoft docs |
| Event 33205/15457 | Microsoft Learn; NetSPI PowerUpSQL (SQL Server Detective Control Cheat Sheet) | Microsoft docs; PowerUpSQL BSD-3 |

## Công cụ tấn công (không kèm trong repo — người dựng lab tự tải)
| Tool | Nguồn | License |
| --- | --- | --- |
| Rubeus | GhostPack — https://github.com/GhostPack/Rubeus | BSD-3 — **không còn dùng**: mọi pha SC2 nay dùng `.NET` native (KerberosRequestorSecurityToken); giữ dòng này chỉ để ghi nhận thiết kế cũ. Xem `docs/PROVENANCE_detection_rules.md` §4 |
| SharpHound | SpecterOps — https://github.com/SpecterOps/BloodHound | Apache-2.0 / GPLv3 (xem repo) |
| Atomic Red Team (mẫu lệnh tham chiếu) | Red Canary — https://github.com/redcanaryco/atomic-red-team | MIT |

## Cơ sở học thuật / phương pháp
- Axelsson, S. (2000). *The Base-Rate Fallacy and the Difficulty of Intrusion Detection.* ACM TISSEC. DOI 10.1145/357830.357849
- Davis & Goadrich (2006). *The Relationship Between Precision-Recall and ROC Curves.* ICML.
- Updyke et al. (2018). *GHOSTS: A Framework for Cyber-Warfare Exercise NPC Simulation.* CMU/SEI.
- J. Atkinson, "Introducing the Funnel of Fidelity", SpecterOps Blog, 20/11/2019. https://specterops.io/blog/2019/11/20/introducing-the-funnel-of-fidelity/
- A. Chuvakin, "Can We Have 'Detection as Code'?", 21/09/2020. https://securityboulevard.com/2020/09/can-we-have-detection-as-code/

## Lưu ý
- Toàn bộ dữ liệu bệnh nhân là giả lập. Mật khẩu chỉ dùng cho lab dùng một lần.
- Lab cố tình cấu hình sai; chỉ chạy trong môi trường cô lập.
