Set-Location $PSScriptRoot

function Parse-Dbl($s){
    $fv=0.0
    if([double]::TryParse($s,[System.Globalization.NumberStyles]::Any,[System.Globalization.CultureInfo]::InvariantCulture,[ref]$fv)){return $fv}
    return $null
}
function Pct($vals,$p){
    $s=$vals|Sort-Object;$n=$s.Count
    $idx=($n-1)*$p/100;$lo=[int][Math]::Floor($idx);$hi=[int][Math]::Ceiling($idx)
    if($lo-eq$hi){return [double]$s[$lo]}
    return [double]($s[$lo]*($hi-$idx)+$s[$hi]*($idx-$lo))
}
function Corr($x,$y){
    $n=$x.Count;$mx=($x|Measure-Object -Average).Average;$my=($y|Measure-Object -Average).Average
    $num=0.0;$dx2=0.0;$dy2=0.0
    for($i=0;$i-lt$n;$i++){$a=$x[$i]-$mx;$b=$y[$i]-$my;$num+=$a*$b;$dx2+=$a*$a;$dy2+=$b*$b}
    $den=[Math]::Sqrt($dx2*$dy2);if($den-eq 0){return 0}
    [Math]::Round($num/$den,4)
}
function SpearmanCorr($x,$y){
    # Fast BinarySearch rank — good enough approximation for large n
    $n=$x.Count
    $xS=[double[]]($x|Sort-Object)
    $yS=[double[]]($y|Sort-Object)
    $xR=@(0.0)*$n; $yR=@(0.0)*$n
    for($i=0;$i-lt$n;$i++){
        $xR[$i]=[Array]::BinarySearch($xS,[double]$x[$i])+1
        $yR[$i]=[Array]::BinarySearch($yS,[double]$y[$i])+1
    }
    return Corr $xR $yR
}

# ── Load cleaned data ──────────────────────────────────────────────────────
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
$feats=@("fixed acidity","volatile acidity","citric acid","residual sugar","chlorides","free sulfur dioxide","total sulfur dioxide","density","ph","sulphates","alcohol","quality")
$numF=@("fixed acidity","volatile acidity","citric acid","residual sugar","chlorides","free sulfur dioxide","total sulfur dioxide","density","ph","sulphates","alcohol")

# ── PROFILE ───────────────────────────────────────────────────────────────────
Write-Host "Computing profile..."
$profile=@{}
foreach($f in $feats){
    $vals=@($allRows|Where-Object{$null-ne $_[$f]}|ForEach-Object{[double]$_[$f]})
    $n=$vals.Count
    $mn=($vals|Measure-Object -Average).Average
    $std=[Math]::Sqrt(($vals|ForEach-Object{($_-$mn)*($_-$mn)}|Measure-Object -Sum).Sum/($n-1))
    $uniq=@($vals|Select-Object -Unique).Count
    $q1=Pct $vals 25;$q3=Pct $vals 75;$iqr=$q3-$q1
    $outliers=@($vals|Where-Object{$_ -lt ($q1-1.5*$iqr) -or $_ -gt ($q3+1.5*$iqr)}).Count
    $profile[$f]=@{
        dtype = if($f-eq"quality"){"int"}else{"float64"}
        missing = 0; missing_pct = 0
        unique = $uniq; n = $n
        mean=[Math]::Round($mn,4); std=[Math]::Round($std,4)
        min=[Math]::Round(($vals|Measure-Object -Minimum).Minimum,4)
        max=[Math]::Round(($vals|Measure-Object -Maximum).Maximum,4)
        q1=[Math]::Round($q1,4); q3=[Math]::Round($q3,4)
        iqr_outliers=$outliers
        example=[Math]::Round($vals[0],3)
        classify=if($f-eq"quality"){"ordinal"}else{"numeric continuous"}
    }
}

# ── MANIPULATION ─────────────────────────────────────────────────────────────
Write-Host "Computing manipulation..."
# Quality groups Low<=5 Mid 6-7 High>=8
# Feature means per quality group
$qualGroups=@{low=@();mid=@();high=@()}
foreach($row in $allRows){
    $q=[int]$row.quality
    if($q -le 5){$qualGroups.low+=$row}
    elseif($q -le 7){$qualGroups.mid+=$row}
    else{$qualGroups.high+=$row}
}

