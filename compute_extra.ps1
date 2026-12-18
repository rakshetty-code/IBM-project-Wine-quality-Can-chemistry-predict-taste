Set-Location $PSScriptRoot

function Parse-Dbl($s){
    $fv=0.0
    if([double]::TryParse($s,[System.Globalization.NumberStyles]::Any,[System.Globalization.CultureInfo]::InvariantCulture,[ref]$fv)){return $fv}
    return $null
}
function Avg($v){($v|Measure-Object -Average).Average}
function Std($v){
    $n=$v.Count;$m=Avg $v
    [Math]::Sqrt(($v|ForEach-Object{($_-$m)*($_-$m)}|Measure-Object -Sum).Sum/($n-1))
}
function Pct($vals,$p){
    $s=$vals|Sort-Object;$n=$s.Count
    $idx=($n-1)*$p/100;$lo=[int][Math]::Floor($idx);$hi=[int][Math]::Ceiling($idx)
    if($lo-eq$hi){return [double]$s[$lo]}
    [double]($s[$lo]*($hi-$idx)+$s[$hi]*($idx-$lo))
}

$lines=Get-Content "cleaned_wine.csv" -Encoding UTF8
$hdrs=$lines[0].Split(',') | ForEach-Object{$_.Trim()}
$allRows=@()
for($i=1;$i-lt$lines.Count;$i++){
    $p=$lines[$i].Split(',');if($p.Count-lt 2){continue}
    $row=[ordered]@{wine_type=$p[0].Trim()}
    for($j=1;$j-lt$hdrs.Count;$j++){$row[$hdrs[$j]]=Parse-Dbl $p[$j].Trim()}
    $allRows+=$row
}
Write-Host "Loaded $($allRows.Count) rows"

$numF=@("fixed acidity","volatile acidity","citric acid","residual sugar","chlorides",
        "free sulfur dioxide","total sulfur dioxide","density","ph","sulphates","alcohol","quality")

# ── SAMPLE ROWS (head 5, tail 5, 10 random) ──────────────────────────────────
Write-Host "Extracting sample rows..."
$rng=[System.Random]::new(42)
$sampleIdx=@(); while($sampleIdx.Count -lt 10){ $i=$rng.Next(0,$allRows.Count); if($sampleIdx -notcontains $i){$sampleIdx+=$i} }
$sampleRows=@()
foreach($idx in $sampleIdx){ $sampleRows+=$allRows[$idx] }
$headRows=@($allRows[0..4])
$tailRows=@($allRows[($allRows.Count-5)..($allRows.Count-1)])

function RowToObj($r){
    $o=@{}; foreach($k in $r.Keys){$o[$k]=$r[$k]}; return $o
}
$headObjs  = $headRows  | ForEach-Object { RowToObj $_ }
$tailObjs  = $tailRows  | ForEach-Object { RowToObj $_ }
$sampleObjs= $sampleRows| ForEach-Object { RowToObj $_ }

# ── LOG-TRANSFORM STATS ───────────────────────────────────────────────────────
Write-Host "Computing log-transform stats..."
$skewedCols=@("chlorides","residual sugar","fixed acidity","volatile acidity","sulphates","free sulfur dioxide")
$logStats=@{}
foreach($f in $skewedCols){
    $vals=@($allRows|ForEach-Object{[double]$_[$f]}|Where-Object{$_ -gt 0})
    $logVals=$vals|ForEach-Object{[Math]::Log($_)}
    $origMean=[Math]::Round((Avg $vals),4)
    $origStd=[Math]::Round((Std $vals),4)
    $logMean=[Math]::Round((Avg $logVals),4)
    $logStd=[Math]::Round((Std $logVals),4)
    # skewness raw
    $n=$vals.Count;$m=Avg $vals;$s=Std $vals
    $origSkew=if($s-gt 0){[Math]::Round(($vals|ForEach-Object{[Math]::Pow(($_-$m)/$s,3)}|Measure-Object -Sum).Sum*$n/(($n-1)*($n-2)),4)}else{0}
    $n2=$logVals.Count;$m2=Avg $logVals;$s2=Std $logVals
    $logSkew=if($s2-gt 0){[Math]::Round(($logVals|ForEach-Object{[Math]::Pow(($_-$m2)/$s2,3)}|Measure-Object -Sum).Sum*$n2/(($n2-1)*($n2-2)),4)}else{0}
    $logStats[$f]=@{orig_mean=$origMean;orig_std=$origStd;orig_skew=$origSkew;log_mean=$logMean;log_std=$logStd;log_skew=$logSkew}
}

