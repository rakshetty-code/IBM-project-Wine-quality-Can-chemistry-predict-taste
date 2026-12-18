Set-Location $PSScriptRoot

function Parse-Double($s) {
    $fv = 0.0
    if ([double]::TryParse($s,[System.Globalization.NumberStyles]::Any,
        [System.Globalization.CultureInfo]::InvariantCulture,[ref]$fv)) { return $fv }
    return $null
}

$lines   = Get-Content "cleaned_wine.csv" -Encoding UTF8
$headers = $lines[0].Split(',') | ForEach-Object { $_.Trim() }
$allRows = @()
for ($i=1;$i -lt $lines.Count;$i++) {
    $p = $lines[$i].Split(',')
    if ($p.Count -lt 2) { continue }
    $row = [ordered]@{}
    for ($j=0;$j -lt $headers.Count;$j++) { $row[$headers[$j]] = Parse-Double $p[$j].Trim() }
    $allRows += $row
}
Write-Host "Loaded $($allRows.Count) rows"

$numFeats = @("fixed acidity","volatile acidity","citric acid","residual sugar","chlorides",
              "free sulfur dioxide","total sulfur dioxide","density","ph","sulphates","alcohol","quality")

# Pre-extract columns as double arrays for speed
$cols = @{}
foreach ($f in $numFeats) {
    $cols[$f] = @($allRows | Where-Object { $null -ne $_[$f] } | ForEach-Object { [double]$_[$f] })
}

function Get-Corr($x, $y) {
    $n  = $x.Count
    $mx = ($x | Measure-Object -Average).Average
    $my = ($y | Measure-Object -Average).Average
    $num = 0.0; $dx2 = 0.0; $dy2 = 0.0
    for ($i=0;$i -lt $n;$i++) {
        $a = $x[$i] - $mx; $b = $y[$i] - $my
        $num += $a * $b; $dx2 += $a*$a; $dy2 += $b*$b
    }
    $den = [Math]::Sqrt($dx2 * $dy2)
    if ($den -eq 0) { return 0 }
    return [Math]::Round($num/$den, 4)
}

# Full 12x12 correlation matrix
$matrix = @{}
foreach ($f1 in $numFeats) {
    $matrix[$f1] = @{}
    foreach ($f2 in $numFeats) {
        if ($f1 -eq $f2) { $matrix[$f1][$f2] = 1.0 }
        else { $matrix[$f1][$f2] = Get-Corr $cols[$f1] $cols[$f2] }
    }
}

# Quality correlations for each type
function Get-TypeCorr($wtype) {
    $subRows = @($allRows | Where-Object { $_.wine_type -eq $wtype })
    $subCols = @{}
    foreach ($f in $numFeats) {
        $subCols[$f] = @($subRows | Where-Object { $null -ne $_[$f] } | ForEach-Object { [double]$_[$f] })
    }
    $res = @{}
    foreach ($f in $numFeats) {
        if ($f -eq "quality") { continue }
        $res[$f] = Get-Corr $subCols[$f] $subCols["quality"]
    }
    return $res
}

$redCorr   = Get-TypeCorr "red"
$whiteCorr = Get-TypeCorr "white"

# Strong pairs (|r| > 0.5, excluding self)
$strongPairs = @()
for ($i=0;$i -lt $numFeats.Count;$i++) {
    for ($j=$i+1;$j -lt $numFeats.Count;$j++) {
        $f1=$numFeats[$i]; $f2=$numFeats[$j]
        $r = $matrix[$f1][$f2]
        if ([Math]::Abs($r) -ge 0.5) {
            $strongPairs += @{ f1=$f1; f2=$f2; r=$r }
        }
    }
}
$strongPairs = $strongPairs | Sort-Object { [Math]::Abs($_.r) } -Descending

$out = @{
    matrix     = $matrix
    features   = $numFeats
    red_vs_quality   = $redCorr
    white_vs_quality = $whiteCorr
    strong_pairs     = $strongPairs
}
$out | ConvertTo-Json -Depth 10 -Compress | Set-Content "corr.json" -Encoding UTF8
Write-Host "Saved corr.json"

Write-Host "`nStrong pairs (|r|>=0.5):"
foreach ($p in $strongPairs) { Write-Host ("  {0,-26} vs {1,-26} r={2}" -f $p.f1,$p.f2,$p.r) }
