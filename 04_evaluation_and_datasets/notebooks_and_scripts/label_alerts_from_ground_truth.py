#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
label_alerts_from_ground_truth.py

Gan nhan tinh (Static Labeling) cho cac canh bao xuat tu SIEM dua tren moc thoi gian ground truth.
Quy uoc (xem README_DATASET_MANIFEST.md): canh bao roi vao khoang [START, END] cua mot pha tan cong
-> True Positive (TP); canh bao ngoai moi khoang tan cong (sinh tu luu luong nen) -> False Positive (FP).

ĐAU VAO:
  --alerts        CSV canh bao xuat tu Kibana (1 dong = 1 canh bao). Can co:
                    - 1 cot thoi gian (mac dinh '@timestamp')
                    - 1 cot cho biet canh bao thuoc phien ban luat nao (mac dinh 'rule_version', vd V1..V4)
                  (Neu moi phien ban xuat 1 file rieng alerts_iteration_v*.csv thi chay script nay
                   cho tung file, truyen --force-version V1/V2/V3/V4.)
  --ground-truth  Mot hoac nhieu CSV dinh dang 'timestamp,scenario,phase' (START/END moi pha).
                  Vi du file WS01 C:\\ground_truth.csv. Voi SC3 (ground_truth_sql.log), hay chuyen
                  thanh CSV cung dinh dang truoc (vd: SC3-P4,START,<SYSDATETIME>).

ĐAU RA:
  --out           CSV giong --alerts nhung them cot: label (TP/FP), matched_scenario, matched_phase.

Vi du:
  python3 -I label_alerts_from_ground_truth.py \
      --alerts alerts_iteration_v1.csv --force-version V1 \
      --ground-truth ground_truth.csv ground_truth_sql.csv \
      --out alerts_iteration_v1_labeled.csv

  V3 (ap nguong trong script, vd SC1 >= 50 su kien 1644 / 1 phut / source.ip):
  python3 -I label_alerts_from_ground_truth.py \
      --alerts alerts_v3_sc1.csv --force-version V3 --scenario SC1 --match-scenario \
      --threshold 50 --window 1min --group-col source.ip \
      --ground-truth ground_truth.csv ground_truth_sql.csv --out v3_sc1_labeled.csv

  Chon nguong V3: them --sweep 1-30 (thay --threshold/--out khong dung) -> in baseline + bang N.

LUU Y (V3 --threshold auto / --sweep): baseline chi tinh tren su kien TRUOC moc ket thuc baseline, la dong
  (scenario=BASELINE, phase=MARK) trong ground truth do Invoke-ReportBurstCluster.ps1 ghi SAU soak va TRUOC
  cum bao cao + tan cong. Cum bao cao (nhieu hop le dồn) chay SAU moc nen KHONG lot vao baseline: neu cum vuot
  nguong thi V3 bao FP that, khong vuot thi V3 van 0 FP. Thieu moc -> script DUNG, khong tu quay ve first_attack_start.
