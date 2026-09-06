# 3人分の抽選。LLMの主観で選ばず、必ずこのスクリプトの出力を使う。
# 使い方: powershell -ExecutionPolicy Bypass -File draw.ps1

param([string]$OutputPath)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$histPath = Join-Path $dir 'history.jsonl'

# --- 直近3回の履歴: 回ごとの組み合わせと、直近1回のワーク ---
$recentSets  = @()   # 各回の2系統をソートして連結した文字列
$recentWorks = @()   # 直近3回に現れた系統（参考出力用）
$lastWorks   = @()   # 直近1回の系統。ここだけ重なりを抑える
$recentConcerns = @() # 直近8回に使った出来事・悩み（"moments:30" 形式。出力用）
$lastUsed = @{}       # 札ごとの最終使用回。古いものから先に出す
if (Test-Path $histPath) {
    $lines = Get-Content $histPath -Encoding utf8 | Where-Object { $_.Trim() -ne '' }
    $tail = @($lines | Select-Object -Last 3)
    foreach ($l in $tail) {
        try {
            $o = $l | ConvertFrom-Json
            if ($null -ne $o.works) {
                $recentSets  += (($o.works | Sort-Object) -join ',')
                $recentWorks += $o.works
            }
        } catch { }
    }
    $idx = 0
    foreach ($l in $lines) {
        try {
            $o = $l | ConvertFrom-Json
            if ($null -ne $o.concerns) { foreach ($c in @($o.concerns)) { $lastUsed[$c] = $idx } }
        } catch { }
        $idx++
    }
    foreach ($l in @($lines | Select-Object -Last 8)) {
        try {
            $o = $l | ConvertFrom-Json
            if ($null -ne $o.concerns) { $recentConcerns += @($o.concerns) }
        } catch { }
    }
    if ($tail.Count -gt 0) {
        try {
            $lastObj = $tail[-1] | ConvertFrom-Json
            if ($null -ne $lastObj.works) { $lastWorks = @($lastObj.works) }
        } catch { }
    }
}
$recentWorks = $recentWorks | Sort-Object -Unique

$MBTI = @('ISTJ','ISFJ','INFJ','INTJ','ISTP','ISFP','INFP','INTP',
          'ESTP','ESFP','ENFP','ENTP','ESTJ','ESFJ','ENFJ','ENTJ')
$PRONOUN = @{
    '男子'   = @('自分','僕','ぼく','俺','オレ','（主語を省く）')
    '女子'   = @('自分','私','わたし','うち','あたし','（主語を省く）')
    '中性的' = @('自分','私','わたし','僕','うち','（主語を省く）')
}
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
    10='起きたこと、思ったこと、別の見方'
    11='今日はデコるだけ';    12='すきなものを並べる'; 13='線を引くだけ'
}
# 群: A=内省・悩み(最大1人) B=明るい(最低1人) C=方向 D=余白(3回に1回・1人まで)
# 悩みのカテゴリ -> 番号範囲と候補ワーク（concern_work_map.md）
$CONCERN_CAT = @(
    @{ name='学業・勉強';           lo=1;  hi=10; works=@(9,2,1,7,4) }
    @{ name='進路・将来';           lo=11; hi=20; works=@(6,7,8,10) }
    @{ name='友人・恋愛・SNS';      lo=21; hi=30; works=@(10,1,3,2,5) }
    @{ name='家族・家庭';           lo=31; hi=38; works=@(3,10,1,6) }
    @{ name='学校・先生・部活動';   lo=39; hi=45; works=@(2,5,10,9,3) }
    @{ name='自分自身・生活リズム'; lo=46; hi=50; works=@(4,8,9,6,5) }
    @{ name='デジタル孤独・SNS';    lo=81; hi=90; works=@(1,10,3,4) }
    # 悩みではない回。everyday_moments_50.md から引く
    @{ name='くだらない・笑えた出来事'; lo=1; hi=50; works=@(4,5,7,8,11,12,13); source='moments' }
)
# ワーク -> 相性のよい悩みカテゴリ（CONCERN_CAT の逆引き）
$WORK_CAT = @{
     1 = @('学業・勉強','友人・恋愛・SNS','家族・家庭','デジタル孤独・SNS')
     2 = @('学業・勉強','友人・恋愛・SNS','学校・先生・部活動')
     3 = @('友人・恋愛・SNS','家族・家庭','学校・先生・部活動','デジタル孤独・SNS')
     4 = @('学業・勉強','自分自身・生活リズム','デジタル孤独・SNS','くだらない・笑えた出来事')
     5 = @('友人・恋愛・SNS','学校・先生・部活動','自分自身・生活リズム','くだらない・笑えた出来事')
     6 = @('進路・将来','家族・家庭','自分自身・生活リズム')
     7 = @('学業・勉強','進路・将来','くだらない・笑えた出来事')
     8 = @('進路・将来','自分自身・生活リズム','くだらない・笑えた出来事')
     9 = @('学業・勉強','学校・先生・部活動','自分自身・生活リズム')
    10 = @('進路・将来','友人・恋愛・SNS','家族・家庭','学校・先生・部活動','デジタル孤独・SNS')
    11 = @('くだらない・笑えた出来事')
    12 = @('くだらない・笑えた出来事')
    13 = @('くだらない・笑えた出来事')
}
$GROUP = @{
    1='A'; 2='A'; 3='A'; 10='A'
    4='B'; 5='B'; 7='B'; 8='B'; 9='B'
    6='C'
    11='D'; 12='D'; 13='D'
}

