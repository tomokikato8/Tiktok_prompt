# 2人分の抽選。LLMの主観で選ばず、必ずこのスクリプトの出力を使う。
# 使い方: powershell -ExecutionPolicy Bypass -File draw.ps1

[CmdletBinding()]
param([string]$OutputPath, [string]$HistoryPath, [string]$CastPath, [string]$Date)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$histPath = if ($HistoryPath) { $HistoryPath } else { Join-Path $dir 'history.jsonl' }
# 配信日。-Date はテストと手動確認用。季節と年度キャストはこの日付から決める。
$today = if ($Date) { [datetime]::ParseExact($Date, 'yyyy-MM-dd', $null) } else { (Get-Date).Date }
$month = $today.Month
$schoolYear = if ($month -ge 4) { $today.Year } else { $today.Year - 1 }

# --- 直近3回の履歴: 回ごとの組み合わせと、直近1回のワーク ---
$recentSets  = @()   # 各回の2系統をソートして連結した文字列
$recentWorks = @()   # 直近3回に現れた系統（参考出力用）
$lastWorks   = @()   # 直近1回の系統。ここだけ重なりを抑える
$recentConcerns = @() # 直近8回に使った出来事・悩み（"moments:30" 形式。出力用）
$lastUsed = @{}       # 札ごとの最終使用回。古いものから先に出す
$workLastUsed = @{}   # ワークごとの最終使用回
$themeLastUsed = @{}  # 手帳テーマごとの最終使用回
$castLastUsed = @{}  # キャストごとの最終登場回（候補として出した回）
# Read history once. Invalid lines are reported rather than silently losing diversity.
$history = @()
if (Test-Path $histPath) {
    $lineNumber = 0
    foreach ($line in Get-Content $histPath -Encoding utf8) {
        $lineNumber++
        if (-not $line.Trim()) { continue }
        try {
            $record = $line | ConvertFrom-Json
            if ($null -eq $record -or $null -eq $record.works) { throw 'works is missing' }
            $history += $record
        } catch { Write-Warning "履歴の $lineNumber 行目を読み込めません。偏りの制御が弱くなる可能性があります。" }
    }
} else { Write-Warning '履歴がありません。初回として抽選します。' }
$idx = 0
foreach ($record in $history) {
    foreach ($c in @($record.concerns)) { if ($null -ne $c) { $lastUsed[[string]$c] = $idx } }
    foreach ($w in @($record.works)) { if ($null -ne $w) { $workLastUsed[[string]$w] = $idx } }
    foreach ($t in @($record.themes)) { if ($null -ne $t) { $themeLastUsed[[string]$t] = $idx } }
    foreach ($c in @($record.cast)) { if ($null -ne $c) { $castLastUsed[[string]$c] = $idx } }
    $idx++
}
foreach ($record in @($history | Select-Object -Last 3)) {
    $recentSets += (($record.works | Sort-Object) -join ',')
    $recentWorks += $record.works
}
foreach ($record in @($history | Select-Object -Last 8)) { $recentConcerns += @($record.concerns) }
if ($history.Count -gt 0) { $lastWorks = @($history[-1].works) }
$recentWorks = @($recentWorks | Sort-Object -Unique)

# One semantic family per topic. Derive counts from old concerns history too.
$topicFamily = @{}
$familyCounts = @{}
$familyData = Get-Content (Join-Path $dir 'topic_families.json') -Raw -Encoding utf8 | ConvertFrom-Json
foreach ($family in $familyData.PSObject.Properties) {
    foreach ($source in @('concerns','moments')) {
        foreach ($id in @($family.Value.$source)) {
            $key = $source + ':' + $id
            if ($topicFamily.ContainsKey($key)) { throw "題材分類が重複しています: $key" }
            $topicFamily[$key] = $family.Name
        }
    }
}
$expectedKeys = @((1..90 | ForEach-Object { "concerns:$_" }) + (1..50 | ForEach-Object { "moments:$_" }))
if ($topicFamily.Count -ne $expectedKeys.Count) { throw '題材分類の件数が一致しません。' }
foreach ($key in $expectedKeys) { if (-not $topicFamily.ContainsKey($key)) { throw "題材分類がありません: $key" } }
foreach ($record in @($history | Select-Object -Last 7)) {
    foreach ($key in @($record.concerns)) {
        if ($null -eq $key -or -not $topicFamily.ContainsKey([string]$key)) { continue }
        $family = $topicFamily[[string]$key]
        $familyCounts[$family] = 1 + [int]$familyCounts[$family]
    }
}

