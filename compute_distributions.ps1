Set-Location $PSScriptRoot

function Parse-Double($s) {
    $fv = 0.0
    if ([double]::TryParse($s, [System.Globalization.NumberStyles]::Any,
                           [System.Globalization.CultureInfo]::InvariantCulture, [ref]$fv)) { return $fv }
    return $null
}

function Get-Pct($vals, $p) {
    $s = $vals | Sort-Object; $n = $s.Count
    $idx = ($n - 1) * $p / 100
    $lo = [int][Math]::Floor($idx); $hi = [int][Math]::Ceiling($idx)
    if ($lo -eq $hi) { return [double]$s[$lo] }
    return [double]($s[$lo] * ($hi - $idx) + $s[$hi] * ($idx - $lo))
}

function Get-Histogram($vals, $bins) {
    $lo = ($vals | Measure-Object -Minimum).Minimum
    $hi = ($vals | Measure-Object -Maximum).Maximum
    $w  = ($hi - $lo) / $bins
    $counts = @(0) * $bins
    $labels = @()
    for ($i = 0; $i -lt $bins; $i++) { $labels += [Math]::Round($lo + $i * $w, 4) }
    foreach ($v in $vals) {
        $idx = [int][Math]::Floor(($v - $lo) / $w)
        if ($idx -ge $bins) { $idx = $bins - 1 }
        $counts[$idx]++
    }
    return @{ labels=$labels; counts=$counts; lo=$lo; hi=$hi; width=[Math]::Round($w,4) }
}

function Get-SkewnessKurtosis($vals) {
    $n  = $vals.Count
    $mn = ($vals | Measure-Object -Average).Average
    $std = [Math]::Sqrt(($vals | ForEach-Object { ($_ - $mn)*($_ - $mn) } | Measure-Object -Sum).Sum / ($n - 1))
    if ($std -eq 0) { return @{skewness=0;kurtosis=0} }
    $sk = ($vals | ForEach-Object { [Math]::Pow(($_ - $mn)/$std, 3) } | Measure-Object -Sum).Sum * $n / (($n-1)*($n-2))
    $ku = ($vals | ForEach-Object { [Math]::Pow(($_ - $mn)/$std, 4) } | Measure-Object -Sum).Sum * $n*($n+1) / (($n-1)*($n-2)*($n+3)) - 3*($n-1)*($n-1)/(($n-2)*($n+3))
    return @{ skewness=[Math]::Round($sk,4); kurtosis=[Math]::Round($ku,4) }
}

function Classify-Distribution($skewness, $kurtosis) {
    $shape = if ([Math]::Abs($skewness) -lt 0.5) { "Approximately Normal" }
             elseif ($skewness -gt 1.5)           { "Strongly Right-Skewed" }
             elseif ($skewness -gt 0.5)           { "Moderately Right-Skewed" }
             elseif ($skewness -lt -1.5)          { "Strongly Left-Skewed" }
             else                                 { "Moderately Left-Skewed" }
    $tail  = if ($kurtosis -gt 1)   { "heavy tails (leptokurtic)" }
             elseif ($kurtosis -lt -1) { "light tails (platykurtic)" }
             else                   { "normal tails (mesokurtic)" }
    return "$shape, $tail"
}

# ── Load cleaned CSV ──────────────────────────────────────────────────────────
Write-Host "Loading cleaned_wine.csv..."
$lines   = Get-Content "cleaned_wine.csv" -Encoding UTF8
$headers = $lines[0].Split(',') | ForEach-Object { $_.Trim() }
$allRows = @()
for ($i = 1; $i -lt $lines.Count; $i++) {
    $p = $lines[$i].Split(',')
    if ($p.Count -lt 2) { continue }
    $row = [ordered]@{}
    for ($j = 0; $j -lt $headers.Count; $j++) { $row[$headers[$j]] = $p[$j].Trim() }
    $allRows += $row
}
Write-Host "Loaded $($allRows.Count) rows"

$numFeats = @("fixed acidity","volatile acidity","citric acid","residual sugar","chlorides",
              "free sulfur dioxide","total sulfur dioxide","density","ph","sulphates","alcohol","quality")

$BINS = @{
    "fixed acidity"        = 15
    "volatile acidity"     = 15
    "citric acid"          = 15
    "residual sugar"       = 15
    "chlorides"            = 15
    "free sulfur dioxide"  = 15
    "total sulfur dioxide" = 15
    "density"              = 15
    "ph"                   = 12
    "sulphates"            = 15
    "alcohol"              = 12
    "quality"              = 7
}