# --- 出来事の性質（everyday_moments_50.md の【タグ】）。噛み合う札だけを箱に入れる ---
$MOMENT_KIND = @{}
foreach ($i in 3,6,7,15,21,26,27,42,44,46)                                 { $MOMENT_KIND[$i] = '発見' }
foreach ($i in 1,2,8,9,10,13,14,17,23,24,29,31,33,36,37,38,39,45,47,48,49) { $MOMENT_KIND[$i] = '笑い' }
foreach ($i in 4,5,11,20,25,34,50)                                         { $MOMENT_KIND[$i] = '温かい' }
foreach ($i in 12,16,18,19,22,28,30,32,35,40,41,43)                        { $MOMENT_KIND[$i] = '無' }
# ワーク -> 受け取れる出来事の性質。ワークが増えたらここへ1行足す
$WORK_MOMENT = @{
     4 = @('温かい','笑い')
     5 = @('笑い','温かい')
     7 = @('発見')
     8 = @('発見')
    11 = @('無'); 12 = @('無'); 13 = @('無')
}

# --- 最終使用が古い順に並べ、古い側の1/3から引く。未使用が最優先、同順位は乱数で崩す ---
# 「直近N回を避ける」方式は、札1件あたりの確率が小さいと窓に入らず効かない。
# 候補が空にならないので、詰まらせるためのフォールバックも要らない。
function Select-Fresh($pool, $prefix) {
    $ranked = @($pool | Sort-Object `
        @{ Expression = { if ($lastUsed.ContainsKey($prefix + $_)) { $lastUsed[$prefix + $_] } else { -1 } } }, `
        @{ Expression = { Get-Random } })
    $take = [Math]::Max(1, [int][Math]::Ceiling($ranked.Count / 3.0))
    return (Get-Random -InputObject @($ranked | Select-Object -First $take))
}
# --- カテゴリは、そのワークから実際に引ける札の数に比例した重みで選ぶ ---
# 等確率で選ぶと、5件のカテゴリと28件のカテゴリが同じ重みになり、
# 件数の少ないカテゴリの札ばかりが何度も出る。
function Get-CatSize($catName, $work) {
    $c = $CONCERN_CAT | Where-Object { $_.name -eq $catName }
    if ($c.source -eq 'moments') {
        $kinds = $WORK_MOMENT[$work]
        return @($MOMENT_KIND.Keys | Where-Object { $MOMENT_KIND[$_] -in $kinds }).Count
    }
    return ($c.hi - $c.lo + 1)
}
function Select-Category($catPool, $work) {
    $bag = @()
    foreach ($cn in $catPool) {
        $size = Get-CatSize $cn $work
        for ($j = 0; $j -lt $size; $j++) { $bag += $cn }
    }
    if ($bag.Count -eq 0) { $bag = @($catPool) }
    return (Get-Random -InputObject $bag)
}
function Draw-Moment($work) {
    $kinds = $WORK_MOMENT[$work]
    $pool  = @($MOMENT_KIND.Keys | Where-Object { $MOMENT_KIND[$_] -in $kinds } | Sort-Object)
    if ($pool.Count -eq 0) { $pool = @(1..50) }
    return (Select-Fresh $pool 'moments:')
}
function Draw-Concern($lo, $hi) {
    return (Select-Fresh @($lo..$hi) 'concerns:')
}

function Draw-Distinct($max, $count) {
    $pool = 1..$max | Sort-Object { Get-Random }
    return @($pool | Select-Object -First $count)
}

# --- ワーク系統: A群は最大1人、B群から最低1人、D群は3回に1回だけ1人 ---
$deep   = @(1,2,3,10)
$bright = @(4,5,7,8,9)
$other  = @(6)
$play   = @(11,12,13)

# D群を入れるか（3回に1回）。直近3回でD群が出ていれば今回は入れない。
$playRecent = @($recentWorks | Where-Object { $_ -in $play }).Count -gt 0
$usePlay = (-not $playRecent) -and ((Get-Random -Minimum 1 -Maximum 4) -eq 1)

