<#
.SYNOPSIS
    Test-GroundTruth.ps1
    Kiểm mốc ground truth ngay sau khi tấn công, trước khi Stop máy. Chỉ đọc file, không sửa gì.
.DESCRIPTION
    Lỗi (phải thu lại): thiếu pha, START/END không thành cặp, END < START, khoảng cách tới pha sau < 1 giây hoặc 2 pha chồng nhau,
      2B/2D cách pha SC2 trước < 600 giây, 1C cách 1B < 60 giây, thiếu mốc BASELINE,MARK hoặc mốc nằm sai chỗ,
      mốc cụm báo cáo (DRIFT) không đủ một cặp hoặc nằm chung file với tập chính.
    Cảnh báo (xem lại): khoảng cách < 10 giây (bước gán nhãn nới mỗi đầu 5 giây nên 2 pha sẽ chạm nhau),
      P3 -> P4C, P4C -> P4 cách nhau < 60 giây, pha chạy 2 lần, pha quá ngắn (< 50 ms, kể cả END = START) hoặc quá dài.
.EXAMPLE
    .\Test-GroundTruth.ps1 -Path C:\ground_truth.csv            # WS01
    .\Test-GroundTruth.ps1 -Path C:\ground_truth_sql.log        # SRV02
    .\Test-GroundTruth.ps1 -Path C:\ground_truth_drift.csv      # WS01, đợt biến thể của seed_2 (guide §8.6a)
#>
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [string[]]$Expected
)
$ErrorActionPreference = "Stop"
$Inv = [Globalization.CultureInfo]::InvariantCulture
# Đọc theo byte rồi tự nhận encoding, giống convert_sqlcmd_gt_log.py. Out-File/Tee-Object -Append của PowerShell 5.1
# vào file 0 byte ra UTF-16LE không BOM, Get-Content trần sẽ đọc thành ký tự xen \x00 và regex không khớp.
$raw = [IO.File]::ReadAllBytes($Path)
if ($raw.Length -ge 3 -and $raw[0] -eq 0xEF -and $raw[1] -eq 0xBB -and $raw[2] -eq 0xBF) { $text = [Text.Encoding]::UTF8.GetString($raw, 3, $raw.Length - 3) }
elseif ($raw.Length -ge 2 -and $raw[0] -eq 0xFF -and $raw[1] -eq 0xFE) { $text = [Text.Encoding]::Unicode.GetString($raw, 2, $raw.Length - 2) }
elseif ($raw.Length -ge 2 -and $raw[0] -eq 0xFE -and $raw[1] -eq 0xFF) { $text = [Text.Encoding]::BigEndianUnicode.GetString($raw, 2, $raw.Length - 2) }
else {
    $n = [Math]::Min($raw.Length, 4000); $nulOdd = 0; $nulEven = 0
    for ($k = 0; $k -lt $n; $k++) { if ($raw[$k] -eq 0) { if ($k % 2) { $nulOdd++ } else { $nulEven++ } } }
    if (($nulOdd + $nulEven) -gt $n / 4) {
        $enc = if ($nulOdd -ge $nulEven) { [Text.Encoding]::Unicode } else { [Text.Encoding]::BigEndianUnicode }
        $text = $enc.GetString($raw)
    } else { $text = [Text.Encoding]::UTF8.GetString($raw) }
}
$lines = @($text -split "`r?`n")
$marks = @()
$baselineMarks = @()
$driftMarks = @()