$UNITS = @{
    "fixed acidity"="g/L (tartaric acid)";"volatile acidity"="g/L (acetic acid)";"citric acid"="g/L"
    "residual sugar"="g/L";"chlorides"="g/L (sodium chloride)";"free sulfur dioxide"="mg/L"
    "total sulfur dioxide"="mg/L";"density"="g/mL";"ph"="pH units"
    "sulphates"="g/L (potassium sulphate)";"alcohol"="% vol";"quality"="score 0-10"
}

$results = @{}

foreach ($f in $numFeats) {
    $vals = @($allRows | Where-Object { $null -ne $_[$f] } | ForEach-Object { [double](Parse-Double $_[$f]) })
    $n    = $vals.Count
    $mn   = ($vals | Measure-Object -Average).Average
    $med  = Get-Pct $vals 50
    $q1   = Get-Pct $vals 25
    $q3   = Get-Pct $vals 75
    $iqr  = $q3 - $q1
    $std  = [Math]::Sqrt(($vals | ForEach-Object { ($_ - $mn)*($_ - $mn) } | Measure-Object -Sum).Sum / ($n - 1))
    $min  = ($vals | Measure-Object -Minimum).Minimum
    $max  = ($vals | Measure-Object -Maximum).Maximum
    $sk   = Get-SkewnessKurtosis $vals
    $hist = Get-Histogram $vals $BINS[$f]
    $desc = Classify-Distribution $sk.skewness $sk.kurtosis

    # boxplot whiskers (Tukey 1.5 IQR)
    $wlo  = [Math]::Max($min, $q1 - 1.5 * $iqr)
    $whi  = [Math]::Min($max, $q3 + 1.5 * $iqr)
    $outlierVals = @($vals | Where-Object { $_ -lt $wlo -or $_ -gt $whi })

    # by wine type
    $redVals   = @($allRows | Where-Object { $_.wine_type -eq 'red'   -and $null -ne $_[$f] } | ForEach-Object { [double](Parse-Double $_[$f]) })
    $whiteVals = @($allRows | Where-Object { $_.wine_type -eq 'white' -and $null -ne $_[$f] } | ForEach-Object { [double](Parse-Double $_[$f]) })

    function BoxStats($v) {
        if ($v.Count -lt 2) { return $null }
        $vq1  = [Math]::Round((Get-Pct $v 25),4)
        $vmed = [Math]::Round((Get-Pct $v 50),4)
        $vq3  = [Math]::Round((Get-Pct $v 75),4)
        $viqr = $vq3 - $vq1
        $vmin = ($v | Measure-Object -Minimum).Minimum
        $vmax = ($v | Measure-Object -Maximum).Maximum
        return @{
            min    = [Math]::Round([Math]::Max($vmin, $vq1 - 1.5*$viqr), 4)
            q1     = $vq1
            median = $vmed
            q3     = $vq3
            max    = [Math]::Round([Math]::Min($vmax, $vq3 + 1.5*$viqr), 4)
            mean   = [Math]::Round(($v | Measure-Object -Average).Average, 4)
        }
    }

    $results[$f] = @{
        n           = $n
        mean        = [Math]::Round($mn, 4)
        median      = [Math]::Round($med, 4)
        std         = [Math]::Round($std, 4)
        min         = [Math]::Round($min, 4)
        max         = [Math]::Round($max, 4)
        q1          = [Math]::Round($q1, 4)
        q3          = [Math]::Round($q3, 4)
        iqr         = [Math]::Round($iqr, 4)
        skewness    = $sk.skewness
        kurtosis    = $sk.kurtosis
        distribution= $desc
        unit        = $UNITS[$f]
        histogram   = $hist
        boxplot_all   = @{ min=[Math]::Round($wlo,4); q1=[Math]::Round($q1,4); median=[Math]::Round($med,4); q3=[Math]::Round($q3,4); max=[Math]::Round($whi,4); mean=[Math]::Round($mn,4) }
        boxplot_red   = BoxStats $redVals
        boxplot_white = BoxStats $whiteVals
        outlier_count = $outlierVals.Count
    }
}

$results | ConvertTo-Json -Depth 10 | Set-Content "distributions.json" -Encoding UTF8
Write-Host "Saved distributions.json"

# Print summary
foreach ($f in $numFeats) {
    $r = $results[$f]
    Write-Host ("  {0,-26} skew={1,7}  dist={2}" -f $f, $r.skewness, $r.distribution)
}