# ワークを均等に引き、そこから相性のよい悩みカテゴリと悩みを決める
# （悩み起点にすると、カテゴリごとの候補数の差でワークが最大9倍偏るため）
$allWork = @(1,2,3,4,5,6,7,8,9,10)
$works = @(); $concerns = @(); $catNames = @(); $sources = @()
for ($try = 0; $try -lt 400; $try++) {
    $cand = @(); $concerns = @(); $catNames = @(); $sources = @(); $usedCat = @()
    for ($k = 0; $k -lt 2; $k++) {
        if ($usePlay -and $k -eq 0) {
            # 余白の回も出来事は引く。ただし「無」タグのものだけ
            $w = Get-Random -InputObject $play
            $cand     += $w
            $catNames += 'くだらない・笑えた出来事'
            $usedCat  += 'くだらない・笑えた出来事'
            $concerns += (Draw-Moment $w)
            $sources  += 'everyday_moments_50.md'
            continue
        }
        # 直近1回に出たワークを避ける。3回分を外すと10種では候補が尽きてB群が全滅する
        $freshW = @($allWork | Where-Object { $_ -notin $lastWorks -and $_ -notin $cand })
        if ($freshW.Count -eq 0) { $freshW = @($allWork | Where-Object { $_ -notin $cand }) }
        # B群が1つも残らない除外は制約を満たせない。そのときだけ除外を解く
        if (-not $usePlay -and @($freshW | Where-Object { $_ -in $bright }).Count -eq 0) {
            $freshW = @($allWork | Where-Object { $_ -notin $cand })
        }
        $w = Get-Random -InputObject $freshW
        $cand += $w
        # そのワークに合うカテゴリから、2人で重ならないよう選ぶ
        $catPool = @($WORK_CAT[$w] | Where-Object { $_ -notin $usedCat })
        if ($catPool.Count -eq 0) { $catPool = $WORK_CAT[$w] }
        $catName = Select-Category $catPool $w
        $usedCat  += $catName
        $catNames += $catName
        $cat = $CONCERN_CAT | Where-Object { $_.name -eq $catName }
        if ($cat.source -eq 'moments') {
            $concerns += (Draw-Moment $w)
            $sources  += 'everyday_moments_50.md'
        } else {
            $concerns += (Draw-Concern $cat.lo $cat.hi)
            $sources  += 'highschool_concerns_free_sources.md'
        }
    }
    if (($cand | Sort-Object -Unique).Count -ne 2) { continue }
    if (@($cand | Where-Object { $_ -in $deep }).Count -gt 1) { continue }
    if (-not $usePlay -and @($cand | Where-Object { $_ -in $bright }).Count -lt 1) { continue }
    # 直近3回と同じ2系統の組み合わせは使わない
    $key = (($cand | Sort-Object) -join ',')
    if ($key -in $recentSets) { continue }
    # 直近1回との重なりは1系統までに抑える（150回試して駄目なら妥協）
    if ($try -lt 200 -and @($cand | Where-Object { $_ -in $lastWorks }).Count -gt 1) { continue }
    break
}
$works = $cand

# --- 各軸を重複なしで抽選 ---
$grades   = Draw-Distinct 3 2
$bmiPool  = @(18.5, 20, 22, 24, 26) | Sort-Object { Get-Random }
$genders  = @('男子','女子','中性的') | Sort-Object { Get-Random }
$mbtis    = @($MBTI | Sort-Object { Get-Random } | Select-Object -First 2)
$faces    = Draw-Distinct 100 2
$rooms    = Draw-Distinct 50 2
$families = Draw-Distinct 20 2
$clubs    = Draw-Distinct 50 2
$cGrade   = Draw-Distinct 10 2
$papers   = Draw-Distinct 8 2
$borders  = Draw-Distinct 10 2
$accents  = Draw-Distinct 10 2
$themes   = Draw-Distinct 50 2
# --- 書き言葉6軸（voice_profiles.md）。一人称・文末・テンポは2人で重複させない ---
$vPerson  = Draw-Distinct 6 2
$vEnding  = Draw-Distinct 10 2
$vTempo   = Draw-Distinct 6 2
$vDoubt   = @(1..2 | ForEach-Object { Get-Random -Minimum 1 -Maximum 11 })
$vRewrite = @(1..2 | ForEach-Object { Get-Random -Minimum 1 -Maximum 9 })
$vDetail  = @(1..2 | ForEach-Object { Get-Random -Minimum 1 -Maximum 9 })
# --- 感情（emotion_profiles.md）。種類と変化は2人で重複させない ---
$eKind    = Draw-Distinct 30 2
$eArc     = Draw-Distinct 8 2
$eBody    = @(1..2 | ForEach-Object { Get-Random -Minimum 1 -Maximum 17 })
# --- 本人のノート枚数 1-3。MBTI・感情強度・系統で偏らせる。毎回5枚に揃えない ---
$SHORT = @('ISTP','ESTP','ISFP','ISTJ','ESTJ')
$LONG  = @('INFP','ENFP','INFJ','ENFJ','INTP')
function Get-NotePages($mbti, $emo, $grp) {
    $n = Get-Random -InputObject @(1,1,2,2,3)
    if ($mbti -in $SHORT) { $n = [Math]::Max(1, $n - 1) }
    if ($mbti -in $LONG)  { $n = [Math]::Min(3, $n + 1) }
    # 強い感情は溢れることも、書けなくなることもある。両方向へ振る
    if ($emo -eq '高') {
        if ((Get-Random -Minimum 1 -Maximum 3) -eq 1) { $n = [Math]::Max(1, $n - 1) }
        else { $n = [Math]::Min(3, $n + 1) }
    }
    if ($emo -eq '低')    { $n = [Math]::Max(1, $n - 1) }
    if ($grp -eq 'D')     { $n = [Math]::Min(2, $n) }
    return $n
}
$rules    = @(1..2 | ForEach-Object { Get-Random -Minimum 1 -Maximum 6 })
$heads    = @(1..2 | ForEach-Object { Get-Random -Minimum 1 -Maximum 11 })
$motifs   = @(1..2 | ForEach-Object { Get-Random -Minimum 1 -Maximum 13 })

