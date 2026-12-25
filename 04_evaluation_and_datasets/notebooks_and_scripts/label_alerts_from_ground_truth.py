#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
label_alerts_from_ground_truth.py

Gan nhan tinh (Static Labeling) cho cac canh bao xuat tu SIEM dua tren moc thoi gian ground truth.
Quy uoc (xem README_DATASET_MANIFEST.md): canh bao roi vao khoang [START, END] cua mot pha tan cong
-> True Positive (TP); canh bao ngoai moi khoang tan cong (sinh tu luu luong nen) -> False Positive (FP).

Dau vao:
  --alerts        CSV canh bao xuat tu Kibana (1 dong = 1 canh bao). Can co:
                    - 1 cot thoi gian (mac dinh '@timestamp')
                    - 1 cot cho biet canh bao thuoc phien ban luat nao (mac dinh 'rule_version', vd V1..V4)
                  (Neu moi phien ban xuat 1 file rieng alerts_iteration_v*.csv thi chay script nay
                   cho tung file, truyen --force-version V1/V2/V3/V4.)
  --ground-truth  Mot hoac nhieu CSV dinh dang 'timestamp,scenario,phase' (START/END moi pha).
                  Vi du file WS01 C:\\ground_truth.csv. Voi SC3 (ground_truth_sql.log), hay chuyen
                  thanh CSV cung dinh dang truoc (vd: SC3-P4,START,<SYSDATETIME>).

Dau ra:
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
  Kiem V3 co bo lot mot pha khi nen chay cung luc: --overlay SC1-1B (docs/METHODOLOGY.md muc 8).

Luu y (V3 --threshold auto / --sweep): baseline la cac su kien truoc dong BASELINE,MARK trong ground truth (do
  Invoke-ReportBurstCluster.ps1 ghi). Thieu moc thi script dung. Ly do: docs/METHODOLOGY.md muc 4.
"""
import argparse
import ipaddress
import os
import sys
import numpy as np
import pandas as pd


def norm_ip(v):
    """Chuoi -> dia chi IP (bo khoang trang, ngoac vuong, tien to ::ffff:). None neu khong phai IP (rong, '-', 'Internal')."""
    try:
        ip = ipaddress.ip_address(str(v).strip().strip("[]"))
    except ValueError:
        return None
    if ip.version == 6 and ip.ipv4_mapped:
        ip = ip.ipv4_mapped
    return ip


def ip_in_nets(v, nets):
    """True/False neu v la IP hop le, None neu khong phai IP."""
    ip = norm_ip(v)
    return None if ip is None else any(ip in n for n in nets)


def build_intervals(gt_files, pad="0s"):
    """Doc cac file ground truth -> list cac khoang (scenario, start, end)."""
    frames = []
    for f in gt_files:
        df = pd.read_csv(f)
        need = {"timestamp", "scenario", "phase"}
        if not need.issubset(df.columns) and len(df.columns) == 3:
            # File khong co dong header: doc lai voi ten cot.
            df = pd.read_csv(f, header=None, names=["timestamp", "scenario", "phase"])
        if not need.issubset(df.columns):
            sys.exit(f"[!] {f} thieu cot {need - set(df.columns)} (can: timestamp,scenario,phase)")
        df["timestamp"] = pd.to_datetime(df["timestamp"], utc=True, errors="coerce", format="ISO8601")
        frames.append(df)
    gt = pd.concat(frames, ignore_index=True)

    intervals = []
    # Ghep START -> END theo tung scenario, theo thu tu thoi gian
    for scen, g in gt.sort_values("timestamp").groupby("scenario"):
        if scenario_family(scen) in ("BASELINE", "DRIFT"):
            # Moc ket thuc baseline va cum bao cao hop le cua dot bien the (RUNBOOK muc 6c) khong phai pha tan cong, bo qua khi dung khoang.
            continue
        starts = g[g["phase"].str.upper() == "START"]["timestamp"].tolist()
        ends = g[g["phase"].str.upper() == "END"]["timestamp"].tolist()
        for i, st in enumerate(starts):
            en = ends[i] if i < len(ends) else None
            if en is None:
                print(f"[i] {scen}: START khong co END tuong ung (bo qua khoang {st}).")
                continue
            if en <= st:
                print(f"[!] {scen}: END <= START ({st}) -> moc ground truth loi, bo qua pha nay. Kiem tra lai script tan cong.")
                continue
            intervals.append((scen, st - pd.Timedelta(pad), en + pd.Timedelta(pad)))
    if not intervals:
        sys.exit("[!] Khong dung duoc khoang tan cong nao tu ground truth. Kiem tra START/END.")
    # Sap theo gio bat dau vi label_rows lay khoang khop dau tien.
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
    event_count (distinct_col=None): dem so su kien trong [t0, t0+window].
    value_count  (distinct_col set): dem so gia tri rieng biet cua distinct_col trong cua so (vd so SPN/ServiceName rieng biet 1 client xin -> kerberoast sweep).
    >= n -> 1 canh bao tai su kien lam nguong cham n, roi nhay qua het cua so (REPLAY_RUNBOOK phu luc B)."""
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
                        v = g.iloc[k][distinct_col]
                        if pd.notna(v):              # nunique() o tren cung bo qua o trong
                            seen.add(v)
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
    """Gom su kien trong cung cua so [t0, t0+window] thanh 1 canh bao (alert-level), cho V1/V2/V4 de dong nhat
    don vi do voi V3. Goi sau label_rows, nhom theo (label, matched_scenario, group_col); group_col nhan nhieu cot cach
    nhau boi dau phay. n_events = so su kien da gom. Ly do: docs/METHODOLOGY.md muc 1 va 8."""
    gcols = [c.strip() for c in str(group_col).split(",") if c.strip()] if group_col else []
    missing = [c for c in gcols if c not in alerts.columns]
    if missing:
        # Khong thoat: van gom duoc theo (label, matched_scenario), chi bao de chon lai cot.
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