# --- 年度キャストと学校の年間行事。人物は抽選せず、キャスト台帳から2人を出す（cast.md） ---
$castFile = if ($CastPath) { $CastPath } else { Join-Path $dir ("cast_$schoolYear.json") }
if (-not (Test-Path $castFile)) { throw "$schoolYear 年度のキャスト台帳がありません: $castFile 。cast.md の手順で作成してください。" }
$CAST = @((Get-Content $castFile -Raw -Encoding utf8 | ConvertFrom-Json).cast)
$calendar = Get-Content (Join-Path $dir 'school_calendar.json') -Raw -Encoding utf8 | ConvertFrom-Json
$TOPIC_MONTHS = @{}
foreach ($t in $calendar.topic_months.PSObject.Properties) { $TOPIC_MONTHS[$t.Name] = @($t.Value | ForEach-Object { [int]$_ }) }
function Test-InSeason($key) { return (-not $TOPIC_MONTHS.ContainsKey($key)) -or ($month -in $TOPIC_MONTHS[$key]) }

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
# 顔レシピ番号だけでは似た顔を引くため、顔の主要軸を独立抽選する。
# 2人は各軸で必ず異なる値を持ち、画像生成プロンプトではこちらを優先する。
$FACE_SHAPE = @('丸顔・柔らかな顎','卵型・均整の取れた顎','面長・細い顎','横幅広め・角のある顎','逆三角形・小さな顎','台形・しっかりした下顎')
$EYE_SHAPE = @('細い横長','自然な丸型','アーモンド型','縦幅のある楕円型','上まぶたが直線的な切れ長','三日月に近い細い目')
$EYE_SIZE = @('小さめ','中くらい','やや大きめ')
$EYE_SPACING = @('やや狭め','標準','やや広め')
$EYELID = @('一重','奥二重','自然な二重','重めのまぶた')
$EYE_TAIL = @('少し上向き','ほぼ水平','少し下向き')
$IRIS_VISIBILITY = @('黒目の見える量が少ない','黒目の見える量が中程度','黒目の見える量がやや多い')
$BROW_SHAPE = @('太めの直線眉','細めの直線眉','ゆるい弓形眉','眉尻が少し下がる短い眉','濃く短い角度のある眉')
$NOSE_SHAPE = @('低く丸い鼻先','短くまっすぐな鼻','小さく幅のある丸鼻','鼻先が少し上向き','細い一筆線の鼻')
$MOUTH_SHAPE = @('横に短い小さな口','横幅のある薄い口','下唇だけ少し丸い口','左右差のある控えめな口角','力の抜けた水平の口')
$SKIN_TONE = @('明るいニュートラル','明るい黄み寄り','中間の健康的な肌','やや日焼けした肌')
$HAIR_SILHOUETTE = @('丸いシルエットの短髪','不揃いな短い前髪と短髪','耳にかかる直線的な髪','軽い段のあるショート','毛先がそろったボブ','低い位置で一つ結び','中央分けのミディアム','柔らかくうねる短髪')
$SMILE_STYLE = @('口角だけがわずかに上がる微笑み','閉じた口が浅く弧を描く微笑み','片側の口角がほんの少し上がる微笑み','頬がわずかに緩む無歯の微笑み')

