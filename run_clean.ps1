Set-Location $PSScriptRoot

function Parse-Double($s) {
    $fv = 0.0
    if ([double]::TryParse($s, [System.Globalization.NumberStyles]::Any,
                           [System.Globalization.CultureInfo]::InvariantCulture, [ref]$fv)) {
        return $fv
    }
    return $null
}

function Get-Percentile($vals, $p) {
    $s = $vals | Sort-Object; $n = $s.Count
    $idx = ($n - 1) * $p / 100
    $lo = [int][Math]::Floor($idx); $hi = [int][Math]::Ceiling($idx)
    if ($lo -eq $hi) { return $s[$lo] }
    return $s[$lo] * ($hi - $idx) + $s[$hi] * ($idx - $lo)
}

function NullCoalesce($a, $b) { if ($null -eq $a) { return $b } else { return $a } }

# ── Step 1: Read & Combine ───────────────────────────────────────────────────
Write-Host "[1] Reading CSVs..."
$redLines   = Get-Content "winequality-red.csv"   -Encoding UTF8
$whiteLines = Get-Content "winequality-white.csv" -Encoding UTF8

$hdrs = $redLines[0].Split(';') | ForEach-Object { $_.Trim().Trim('"').ToLower() }

$allRows = @()
foreach ($pair in @( @{lines=$redLines; type="red"}, @{lines=$whiteLines; type="white"} )) {
    $lines = $pair.lines; $wtype = $pair.type
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $p = $lines[$i].Split(';')
        if ($p.Count -lt 2) { continue }
        $row = [ordered]@{ wine_type = $wtype }
        for ($j = 0; $j -lt $hdrs.Count; $j++) { $row[$hdrs[$j]] = $p[$j].Trim() }
        $allRows += $row
    }
}
$totalBefore = $allRows.Count
Write-Host "   Loaded $totalBefore rows (red + white combined)"

# ── Step 2: Coerce types ─────────────────────────────────────────────────────
Write-Host "[2] Coercing data types..."
$feats    = $hdrs  # 12 columns
$numFeats = $feats | Where-Object { $_ -ne "quality" }
$coerceFail = 0
foreach ($row in $allRows) {
    foreach ($f in $feats) {
        $v = $row[$f]
        $fv = Parse-Double $v
        if ($null -eq $fv -and $v -ne "") { $coerceFail++ }
        $row[$f] = $fv
    }
}
Write-Host "   Coerce failures: $coerceFail"

# ── Step 3: Missing values ───────────────────────────────────────────────────
Write-Host "[3] Handling missing values..."
$gmed = @{}
foreach ($f in $numFeats) {
    foreach ($t in @("red","white")) {
        $vals = @($allRows | Where-Object { $_.wine_type -eq $t -and $null -ne $_[$f] } | ForEach-Object { $_[$f] })
        if ($vals.Count -gt 0) {
            $med = Get-Percentile $vals 50
            $gmed["${f}_${t}"] = $med
        }
    }
}
$filled = 0
foreach ($row in $allRows) {
    foreach ($f in $numFeats) {
        if ($null -eq $row[$f]) {
            $key = "${f}_$($row.wine_type)"
            if ($gmed.ContainsKey($key)) { $row[$f] = $gmed[$key]; $filled++ }
        }
    }
}
$before3 = $allRows.Count
$allRows = @($allRows | Where-Object { $null -ne $_.quality })
$qualDropped = $before3 - $allRows.Count
Write-Host "   Filled $filled cells | Quality rows dropped: $qualDropped"

# ── Step 4: Exact duplicates ─────────────────────────────────────────────────
Write-Host "[4] Removing exact duplicates..."
$seen = @{}; $uniq = @(); $exDups = 0
foreach ($row in $allRows) {
    $key = ($feats | ForEach-Object { [math]::Round([double]($row[$_]),5) }) -join "|"
    $key += "|$($row.wine_type)"
    if ($seen.ContainsKey($key)) { $exDups++ } else { $seen[$key] = 1; $uniq += $row }
}
$allRows = $uniq
Write-Host "   Exact duplicates removed: $exDups | Remaining: $($allRows.Count)"

# ── Step 5: Text standardise ─────────────────────────────────────────────────
Write-Host "[5] Standardising text (headers already clean)..."
$textFixes = 0
foreach ($row in $allRows) {
    $cleaned = $row.wine_type.Trim().ToLower()
    if ($cleaned -ne $row.wine_type) { $row.wine_type = $cleaned; $textFixes++ }
}
Write-Host "   Text fixes: $textFixes"