# ── CLT SIMULATION (sample mean distribution) ────────────────────────────────
Write-Host "CLT simulation..."
$alcVals=@($allRows|ForEach-Object{[double]$_.alcohol})
$rng2=[System.Random]::new(99)
function SampleMeans($vals,$n,$reps){
    $means=@()
    for($r=0;$r-lt$reps;$r++){
        $sum=0.0; for($i=0;$i-lt$n;$i++){$sum+=$vals[$rng2.Next(0,$vals.Count)]}
        $means+=[Math]::Round($sum/$n,4)
    }
    return $means
}
Write-Host "  n=30 (200 reps)..."
$means30=SampleMeans $alcVals 30 200
Write-Host "  n=300 (200 reps)..."
$means300=SampleMeans $alcVals 300 200

function HistBins($vals,$bins){
    $lo=($vals|Measure-Object -Minimum).Minimum; $hi=($vals|Measure-Object -Maximum).Maximum; $w=($hi-$lo)/$bins
    $counts=@(0)*$bins; $labels=@()
    for($i=0;$i-lt$bins;$i++){$labels+=[Math]::Round($lo+$i*$w,3)}
    foreach($v in $vals){$idx=[int][Math]::Min([Math]::Floor(($v-$lo)/$w),$bins-1); $counts[$idx]++}
    return @{labels=$labels;counts=$counts}
}
$clt30 =HistBins $means30  12
$clt300=HistBins $means300 12

# ── BOOTSTRAP CI for median quality ──────────────────────────────────────────
Write-Host "Bootstrap CI for median quality..."
$qualVals=@($allRows|ForEach-Object{[double]$_.quality})
$rng3=[System.Random]::new(7)
$bootMeds=@()
for($r=0;$r-lt 500;$r++){
    $samp=@(); for($i=0;$i-lt 200;$i++){$samp+=$qualVals[$rng3.Next(0,$qualVals.Count)]}
    $bootMeds+=Pct $samp 50
}
$bootMeds=$bootMeds|Sort-Object
$bootMedVal=[Math]::Round((Pct $qualVals 50),4)
$bootCI=@{lower=[Math]::Round($bootMeds[12],4);upper=[Math]::Round($bootMeds[487],4);median=$bootMedVal}

# ── PERMUTATION TEST (red vs white quality) ───────────────────────────────────
Write-Host "Permutation test..."
$redQ=@($allRows|Where-Object{$_.wine_type-eq"red"}|ForEach-Object{[double]$_.quality})
$whQ=@($allRows|Where-Object{$_.wine_type-eq"white"}|ForEach-Object{[double]$_.quality})
$obsDiff=[Math]::Round((Avg $whQ)-(Avg $redQ),4)
$allQ=$redQ+$whQ; $nr=$redQ.Count
$rng4=[System.Random]::new(13)
$permDiffs=@()
$allQarr=[double[]]$allQ
$nAll=$allQarr.Count
for($r=0;$r-lt 200;$r++){
    # Fisher-Yates partial shuffle for first $nr elements
    $idx=@(0..($nAll-1))
    for($k=0;$k-lt$nr;$k++){
        $j=$rng4.Next($k,$nAll); $tmp=$idx[$k]; $idx[$k]=$idx[$j]; $idx[$j]=$tmp
    }
    $sum1=0.0;for($k=0;$k-lt$nr;$k++){$sum1+=$allQarr[$idx[$k]]}
    $sum2=0.0;for($k=$nr;$k-lt$nAll;$k++){$sum2+=$allQarr[$idx[$k]]}
    $permDiffs+=[Math]::Round($sum2/($nAll-$nr)-$sum1/$nr,4)
}
$pVal=($permDiffs|Where-Object{[Math]::Abs($_)-ge [Math]::Abs($obsDiff)}).Count/200.0
$permTest=@{observed_diff=$obsDiff;p_value=[Math]::Round($pVal,4);significant=($pVal-lt 0.05);n_red=$nr;n_white=$whQ.Count}