$MECHANICAL_PENCIL = @(
    '半透明ミルク白の軸、淡い桃色のクリップ、小さな丸いノック部',
    'くすみ水色の細軸、白い雲の小さな一般模様、銀色クリップ',
    '淡いラベンダーの軸、透明グリップ、乳白色のノック部',
    '薄いセージ色の軸、小さな葉の一般模様、生成りのクリップ',
    '透明軸の中に淡い青の細かな粒、白いグリップ',
    '薄いピーチ色の軸、丸い金色クリップ、透明ノック部',
    '生成りの軸、からし色の短いストライプ、焦げ茶のクリップ',
    '淡い空色と白のツートーン、丸みのある短いクリップ',
    '薄い灰色の軸、小さな星と点の一般模様、淡い黄色のノック部',
    'くすみ赤の細軸、乳白色グリップ、小さな丸飾り',
    '抹茶色の軸、薄橙のリング、透明クリップ',
    '薄桃色の透明軸、白い水玉、銀色の細いクリップ',
    '淡い黄色の軸、小さな花びらの一般模様、白いグリップ',
    'くすみ紫と生成りのツートーン、丸いノック部',
    '透明な薄緑の軸、小さな気泡風の点、乳白色クリップ',
    '淡い青灰色の軸、細い波線の一般模様、白いノック部',
    '薄い杏色の軸、小さな三角の一般模様、透明グリップ',
    'アイボリーの軸、淡い緑の短い格子線、金色クリップ',
    '淡い藤色の軸、白い小さな円模様、透明ノック部',
    'くすみ青緑の軸、生成りのリング、銀色クリップ',
    '透明軸の中に淡い桃色と黄色の小粒、白いグリップ',
    '薄茶色の軸、クリーム色の細い波模様、焦げ茶クリップ',
    '淡いコーラル色の軸、乳白色の短いクリップ、透明ノック部',
    '淡いミント色の軸、小さな雫の一般模様、白いグリップ',
    '白い軸、くすみ青の細い縦線、淡い橙のノック部',
    '薄い紫灰色の透明軸、小さな六角形の一般模様、銀色クリップ',
    'クリーム色の軸、淡い青の丸いリング、透明グリップ',
    'くすみ桃色と灰色のツートーン、丸みのある白いクリップ',
    '淡い緑青色の軸、小さな葉と点の一般模様、透明ノック部',
    '半透明の薄橙色の軸、白い細かな水玉、金色の細いクリップ'
)

$FACE_AXES = [ordered]@{
    face_shape=$FACE_SHAPE; eye_shape=$EYE_SHAPE; eye_size=$EYE_SIZE; eye_spacing=$EYE_SPACING; eyelid=$EYELID
    eye_tail=$EYE_TAIL; iris_visibility=$IRIS_VISIBILITY; brow_shape=$BROW_SHAPE; nose_shape=$NOSE_SHAPE
    mouth_shape=$MOUTH_SHAPE; skin_tone=$SKIN_TONE; hair_silhouette=$HAIR_SILHOUETTE; smile_style=$SMILE_STYLE
}
# 台帳の検査。手で編集した台帳の誤りで、似た2人や不正なIDが配信されないようにする。
if ($CAST.Count -lt 6) { throw 'キャストが少なすぎます（6人以上）。' }
foreach ($field in @('id','name','mbti','mechanical_pencil','club','room','family','face')) {
    if (@($CAST | ForEach-Object { [string]$_.$field } | Sort-Object -Unique).Count -ne $CAST.Count) { throw "キャストの $field が重複しています。" }
}
foreach ($c in $CAST) {
    if ($c.grade -notin @(1,2,3) -or $c.gender -notin $PRONOUN.Keys -or $c.mbti -notin $MBTI) { throw "キャスト $($c.id) の学年・性別・MBTIが不正です。" }
    if ($c.pronoun -notin $PRONOUN[$c.gender]) { throw "キャスト $($c.id) の一人称が候補にありません。" }
    if ($c.mechanical_pencil -lt 1 -or $c.mechanical_pencil -gt $MECHANICAL_PENCIL.Count) { throw "キャスト $($c.id) のシャーペンIDが不正です。" }
    foreach ($axis in $FACE_AXES.Keys) { if ($c.$axis -notin $FACE_AXES[$axis]) { throw "キャスト $($c.id) の顔軸 $axis が候補にありません。" } }
}
$MIN_FACE_DIFF = 9
function Get-FaceDiff($a, $b) { return @($FACE_AXES.Keys | Where-Object { $a.$_ -ne $b.$_ }).Count }
# 同じ配信の2人：学年・性別・体格帯が異なり、顔軸が9軸以上異なる
function Test-CastPair($a, $b) {
    return ($a.grade -ne $b.grade) -and ($a.gender -ne $b.gender) -and ($a.bmi_internal -ne $b.bmi_internal) -and ((Get-FaceDiff $a $b) -ge $MIN_FACE_DIFF)
}