for ($i = 0; $i -lt $lines.Count; $i++) {
    $l = $lines[$i].Trim()
    if ($l -match '^"?(\d{4}-\d\d-\d\dT[^",]+)"?,"?BASELINE"?,"?MARK"?$') {
        # Mốc kết thúc baseline (không phải pha tấn công) do Invoke-ReportBurstCluster.ps1 ghi.
        $baselineMarks += [DateTimeOffset]::Parse($Matches[1], $Inv)
    } elseif ($l -match '^"?(\d{4}-\d\d-\d\dT[^",]+)"?,"?DRIFT"?,"?(START|END)"?$') {
        # Cụm báo cáo hợp lệ ở đợt biến thể của seed_2, không phải pha tấn công.
        $driftMarks += [pscustomobject]@{ Kind = $Matches[2]; Time = [DateTimeOffset]::Parse($Matches[1], $Inv) }
    } elseif ($l -match '^"?(\d{4}-\d\d-\d\dT[^",]+)"?,"?([^",]+)"?,"?(START|END)"?$') {
        # ground_truth.csv
        $marks += [pscustomobject]@{ Phase = $Matches[2]; Kind = $Matches[3]; Time = [DateTimeOffset]::Parse($Matches[1], $Inv) }
    } elseif ($l -match '^(\w+)_(BatDau|KetThuc)$') {
        # ground_truth_sql.log: nhãn, sau đó vài dòng mới tới thời gian.
        # Chuẩn hóa tên pha trùng với convert_sqlcmd_gt_log.py (quy ước chung cả repo):
        #   VARIANT_P2 -> SC3-VAR-P2 ; VARIANT_AUDITOFF -> SC3-VAR-AUDITOFF ; VARIANT (cũ) -> SC3-VAR-AUDITFIRST ;
        #   còn lại P3/P4/... -> SC3-P3/SC3-P4...
        $base = $Matches[1]
        if ($base -ieq 'VARIANT') {
            $phase = 'SC3-VAR-AUDITFIRST'
        } elseif ($base -imatch '^VARIANT_(.+)$') {
            $phase = "SC3-VAR-$($Matches[1])"
        } else {
            $phase = "SC3-$base"
        }
        $kind = if ($l -match '_BatDau$') { 'START' } else { 'END' }
        $time = $null
        for ($j = $i + 1; $j -lt [Math]::Min($i + 15, $lines.Count); $j++) {
            if ($lines[$j] -match '\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+') { $time = [DateTimeOffset]::Parse($Matches[0] + "Z", $Inv); break }
        }
        if ($time) { $marks += [pscustomobject]@{ Phase = $phase; Kind = $kind; Time = $time } }
    }
}
# File của đợt biến thể §8.6a: có mốc DRIFT, 2C hoặc một trong ba ca tài khoản dịch vụ bị chiếm.
$isDrift = $driftMarks.Count -gt 0 -or @($marks.Phase | Where-Object { $_ -in 'SC2-2C', 'SC2-VAR-SPN', 'SC3-VAR-UPDATE', 'SC3-VAR-SYNCREAD' }).Count -gt 0
if (-not $Expected) {
    $variantPhases = @($marks.Phase | Where-Object { $_ -like 'SC3-VAR-*' } | Select-Object -Unique)
    if ($isDrift) { $Expected = 'SC2-2C', 'SC2-VAR-SPN', 'SC3-VAR-UPDATE', 'SC3-VAR-SYNCREAD' }   # đợt biến thể §8.6a
    elseif ($variantPhases.Count) { $Expected = $variantPhases }   # biến thể SC3 "tắt audit trước": SC3-VAR-P2 + SC3-VAR-AUDITOFF
    elseif ($marks.Phase -like 'SC3-*') { $Expected = 'SC3-P2', 'SC3-P3', 'SC3-P4', 'SC3-P4C', 'SC3-P5' }
    else { $Expected = 'SC1-1A', 'SC1-1B', 'SC1-1C', 'SC2-2A', 'SC2-2B', 'SC2-2D' }
}

$errors = @(); $warnings = @(); $spans = @()
foreach ($p in $Expected) { if ($marks.Phase -notcontains $p) { $errors += "${p}: thieu, khong co moc nao." } }