def count_unlabeled_collapse(alerts, time_col, group_col, window):
    """Doi chung cho collapse_to_alerts: gom theo (group_col, cua so) nhu SIEM, khong dung nhan. Cua so co it nhat 1 su kien
    tan cong -> TP, con lai FP. Tra ve (TP, FP). Xem docs/METHODOLOGY.md muc 8."""
    gcols = [c.strip() for c in str(group_col).split(",") if c.strip() in alerts.columns] if group_col else []
    w = pd.Timedelta(window)
    df = alerts.dropna(subset=[time_col]).sort_values(time_col)
    tp, fp = 0, int(alerts[time_col].isna().sum())
    for _, g in (df.groupby(gcols, dropna=False) if gcols else [("ALL", df)]):
        ts, lab = g[time_col].tolist(), g["label"].tolist()
        i = 0
        while i < len(ts):
            j = i
            while j < len(ts) and ts[j] <= ts[i] + w:
                j += 1
            if "TP" in lab[i:j]:
                tp += 1
            else:
                fp += 1
            i = j
    return tp, fp


def baseline_cut(gt_files):
    """Moc ket thuc baseline: dong BASELINE,MARK trong ground truth. Thieu moc thi dung, khong doan moc khac."""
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
                 "    Chay Invoke-ReportBurstCluster.ps1 sau khi soak xong va truoc khi tan cong (guide 6.1).")
    return min(cuts)


def baseline_events(alerts, gt_files, time_col):
    """Su kien truoc moc BASELINE,MARK. Rong thi dung: N = 0 + 1 = 1 se bien moi su kien thanh canh bao."""
    t0 = baseline_cut(gt_files)
    benign = alerts[alerts[time_col] < t0]
    if benign.empty:
        sys.exit(f"[!] Khong co su kien nen nao truoc moc baseline {t0}, khong tinh duoc nguong.\n"
                 "    Kiem nhieu nen da sinh log chua (guide 8.2, 8.4) va gio cua moc BASELINE,MARK.")
    return benign, t0


def label_rows(alerts, intervals, time_col, match_scenario, attack_ip=None):
    """Gan TP/FP: canh bao roi trong [START-pad, END+pad] (cung nhom kich ban neu match_scenario) -> TP.
    attack_ip: canh bao trong khoang nhung source.ip khac may tan cong la nhieu nen -> FP."""
    if attack_ip and "source.ip" not in alerts.columns:
        sys.exit("[!] --attack-ip can cot 'source.ip' trong file alerts.")
    atk = norm_ip(attack_ip) if attack_ip else None
    if attack_ip and atk is None:
        sys.exit(f"[!] --attack-ip '{attack_ip}' khong phai dia chi IP.")
    labels, matched_scen, matched_phase = [], [], []
    for _, row in alerts.iterrows():
        t = row[time_col]
        hit = None
        if pd.notna(t) and (atk is None or norm_ip(row["source.ip"]) == atk):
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
    benign, t0 = baseline_events(alerts, args.ground_truth, args.time_col)
    attack = base[base["label"] == "TP"]
    dc = getattr(args, "distinct_col", None)
    b_max = max_count_in_window(benign, args.time_col, args.group_col, args.window, dc)
    a_max = max_count_in_window(attack, args.time_col, args.group_col, args.window, dc)
    unit = f"{dc} rieng biet" if dc else "su kien"
    print(f"[+] Su kien: {len(base)} (trong khoang tan cong: {len(attack)}, baseline [truoc moc ket thuc baseline < {t0}]: {len(benign)})")
    print(f"[+] Cua so {args.window}, nhom theo {args.group_col or 'tat ca'} (dem {unit}):")
    print(f"    max BASELINE / 1 cua so / 1 nhom = {b_max}")
    print(f"    max tan cong / 1 cua so / 1 nhom = {a_max}")
    print(f"    -> Nguong theo baseline (khong FP tren nen) = {b_max + 1}")
    lo, hi = (int(x) for x in args.sweep.split("-"))
    print("\n  N | alerts | TP_raw | FP | phat_hien_kich_ban")
    for n in range(lo, hi + 1):
        out = apply_threshold(alerts, args.time_col, args.group_col, n, args.window, quiet=True, distinct_col=dc)
        lab = label_rows(out, intervals, args.time_col, args.match_scenario, args.attack_ip)
        tp = int((lab["label"] == "TP").sum()); fp = int((lab["label"] == "FP").sum())
        fams = sorted(set(scenario_family(s) for s in lab.loc[lab["label"] == "TP", "matched_scenario"]))
        print(f"{n:>3} | {len(lab):>6} | {tp:>6} | {fp:>2} | {','.join(fams) or '-'}")