function Draw-TwoDistinctValues($pool) {
    return @($pool | Sort-Object { Get-Random } | Select-Object -First 2)
}
$WORK_NAME = @{
    1='考えと少し距離をとる'; 2='自分への友達ことば'; 3='まとまらないまま書く'
    4='今日のよかった三つ';   5='いい瞬間をもう一回'; 6='大事にしたいもの探し'
    7='好奇心のコンパス';     8='得意の種探し';       9='小さな目標と一週間企画'
    10='起きたこと、思ったこと、別の見方'
    11='今日はデコるだけ';    12='すきなものを並べる'; 13='線を引くだけ'
    14='許すかどうかは後で決める'
}
# 群: A=内省・悩み(最大1人) B=明るい(最低1人) C=方向 D=余白(前回なしの場合1/3・1人まで)
# 悩みのカテゴリ -> 番号範囲と候補ワーク（concern_work_map.md）
$CONCERN_CAT = @(
    @{ name='学業・勉強';           lo=1;  hi=10; works=@(9,2,1,7,4) }
    @{ name='進路・将来';           lo=11; hi=20; works=@(6,7,8,10) }
    @{ name='友人・恋愛・SNS';      lo=21; hi=30; works=@(10,1,3,2,5) }
    @{ name='家族・家庭';           lo=31; hi=38; works=@(3,10,1,6) }
    @{ name='学校・先生・部活動';   lo=39; hi=45; works=@(2,5,10,9,3) }
    @{ name='自分自身・生活リズム'; lo=46; hi=50; works=@(4,8,9,6,5) }
    @{ name='高校1年テーマ';       lo=51; hi=60; grade=1 }
    @{ name='高校2年テーマ';       lo=61; hi=70; grade=2 }
    @{ name='高校3年テーマ';       lo=71; hi=80; grade=3 }
    @{ name='デジタル孤独・SNS';    lo=81; hi=90; works=@(1,10,3,4) }
    # 悩みではない回。everyday_moments_50.md から引く
    @{ name='くだらない・笑えた出来事'; lo=1; hi=50; works=@(4,5,7,11,12,13); source='moments' }
)
# 相手の言動で傷ついた題材だけに許しのワーク(14)を足す。いじめ・暴力・家庭内の加害は題材にない前提。
$TOPIC_EXTRA_WORK = @{ 24=@(14); 32=@(14); 45=@(14) }
# 学年専用題材は内容ごとに相性のよいワークを定義する。題材を引いた後にこの表を使う。
$GRADE_CONCERN_WORK = @{
    51=@(1,2,3,10); 52=@(1,2,3,10); 53=@(1,4,10);   54=@(1,2,9,10); 55=@(4,5,9)
    56=@(2,9,10);   57=@(3,5,10);   58=@(2,3,6,10); 59=@(2,3,5,10); 60=@(1,2,3,10)
    61=@(1,2,3,10); 62=@(3,5,10);   63=@(6,7,8,10); 64=@(2,6,7,8,9); 65=@(2,8,9)
    66=@(2,3,6,9,10); 67=@(1,3,10); 68=@(3,5,6);    69=@(5,6,7,9,10); 70=@(1,2,3,8)
    71=@(1,2,6,9,10); 72=@(2,6,7,10); 73=@(1,2,4,5,10); 74=@(1,3,6,10); 75=@(3,6,9,10)
    76=@(1,3,6,9,10); 77=@(4,5,6,7,8,9); 78=@(2,3,5,6,10); 79=@(1,3,4,10); 80=@(4,5,6)
}
$GROUP = @{
    1='A'; 2='A'; 3='A'; 10='A'; 14='A'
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
# --- 最終使用が古い順に並べ、古い側の1/3から引く。未使用が最優先、同順位は乱数で崩す ---
# 「直近N回を避ける」方式は、札1件あたりの確率が小さいと窓に入らず効かない。
# 候補が空にならないので、詰まらせるためのフォールバックも要らない。
function Select-Fresh($pool, $prefix) {
    $ranked = @($pool | Sort-Object `
        @{ Expression = { if ($lastUsed.ContainsKey($prefix + $_)) { $lastUsed[$prefix + $_] } else { -1 } } }, `
        @{ Expression = { Get-Random } })
    $take = [Math]::Max(1, [int][Math]::Ceiling($ranked.Count / 3.0))
    # Keep the oldest third, then softly reduce frequently seen semantic families.
    $candidates = @($ranked | Select-Object -First $take)
    $weights = @($candidates | ForEach-Object { 1.0 / (1 + [int]$familyCounts[$topicFamily[$prefix + $_]]) })
    $total = ($weights | Measure-Object -Sum).Sum
    $roll = (Get-Random -Minimum 0.0 -Maximum 1.0) * $total
    for ($j = 0; $j -lt $candidates.Count; $j++) {
        $roll -= $weights[$j]
        if ($roll -lt 0) { return $candidates[$j] }
    }
    return $candidates[-1]
}
function Select-FreshByMap($pool, $usageMap) {
    $ranked = @($pool | Sort-Object `
        @{ Expression = { if ($usageMap.ContainsKey([string]$_)) { $usageMap[[string]$_] } else { -1 } } }, `
        @{ Expression = { Get-Random } })
    $take = [Math]::Max(1, [int][Math]::Ceiling($ranked.Count / 3.0))
    return (Get-Random -InputObject @($ranked | Select-Object -First $take))
}

function Get-ConcernMeta($id) {
    return ($CONCERN_CAT | Where-Object { $_.source -ne 'moments' -and $id -ge $_.lo -and $id -le $_.hi } | Select-Object -First 1)
}

function Get-CompatibleWorks($source, $id) {
    if ($source -eq 'everyday_moments_50.md') {
        switch ($MOMENT_KIND[$id]) {
            '発見'   { return @(7) } # 観察だけで本人の得意・強みを創作しない
            '笑い'   { return @(4,5) }
            '温かい' { return @(4,5) }
            '無'     { return @(11,12,13) }
        }
    }
    if ($GRADE_CONCERN_WORK.ContainsKey([int]$id)) { return @($GRADE_CONCERN_WORK[[int]$id]) }
    $meta = Get-ConcernMeta $id
    return @(@($meta.works) + @($TOPIC_EXTRA_WORK[[int]$id] | Where-Object { $null -ne $_ }))
}

function Draw-Distinct($max, $count) {
    $pool = 1..$max | Sort-Object { Get-Random }
    return @($pool | Select-Object -First $count)
}

# --- 投稿タイプ → 学年 → 題材 → 相性のよいワーク → 手帳デザイン ---
$deep   = @(1,2,3,10,14)
$bright = @(4,5,7,8,9)
$other  = @(6)
$play   = @(11,12,13)

# 投稿タイプ。手帳回は前回なしの場合1/3、最大1人、連続配信にはしない（長期平均は約1/4）。
$playLastRun = @($lastWorks | Where-Object { $_ -in $play }).Count -gt 0
$usePlay = (-not $playLastRun) -and ((Get-Random -Minimum 1 -Maximum 4) -eq 1)
$postTypes = @('セルフワーク','セルフワーク')
if ($usePlay) { $postTypes[(Get-Random -Minimum 0 -Maximum 2)] = '手帳を楽しむ' }

# 投稿タイプの次にキャスト2人を決める。登場が古い人を優先し、学年は2人で重複させない。
function Select-CastPair {
    $ranked = @($CAST | Sort-Object `
        @{ Expression = { if ($castLastUsed.ContainsKey([string]$_.id)) { $castLastUsed[[string]$_.id] } else { -1 } } }, `
        @{ Expression = { Get-Random } })
    $take = [Math]::Max(1, [int][Math]::Ceiling($ranked.Count / 3.0))
    foreach ($first in @($ranked | Select-Object -First $take | Sort-Object { Get-Random })) {
        $partners = @($ranked | Where-Object { $_.id -ne $first.id -and (Test-CastPair $first $_) })
        if ($partners.Count -eq 0) { continue }
        $ptake = [Math]::Max(1, [int][Math]::Ceiling($partners.Count / 3.0))
        $second = Get-Random -InputObject @($partners | Select-Object -First $ptake)
        return @($first, $second) | Sort-Object { Get-Random }
    }
    throw '条件を満たすキャストの組み合わせがありません。cast.md の条件で台帳を見直してください。'
}
$castPair = @(Select-CastPair)
$grades = @($castPair | ForEach-Object { [int]$_.grade })

function Draw-Topic($postType, $grade, $excludeKeys, $requireBright) {
    for ($attempt = 0; $attempt -lt 100; $attempt++) {
        if ($postType -eq '手帳を楽しむ') {
            $source = 'everyday_moments_50.md'
            $pool = @($MOMENT_KIND.Keys | Where-Object { $MOMENT_KIND[$_] -eq '無' })
        } else {
            $roll = Get-Random -Minimum 1 -Maximum 101
            if ($roll -le 25) {
                $source = 'everyday_moments_50.md'
                $pool = @($MOMENT_KIND.Keys | Where-Object { $MOMENT_KIND[$_] -in @('発見','笑い','温かい') })
            } elseif ($roll -le 70) {
                $source = 'highschool_concerns_free_sources.md'
                $lo = 51 + (($grade - 1) * 10)
                $pool = @($lo..($lo + 9) | Where-Object { Test-InSeason ('concerns:' + $_) })
                # 季節外を除いて候補が少ない月は、同じ題材の連続を避けて共通テーマへ回す
                if ($pool.Count -lt 3) { $pool = @(1..50) + @(81..90) }
            } else {
                $source = 'highschool_concerns_free_sources.md'
                $pool = @(1..50) + @(81..90)
            }
        }

        $prefix = $(if ($source -eq 'everyday_moments_50.md') { 'moments:' } else { 'concerns:' })
        $pool = @($pool | Where-Object {
            $key = $prefix + $_
            if ($key -in $excludeKeys) { return $false }
            if (-not (Test-InSeason $key)) { return $false }
            $compatible = @(Get-CompatibleWorks $source $_)
            if ($requireBright) { return @($compatible | Where-Object { $_ -in $bright }).Count -gt 0 }
            return $compatible.Count -gt 0
        })
        if ($pool.Count -eq 0) { continue }
        $id = Select-Fresh $pool $prefix
        $category = $(if ($source -eq 'everyday_moments_50.md') { 'くだらない・笑えた出来事' } else { (Get-ConcernMeta $id).name })
        return [pscustomobject]@{
            id = $id
            source = $source
            key = $prefix + $id
            category = $category
            moment_kind = $(if ($source -eq 'everyday_moments_50.md') { $MOMENT_KIND[$id] } else { '' })
            compatible_works = @(Get-CompatibleWorks $source $id)
        }
    }
    throw "題材を抽選できませんでした: postType=$postType grade=$grade requireBright=$requireBright"
}

$works = @(); $concerns = @(); $catNames = @(); $sources = @(); $momentKinds = @(); $topicKeys = @()
$drawOk = $false
for ($try = 0; $try -lt 400; $try++) {
    $cand = @(); $concerns = @(); $catNames = @(); $sources = @(); $momentKinds = @(); $topicKeys = @()
    for ($k = 0; $k -lt 2; $k++) {
        $requireBright = $usePlay -and $postTypes[$k] -eq 'セルフワーク'
        $topic = Draw-Topic $postTypes[$k] $grades[$k] $topicKeys $requireBright
        $availableWorks = @($topic.compatible_works | Where-Object { $_ -notin $cand })
        if ($availableWorks.Count -eq 0) { break }
        $w = Select-FreshByMap $availableWorks $workLastUsed
        $cand += $w
        $concerns += $topic.id
        $catNames += $topic.category
        $sources += $topic.source
        $momentKinds += $topic.moment_kind
        $topicKeys += $topic.key
    }
    if ($cand.Count -ne 2) { continue }
    if (($cand | Sort-Object -Unique).Count -ne 2) { continue }
    if (@($cand | Where-Object { $_ -in $deep }).Count -gt 1) { continue }
    if (@($cand | Where-Object { $_ -in $bright }).Count -lt 1) { continue }
    if ($catNames[0] -eq $catNames[1] -and $catNames[0] -ne 'くだらない・笑えた出来事') { continue }
    # 直近3回と同じ2系統の組み合わせは使わない
    $key = (($cand | Sort-Object) -join ',')
    if ($key -in $recentSets) { continue }
    $drawOk = $true
    break
}
$works = $cand
# 400回で制約を満たせなかった場合、最後の候補（制約違反）を黙って採用しない
if (-not $drawOk) {
    throw '投稿タイプ→学年→題材→ワークの制約を満たす抽選に失敗しました。'
}

# --- 手帳の見た目を重複なしで抽選 ---
# 人物の属性はキャスト台帳から読む。手帳の紙・枠・色・テーマだけを配信ごとに抽選する。
$papers   = Draw-Distinct 8 2
$borders  = Draw-Distinct 10 2
$accents  = Draw-Distinct 10 2
$themes = @()
for ($i = 0; $i -lt 2; $i++) {
    $themePool = @(1..50 | Where-Object { $_ -notin $themes })
    $themes += (Select-FreshByMap $themePool $themeLastUsed)
}

# --- 本人のノート枚数。通常群2-3、説明のないD群3-4。各人物の画像生成プロンプトを3本以上にする ---
$SHORT = @('ISTP','ESTP','ISFP','ISTJ','ESTJ')
$LONG  = @('INFP','ENFP','INFJ','ENFJ','INTP')
function Get-NotePages($mbti, $emo, $grp) {
    $n = Get-Random -InputObject @(2,2,2,3,3)
    if ($mbti -in $SHORT) { $n = [Math]::Max(2, $n - 1) }
    if ($mbti -in $LONG)  { $n = [Math]::Min(3, $n + 1) }
    # 強い感情は溢れることも、書けなくなることもある。両方向へ振る
    if ($emo -eq '高') {
        if ((Get-Random -Minimum 1 -Maximum 3) -eq 1) { $n = [Math]::Max(2, $n - 1) }
        else { $n = [Math]::Min(3, $n + 1) }
    }
    if ($emo -eq '低')    { $n = [Math]::Max(2, $n - 1) }
    # D群には説明ページがないため、本人ノートを1枚足してプロンプト総数を3-4本に保つ。
    if ($grp -eq 'D')     { $n = $n + 1 }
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

$monthCal = $calendar.months.([string]$month)
$profiles = @()
for ($i = 0; $i -lt 2; $i++) {
    $c = $castPair[$i]
    $g = [int]$c.grade
    $p = [ordered]@{
        person       = $i + 1
        cast_id      = $c.id
        name         = $c.name
        post_type    = $postTypes[$i]
        grade        = $g
        age          = 15 + $g
        gender       = $c.gender
        mbti         = $c.mbti
        bmi_internal = $c.bmi_internal
        face         = $c.face
    }
    foreach ($axis in $FACE_AXES.Keys) { $p[$axis] = $c.$axis }
    $p['handedness']   = $c.handedness
    $p['personality']  = $c.personality
    $p['likes']        = @($c.likes)
    $p['writing_habit'] = $c.writing_habit
    $p['room']         = $c.room
    $p['family']       = $c.family
    $p['club']         = $c.club
    $p['season_events'] = @(@($monthCal.common) + @($monthCal.grade.([string]$g)))
    $p['concern_category'] = $catNames[$i]
    $p['concern']          = $concerns[$i]
    $p['concern_source']   = $sources[$i]
    $p['concern_key']      = $topicKeys[$i]
    $p['topic_family']     = $topicFamily[$topicKeys[$i]]
    $p['moment_kind']      = $momentKinds[$i]
    $p['work']         = $works[$i]
    $p['work_name']    = $WORK_NAME[$works[$i]]
    $p['group']        = $GROUP[$works[$i]]
    $p['note_type']    = $NOTE_TYPE[$c.mbti]
    $p['emotion']      = $emotions[$i]
    $p['paper']        = $papers[$i]
    $p['rule']         = $rules[$i]
    $p['border']       = $borders[$i]
    $p['head']         = $heads[$i]
    $p['motif']        = $motifs[$i]
    $p['accent']       = $accents[$i]
    $p['theme']        = $themes[$i]
    $p['mechanical_pencil'] = [int]$c.mechanical_pencil
    $p['mechanical_pencil_design'] = $MECHANICAL_PENCIL[[int]$c.mechanical_pencil - 1]
    $p['pronoun']      = $c.pronoun
    $p['note_pages']   = (Get-NotePages $c.mbti $emotions[$i] $GROUP[$works[$i]])
    $p['stickers']     = $(if ($GROUP[$works[$i]] -eq 'D') { Get-Random -Minimum 6 -Maximum 11 } else { Get-Random -Minimum 3 -Maximum 7 })
    $profiles += $p
}

$out = [ordered]@{
    schema_version = 3
    date          = $today.ToString('yyyy-MM-dd')
    run           = 'regular'
    random_method = 'PowerShell Get-Random'
    school_year   = $schoolYear
    month         = $month
    cast_file     = (Split-Path -Leaf $castFile)
    selection_order = @('post_type','cast','topic','work','notebook_theme')
    recent_works  = $recentWorks
    last_works    = $lastWorks
    recent_concerns = $recentConcerns
    play_included = $usePlay
    profiles      = $profiles
}
$json = $out | ConvertTo-Json -Depth 5 -Compress
$outPath = if ($OutputPath) { $OutputPath } else { Join-Path $dir ('draw_' + $today.ToString('yyyy-MM-dd') + '.json') }
[System.IO.File]::WriteAllText($outPath, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Output "saved: $outPath"