$groupMeans=@{}
foreach($g in @("low","mid","high")){
    $rows=$qualGroups[$g]
    $groupMeans[$g]=@{count=$rows.Count}
    foreach($f in $numF){
        $v=@($rows|ForEach-Object{[double]$_[$f]})
        $groupMeans[$g][$f]=[Math]::Round(($v|Measure-Object -Average).Average,4)
    }
}

# Quality score counts
$qualCounts=@{}
foreach($row in $allRows){$q="$([int]$row.quality)";if($qualCounts.ContainsKey($q)){$qualCounts[$q]++}else{$qualCounts[$q]=1}}

# Alcohol bins: low<9.5 mid 9.5-11.4 high>11.4
$alcBins=@{low=0;mid=0;high=0}
foreach($row in $allRows){
    $a=[double]$row.alcohol
    if($a-lt 9.5){$alcBins.low++}elseif($a-le 11.4){$alcBins.mid++}else{$alcBins.high++}
}

# Average feature by quality score (for line charts)
$featByQual=@{}
foreach($f in $numF){
    $featByQual[$f]=@{}
    foreach($row in $allRows){
        $q="$([int]$row.quality)"
        if(-not $featByQual[$f].ContainsKey($q)){$featByQual[$f][$q]=@()}
        $featByQual[$f][$q]+=[double]$row[$f]
    }
    $avgByQ=@{}
    foreach($q in $featByQual[$f].Keys){
        $avgByQ[$q]=[Math]::Round(($featByQual[$f][$q]|Measure-Object -Average).Average,4)
    }
    $featByQual[$f]=$avgByQ
}

# ── STATISTICS ────────────────────────────────────────────────────────────────
Write-Host "Computing statistics..."

# 95% CI for mean alcohol
$alcVals=@($allRows|ForEach-Object{[double]$_.alcohol})
$alcMean=($alcVals|Measure-Object -Average).Average
$alcStd=[Math]::Sqrt(($alcVals|ForEach-Object{($_-$alcMean)*($_-$alcMean)}|Measure-Object -Sum).Sum/($alcVals.Count-1))
$alcSE=$alcStd/[Math]::Sqrt($alcVals.Count)
$alcCI=@{mean=[Math]::Round($alcMean,4);lower=[Math]::Round($alcMean-1.96*$alcSE,4);upper=[Math]::Round($alcMean+1.96*$alcSE,4);se=[Math]::Round($alcSE,5)}

# t-test red vs white quality (Welch)
$redQ=@($allRows|Where-Object{$_.wine_type-eq"red"}|ForEach-Object{[double]$_.quality})
$whQ=@($allRows|Where-Object{$_.wine_type-eq"white"}|ForEach-Object{[double]$_.quality})
$rMean=($redQ|Measure-Object -Average).Average;$wMean=($whQ|Measure-Object -Average).Average
$rStd=[Math]::Sqrt(($redQ|ForEach-Object{($_-$rMean)*($_-$rMean)}|Measure-Object -Sum).Sum/($redQ.Count-1))
$wStd=[Math]::Sqrt(($whQ|ForEach-Object{($_-$wMean)*($_-$wMean)}|Measure-Object -Sum).Sum/($whQ.Count-1))
$tStat=($rMean-$wMean)/[Math]::Sqrt($rStd*$rStd/$redQ.Count+$wStd*$wStd/$whQ.Count)
$tTest=@{red_mean=[Math]::Round($rMean,4);white_mean=[Math]::Round($wMean,4);
         t_stat=[Math]::Round($tStat,4);significant=([Math]::Abs($tStat)-gt 1.96);
         red_n=$redQ.Count;white_n=$whQ.Count;
         red_std=[Math]::Round($rStd,4);white_std=[Math]::Round($wStd,4)}