foreach ($g in ($marks | Group-Object Phase)) {
    $s = @($g.Group | Where-Object Kind -eq 'START'); $e = @($g.Group | Where-Object Kind -eq 'END')
    if ($s.Count -ne $e.Count) { $errors += "$($g.Name): $($s.Count) START nhung $($e.Count) END." }
    if ($s.Count -gt 1) { $warnings += "$($g.Name): chay $($s.Count) lan, ca $($s.Count) khoang deu duoc tinh la tan cong." }
    for ($k = 0; $k -lt [Math]::Min($s.Count, $e.Count); $k++) {
        $sec = ($e[$k].Time - $s[$k].Time).TotalSeconds
        $spans += [pscustomobject]@{ Phase = $g.Name; Start = $s[$k].Time; End = $e[$k].Time; Seconds = [Math]::Round($sec, 3) }
        # SC1-1B cố ý chạy chậm nên được phép dài hơn
        $max = if ($g.Name -eq 'SC1-1B') { 3600 } else { 300 }
        if ($sec -lt 0) { $errors += "$($g.Name): END < START." }
        elseif ($sec -lt 0.05) { $warnings += "$($g.Name): chi dai $([Math]::Round($sec * 1000, 1)) ms, kiem tra xem log co su kien khong." }
        elseif ($sec -gt $max) { $warnings += "$($g.Name): dai $([Math]::Round($sec)) giay (> $max)." }
    }
}
$spans = @($spans | Sort-Object Start)
for ($k = 1; $k -lt $spans.Count; $k++) {
    $gap = ($spans[$k].Start - $spans[$k - 1].End).TotalSeconds
    $msg = "$($spans[$k - 1].Phase) -> $($spans[$k].Phase): cach nhau $([Math]::Round($gap, 3)) giay"
    if ($gap -lt 1) { $errors += "$msg (can >= 1)." } elseif ($gap -lt 10) { $warnings += "$msg (nen >= 10)." }
}

# SC2-2D cách pha SC2 trước >= 600 giây để không chung cửa sổ 10 phút của SC2-V3.
$d2d = @($spans | Where-Object Phase -eq 'SC2-2D')
if ($d2d.Count) {
    $prevSc2 = @($spans | Where-Object { $_.Phase -like 'SC2-*' -and $_.Phase -ne 'SC2-2D' -and $_.End -le $d2d[0].Start } | Sort-Object End)
    if ($prevSc2.Count) {
        $gap2d = ($d2d[0].Start - $prevSc2[-1].End).TotalSeconds
        if ($gap2d -lt 600) {
            $errors += "SC2-2D cach pha SC2 truoc ($($prevSc2[-1].Phase)) chi $([Math]::Round($gap2d)) giay (can >= 600 de khong chung cua so 10 phut cua V3)."
        }
    }
}

# SC2-2B cách SC2-2A >= 600 giây, cùng lý do.
$a2 = @($spans | Where-Object Phase -eq 'SC2-2A')
$b2 = @($spans | Where-Object Phase -eq 'SC2-2B')
if ($a2.Count -and $b2.Count) {
    $gap2b = ($b2[0].Start - $a2[-1].End).TotalSeconds
    if ($gap2b -lt 600) {
        $errors += "SC2-2B cach SC2-2A chi $([Math]::Round($gap2b)) giay (can >= 600 de khong chung cua so 10 phut cua V3)."
    }
}

# SC1-1C cách SC1-1B >= 60 giây để không chung cửa sổ 1 phút của SC1-V3.
$b1c = @($spans | Where-Object Phase -eq 'SC1-1C')
$b1b = @($spans | Where-Object Phase -eq 'SC1-1B')
if ($b1c.Count -and $b1b.Count) {
    $gap1c = ($b1c[0].Start - $b1b[-1].End).TotalSeconds
    if ($gap1c -lt 60) {
        $errors += "SC1-1C cach SC1-1B chi $([Math]::Round($gap1c)) giay (can >= 60 de khong chung cua so 1 phut cua SC1-V3)."
    }
}

# P4C được guide §7.3 tách khỏi P3 và P4 bằng 90 giây chờ. Chờ thiếu không làm V3 đếm chung (P4C chạy tài khoản khác) nên chỉ cảnh báo.
foreach ($pair in @('SC3-P3', 'SC3-P4C'), @('SC3-P4C', 'SC3-P4')) {
    $x = @($spans | Where-Object Phase -eq $pair[0]); $y = @($spans | Where-Object Phase -eq $pair[1])
    if ($x.Count -and $y.Count) {
        $gapP = ($y[0].Start - $x[-1].End).TotalSeconds
        if ($gapP -ge 10 -and $gapP -lt 60) { $warnings += "$($pair[0]) -> $($pair[1]): cach nhau $([Math]::Round($gapP)) giay (guide 7.3 cho it nhat 90 giay)." }
    }
}