# --- 感情強度: 中を基本にし、高は最大1人。低ばかりだと文が平板になる ---
$emotions = @('中','中')
if ((Get-Random -Minimum 1 -Maximum 3) -eq 1) { $emotions[0] = '高' }   # 1/2で1人が高
if ((Get-Random -Minimum 1 -Maximum 4) -eq 1) { $emotions[1] = '低' }   # 1/3で1人が低
$emotions = @($emotions | Sort-Object { Get-Random })

$profiles = @()
for ($i = 0; $i -lt 2; $i++) {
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
        concern_category = $catNames[$i]
        concern          = $concerns[$i]
        concern_source   = $sources[$i]
        concern_key      = $(if ($sources[$i] -eq 'everyday_moments_50.md') { 'moments:' + $concerns[$i] } else { 'concerns:' + $concerns[$i] })
        moment_kind      = $(if ($sources[$i] -eq 'everyday_moments_50.md') { $MOMENT_KIND[$concerns[$i]] } else { '' })
        stray_line       = ((Get-Random -Minimum 1 -Maximum 4) -eq 1)
        concern_grade    = (50 + ($grades[$i] - 1) * 10 + $cGrade[$i])
        work         = $works[$i]
        work_name    = $WORK_NAME[$works[$i]]
        group        = $GROUP[$works[$i]]
        note_type    = $NOTE_TYPE[$mbtis[$i]]
        emotion      = $emotions[$i]
        paper        = $papers[$i]
        rule         = $rules[$i]
        border       = $borders[$i]
        head         = $heads[$i]
        motif        = $motifs[$i]
        accent       = $accents[$i]
        theme        = $themes[$i]
        voice_person  = $vPerson[$i]
        pronoun       = $PRONOUN[$genders[$i]][$vPerson[$i] - 1]
        voice_ending  = $vEnding[$i]
        voice_doubt   = $vDoubt[$i]
        voice_rewrite = $vRewrite[$i]
        voice_detail  = $vDetail[$i]
        voice_tempo   = $vTempo[$i]
        emotion_kind  = $eKind[$i]
        emotion_body  = $eBody[$i]
        emotion_arc   = $eArc[$i]
        note_pages    = (Get-NotePages $mbtis[$i] $emotions[$i] $GROUP[$works[$i]])
        use_emotion_word = ((Get-Random -Minimum 1 -Maximum 4) -ne 1)   # 3回に2回
        use_body         = ((Get-Random -Minimum 1 -Maximum 3) -eq 1)   # 2回に1回
        entry_style      = $(if ((Get-Random -Minimum 1 -Maximum 4) -eq 1) { '一気書き' } else { '段落あり' })
        stickers     = $(if ($GROUP[$works[$i]] -eq 'D') { Get-Random -Minimum 6 -Maximum 11 } else { Get-Random -Minimum 3 -Maximum 7 })
    }
}

$out = [ordered]@{
    date          = (Get-Date -Format 'yyyy-MM-dd')
    run           = 'regular'
    random_method = 'PowerShell Get-Random'
    recent_works  = $recentWorks
    last_works    = $lastWorks
    recent_concerns = $recentConcerns
    play_included = $usePlay
    profiles      = $profiles
}
$json = $out | ConvertTo-Json -Depth 5 -Compress
$outPath = if ($OutputPath) { $OutputPath } else { Join-Path $dir ('draw_' + (Get-Date -Format 'yyyy-MM-dd') + '.json') }
[System.IO.File]::WriteAllText($outPath, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Output "saved: $outPath"