# ANOVA alcohol across quality groups (F-stat)
$qualAlcGroups=@{}
foreach($row in $allRows){
    $q="$([int]$row.quality)"
    if(-not $qualAlcGroups.ContainsKey($q)){$qualAlcGroups[$q]=@()}
    $qualAlcGroups[$q]+=[double]$row.alcohol
}
$allAlcMean=($alcVals|Measure-Object -Average).Average
$ssBetween=0.0;$ssWithin=0.0;$dfBetween=$qualAlcGroups.Count-1;$dfWithin=0
foreach($q in $qualAlcGroups.Keys){
    $gv=$qualAlcGroups[$q];$gn=$gv.Count;$gm=($gv|Measure-Object -Average).Average
    $ssBetween+=$gn*($gm-$allAlcMean)*($gm-$allAlcMean)
    foreach($v in $gv){$ssWithin+=($v-$gm)*($v-$gm)}
    $dfWithin+=$gn-1
}
$fStat=[Math]::Round(($ssBetween/$dfBetween)/($ssWithin/$dfWithin),2)
$anova=@{f_stat=$fStat;df_between=$dfBetween;df_within=$dfWithin;significant=($fStat-gt 3.0);
         group_means=($qualAlcGroups.Keys|Sort-Object|ForEach-Object{@{q=$_;mean=[Math]::Round(($qualAlcGroups[$_]|Measure-Object -Average).Average,4)}})}

# Descriptive per group
$groupDesc=@{}
foreach($g in @("low","mid","high")){
    $rows=$qualGroups[$g]
    $qv=@($rows|ForEach-Object{[double]$_.quality})
    $groupDesc[$g]=@{
        count=$rows.Count
        pct=[Math]::Round($rows.Count/$allRows.Count*100,1)
        quality_mean=[Math]::Round(($qv|Measure-Object -Average).Average,3)
        alcohol_mean=[Math]::Round(($rows|ForEach-Object{[double]$_.alcohol}|Measure-Object -Average).Average,3)
        volatile_mean=[Math]::Round(($rows|ForEach-Object{[double]$_."volatile acidity"}|Measure-Object -Average).Average,3)
        density_mean=[Math]::Round(($rows|ForEach-Object{[double]$_.density}|Measure-Object -Average).Average,4)
        sulphates_mean=[Math]::Round(($rows|ForEach-Object{[double]$_.sulphates}|Measure-Object -Average).Average,3)
    }
}

# ── SPEARMAN CORRELATIONS with quality ───────────────────────────────────────
Write-Host "Computing Spearman correlations (this takes a moment)..."
$qVals=@($allRows|ForEach-Object{[double]$_.quality})
$spearman=@{}
foreach($f in $numF){
    $fv=@($allRows|ForEach-Object{[double]$_[$f]})
    $sp=SpearmanCorr $fv $qVals
    $pe=Corr $fv $qVals
    $spearman[$f]=@{pearson=$pe;spearman=$sp}
    Write-Host "  $f : Pearson=$pe  Spearman=$sp"
}

# ── INSIGHTS ─────────────────────────────────────────────────────────────────
# CV per group
$cvGroups=@{}
foreach($g in @("low","mid","high")){
    $rows=$qualGroups[$g]
    $av=@($rows|ForEach-Object{[double]$_.alcohol})
    $am=($av|Measure-Object -Average).Average
    $asd=[Math]::Sqrt(($av|ForEach-Object{($_-$am)*($_-$am)}|Measure-Object -Sum).Sum/($av.Count-1))
    $cvGroups[$g]=[Math]::Round($asd/$am*100,2)
}

# ── SAVE ─────────────────────────────────────────────────────────────────────
$out=@{
    profile=$profile
    group_means=$groupMeans
    qual_counts=$qualCounts
    alc_bins=$alcBins
    feat_by_qual=$featByQual
    alc_ci=$alcCI
    t_test=$tTest
    anova=$anova
    group_desc=$groupDesc
    spearman=$spearman
    cv_groups=$cvGroups
}
$out|ConvertTo-Json -Depth 10 -Compress|Set-Content "analysis_data.json" -Encoding UTF8
Write-Host "Saved analysis_data.json"
Write-Host "ANOVA F=$fStat (significant=$($anova.significant))"
Write-Host "t-test red($([Math]::Round($rMean,3))) vs white($([Math]::Round($wMean,3))) t=$([Math]::Round($tStat,3))"
Write-Host "95% CI alcohol: $($alcCI.lower) to $($alcCI.upper)"
