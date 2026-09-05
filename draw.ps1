# 3人分の抽選。LLMの主観で選ばず、必ずこのスクリプトの出力を使う。
# 使い方: powershell -ExecutionPolicy Bypass -File draw.ps1

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$histPath = Join-Path $dir 'history.jsonl'

# --- 直近3回で使ったワーク系統を集める ---
$recentWorks = @()
if (Test-Path $histPath) {
    $lines = Get-Content $histPath -Encoding utf8 | Where-Object { $_.Trim() -ne '' }
    $tail = $lines | Select-Object -Last 3
    foreach ($l in $tail) {
        try {
            $o = $l | ConvertFrom-Json
            if ($null -ne $o.works) { $recentWorks += $o.works }
        } catch { }
    }
}
$recentWorks = $recentWorks | Sort-Object -Unique

$MBTI = @('ISTJ','ISFJ','INFJ','INTJ','ISTP','ISFP','INFP','INTP',
          'ESTP','ESFP','ENFP','ENTP','ESTJ','ESFJ','ENFJ','ENTJ')
$NOTE_TYPE = @{
    ISTJ='整理型'; ISFJ='整理型'; INFJ='混合型'; INTJ='図解型'
    ISTP='ラベル型'; ISFP='走り書き型'; INFP='走り書き型'; INTP='図解型'
    ESTP='ラベル型'; ESFP='走り書き型'; ENFP='図解型'; ENTP='図解型'
    ESTJ='整理型'; ESFJ='整理型'; ENFJ='混合型'; ENTJ='整理型'
}
$WORK_NAME = @{
    1='考えと少し距離をとる'; 2='自分への友達ことば'; 3='まとまらないまま書く'
    4='今日のよかった三つ';   5='いい瞬間をもう一回'; 6='大事にしたいもの探し'
    7='好奇心のコンパス';     8='得意の種探し';       9='小さな目標と一週間企画'
}

function Draw-Distinct($max, $count) {
    $pool = 1..$max | Sort-Object { Get-Random }
    return @($pool | Select-Object -First $count)
}

# --- ワーク系統: 内省系(1-3)は最大1人、明るい系(4,5,7,8,9)から最低1人 ---
$deep   = @(1,2,3)
$bright = @(4,5,7,8,9)
$other  = @(6)

for ($try = 0; $try -lt 200; $try++) {
    $cand = @()
    $cand += Get-Random -InputObject $bright
    $rest = ($deep + $bright + $other) | Where-Object { $_ -notin $cand }
    $cand += @($rest | Sort-Object { Get-Random } | Select-Object -First 2)
    $deepCount = @($cand | Where-Object { $_ -in $deep }).Count
    if ($deepCount -gt 1) { continue }
    $overlap = @($cand | Where-Object { $_ -in $recentWorks }).Count
    if ($overlap -le 1) { break }
}
$works = @($cand | Sort-Object { Get-Random })

# --- 各軸を重複なしで抽選 ---
$grades   = Draw-Distinct 3 3
$bmiPool  = @(18.5, 20, 22, 24, 26) | Sort-Object { Get-Random }
$genders  = @('男子','女子','中性的') | Sort-Object { Get-Random }
$mbtis    = @($MBTI | Sort-Object { Get-Random } | Select-Object -First 3)
$faces    = Draw-Distinct 100 3
$rooms    = Draw-Distinct 50 3
$families = Draw-Distinct 20 3
$clubs    = Draw-Distinct 50 3
$cCommon  = Draw-Distinct 50 3
$cGrade   = Draw-Distinct 12 3
$papers   = Draw-Distinct 8 3
$borders  = Draw-Distinct 10 3
$accents  = Draw-Distinct 10 3
$rules    = @(1..3 | ForEach-Object { Get-Random -Minimum 1 -Maximum 6 })
$heads    = @(1..3 | ForEach-Object { Get-Random -Minimum 1 -Maximum 11 })
$motifs   = @(1..3 | ForEach-Object { Get-Random -Minimum 1 -Maximum 13 })

# --- 感情強度: 高は最大1人 ---
$emotions = @('低','中','中') | Sort-Object { Get-Random }
if ((Get-Random -Minimum 1 -Maximum 4) -eq 1) { $emotions[0] = '高' }

$profiles = @()
for ($i = 0; $i -lt 3; $i++) {
    $g = $grades[$i]
    $profiles += [ordered]@{
        person       = $i + 1
        grade        = $g
        age          = 15 + $g
        gender       = $genders[$i]
        mbti         = $mbtis[$i]
        bmi_internal = $bmiPool[$i]
        face         = $faces[$i]
        room         = $rooms[$i]
        family       = $families[$i]
        club         = $clubs[$i]
        concern_common = $cCommon[$i]
        concern_grade  = $cGrade[$i]
        work         = $works[$i]
        work_name    = $WORK_NAME[$works[$i]]
        note_type    = $NOTE_TYPE[$mbtis[$i]]
        emotion      = $emotions[$i]
        paper        = $papers[$i]
        rule         = $rules[$i]
        border       = $borders[$i]
        head         = $heads[$i]
        motif        = $motifs[$i]
        accent       = $accents[$i]
    }
}

$out = [ordered]@{
    date          = (Get-Date -Format 'yyyy-MM-dd')
    run           = 'regular'
    random_method = 'PowerShell Get-Random'
    recent_works  = $recentWorks
    profiles      = $profiles
}
$json = $out | ConvertTo-Json -Depth 5 -Compress
$outPath = Join-Path $dir ('draw_' + (Get-Date -Format 'yyyy-MM-dd') + '.json')
[System.IO.File]::WriteAllText($outPath, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Output "saved: $outPath"