# ── Step 6: Valid range checks ───────────────────────────────────────────────
Write-Host "[6] Checking valid ranges..."
$RANGES = @{
    "fixed acidity"        = @(1,   20)
    "volatile acidity"     = @(0,   3)
    "citric acid"          = @(0,   1.5)
    "residual sugar"       = @(0,   65)
    "chlorides"            = @(0,   0.6)
    "free sulfur dioxide"  = @(0,   300)
    "total sulfur dioxide" = @(0,   500)
    "density"              = @(0.98, 1.01)
    "ph"                   = @(2.5, 4.5)
    "sulphates"            = @(0,   2.5)
    "alcohol"              = @(5,   20)
    "quality"              = @(0,   10)
}
$rangeViols = @{
    "fixed acidity"=0;"volatile acidity"=0;"citric acid"=0;"residual sugar"=0
    "chlorides"=0;"free sulfur dioxide"=0;"total sulfur dioxide"=0;"density"=0
    "ph"=0;"sulphates"=0;"alcohol"=0;"quality"=0
}
$before6 = $allRows.Count
$valid = @()
foreach ($row in $allRows) {
    $bad = $false
    foreach ($f in $RANGES.Keys) {
        $v = $row[$f]
        if ($null -ne $v) {
            $lo = $RANGES[$f][0]; $hi = $RANGES[$f][1]
            if ($v -lt $lo -or $v -gt $hi) { $rangeViols[$f]++; $bad = $true }
        }
    }
    if (-not $bad) { $valid += $row }
}
$allRows = $valid
$rangeDrop = $before6 - $allRows.Count
Write-Host "   Range violations dropped: $rangeDrop"

$so2Fixed = 0
foreach ($row in $allRows) {
    $free  = $row["free sulfur dioxide"]
    $total = $row["total sulfur dioxide"]
    if ($null -ne $free -and $null -ne $total -and $total -lt $free) {
        $row["total sulfur dioxide"] = $free
        $row["free sulfur dioxide"]  = $total
        $so2Fixed++
    }
}
Write-Host "   SO2 swaps fixed: $so2Fixed"

# ── Step 7: Outliers (3×IQR) ────────────────────────────────────────────────
Write-Host "[7] Detecting outliers..."
$iqrBounds = @{}
foreach ($f in $feats) {
    $vals = @($allRows | Where-Object { $null -ne $_[$f] } | ForEach-Object { [double]$_[$f] })
    if ($vals.Count -lt 4) { $iqrBounds[$f] = @([double]-1e9, [double]1e9); continue }
    $q1  = [double](Get-Percentile $vals 25)
    $q3  = [double](Get-Percentile $vals 75)
    $iqr = [double]($q3 - $q1)
    $lo  = [double]($q1 - 3.0 * $iqr)
    $hi  = [double]($q3 + 3.0 * $iqr)
    $iqrBounds[$f] = @($lo, $hi)
}
$outlierFlags = @{}
foreach ($f in $feats) { $outlierFlags[$f] = 0 }
$multiOut = 0; $before7 = $allRows.Count
$clean = @()
foreach ($row in $allRows) {
    $flags = 0
    foreach ($f in $feats) {
        $v = $row[$f]; if ($null -eq $v) { continue }
        $lo = $iqrBounds[$f][0]; $hi = $iqrBounds[$f][1]
        if ($v -lt $lo -or $v -gt $hi) { $outlierFlags[$f]++; $flags++ }
    }
    if ($flags -ge 3) { $multiOut++ } else { $clean += $row }
}
$allRows = $clean
Write-Host "   Multi-outlier rows dropped: $multiOut | Final rows: $($allRows.Count)"

# ── Profile before / after (mean, std, min, max, q1, q3 per feature) ─────────
Write-Host "[8] Computing before/after profiles..."
function Get-Profile($rows) {
    $p = @{}
    $cols = @("fixed acidity","volatile acidity","citric acid","residual sugar","chlorides",
              "free sulfur dioxide","total sulfur dioxide","density","ph","sulphates","alcohol","quality")
    foreach ($f in $cols) {
        $vals = @($rows | Where-Object { $null -ne $_[$f] } | ForEach-Object { $_[$f] })
        if ($vals.Count -eq 0) { $p[$f] = @{}; continue }
        $mn  = ($vals | Measure-Object -Average).Average
        $mn2 = ($vals | Measure-Object -Sum).Sum
        $std = if ($vals.Count -gt 1) { [Math]::Sqrt( ($vals | ForEach-Object { ($_ - $mn)*($_ - $mn) } | Measure-Object -Sum).Sum / ($vals.Count-1) ) } else { 0 }
        $p[$f] = @{
            count  = $vals.Count
            mean   = [Math]::Round($mn,4)
            std    = [Math]::Round($std,4)
            min    = [Math]::Round(($vals | Measure-Object -Minimum).Minimum,4)
            max    = [Math]::Round(($vals | Measure-Object -Maximum).Maximum,4)
            q1     = [Math]::Round((Get-Percentile $vals 25),4)
            median = [Math]::Round((Get-Percentile $vals 50),4)
            q3     = [Math]::Round((Get-Percentile $vals 75),4)
            missing = ($rows | Where-Object { $null -eq $_[$f] }).Count
        }
    }
    $p["__count__"]  = $rows.Count
    $p["__red__"]    = ($rows | Where-Object { $_.wine_type -eq "red" }).Count
    $p["__white__"]  = ($rows | Where-Object { $_.wine_type -eq "white" }).Count
    return $p
}