# Mốc kết thúc baseline (BASELINE,MARK): V3 (--threshold auto/--sweep) tính ngưỡng chỉ trên sự kiện trước mốc này.
# File WS01 (có pha SC1/SC2) phải có mốc, và mốc phải nằm trước pha tấn công đầu tiên (soak -> mốc -> tấn công).
$hasWs01Phase = @($marks.Phase | Where-Object { $_ -like 'SC1-*' -or ($_ -like 'SC2-*' -and $_ -notin 'SC2-2C', 'SC2-VAR-SPN') }).Count -gt 0
if ($baselineMarks.Count) {
    $firstStart = if ($spans.Count) { $spans[0].Start } else { $null }
    foreach ($bm in $baselineMarks) {
        if ($firstStart -and $bm -ge $firstStart) {
            $errors += "Moc BASELINE,MARK ($($bm.ToString('HH:mm:ss'))) khong nam truoc pha tan cong dau tien ($($firstStart.ToString('HH:mm:ss'))) -> baseline V3 se lan vao pha tan cong. Chay lai dung thu tu: soak -> moc -> tan cong."
        }
    }
    if ($baselineMarks.Count -gt 1) { $warnings += "Co $($baselineMarks.Count) moc BASELINE,MARK; label_alerts lay moc som nhat." }
    Write-Host "[i] Moc ket thuc baseline: $(($baselineMarks | Sort-Object | ForEach-Object { $_.ToString('HH:mm:ss') }) -join ', ')" -ForegroundColor Cyan
} elseif ($hasWs01Phase) {
    $errors += "Khong thay moc BASELINE,MARK trong file nay, khong tinh duoc nguong V3. Chay Invoke-ReportBurstCluster.ps1 sau soak, truoc tan cong."
}

# Đợt biến thể (guide §8.6a): đúng một cặp DRIFT, ở file riêng, cụm nằm gọn trong 1 phút (cửa sổ của SC3-V3).
if ($isDrift) {
    $ds = @($driftMarks | Where-Object Kind -eq 'START'); $de = @($driftMarks | Where-Object Kind -eq 'END')
    if ($baselineMarks.Count -or $hasWs01Phase) { $errors += "Ca cua dot bien the nam chung file voi tap chinh. Dot bien the phai ghi vao ground_truth_drift.csv (guide 8.6a)." }
    if ($ds.Count -ne 1 -or $de.Count -ne 1) { $errors += "DRIFT: $($ds.Count) START va $($de.Count) END (can dung 1 cap)." }
    elseif ($de[0].Time -le $ds[0].Time) { $errors += "DRIFT: END <= START." }
    else {
        $sec = ($de[0].Time - $ds[0].Time).TotalSeconds
        Write-Host "[i] Cum bao cao (DRIFT): $($ds[0].Time.ToString('HH:mm:ss')) -> $($de[0].Time.ToString('HH:mm:ss')), $([Math]::Round($sec)) giay" -ForegroundColor Cyan
        if ($sec -gt 60) { $warnings += "Cum bao cao dai hon 60 giay, co the khong cham nguong SC3-V3." }
    }
}

$spans | Format-Table Phase, @{n = 'Start'; e = { $_.Start.ToString('HH:mm:ss.fff') } }, @{n = 'End'; e = { $_.End.ToString('HH:mm:ss.fff') } }, Seconds -AutoSize | Out-String -Width 160 | Write-Host
$warnings | ForEach-Object { Write-Host "[CANH BAO] $_" -ForegroundColor Yellow }
$errors | ForEach-Object { Write-Host "[LOI] $_" -ForegroundColor Red }
if ($errors) { throw "Ground truth chua dat: $($errors.Count) loi. Chua Stop may, sua roi thu lai." }
Write-Host "[OK] $($spans.Count) khoang tan cong hop le." -ForegroundColor Green