# ── MULTICOLLINEARITY TABLE ───────────────────────────────────────────────────
Write-Host "Multicollinearity..."
function CorrPair($rows,$f1,$f2){
    $x=@($rows|ForEach-Object{[double]$_[$f1]}); $y=@($rows|ForEach-Object{[double]$_[$f2]})
    $n=$x.Count;$mx=Avg $x;$my=Avg $y
    $num=0.0;$dx2=0.0;$dy2=0.0
    for($i=0;$i-lt$n;$i++){$a=$x[$i]-$mx;$b=$y[$i]-$my;$num+=$a*$b;$dx2+=$a*$a;$dy2+=$b*$b}
    $den=[Math]::Sqrt($dx2*$dy2);if($den-eq 0){return 0}
    [Math]::Round($num/$den,4)
}
$highCorr=@()
for($i=0;$i-lt$numF.Count;$i++){
    for($j=$i+1;$j-lt$numF.Count;$j++){
        $f1=$numF[$i];$f2=$numF[$j];if($f1-eq"quality"-or$f2-eq"quality"){continue}
        $r=CorrPair $allRows $f1 $f2
        if([Math]::Abs($r)-ge 0.5){
            $flag=if([Math]::Abs($r)-ge 0.8){"HIGH multicollinearity"}else{"moderate"}
            $highCorr+=@{f1=$f1;f2=$f2;r=$r;flag=$flag}
        }
    }
}
$highCorr=$highCorr|Sort-Object{[Math]::Abs($_.r)} -Descending

# ── NORMALITY STATS (D'Agostino approximation via skewness+kurtosis) ─────────
Write-Host "Normality stats..."
$normality=@{}
foreach($f in $numF){
    $v=@($allRows|ForEach-Object{[double]$_[$f]})
    $n=$v.Count;$m=Avg $v;$s=Std $v
    if($s-eq 0){continue}
    $sk=[Math]::Round(($v|ForEach-Object{[Math]::Pow(($_-$m)/$s,3)}|Measure-Object -Sum).Sum*$n/(($n-1)*($n-2)),4)
    $ku=[Math]::Round(($v|ForEach-Object{[Math]::Pow(($_-$m)/$s,4)}|Measure-Object -Sum).Sum*$n*($n+1)/(($n-1)*($n-2)*($n+3))-3*($n-1)*($n-1)/(($n-2)*($n+3)),4)
    # Jarque-Bera approximation
    $jb=[Math]::Round($n/6*($sk*$sk+$ku*$ku/4),2)
    $normal=($jb-lt 10)  # rough threshold
    $label=if($normal){"Approximately Normal"}elseif($sk-gt 1){"Right-Skewed"}elseif($sk-lt -1){"Left-Skewed"}else{"Approx Normal"}
    $normality[$f]=@{skewness=$sk;kurtosis=$ku;jb_stat=$jb;normal=$normal;label=$label}
}

# ── SAVE ─────────────────────────────────────────────────────────────────────
$m30=[Math]::Round((Avg $means30),4); $s30=[Math]::Round((Std $means30),4)
$m300=[Math]::Round((Avg $means300),4); $s300=[Math]::Round((Std $means300),4)
$clt30obj=@{labels=$clt30.labels;counts=$clt30.counts;mean=$m30;std=$s30}
$clt300obj=@{labels=$clt300.labels;counts=$clt300.counts;mean=$m300;std=$s300}
$cltObj=@{n30=$clt30obj;n300=$clt300obj}
$out=@{
    head_rows=$headObjs; tail_rows=$tailObjs; sample_rows=$sampleObjs
    log_stats=$logStats
    clt=$cltObj
    bootstrap_ci=$bootCI
    permutation_test=$permTest
    multicollinearity=$highCorr
    normality=$normality
}
$out|ConvertTo-Json -Depth 10 -Compress|Set-Content "extra_data.json" -Encoding UTF8
Write-Host "Saved extra_data.json"
Write-Host "Bootstrap CI median quality: $($bootCI.lower) to $($bootCI.upper)"
Write-Host "Permutation p-value: $($permTest.p_value) (significant=$($permTest.significant))"
Write-Host "Multicollinearity pairs:"
foreach($p in $highCorr){ Write-Host "  $($p.f1) vs $($p.f2): r=$($p.r) [$($p.flag)]" }