# re-read raw for before-profile
$rawRows = @()
foreach ($pair in @( @{lines=(Get-Content "winequality-red.csv" -Encoding UTF8); type="red"},
                     @{lines=(Get-Content "winequality-white.csv" -Encoding UTF8); type="white"} )) {
    $lines = $pair.lines; $wtype = $pair.type
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $p2 = $lines[$i].Split(';')
        if ($p2.Count -lt 2) { continue }
        $row2 = [ordered]@{ wine_type = $wtype }
        for ($j = 0; $j -lt $hdrs.Count; $j++) { $row2[$hdrs[$j]] = Parse-Double $p2[$j].Trim() }
        $rawRows += $row2
    }
}
$profileBefore = Get-Profile $rawRows
$profileAfter  = Get-Profile $allRows

# ── Write cleaned CSV ─────────────────────────────────────────────────────────
Write-Host "[9] Writing outputs..."
$outCols = @("wine_type") + $feats
$csvOut = @($outCols -join ",")
foreach ($row in $allRows) {
    $line = ($outCols | ForEach-Object {
        $v = $row[$_]; if ($null -eq $v) { "" } else { [string]$v }
    }) -join ","
    $csvOut += $line
}
$csvOut | Set-Content "cleaned_wine.csv" -Encoding UTF8

# ── Write comparison JSON ─────────────────────────────────────────────────────
$rangeViolsClean = @{}
foreach ($k in $rangeViols.Keys) { if ($rangeViols[$k] -gt 0) { $rangeViolsClean[$k] = $rangeViols[$k] } }
$outlierClean = @{}
foreach ($k in $outlierFlags.Keys) { if ($outlierFlags[$k] -gt 0) { $outlierClean[$k] = $outlierFlags[$k] } }

$iqrArr = @()
foreach ($f in $feats) {
    $iqrArr += @{ feat=$f; lo=[Math]::Round($iqrBounds[$f][0],4); hi=[Math]::Round($iqrBounds[$f][1],4) }
}

$comparison = @{
    summary = @{
        rows_before    = $totalBefore
        rows_after     = $allRows.Count
        rows_removed   = $totalBefore - $allRows.Count
        red_before     = ($rawRows   | Where-Object { $_.wine_type -eq "red"   }).Count
        red_after      = ($allRows   | Where-Object { $_.wine_type -eq "red"   }).Count
        white_before   = ($rawRows   | Where-Object { $_.wine_type -eq "white" }).Count
        white_after    = ($allRows   | Where-Object { $_.wine_type -eq "white" }).Count
        exact_dups     = $exDups
        range_dropped  = $rangeDrop
        multi_out_dropped = $multiOut
        so2_fixed      = $so2Fixed
        filled_cells   = $filled
    }
    profile_before = $profileBefore
    profile_after  = $profileAfter
    range_violations = $rangeViolsClean
    outlier_flags    = $outlierClean
    iqr_bounds       = $iqrArr
    log = @(
        @{ step=1; task="Read and Combine"; problem="Two separate files, no type column"; fix="Combined with wine_type column (red/white)"; rows_affected=$totalBefore }
        @{ step=2; task="Data Type Coercion"; problem="All 12 columns stored as text strings"; fix="Coerced to float; quality to int."; rows_affected=$coerceFail }
        @{ step=3; task="Missing Values"; problem="Null values after coercion"; fix="Features: filled with group-median by wine_type. Quality rows dropped where quality was null."; rows_affected=($filled+$qualDropped) }
        @{ step=4; task="Exact Duplicates"; problem="Exact duplicate rows found (identical on all 12 columns + type)"; fix="Removed exact duplicates. Near-duplicates (same chemistry, different quality score) kept - different expert ratings."; rows_affected=$exDups }
        @{ step=5; task="Standardise Text"; problem="Headers had surrounding double-quotes (CSV artefact)"; fix="Stripped quotes and lowercased. wine_type already lowercase. No free-text fields."; rows_affected=$textFixes }
        @{ step=6; task="Valid Range Checks"; problem="Rows outside physicochemical domain ranges"; fix="Dropped rows with impossible values. Fixed rows where free SO2 > total SO2 by swapping."; rows_affected=($rangeDrop+$so2Fixed) }
        @{ step=7; task="Outlier Detection 3xIQR"; problem="Extreme values in multiple columns"; fix="Single-column outliers KEPT (real but rare wines). Rows with 3+ simultaneous extreme outliers DROPPED - instrument error."; rows_affected=$multiOut }
    )
}

$comparison | ConvertTo-Json -Depth 10 | Set-Content "comparison.json" -Encoding UTF8

Write-Host ""
Write-Host "============================================"
Write-Host "CLEANING COMPLETE"
Write-Host "============================================"
Write-Host "Rows before : $totalBefore"
Write-Host "Rows after  : $($allRows.Count)"
Write-Host "Removed     : $($totalBefore - $allRows.Count)"
Write-Host "  Exact dups: $exDups"
Write-Host "  Range drop: $rangeDrop"
Write-Host "  Outlier drp: $multiOut"
Write-Host "Outputs: cleaned_wine.csv, comparison.json"