"""
import argparse
import sys
import pandas as pd


def build_intervals(gt_files, pad="0s"):
    """Doc cac file ground truth -> list cac khoang (scenario, start, end)."""
    frames = []
    for f in gt_files:
        df = pd.read_csv(f)
        need = {"timestamp", "scenario", "phase"}
        if not need.issubset(df.columns) and len(df.columns) == 3:
            # Script kich ban hien ghi C:\ground_truth.csv CO dong header (timestamp,scenario,phase) ->
            # nhanh tren da nhan dung cot. Fallback nay chi cho file CU khong header: doc lai voi ten cot.
            df = pd.read_csv(f, header=None, names=["timestamp", "scenario", "phase"])
        if not need.issubset(df.columns):
            sys.exit(f"[!] {f} thieu cot {need - set(df.columns)} (can: timestamp,scenario,phase)")
        df["timestamp"] = pd.to_datetime(df["timestamp"], utc=True, errors="coerce", format="ISO8601")
        frames.append(df)
    gt = pd.concat(frames, ignore_index=True)

    intervals = []
    # Ghep START -> END theo tung scenario, theo thu tu thoi gian
    for scen, g in gt.sort_values("timestamp").groupby("scenario"):
        if scenario_family(scen) == "BASELINE":
            # Moc ket thuc baseline (BASELINE,MARK) - KHONG phai pha tan cong, bo qua khi dung khoang.
            continue
        starts = g[g["phase"].str.upper() == "START"]["timestamp"].tolist()
        ends = g[g["phase"].str.upper() == "END"]["timestamp"].tolist()
        for i, st in enumerate(starts):
            en = ends[i] if i < len(ends) else None
            if en is None:
                print(f"[i] {scen}: START khong co END tuong ung (bo qua khoang {st}).")
                continue
            if en <= st:
                print(f"[!] {scen}: END <= START ({st}) -> moc ground truth loi, BO QUA pha nay. Kiem tra lai script tan cong.")
                continue
            intervals.append((scen, st - pd.Timedelta(pad), en + pd.Timedelta(pad)))
    if not intervals:
        sys.exit("[!] Khong dung duoc khoang tan cong nao tu ground truth. Kiem tra START/END.")
    # Sap theo thoi gian bat dau (KHONG theo ten scenario): groupby('scenario') tra ve theo thu tu chu cai,
    # vd 'SC3-VAR-AUDITOFF' dung truoc 'SC3-VAR-P2'; neu 2 cua so lo cham nhau, label_rows (break o khop dau)
    # se gan nham pha som hon. Sap theo start -> khop dung pha xay ra truoc ve thoi gian.
    intervals.sort(key=lambda x: x[1])
    print(f"[+] Dung duoc {len(intervals)} khoang tan cong:")
    for scen, st, en in intervals:
        print(f"    {scen}: {st} -> {en}")
    return intervals


def scenario_family(scen):
    """SC1-1A, SC1-1B -> 'SC1'. Dung de doi chieu canh bao voi dung nhom kich ban khi can."""
    return str(scen).split("-")[0].strip().upper()


def apply_threshold(alerts, time_col, group_col, n, window, quiet=False, distinct_col=None):
    """V3 Sigma Correlation -> canh bao.
    event_count (distinct_col=None): dem SO SU KIEN trong [t0, t0+window].
    value_count  (distinct_col set): dem SO GIA TRI RIENG BIET cua distinct_col trong cua so (vd so SPN/ServiceName rieng biet 1 client xin -> kerberoast sweep).
    Moi nhom: lay su kien som nhat chua dung t0, dem trong [t0, t0+window]; >= n -> 1 canh bao, nhay qua het cua so; < n -> bo t0, xet tiep.
    Moc thoi gian canh bao = su kien LAM NGUONG CHAM n (khong phai t0 dau cua so), de --match-scenario gan dung pha (vd sweep 2D) thay vi gan nham pha som nhat trong cung cua so."""
    if group_col and group_col not in alerts.columns:
        sys.exit(f"[!] Khong co cot '{group_col}' de gom nhom. Xem ten cot trong CSV.")
    if distinct_col and distinct_col not in alerts.columns:
        sys.exit(f"[!] Khong co cot '{distinct_col}' de dem gia tri rieng biet. Xem ten cot trong CSV.")
    w = pd.Timedelta(window)
    df = alerts.dropna(subset=[time_col]).sort_values(time_col)
    groups = df.groupby(group_col, dropna=False) if group_col else [("ALL", df)]
    rows = []
    for key, g in groups:
        ts = g[time_col].tolist()
        i = 0
        while i < len(ts):
            j = i
            while j < len(ts) and ts[j] <= ts[i] + w:
                j += 1
            cnt = g.iloc[i:j][distinct_col].nunique() if distinct_col else j - i
            if cnt >= n:
                # Moc canh bao = su kien lam nguong cham n (trigger), khong phai t0.
                if distinct_col:
                    seen, trig = set(), j - 1
                    for k in range(i, j):
                        seen.add(g.iloc[k][distinct_col])
                        if len(seen) >= n:
                            trig = k
                            break
                else:
                    trig = i + n - 1
                r = g.iloc[trig].copy()
                r["event_count"] = cnt
                rows.append(r)
                i = j
            else:
                i += 1
    out = pd.DataFrame(rows, columns=list(alerts.columns) + ["event_count"])
    if not quiet:
        kind = f"{distinct_col} rieng biet" if distinct_col else "su kien"
        print(f"[+] V3: {len(df)} su kien -> {len(out)} canh bao (nguong >= {n} {kind}/{window}, nhom theo {group_col or 'tat ca'})")
    return out


def collapse_to_alerts(alerts, time_col, group_col, window, quiet=False):
    """Gom su kien trong cung cua so [t0, t0+window] thanh 1 CANH BAO (alert-level), cho V1/V2/V4 de dong nhat
    don vi do voi V3 va de Precision khong bi so vong lap script tan cong thao tung.
    PHAI goi SAU label_rows: gom theo (label, matched_scenario, cot nhom) nen su kien nen dau cua so KHONG keo
    ca pha tan cong thanh FP, va cac pha khac nhau khong bi gop. group_col nhan nhieu cot cach nhau boi dau phay
    (vd SC1: account,source.ip). Giu n_events de doi chieu cach dem theo su kien. Xem docs/METHODOLOGY.md muc 1."""
    gcols = [c.strip() for c in str(group_col).split(",") if c.strip()] if group_col else []
    missing = [c for c in gcols if c not in alerts.columns]
    if missing:
        # KHONG thoat: gom theo (label, matched_scenario) van tach TP/FP va cac pha. Chi mat kha nang tach
        # 2 thuc the khac nhau trong cung pha (hiem trong lab 1 ke tan cong). Bao de nguoi chay chon lai cot.
        print(f"[!] --collapse-group thieu cot {missing} (vd 33205/1644 khong co source.ip) -> gom theo "
              f"(label,matched_scenario){'+'+'+'.join(c for c in gcols if c not in missing) if any(c not in missing for c in gcols) else ''}. "
              f"Cot dang co: {list(alerts.columns)}")
        gcols = [c for c in gcols if c not in missing]
    w = pd.Timedelta(window)
    df = alerts.dropna(subset=[time_col]).sort_values(time_col)
    na = alerts[alerts[time_col].isna()].copy()     # dong khong co thoi gian -> giu, se thanh FP
    key_cols = [c for c in ["label", "matched_scenario"] if c in df.columns] + gcols
    groups = df.groupby(key_cols, dropna=False) if key_cols else [("ALL", df)]
    rows = []
    for _, g in groups:
        g = g.sort_values(time_col).reset_index(drop=True)
        ts = g[time_col].tolist()
        i = 0
        while i < len(ts):
            j = i
            while j < len(ts) and ts[j] <= ts[i] + w:
                j += 1
            r = g.iloc[i].copy()           # moc canh bao = su kien dau cua so (trong cung nhan+pha+nhom)
            r["n_events"] = j - i
            rows.append(r)
            i = j
    out = pd.DataFrame(rows, columns=list(alerts.columns) + ["n_events"])
    if len(na):
        na["n_events"] = 1
        out = pd.concat([out, na], ignore_index=True)
    if not quiet:
        print(f"[+] Gom alert-level: {len(df)} su kien -> {len(out)} canh bao "
              f"(cua so {window}, nhom theo {'+'.join(key_cols) if key_cols else 'tat ca'}).")
    return out


def first_attack_start(intervals):
    """Moc bat dau pha tan cong SOM NHAT (chi de tham chieu/kiem tra thu tu)."""
    return min(st for _, st, _ in intervals)


def baseline_cut(gt_files):
    """Moc KET THUC baseline: dong (scenario=BASELINE, phase=MARK) do buoc Invoke-ReportBurstCluster.ps1 ghi
    SAU khi nhieu nen (soak) xong va TRUOC khi chay cum bao cao + tan cong.
    Nguong V3 (auto/sweep) chi tinh tren su kien TRUOC moc nay, nen CUM BAO CAO (chay sau moc) khong lot vao
    baseline: neu cum vuot nguong thi SC3-V3 bao FP (that), con khong vuot thi V3 van 0 FP - bao dung nhu vay.
    Thieu moc -> DUNG han, KHONG am tham quay ve first_attack_start (se tinh nguong lan vao cum bao cao)."""
    cuts = []
    for f in gt_files:
        df = pd.read_csv(f)
        if not {"scenario", "phase", "timestamp"}.issubset(df.columns) and len(df.columns) == 3:
            df = pd.read_csv(f, header=None, names=["timestamp", "scenario", "phase"])
        if not {"scenario", "phase", "timestamp"}.issubset(df.columns):
            continue
        m = df[(df["scenario"].astype(str).str.upper().str.startswith("BASELINE"))
               & (df["phase"].astype(str).str.upper() == "MARK")]
        for t in m["timestamp"].tolist():
            cuts.append(pd.to_datetime(t, utc=True, errors="coerce", format="ISO8601"))
    cuts = [t for t in cuts if pd.notna(t)]
    if not cuts:
        sys.exit("[!] Khong thay moc ket thuc baseline (dong BASELINE,MARK) trong ground truth.\n"
                 "    Chay Invoke-ReportBurstCluster.ps1 (ghi moc BASELINE,MARK roi moi chay cum bao cao) "
                 "SAU khi soak xong va TRUOC khi tan cong.\n"
                 "    Script DUNG tai day, KHONG tu quay ve first_attack_start de tranh tinh nguong lan vao cum bao cao.")
    return min(cuts)


def label_rows(alerts, intervals, time_col, match_scenario, attack_ip=None):
    """Gan TP/FP: canh bao roi trong [START-pad, END+pad] (cung nhom kich ban neu match_scenario) -> TP.
    attack_ip: canh bao trong khoang nhung source.ip khac may tan cong la nhieu nen -> FP."""
    if attack_ip and "source.ip" not in alerts.columns:
        sys.exit("[!] --attack-ip can cot 'source.ip' trong file alerts.")
    labels, matched_scen, matched_phase = [], [], []
    for _, row in alerts.iterrows():
        t = row[time_col]
        hit = None
        if pd.notna(t) and (not attack_ip or str(row["source.ip"]) == attack_ip):
            for scen, st, en in intervals:
                if st <= t <= en:
                    if match_scenario and "scenario" in alerts.columns:
                        if scenario_family(row.get("scenario", "")) != scenario_family(scen):
                            continue
                    hit = (scen, st, en)
                    break
        if hit:
            labels.append("TP"); matched_scen.append(hit[0]); matched_phase.append(f"{hit[1]}..{hit[2]}")
        else:
            labels.append("FP"); matched_scen.append(""); matched_phase.append("")
    alerts = alerts.copy()
    alerts["label"] = labels
    alerts["matched_scenario"] = matched_scen
    alerts["matched_phase"] = matched_phase
    return alerts


def max_count_in_window(df, time_col, group_col, window, distinct_col=None):
    """Gia tri lon nhat trong 1 cua so [t, t+window] cua cung 1 nhom:
    so su kien (distinct_col=None) hoac so gia tri rieng biet cua distinct_col (value_count)."""
    w = pd.Timedelta(window)
    best = 0
    groups = df.groupby(group_col, dropna=False) if group_col else [("ALL", df)]
    for _, g in groups:
        g = g.dropna(subset=[time_col]).sort_values(time_col).reset_index(drop=True)
        ts = g[time_col].tolist()
        j = 0
        for i in range(len(ts)):
            while j < len(ts) and ts[j] <= ts[i] + w:
                j += 1
            cnt = g.iloc[i:j][distinct_col].nunique() if distinct_col else j - i
            best = max(best, cnt)
    return best


def sweep(alerts, intervals, args):
    """V3: in bang nguong N -> so canh bao/TP/FP, kem baseline (su kien ngoai khoang tan cong)."""
    if args.group_col and args.group_col not in alerts.columns:
        sys.exit(f"[!] Khong co cot '{args.group_col}'. Cac cot dang co: {list(alerts.columns)}")
    base = label_rows(alerts, intervals, args.time_col, args.match_scenario, args.attack_ip)
    # BASELINE lay tren su kien TRUOC moc ket thuc baseline (BASELINE,MARK) - khong lan vao cum bao cao chay sau moc,
    # va khong dung nhan ground truth xuyen suot ca tap (tranh data leakage). Chi tinh nguong N tren phan nen sach nay.
    t0 = baseline_cut(args.ground_truth)
    benign = alerts[alerts[args.time_col] < t0]
    attack = base[base["label"] == "TP"]
    dc = getattr(args, "distinct_col", None)
    b_max = max_count_in_window(benign, args.time_col, args.group_col, args.window, dc)
    a_max = max_count_in_window(attack, args.time_col, args.group_col, args.window, dc)
    unit = f"{dc} rieng biet" if dc else "su kien"
    print(f"[+] Su kien: {len(base)} (trong khoang tan cong: {len(attack)}, baseline [truoc moc ket thuc baseline < {t0}]: {len(benign)})")
    print(f"[+] Cua so {args.window}, nhom theo {args.group_col or 'tat ca'} (dem {unit}):")
    print(f"    max BASELINE / 1 cua so / 1 nhom = {b_max}")
    print(f"    max TAN CONG / 1 cua so / 1 nhom = {a_max}")
    print(f"    -> Nguong theo baseline (khong FP tren nen) = {b_max + 1}")
    lo, hi = (int(x) for x in args.sweep.split("-"))
    print("\n  N | alerts | TP_raw | FP | phat_hien_kich_ban")
    for n in range(lo, hi + 1):
        out = apply_threshold(alerts, args.time_col, args.group_col, n, args.window, quiet=True, distinct_col=dc)
        lab = label_rows(out, intervals, args.time_col, args.match_scenario, args.attack_ip)
        tp = int((lab["label"] == "TP").sum()); fp = int((lab["label"] == "FP").sum())
        fams = sorted(set(scenario_family(s) for s in lab.loc[lab["label"] == "TP", "matched_scenario"]))
        print(f"{n:>3} | {len(lab):>6} | {tp:>6} | {fp:>2} | {','.join(fams) or '-'}")


def main():
    ap = argparse.ArgumentParser(description="Gan nhan TP/FP cho canh bao SIEM theo ground truth.")
    ap.add_argument("--alerts", required=True, help="CSV canh bao xuat tu Kibana")
    ap.add_argument("--ground-truth", nargs="+", required=True, help="Mot/nhieu CSV timestamp,scenario,phase")
    ap.add_argument("--out", default=None, help="CSV ket qua co cot label")
    ap.add_argument("--time-col", default="@timestamp", help="Ten cot thoi gian trong file alerts")
    ap.add_argument("--version-col", default="rule_version", help="Ten cot phien ban luat")
    ap.add_argument("--force-version", default=None, help="Gan cung 1 phien ban (vd V1) neu file khong co cot do")
    ap.add_argument("--match-scenario", action="store_true",
                    help="Chi tinh TP khi canh bao trung dung nhom kich ban (can cot 'scenario' trong alerts).")
    ap.add_argument("--attack-ip", default=None,
                    help="Chi tinh TP khi source.ip = IP nay (SC1: 1644 nen cua DC01 roi trung khoang tan cong se la FP).")
    ap.add_argument("--exclude-source-ip", "--baseline-exclude-ip", dest="exclude_source_ip", default=None,
                    help="Loai HOAN TOAN source.ip nay khoi pham vi luat (ca luc tinh nguong, ap nguong LAN gan nhan) "
                         "- vd SC1-V3 loai DC01 172.31.10.10 vi DC tu truy van LDAP noi bo rat nhieu, khong thuoc "
                         "pham vi 'may tram quet LDAP'. Luat SC1-V3/KQL cung loai DC01 nen offline va luat nhat quan. "
                         "(Ten cu --baseline-exclude-ip van dung duoc.)")
    ap.add_argument("--pad", default="0s",
                    help="Noi moi khoang [START-pad, END+pad] (vd 5s): bu lech dong ho giua cac may + do tre ghi log.")
    ap.add_argument("--scenario", default=None,
                    help="Gan cung cot 'scenario' (vd SC1) khi moi file CSV la 1 saved query cua 1 kich ban.")
    # V3: ap nguong trong script (saved query Kibana khong tu dem theo cua so)
    ap.add_argument("--threshold", default=None,
                    help="V3: so su kien toi thieu trong 1 cua so -> 1 canh bao. 'auto' = max baseline + 1 (quy tac chon nguong cua do an).")
    ap.add_argument("--window", default="1min", help="V3: do dai cua so (vd 1min, 10min)")
    ap.add_argument("--group-col", default=None, help="V3: cot gom nhom (vd source.ip, winlog.event_data.TargetUserName)")
    ap.add_argument("--distinct-col", default=None,
                    help="V3 value_count: dem SO GIA TRI RIENG BIET cua cot nay trong cua so thay vi dem su kien (vd winlog.event_data.ServiceName cho kerberoast sweep SC2).")
    ap.add_argument("--sweep", default=None,
                    help="V3: thu nguong trong khoang (vd 1-30), in bang + baseline roi thoat, KHONG ghi --out.")
    ap.add_argument("--collapse-window", default=None,
                    help="V1/V2/V4 (alert-level): gom su kien trong 1 cua so (vd 5min) cung (nhan,pha,nhom) thanh 1 CANH BAO "
                         "-> dong nhat don vi do voi V3, Precision khong bi so vong lap thao tung. KHONG dung voi --threshold "
                         "(V3 da alert-level). Chon cua so TRUOC khi xem so; gom chay SAU khi gan nhan.")
    ap.add_argument("--collapse-group", default="source.ip",
                    help="Cot gom nhom khi --collapse-window, nhieu cot cach nhau boi dau phay. Chon dung kich ban (truong "
                         "33205/1644 khong co source.ip se bao loi): SC1 'source.ip' (hoac 'winlog.event_data.SubjectUserName,source.ip'); "
                         "SC2 'winlog.event_data.TargetUserName'; SC3 'winlog.event_data.server_principal_name'; 4104 'winlog.user.name'.")
    args = ap.parse_args()

    if not args.sweep and not args.out:
        sys.exit("[!] Can --out (tru khi dung --sweep).")
    intervals = build_intervals(args.ground_truth, args.pad)

    alerts = pd.read_csv(args.alerts)
    if args.time_col not in alerts.columns:
        sys.exit(f"[!] File alerts khong co cot thoi gian '{args.time_col}'. Dung --time-col de chi dinh.")
    alerts[args.time_col] = pd.to_datetime(alerts[args.time_col], utc=True, errors="coerce", format="ISO8601")
    n_bad = int(alerts[args.time_col].isna().sum())
    if n_bad:
        print(f"[!] {n_bad} dong khong doc duoc thoi gian (khong phai ISO 8601) -> bi tinh FP. Kiem dateFormat Kibana.")

    if args.exclude_source_ip:
        if "source.ip" in alerts.columns:
            before = len(alerts)
            alerts = alerts[alerts["source.ip"].astype(str) != str(args.exclude_source_ip)].copy()
            print(f"[+] Loai source.ip={args.exclude_source_ip} khoi pham vi luat (nhat quan voi KQL SC1-V3): {before} -> {len(alerts)} dong.")
        else:
            print("[!] --exclude-source-ip duoc dat nhung file alerts khong co cot 'source.ip' -> bo qua.")

    if args.scenario:
        alerts["scenario"] = args.scenario

    if args.sweep:
        sweep(alerts, intervals, args)
        return

    if args.threshold:
        if str(args.threshold).lower() == "auto":
            # Baseline = su kien TRUOC moc ket thuc baseline (BASELINE,MARK) - khong lan vao cum bao cao chay sau moc,
            # khong dung nhan ground truth xuyen suot ca tap (tranh data leakage). N = max baseline + 1.
            # seed_2: KHONG tinh lai auto, truyen thang N cua seed_1 (--threshold <N>) de danh gia cung nguong.
            t0 = baseline_cut(args.ground_truth)
            benign = alerts[alerts[args.time_col] < t0]
            n = max_count_in_window(benign, args.time_col, args.group_col, args.window, args.distinct_col) + 1
            print(f"[+] V3 nguong auto = max baseline (truoc moc ket thuc baseline < {t0}) + 1 = {n}")
        else:
            n = int(args.threshold)
        alerts = apply_threshold(alerts, args.time_col, args.group_col, n, args.window, distinct_col=args.distinct_col)

    if args.force_version:
        alerts["rule_version"] = args.force_version
    elif args.version_col in alerts.columns:
        alerts["rule_version"] = alerts[args.version_col]
    else:
        alerts["rule_version"] = "UNKNOWN"

    # Gan nhan TRUOC roi moi gom alert-level: neu gom truoc, su kien nen o dau cua so se gan nham ca pha tan cong
    # thanh FP va lam mat pha. --collapse-window (V1/V2/V4) khong di cung --threshold (V3 da alert-level).
    alerts = label_rows(alerts, intervals, args.time_col, args.match_scenario, args.attack_ip)
    if args.collapse_window and not args.threshold:
        alerts = collapse_to_alerts(alerts, args.time_col, args.collapse_group, args.collapse_window)
    alerts.to_csv(args.out, index=False)

    n_tp = int((alerts["label"] == "TP").sum()); n_fp = int((alerts["label"] == "FP").sum())
    print(f"[+] Da ghi {args.out}: {len(alerts)} canh bao -> TP(raw)={n_tp}, FP={n_fp}")
    print("    (TP dem theo tung canh bao; Precision va Detection Rate tinh o calculate_confusion_matrix.py.)")


if __name__ == "__main__":
    main()