def overlay(alerts, intervals, args, step="5s"):
    """Dat cac su kien cua mot pha tan cong len moi vi tri trong baseline (buoc 5 giay) roi hoi V3 co bao khong.
    N = max baseline + 1 nen baseline mot minh khong bao; vi tri nao vuot N la nho cong them su kien tan cong.
    Tan cong chay sau khi nen dung, nen phep nay cho biet ket luan 'V3 bo lot' phu thuoc nen toi muc nao."""
    name = args.overlay.strip().upper()
    iv = [x for x in intervals if str(x[0]).strip().upper() == name]
    if not iv:
        sys.exit(f"[!] --overlay: ground truth khong co pha {name}.")
    if not args.group_col or args.distinct_col:
        sys.exit("[!] --overlay can --group-col va chi dung cho luat dem su kien (khong dung voi --distinct-col).")
    lab = label_rows(alerts, iv, args.time_col, args.match_scenario, args.attack_ip)
    atk = lab[lab["label"] == "TP"]
    if atk.empty:
        sys.exit(f"[!] --overlay: khong co su kien nao trong pha {name}.")
    groups = atk[args.group_col].unique()
    if len(groups) != 1:
        sys.exit(f"[!] --overlay: su kien cua {name} thuoc nhieu nhom {list(groups)}, can --attack-ip de loc.")
    benign, t0 = baseline_events(alerts, args.ground_truth, args.time_col)
    if not args.threshold:
        sys.exit("[!] --overlay can --threshold (auto o seed_1, <N> cua seed_1 o seed_2).")
    n = (max_count_in_window(benign, args.time_col, args.group_col, args.window) + 1
         if str(args.threshold).lower() == "auto" else int(args.threshold))
    ns = lambda s: np.sort(s.dropna().map(lambda t: t.value).to_numpy(dtype="int64"))
    base, a = ns(benign.loc[benign[args.group_col] == groups[0], args.time_col]), ns(atk[args.time_col])
    if not len(base):
        sys.exit(f"[!] --overlay: baseline khong co su kien nao cua nhom {groups[0]}.")
    w = pd.Timedelta(args.window).value
    last = base[-1] - (a[-1] - a[0])
    if last < base[0]:
        sys.exit(f"[!] --overlay: pha {name} dai hon baseline cua nhom {groups[0]}, khong dat vua.")
    peaks = []
    for start in range(int(base[0]), int(last) + 1, pd.Timedelta(step).value):
        t = np.sort(np.concatenate([base, a - a[0] + start]))
        peaks.append(int((np.searchsorted(t, t + w, side="right") - np.arange(len(t))).max()))
    hit = sum(p >= n for p in peaks)
    alone = int((np.searchsorted(a, a + w, side="right") - np.arange(len(a))).max())
    print(f"[+] Chong pha {name} ({len(a)} su kien, max {alone}/{args.window}) len baseline cua {groups[0]} ({len(base)} su kien), N = {n}")
    print(f"    So vi tri thu (buoc {step}): {len(peaks)}")
    print(f"    So vi tri V3 bao: {hit} ({hit / len(peaks):.1%}), max su kien/cua so qua cac vi tri: {min(peaks)}..{max(peaks)}")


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
                    help="Danh sach IP/CIDR cach nhau dau phay, loai khoi pham vi luat (ca luc tinh nguong, ap nguong lan gan nhan). "
                         "Dong khong co source.ip hop le cung bi loai vi luat gom theo nguon. Vd SC1-V3: "
                         "'172.31.10.10,127.0.0.0/8,::1,fe80::/10' (DC01 tu truy van LDAP qua IP rieng, loopback, link-local). "
                         "Luat SC1-V3/KQL loai cung pham vi. (Ten cu --baseline-exclude-ip van dung duoc.)")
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
                    help="V3 value_count: dem so gia tri rieng biet cua cot nay trong cua so thay vi dem su kien (vd winlog.event_data.ServiceName cho kerberoast sweep SC2).")
    ap.add_argument("--sweep", default=None,
                    help="V3: thu nguong trong khoang (vd 1-30), in bang + baseline roi thoat, khong ghi --out.")
    ap.add_argument("--overlay", default=None,
                    help="V3: chong su kien cua mot pha (vd SC1-1B) len moi vi tri cua baseline, in ti le vi tri vuot nguong roi thoat. "
                         "Can --threshold, --group-col, --window.")
    ap.add_argument("--collapse-window", default=None,
                    help="V1/V2/V4 (alert-level): gom su kien trong 1 cua so (vd 5min) cung (nhan,pha,nhom) thanh 1 canh bao "
                         "-> dong nhat don vi do voi V3, Precision khong bi so vong lap thao tung. Khong dung voi --threshold "
                         "(V3 da alert-level). Chon cua so truoc khi xem so; gom chay sau khi gan nhan.")
    ap.add_argument("--collapse-group", default="",
                    help="Cot gom nhom khi --collapse-window, nhieu cot cach nhau boi dau phay. Mac dinh rong = chi gom theo "
                         "(label,matched_scenario). Chon dung kich ban (truong "
                         "33205/1644 khong co source.ip se bao loi): SC1 'source.ip' (hoac 'winlog.event_data.SubjectUserName,source.ip'); "
                         "SC2 'winlog.event_data.TargetUserName'; SC3 'winlog.event_data.server_principal_name'; 4104 'winlog.user.name'.")
    ap.add_argument("--collapse-check", default=None,
                    help="CSV de ghi noi them 1 dong TP/FP theo hai cach gom (co nhan / khong nhan) cua file nay. Dung voi --collapse-window.")
    args = ap.parse_args()

    if not args.sweep and not args.overlay and not args.out:
        sys.exit("[!] Can --out (tru khi dung --sweep hoac --overlay).")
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
            nets = [ipaddress.ip_network(x.strip(), strict=False) for x in args.exclude_source_ip.split(",") if x.strip()]
            m = alerts["source.ip"].map(lambda v: ip_in_nets(v, nets))
            n_noip, n_ex = int(m.isna().sum()), int((m == True).sum())  # noqa: E712
            alerts = alerts[m == False].copy()  # noqa: E712
            print(f"[+] Loai {n_ex} dong co source.ip thuoc {args.exclude_source_ip} va {n_noip} dong khong co IP hop le "
                  f"(nhat quan voi KQL SC1-V3): con {len(alerts)} dong.")
        else:
            print("[!] --exclude-source-ip duoc dat nhung file alerts khong co cot 'source.ip' -> bo qua.")

    if args.scenario:
        alerts["scenario"] = args.scenario

    if args.sweep:
        sweep(alerts, intervals, args)
        return

    if args.overlay:
        overlay(alerts, intervals, args)
        return

    if args.threshold:
        if str(args.threshold).lower() == "auto":
            # N = max baseline + 1. seed_2 khong tinh lai auto ma truyen N cua seed_1 (--threshold <N>).
            benign, t0 = baseline_events(alerts, args.ground_truth, args.time_col)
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

    # Gan nhan truoc, gom sau (docs/METHODOLOGY.md muc 8). V3 da o muc canh bao nen khong gom.
    alerts = label_rows(alerts, intervals, args.time_col, args.match_scenario, args.attack_ip)
    if args.collapse_window and not args.threshold:
        raw = alerts
        alerts = collapse_to_alerts(raw, args.time_col, args.collapse_group, args.collapse_window)
        if args.collapse_check:
            tp_u, fp_u = count_unlabeled_collapse(raw, args.time_col, args.collapse_group, args.collapse_window)
            row = pd.DataFrame([{"rule_version": args.force_version, "scenario": args.scenario,
                                 "TP": int((alerts["label"] == "TP").sum()), "FP": int((alerts["label"] == "FP").sum()),
                                 "TP_khong_nhan": tp_u, "FP_khong_nhan": fp_u}])
            row.to_csv(args.collapse_check, mode="a", index=False, header=not os.path.exists(args.collapse_check))
    alerts.to_csv(args.out, index=False)

    n_tp = int((alerts["label"] == "TP").sum()); n_fp = int((alerts["label"] == "FP").sum())
    print(f"[+] Da ghi {args.out}: {len(alerts)} canh bao -> TP(raw)={n_tp}, FP={n_fp}")
    print("    (TP dem theo tung canh bao; Precision va Detection Rate tinh o calculate_confusion_matrix.py.)")


if __name__ == "__main__":
    main()
