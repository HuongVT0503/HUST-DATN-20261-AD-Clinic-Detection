<#
.SYNOPSIS
    Test-GroundTruth.ps1
    Kiểm mốc ground truth ngay sau khi tấn công, trước khi Stop máy. Chỉ đọc file, không sửa gì.
.DESCRIPTION
    Lỗi (phải thu lại pha đó): thiếu pha, START/END không thành cặp, END <= START,
      khoảng cách tới pha sau < 1 giây hoặc 2 pha chồng nhau.
    Cảnh báo (xem lại): khoảng cách < 10 giây (bước gán nhãn nới mỗi đầu 5 giây nên 2 pha sẽ chạm nhau),
      pha chạy 2 lần, pha quá ngắn (< 50 ms) hoặc quá dài.
.EXAMPLE
    .\Test-GroundTruth.ps1 -Path C:\ground_truth.csv            # WS01
    .\Test-GroundTruth.ps1 -Path C:\ground_truth_sql.log        # SRV02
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

for ($i = 0; $i -lt $lines.Count; $i++) {
    $l = $lines[$i].Trim()
    if ($l -match '^"?(\d{4}-\d\d-\d\dT[^",]+)"?,"?BASELINE"?,"?MARK"?$') {
        # Mốc kết thúc baseline (không phải pha tấn công) do Invoke-ReportBurstCluster.ps1 ghi.
        $baselineMarks += [DateTimeOffset]::Parse($Matches[1], $Inv)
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
if (-not $Expected) {
    $variantPhases = @($marks.Phase | Where-Object { $_ -like 'SC3-VAR-*' } | Select-Object -Unique)
    if ($variantPhases.Count) { $Expected = $variantPhases }   # biến thể SC3 "tắt audit trước": SC3-VAR-P2 + SC3-VAR-AUDITOFF
    elseif ($marks.Phase -like 'SC3-*') { $Expected = 'SC3-P2', 'SC3-P3', 'SC3-P4', 'SC3-P4C', 'SC3-P5' }
    # SC2-2C chỉ chạy ở lần đánh giá (seed_2), không chạy ở seed_1 (xem AWS_..GUIDE §7.2) -> không đưa vào
    # danh sách bắt buộc mặc định, nếu không seed_1 sẽ báo thiếu pha. Nếu có mặt (seed_2) vẫn được kiểm span/gap.
    # Lần seed_2: truyền -Expected SC1-1A,SC1-1B,SC1-1C,SC2-2A,SC2-2B,SC2-2C,SC2-2D để kiểm cả 2C (dùng dấu phẩy cho mảng).
    else { $Expected = 'SC1-1A', 'SC1-1B', 'SC1-1C', 'SC2-2A', 'SC2-2B', 'SC2-2D' }
}

$errors = @(); $warnings = @(); $spans = @()
foreach ($p in $Expected) { if ($marks.Phase -notcontains $p) { $errors += "${p}: thiếu, không có mốc nào." } }

foreach ($g in ($marks | Group-Object Phase)) {
    $s = @($g.Group | Where-Object Kind -eq 'START'); $e = @($g.Group | Where-Object Kind -eq 'END')
    if ($s.Count -ne $e.Count) { $errors += "$($g.Name): $($s.Count) START nhưng $($e.Count) END." }
    if ($s.Count -gt 1) { $warnings += "$($g.Name): chạy $($s.Count) lần, cả $($s.Count) khoảng đều được tính là tấn công." }
    for ($k = 0; $k -lt [Math]::Min($s.Count, $e.Count); $k++) {
        $sec = ($e[$k].Time - $s[$k].Time).TotalSeconds
        $spans += [pscustomobject]@{ Phase = $g.Name; Start = $s[$k].Time; End = $e[$k].Time; Seconds = [Math]::Round($sec, 3) }
        # SC1-1B cố ý chạy chậm nên được phép dài hơn
        $max = if ($g.Name -eq 'SC1-1B') { 3600 } else { 300 }
        if ($sec -le 0) { $errors += "$($g.Name): END <= START." }
        elseif ($sec -lt 0.05) { $warnings += "$($g.Name): chỉ dài $([Math]::Round($sec * 1000, 1)) ms, kiểm tra xem log có sự kiện không." }
        elseif ($sec -gt $max) { $warnings += "$($g.Name): dài $([Math]::Round($sec)) giây (> $max)." }
    }
}
$spans = @($spans | Sort-Object Start)
for ($k = 1; $k -lt $spans.Count; $k++) {
    $gap = ($spans[$k].Start - $spans[$k - 1].End).TotalSeconds
    $msg = "$($spans[$k - 1].Phase) -> $($spans[$k].Phase): cách nhau $([Math]::Round($gap, 3)) giây"
    if ($gap -lt 1) { $errors += "$msg (cần >= 1)." } elseif ($gap -lt 10) { $warnings += "$msg (nên >= 10)." }
}

# SC2-2D (sweep) phải cách pha SC2 trước đó >= 600 giây: V3-SC2 gom theo cửa sổ 10 phút/1 client; nếu 2D
# nằm chung cửa sổ với pha trước thì value_count trộn SPN của nhiều pha, không tách được pha kích ngưỡng.
$d2d = @($spans | Where-Object Phase -eq 'SC2-2D')
if ($d2d.Count) {
    $prevSc2 = @($spans | Where-Object { $_.Phase -like 'SC2-*' -and $_.Phase -ne 'SC2-2D' -and $_.End -le $d2d[0].Start } | Sort-Object End)
    if ($prevSc2.Count) {
        $gap2d = ($d2d[0].Start - $prevSc2[-1].End).TotalSeconds
        if ($gap2d -lt 600) {
            $errors += "SC2-2D cách pha SC2 trước ($($prevSc2[-1].Phase)) chỉ $([Math]::Round($gap2d)) giây (cần >= 600 để không chung cửa sổ 10 phút của V3)."
        }
    }
}

# SC2-2B phải cách SC2-2A >= 600 giây vì cùng lý do: hai pha xin vé 2 SPN khác nhau, chung cửa sổ thì V3 cộng lại.
$a2 = @($spans | Where-Object Phase -eq 'SC2-2A')
$b2 = @($spans | Where-Object Phase -eq 'SC2-2B')
if ($a2.Count -and $b2.Count) {
    $gap2b = ($b2[0].Start - $a2[-1].End).TotalSeconds
    if ($gap2b -lt 600) {
        $errors += "SC2-2B cách SC2-2A chỉ $([Math]::Round($gap2b)) giây (cần >= 600 để không chung cửa sổ 10 phút của V3)."
    }
}

# SC1-1C (burst) phải cách SC1-1B >= 60 giây: SC1-V3 gom theo cửa sổ 1 phút; nếu 1C nằm chung cửa sổ với
# đuôi của 1B thì tần suất bị trộn giữa hai pha, không tách được pha kích ngưỡng (và baseline/1B có thể dính burst).
$b1c = @($spans | Where-Object Phase -eq 'SC1-1C')
$b1b = @($spans | Where-Object Phase -eq 'SC1-1B')
if ($b1c.Count -and $b1b.Count) {
    $gap1c = ($b1c[0].Start - $b1b[-1].End).TotalSeconds
    if ($gap1c -lt 60) {
        $errors += "SC1-1C cách SC1-1B chỉ $([Math]::Round($gap1c)) giây (cần >= 60 để không chung cửa sổ 1 phút của SC1-V3)."
    }
}

# Mốc kết thúc baseline (BASELINE,MARK): V3 (--threshold auto/--sweep) tính ngưỡng chỉ trên sự kiện trước mốc này.
# File WS01 (có pha SC1/SC2) phải có mốc, và mốc phải nằm trước pha tấn công đầu tiên (baseline -> cụm báo cáo nếu là seed_2 -> tấn công).
$hasWs01Phase = @($marks.Phase | Where-Object { $_ -like 'SC1-*' -or $_ -like 'SC2-*' }).Count -gt 0
if ($baselineMarks.Count) {
    $firstStart = if ($spans.Count) { $spans[0].Start } else { $null }
    foreach ($bm in $baselineMarks) {
        if ($firstStart -and $bm -ge $firstStart) {
            $errors += "Mốc BASELINE,MARK ($($bm.ToString('HH:mm:ss'))) không nằm trước pha tấn công đầu tiên ($($firstStart.ToString('HH:mm:ss'))) -> baseline V3 sẽ lẫn vào pha tấn công. Chạy lại đúng thứ tự: soak -> mốc -> cụm báo cáo -> tấn công."
        }
    }
    if ($baselineMarks.Count -gt 1) { $warnings += "Có $($baselineMarks.Count) mốc BASELINE,MARK; label_alerts lấy mốc sớm nhất." }
    Write-Host "[i] Mốc kết thúc baseline: $(($baselineMarks | Sort-Object | ForEach-Object { $_.ToString('HH:mm:ss') }) -join ', ')" -ForegroundColor Cyan
} elseif ($hasWs01Phase) {
    $warnings += "Không thấy mốc BASELINE,MARK trong file này. V3 (--threshold auto/--sweep) sẽ dừng khi gán nhãn. Chạy Invoke-ReportBurstCluster.ps1 (ghi mốc; seed_2 thêm -Drift) sau soak, trước tấn công."
}

$spans | Format-Table Phase, @{n = 'Start'; e = { $_.Start.ToString('HH:mm:ss.fff') } }, @{n = 'End'; e = { $_.End.ToString('HH:mm:ss.fff') } }, Seconds -AutoSize | Out-String -Width 160 | Write-Host
$warnings | ForEach-Object { Write-Host "[CẢNH BÁO] $_" -ForegroundColor Yellow }
$errors | ForEach-Object { Write-Host "[LỖI] $_" -ForegroundColor Red }
if ($errors) { throw "Ground truth chưa đạt: $($errors.Count) lỗi. Chưa Stop máy, sửa rồi thu lại." }
Write-Host "[OK] $($spans.Count) khoảng tấn công hợp lệ." -ForegroundColor Green
