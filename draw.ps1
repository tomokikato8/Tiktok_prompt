# 2人分の抽選。LLMの主観で選ばず、必ずこのスクリプトの出力を使う。
# 使い方: powershell -ExecutionPolicy Bypass -File draw.ps1

[CmdletBinding()]
param([string]$OutputPath, [string]$HistoryPath, [string]$Date,
    # auto = 4日に1度だけ紹介回。intro / story は、ユーザーが指定したときに使う
    [ValidateSet('auto','intro','story')][string]$Mode = 'auto')

$ErrorActionPreference = 'Stop'
# 年代ごとの設定。TikTokは学生と20代、Instagramは30代以上。
# topics / room / family / club は、その年代だけが使うカタログのID（1〜50台=高校生用、101〜=adult_catalog.md、121〜かつ若い世代=young_catalog.md）
$GENERATION = [ordered]@{
    '高校生' = @{ platform='TikTok';    source='highschool_concerns_free_sources.md'; age=@(16,18); room=1..50;    family=1..20;    club=1..50 }
    '大学生' = @{ platform='TikTok';    source='young_catalog.md'; topics=151..170;    age=@(18,22); room=121..130; family=121..127; club=131..142 }
    '20代'   = @{ platform='TikTok';    source='young_catalog.md'; topics=171..190;    age=@(22,29); room=131..140; family=131..138; club=143..154 }
    '社会人' = @{ platform='Instagram'; source='adult_catalog.md'; topics=101..125;    age=@(30,49); room=101..110; family=101..110; club=101..115 }
    '50代'   = @{ platform='Instagram'; source='adult_catalog.md'; topics=126..150;    age=@(50,59); room=111..120; family=111..120; club=116..130 }
}
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$histPath = if ($HistoryPath) { $HistoryPath } else { Join-Path $dir 'history.jsonl' }
# 配信日。-Date はテストと手動確認用。季節の行事と題材はこの日付から決める。
$today = if ($Date) { [datetime]::ParseExact($Date, 'yyyy-MM-dd', $null) } else { (Get-Date).Date }
$month = $today.Month

# --- 直近3回の履歴: 回ごとの組み合わせと、直近1回のワーク ---
$recentSets  = @()   # 各回の2系統をソートして連結した文字列
$recentWorks = @()   # 直近3回に現れた系統（参考出力用）
$lastWorks   = @()   # 直近1回の系統。ここだけ重なりを抑える
$recentConcerns = @() # 直近8回に使った出来事・悩み（"moments:30" 形式。出力用）
$lastUsed = @{}       # 札ごとの最終使用回。古いものから先に出す
$workLastUsed = @{}   # ワークごとの最終使用回
$themeLastUsed = @{}  # 手帳テーマごとの最終使用回
$mechanicalPencilLastUsed = @{} # シャーペンの最終使用回
$markLastUsed = @{}  # 遠目で分かる特徴ごとの最終使用回
$generationLastUsed = @{} # 年代ごとの最終使用回
$introLastUsed = @{} # 紹介回の項目ごとの最終使用回
$viewLastUsed = @{ 'TikTok'=@{}; 'Instagram'=@{} } # 媒体ごとの、表紙の向きの最終使用回
$lastView = @{ 'TikTok'=4; 'Instagram'=4 }     # 媒体ごとの、直前の表紙の向き。記録がない回は、それまでの型（4）とみなす
$gestureGap = @{ 'TikTok'=0; 'Instagram'=0 }   # 媒体ごとの、なにげない動作を最後に入れてからの回数。一度も入れていなければ、これまでの回数
$gestureLastUsed = @{}  # 動作ごとの最終使用回
$lastNoteView = @{ 'TikTok'=2; 'Instagram'=2 } # 媒体ごとの、直前の手帳の見え方
$introLastId = @{}   # 媒体ごとの、直前の紹介回の項目
$storyDates = @{ 'TikTok'=@{}; 'Instagram'=@{} } # 媒体ごとの、直前の紹介回より後に通常回を作った日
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
    foreach ($m in @($record.mechanical_pencils)) { if ($null -ne $m) { $mechanicalPencilLastUsed[[string]$m] = $idx } }
    foreach ($m in @($record.distinctive_marks)) { if ($null -ne $m) { $markLastUsed[[string]$m] = $idx } }
    foreach ($a in @($record.intros)) { if ($null -ne $a) { $introLastUsed[[string]$a] = $idx } }
    # generations のない旧履歴は、すべて高校生（TikTok）の通常回
    $people = @(if ($null -ne $record.generations) { $record.generations } else { '高校生' })
    for ($j = 0; $j -lt $people.Count; $j++) {
        $pf = $GENERATION[[string]$people[$j]].platform
        if (-not $pf) { throw "履歴に知らない年代があります: $($people[$j])" }
        $generationLastUsed[[string]$people[$j]] = $idx
        if ($null -ne $record.content_modes -and @($record.content_modes)[$j] -eq 'journaling_intro') {
            $storyDates[$pf] = @{}
            $introLastId[$pf] = [string]@($record.intros)[$j]
            $storyDates[$pf]['intro_date'] = [string]$record.date
        } elseif ($record.date) { $storyDates[$pf]['d' + $record.date] = $true }
        $v = $(if ($null -ne $record.cover_views) { @($record.cover_views)[$j] } else { $null })
        if ($null -eq $v) { $v = 4 }
        $lastView[$pf] = [int]$v; $viewLastUsed[$pf][[string]$v] = $idx
        $gs = $(if ($null -ne $record.cover_gestures) { @($record.cover_gestures)[$j] } else { $null })
        if ($null -ne $gs) { $gestureGap[$pf] = 0; $gestureLastUsed[[string]$gs] = $idx } else { $gestureGap[$pf]++ }
        $nv = $(if ($null -ne $record.note_views) { @($record.note_views)[$j] } else { $null })
        if ($null -ne $nv) { $lastNoteView[$pf] = [int]$nv }
    }
    $idx++
}
foreach ($record in @($history | Select-Object -Last 3)) {
    $recentSets += (($record.works | Sort-Object) -join ',')
    $recentWorks += $record.works
}
foreach ($record in @($history | Select-Object -Last 8)) { $recentConcerns += @($record.concerns) }
if ($history.Count -gt 0) { $lastWorks = @($history[-1].works) }
$lastTwoWorks = @($history | Select-Object -Last 2 | ForEach-Object { $_.works })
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
$expectedKeys = @((@(1..90) + @(101..190) | ForEach-Object { "concerns:$_" }) + (1..50 | ForEach-Object { "moments:$_" }))
if ($topicFamily.Count -ne $expectedKeys.Count) { throw '題材分類の件数が一致しません。' }
foreach ($key in $expectedKeys) { if (-not $topicFamily.ContainsKey($key)) { throw "題材分類がありません: $key" } }
foreach ($record in @($history | Select-Object -Last 7)) {
    foreach ($key in @($record.concerns)) {
        if ($null -eq $key -or -not $topicFamily.ContainsKey([string]$key)) { continue }
        $family = $topicFamily[[string]$key]
        $familyCounts[$family] = 1 + [int]$familyCounts[$family]
    }
}

# --- 学校の年間行事。季節が限られる題材はその月だけ候補にする ---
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
    '男性'   = @('自分','僕','俺','私','（主語を省く）','（主語を省く）')
    '女性'   = @('自分','私','わたし','私','（主語を省く）','（主語を省く）')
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
# 遠目で分かる特徴。顔13軸は表紙の顔の大きさでは見分けにくいため、人物の識別はこちらを先に描く。
# 同じ group は1人に1つまで。髪型・眉・体格と食い違う組み合わせは候補から外す。
# 八重歯は、全員が口を閉じた微笑みの表紙では見えないため候補に入れない。
$DISTINCTIVE_MARKS = @(
    @{ mark='丸い眼鏡'; group='glasses' }
    @{ mark='四角い眼鏡'; group='glasses' }
    @{ mark='鼻と頬のそばかす'; group='skin' }
    @{ mark='いつも赤みのある頬'; group='skin'; avoid_gen=@('50代') }
    @{ mark='目元のほくろ'; group='mole' }
    @{ mark='口元のほくろ'; group='mole' }
    @{ mark='毛先の外はね'; group='hair'; avoid_hair=@('低い位置で一つ結び') }
    @{ mark='強いくせ毛'; group='hair'; avoid_hair=@('毛先がそろったボブ','耳にかかる直線的な髪') }
    @{ mark='ぱっつん前髪'; group='hair'; avoid_hair=@('中央分けのミディアム'); avoid_gen=@('50代') }
    @{ mark='明るめの茶髪'; group='hair_color' }
    @{ mark='白髪の混じった髪'; group='hair_color'; only_gen=@('50代') }
    @{ mark='太く濃い眉'; group='brow'; avoid_brow=@('細めの直線眉') }
    @{ mark='がっしりした肩'; group='body'; min_bmi=22 }
    @{ mark='かなり細身'; group='body'; max_bmi=18.5 }
)
function Test-MarkFits($m, $hair, $brow, $bmi, $gen) {
    if ($m.avoid_gen -and $gen -in $m.avoid_gen) { return $false }
    if ($m.only_gen -and $gen -notin $m.only_gen) { return $false }
    if ($m.avoid_hair -and $hair -in $m.avoid_hair) { return $false }
    if ($m.avoid_brow -and $brow -in $m.avoid_brow) { return $false }
    if ($m.ContainsKey('min_bmi') -and $bmi -lt $m.min_bmi) { return $false }
    if ($m.ContainsKey('max_bmi') -and $bmi -gt $m.max_bmi) { return $false }
    return $true
}
# 1人2つ、2人で重複させない。使用が古い特徴を優先する。
function Select-Marks($hair, $brow, $bmi, $taken, $gen) {
    $picked = @()
    for ($n = 0; $n -lt 2; $n++) {
        $usedGroups = @($DISTINCTIVE_MARKS | Where-Object { $_.mark -in $picked } | ForEach-Object { $_.group })
        $pool = @($DISTINCTIVE_MARKS | Where-Object {
            $_.mark -notin $taken -and $_.mark -notin $picked -and $_.group -notin $usedGroups -and (Test-MarkFits $_ $hair $brow $bmi $gen)
        } | ForEach-Object { $_.mark })
        if ($pool.Count -eq 0) { throw '遠目で分かる特徴を2つ選べませんでした。候補を見直してください。' }
        $picked += (Select-FreshByMap $pool $markLastUsed)
    }
    return $picked
}

function Draw-TwoDistinctValues($pool) {
    return @($pool | Sort-Object { Get-Random } | Select-Object -First 2)
}
$WORK_NAME = @{
    # 1〜5・15・16の名前は、Asterismのワークのカードにそろえる（本人指定・2026-12-27）
    1='思考のクセに気づく'; 2='自分にやさしくする'; 3='モヤモヤを整理する'
    4='よかったことを拾う'; 5='心地よさを味わう'; 15='今日の日記'; 16='過去から拾う'; 6='大事にしたいもの探し'
    7='好奇心のコンパス';     8='得意の種探し';       9='小さな目標と一週間企画'
    10='起きたこと、思ったこと、別の見方'
    11='今日はデコるだけ';    12='すきなものを並べる'; 13='線を引くだけ'
    14='許すかどうかは後で決める'
}
# 群: A=内省・悩み(最大1人) B=明るい(Eと合わせて最低1人) C=方向 E=ただの日記 D=余白(前回なしの場合1/3・1人まで)
# 悩みのカテゴリ -> 番号範囲と候補ワーク（concern_work_map.md）
$CONCERN_CAT = @(
    @{ name='学業・勉強';           lo=1;  hi=10; works=@(9,2,1,7,4) }
    @{ name='進路・将来';           lo=11; hi=20; works=@(6,7,8,10,16) }
    @{ name='友人・恋愛・SNS';      lo=21; hi=30; works=@(10,1,3,2,5) }
    @{ name='家族・家庭';           lo=31; hi=38; works=@(3,10,1,6) }
    @{ name='学校・先生・部活動';   lo=39; hi=45; works=@(2,5,10,9,3) }
    @{ name='自分自身・生活リズム'; lo=46; hi=50; works=@(4,8,9,6,5,15,16) }
    @{ name='高校1年テーマ';       lo=51; hi=60; grade=1 }
    @{ name='高校2年テーマ';       lo=61; hi=70; grade=2 }
    @{ name='高校3年テーマ';       lo=71; hi=80; grade=3 }
    @{ name='デジタル孤独・SNS';    lo=81; hi=90; works=@(1,10,3,4) }
    # 101〜150は大人用（adult_catalog.md）、151〜190は大学生と20代用（young_catalog.md）
    @{ name='社会人・仕事';         lo=101; hi=110; works=@(2,10,9,1,5) }
    @{ name='社会人・人との距離';   lo=111; hi=116; works=@(10,1,3,2,5) }
    @{ name='社会人・暮らしとお金'; lo=117; hi=120; works=@(4,9,2,6,15) }
    @{ name='社会人・自分のこと';   lo=121; hi=125; works=@(4,8,9,6,7,15,16) }
    @{ name='50代・仕事';       lo=126; hi=132; works=@(2,10,1,8,6) }
    @{ name='50代・夫婦と子ども'; lo=133; hi=139; works=@(3,10,1,6,4,5,16) }
    @{ name='50代・親と実家';   lo=140; hi=143; works=@(3,2,6,5,16) }
    @{ name='50代・体と暮らし'; lo=144; hi=147; works=@(4,9,2,1,15) }
    @{ name='50代・これから';   lo=148; hi=150; works=@(6,7,8,16) }
    @{ name='大学生・授業';           lo=151; hi=155 }
    @{ name='大学生・友達とサークル'; lo=156; hi=160 }
    @{ name='大学生・暮らしとバイト'; lo=161; hi=165 }
    @{ name='大学生・これから';       lo=166; hi=170 }
    @{ name='20代・仕事';             lo=171; hi=176 }
    @{ name='20代・人との距離';       lo=177; hi=181 }
    @{ name='20代・暮らしとお金';     lo=182; hi=186 }
    @{ name='20代・自分のこと';       lo=187; hi=190 }
    # 悩みではない回。everyday_moments_50.md から引く
    @{ name='くだらない・笑えた出来事'; lo=1; hi=50; works=@(4,5,7,11,12,13); source='moments' }
)
# 相手の言動で傷ついた題材だけに許しのワーク(14)を足す。いじめ・暴力・家庭内の加害は題材にない前提。
$TOPIC_EXTRA_WORK = @{ 24=@(14); 32=@(14); 45=@(14)
    # 昔の友達、長く続けた仕事など、時期を思い出しやすい題材には「過去から拾う」(16)を足す
    110=@(16); 112=@(16); 115=@(16); 131=@(16); 132=@(16) }
# 学年専用の題材と、大学生・20代の題材は、内容ごとに相性のよいワークを定義する。題材を引いた後にこの表を使う。
$TOPIC_WORK = @{
    51=@(1,2,3,10); 52=@(1,2,3,10); 53=@(1,4,10);   54=@(1,2,9,10); 55=@(4,5,9)
    56=@(2,9,10);   57=@(3,5,10);   58=@(2,3,6,10); 59=@(2,3,5,10); 60=@(1,2,3,10)
    61=@(1,2,3,10); 62=@(3,5,10);   63=@(6,7,8,10,16); 64=@(2,6,7,8,9,16); 65=@(2,8,9)
    66=@(2,3,6,9,10); 67=@(1,3,10); 68=@(3,5,6,15);    69=@(5,6,7,9,10); 70=@(1,2,3,8)
    71=@(1,2,6,9,10,16); 72=@(2,6,7,10); 73=@(1,2,4,5,10); 74=@(1,3,6,10,16); 75=@(3,6,9,10)
    76=@(1,3,6,9,10); 77=@(4,5,6,7,8,9,15,16); 78=@(2,3,5,6,10); 79=@(1,3,4,10); 80=@(4,5,6,16)
    151=@(10,9,7,2); 152=@(2,9,4);  153=@(2,9,1);   154=@(10,3,1);  155=@(7,5,4)
    156=@(3,1,2,4); 157=@(3,6,10);  158=@(1,10,4);  159=@(3,5,6,16);   160=@(3,6,2,9)
    161=@(9,4,2,15);   162=@(3,10,5);  163=@(9,2,6);   164=@(10,1,2);  165=@(9,6,4,15)
    166=@(1,6,3);   167=@(8,2,7,16);   168=@(1,2,6,8); 169=@(6,7,8,16);   170=@(4,6,7,8,5,15,16)
    171=@(2,10,9);  172=@(3,9,2);   173=@(2,9,10);  174=@(1,10,8,2,16); 175=@(10,1); 176=@(4,8,3,16)
    177=@(1,6,3,5); 178=@(3,10,5,16);  179=@(3,10,2);  180=@(5,9,4);   181=@(4,3,6)
    182=@(4,9,6,15);   183=@(7,9,6,15);   184=@(4,2,9,15);   185=@(4,5,9,15);   186=@(9,7,3,15)
    187=@(6,1,7,16);   188=@(7,8,6,5,16); 189=@(6,1,3,8,16); 190=@(7,6,4,16)
}
$GROUP = @{
    1='A'; 2='A'; 3='A'; 10='A'; 14='A'
    4='B'; 5='B'; 7='B'; 8='B'; 9='B'
    6='C'; 16='C'
    15='E'
    11='D'; 12='D'; 13='D'
}

# --- 出来事の性質（everyday_moments_50.md の【タグ】）。噛み合う札だけを箱に入れる ---
$MOMENT_KIND = @{}
foreach ($i in 3,6,7,15,21,26,27,42,44,46)                                 { $MOMENT_KIND[$i] = '発見' }
foreach ($i in 1,2,8,9,10,13,14,17,23,24,29,31,33,36,37,38,39,45,47,48,49) { $MOMENT_KIND[$i] = '笑い' }
foreach ($i in 4,5,11,20,25,34,50)                                         { $MOMENT_KIND[$i] = '温かい' }
foreach ($i in 12,16,18,19,22,28,30,32,35,40,41,43)                        { $MOMENT_KIND[$i] = '無' }
# 高校の場面を前提にしない出来事だけを、大学生以上に使う
$ADULT_MOMENTS = @(16,17,18,19,20,21,22,24,27,29,30,31,33,35,36,37,38,39,40,42,43,44,45,47,48)
# 社会人・50代の手元にもなじむ、柄の控えめなシャーペン
$ADULT_PENCILS = @(3,8,10,11,14,18,20,25,27,28)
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
            '発見'   { return @(7,15) } # 観察だけで本人の得意・強みを創作しない
            '笑い'   { return @(4,5,15) }
            '温かい' { return @(4,5,15) }
            '無'     { return @(11,12,13) }
        }
    }
    if ($TOPIC_WORK.ContainsKey([int]$id)) { return @($TOPIC_WORK[[int]$id]) }
    $meta = Get-ConcernMeta $id
    return @(@($meta.works) + @($TOPIC_EXTRA_WORK[[int]$id] | Where-Object { $null -ne $_ }))
}

# --- 題材・家族・部屋・日中の過ごし方の食い違いを防ぐ（101〜150番台の大人は adult_catalog.md、大学生と20代は young_catalog.md） ---
$TOPIC_FAMILY = @{
    114=@(101,102,103,108,109,110); 115=@(101,103,104,105,106,107,108,109,110); 119=@(101,103,104,108,109,110)
    133=@(114); 134=@(112,113,114,118,119); 135=@(111,112,113,114,117,120); 136=@(112,118)
    137=@(111,112,113,114,117,120); 138=@(115,119)
    140=@(111,112,113,114,115,118,119,120); 141=@(111,112,113,114,115,118,119,120); 142=@(111,112,113,114,115,118,119,120)
    158=@(121,125); 161=@(121); 162=@(121,125,126)
    177=@(131,132,134,135,136,138); 179=@(131,132,134,135,136,138); 180=@(131,133,134,135,136,137,138); 186=@(131,133,134,135,137,138)
}
# 日中の過ごし方が決まっている題材
$TOPIC_CLUB = @{
    151=@(131,132,133,134,135,136,137,138,139,140); 155=@(131,132,133,134,135,136,137,138,139,140)
    157=@(131,136); 163=@(131,132,135,136,138,139,141); 164=@(131,132,135,136,138,139,141)
    166=@(131,132,133,135,136,137,138,139,140,142); 167=@(131,132,133,135,136,137,138,139,140,142); 168=@(131,132,133,135,136,137,138,139,140,142)
    171=@(143,144,148,151,152,153); 174=@(143,144,145,146,147,148,149,150,151,152); 189=@(143,144,145,146,147,148,149,150,151,152,153)
}
# 年代の幅より狭い年齢でしか成り立たないもの（最小, 最大）。友達の結婚と乳幼児のいる家族は30代まで
$AGE_LIMIT = @{
    'topic:111'=@(30,39); 'family:105'=@(30,39)
    'topic:166'=@(20,22); 'topic:167'=@(20,22); 'topic:168'=@(21,22); 'topic:170'=@(20,20); 'club:141'=@(18,20); 'club:142'=@(21,22)
    'topic:171'=@(22,23); 'topic:172'=@(22,24); 'topic:176'=@(22,25); 'topic:177'=@(25,29); 'topic:187'=@(24,29)
    'club:143'=@(22,24); 'club:154'=@(24,29); 'family:137'=@(25,29)
}
# 条件をすべて満たす年齢の一覧。1つもなければ、その組み合わせは使えない
function Get-FitAges($range, $topic, $family, $club) {
    $lo = $range[0]; $hi = $range[1]
    foreach ($key in @("topic:$topic", "family:$family", "club:$club")) {
        if ($AGE_LIMIT.ContainsKey($key)) { $lo = [Math]::Max($lo, $AGE_LIMIT[$key][0]); $hi = [Math]::Min($hi, $AGE_LIMIT[$key][1]) }
    }
    if ($lo -gt $hi) { return @() }
    return @($lo..$hi)
}
function Test-FitFamily($topic, $family) { return (-not $TOPIC_FAMILY.ContainsKey($topic)) -or ($family -in $TOPIC_FAMILY[$topic]) }
function Test-FitClub($topic, $family, $club) {
    if ($TOPIC_CLUB.ContainsKey($topic) -and $club -notin $TOPIC_CLUB[$topic]) { return $false }
    if ($club -eq 114 -and $family -notin @(105,106,107)) { return $false }        # 育児の時短勤務
    if (($club -eq 130) -ne ($family -eq 119)) { return $false }                    # 単身赴任
    if ((($topic -ge 101 -and $topic -le 110) -or $topic -eq 116) -and $club -eq 115) { return $false } # 仕事の題材
    if ($topic -eq 116 -and $club -eq 112) { return $false }
    if ($topic -ge 126 -and $topic -le 132 -and $club -in @(119,127,128)) { return $false }
    if ($topic -eq 129 -and $club -notin @(116,120,121,125,130)) { return $false }  # 部下がいる
    if ($topic -eq 132 -and $club -in @(118,129)) { return $false }                 # 定年がある
    return $true
}
function Test-FitRoom($family, $room) {
    switch ($room) {
        101 { return $family -in @(101,110) }      # ワンルーム
        105 { return $family -eq 102 }             # 実家の部屋
        106 { return $family -in @(105,106,107) }  # 子どもが寝たあとの居間
        113 { return $family -eq 114 }             # 家を出た子どもの机
        118 { return $family -eq 119 }             # 単身赴任先
        120 { return $family -in @(116,117) }      # 実家の茶の間
        121 { return $family -eq 121 }             # 大学生のワンルーム
        122 { return $family -eq 125 }             # 学生寮
        123 { return $family -in @(122,123,124,127) } # 実家・祖父母の家の自分の部屋
        128 { return $family -in @(121,126) }      # 台所とつながった部屋
        129 { return $family -in @(123,126) }      # きょうだいと分け合う部屋
        130 { return $family -in @(121,126) }      # 古いアパート
        131 { return $family -in @(131,138) }      # 20代のワンルーム
        135 { return $family -eq 132 }             # 実家の勉強机
        136 { return $family -eq 136 }             # 会社の寮
        138 { return $family -in @(133,134,135,137) } # 二人暮らしの食卓
        139 { return $family -notin @(132,136) }   # 引っ越しの段ボール
    }
    if ($room -in @(132,134,140) -and $family -eq 136) { return $false } # 会社の寮に居間や台所はない
    return $family -ne 119
}

function Draw-Distinct($max, $count) {
    $pool = 1..$max | Sort-Object { Get-Random }
    return @($pool | Select-Object -First $count)
}

# --- 投稿タイプ → 学年 → 題材 → 相性のよいワーク → 手帳デザイン ---
$deep   = @(1,2,3,10,14)
$bright = @(4,5,7,8,9,15)
$other  = @(6,16)
# Asterismのカードにある7つ。合うものがあれば、3回に2回はこの中から選ぶ
$cards  = @(1,2,3,4,5,15,16)
# 7つのうち、直近8回に一度も出ていないもの。あれば先に出す
$recentEight = @($history | Select-Object -Last 8 | ForEach-Object { $_.works })
$dueCards = @($cards | Where-Object { $_ -notin $recentEight })
$play   = @(11,12,13)

# 紹介回は媒体ごとに4日に1度。通常回を3日ぶん作ったら、次の日を紹介回にする。
# 日数は「作った日」で数えるので、休んだ日があっても紹介回ばかりにならない。
$platforms = @('TikTok','Instagram')
function Select-ContentMode($pf) {
    if ($Mode -eq 'intro') { return 'journaling_intro' }
    if ($Mode -eq 'story') { return 'story' }
    $todayKey = $today.ToString('yyyy-MM-dd')
    if ($storyDates[$pf]['intro_date'] -eq $todayKey) { return 'story' }
    $days = @($storyDates[$pf].Keys | Where-Object { $_ -like 'd*' -and $_ -ne ('d' + $todayKey) }).Count
    if ($days -ge 3) { return 'journaling_intro' }
    return 'story'
}
$contentModes = @($platforms | ForEach-Object { Select-ContentMode $_ })
# Windows PowerShell 5.1 は JSON 配列を1要素として流すため、括弧で展開してから配列にする。
$introCatalog = @((Get-Content (Join-Path $dir 'journaling_intros.json') -Raw -Encoding utf8 | ConvertFrom-Json) | ForEach-Object { $_ })
if (@($introCatalog.id | Sort-Object -Unique).Count -ne $introCatalog.Count) { throw '紹介回のIDが重複しています。' }
# 研究の紹介とやり方の紹介を交互にする
# 使用が古いものを優先する。それで組み合わせが作れないとき（$wide）は、全候補から選ぶ
function Select-Intro($pf, $exclude, $wide) {
    $lastKind = ($introCatalog | Where-Object { $_.id -eq $introLastId[$pf] }).kind
    $ids = @($introCatalog | Where-Object { $pf -in $_.platforms -and $_.kind -ne $lastKind -and $_.id -notin $exclude } | ForEach-Object { $_.id })
    $picked = $(if ($wide) { Get-Random -InputObject $ids } else { Select-FreshByMap $ids $introLastUsed })
    return ($introCatalog | Where-Object { $_.id -eq $picked })
}
# 手帳回は、2人とも通常回かつ前回なしの場合に1/2。最大1人、連続配信にはしない。
$playLastRun = @($lastWorks | Where-Object { $_ -in $play }).Count -gt 0
$usePlay = ('journaling_intro' -notin $contentModes) -and (-not $playLastRun) -and ((Get-Random -Minimum 1 -Maximum 3) -eq 1)
$postTypes = @('セルフワーク','セルフワーク')
if ($usePlay) { $postTypes[(Get-Random -Minimum 0 -Maximum 2)] = '手帳を楽しむ' }

# 投稿タイプの次に年代を確定する。1人目はTikTok用（高校生・大学生・20代）、2人目はInstagram用（社会人・50代）。
# 媒体ごとに、使用が最も古い年代を選ぶ。同じ古さなら乱数で決めるので、続ければ順ぐりになる。
$generations = @($platforms | ForEach-Object {
    $pf = $_
    @($GENERATION.Keys | Where-Object { $GENERATION[$_].platform -eq $pf } | Sort-Object `
        @{ Expression = { if ($generationLastUsed.ContainsKey($_)) { $generationLastUsed[$_] } else { -1 } } }, `
        @{ Expression = { Get-Random } })[0]
})
# 学年は高校生だけに付ける。年齢は、題材・家族・日中の過ごし方が決まったあとに選ぶ
$grades = @($generations | ForEach-Object { if ($_ -eq '高校生') { Get-Random -Minimum 1 -Maximum 4 } else { 0 } })

function Draw-Topic($postType, $grade, $excludeKeys, $requireBright, $gen, $onlyWorks) {
    for ($attempt = 0; $attempt -lt 100; $attempt++) {
        if ($postType -eq '手帳を楽しむ') {
            $source = 'everyday_moments_50.md'
            $pool = @($MOMENT_KIND.Keys | Where-Object { $MOMENT_KIND[$_] -eq '無' })
        } else {
            $roll = Get-Random -Minimum 1 -Maximum 101
            if ($roll -le 25) {
                $source = 'everyday_moments_50.md'
                $pool = @($MOMENT_KIND.Keys | Where-Object { $MOMENT_KIND[$_] -in @('発見','笑い','温かい') })
            } elseif ($gen -ne '高校生') {
                $source = $GENERATION[$gen].source
                $pool = @($GENERATION[$gen].topics)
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
            if ($gen -ne '高校生' -and $source -eq 'everyday_moments_50.md' -and $_ -notin $ADULT_MOMENTS) { return $false }
            if (-not (Test-InSeason $key)) { return $false }
            $compatible = @(Get-CompatibleWorks $source $_)
            if ($onlyWorks) { return @($compatible | Where-Object { $_ -in $onlyWorks }).Count -gt 0 }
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
    $cand = @(); $concerns = @(); $catNames = @(); $sources = @(); $momentKinds = @(); $topicKeys = @(); $intros = @($null, $null)
    # しばらく出ていないワークがあれば、通常回の1人に、そのワークに合う題材だけを引かせる
    $duePerson = -1; $dueWork = 0
    $duePeople = @(0,1 | Where-Object { $contentModes[$_] -eq 'story' -and $postTypes[$_] -eq 'セルフワーク' })
    $duePool = @($dueCards | Where-Object { -not $usePlay -or $_ -in $bright })
    if ($try -lt 10 -and $duePool.Count -gt 0 -and $duePeople.Count -gt 0) { $duePerson = Get-Random -InputObject $duePeople; $dueWork = Get-Random -InputObject $duePool }
    for ($k = 0; $k -lt 2; $k++) {
        $requireBright = $usePlay -and $postTypes[$k] -eq 'セルフワーク'
        $onlyWorks = @()
        if ($contentModes[$k] -eq 'journaling_intro') {
            $intros[$k] = Select-Intro $platforms[$k] @($intros | Where-Object { $_ } | ForEach-Object { $_.id }) ($try -ge 60)
            $onlyWorks = @($intros[$k].works)
        } elseif ($k -eq $duePerson) { $onlyWorks = @($dueWork) }
        $topic = Draw-Topic $postTypes[$k] $grades[$k] $topicKeys $requireBright $generations[$k] $onlyWorks
        $availableWorks = @($topic.compatible_works | Where-Object { $_ -notin $cand -and ($onlyWorks.Count -eq 0 -or $_ -in $onlyWorks) })
        if ($availableWorks.Count -eq 0) { break }
        $cardWorks = @($availableWorks | Where-Object { $_ -in $cards })
        if ($cardWorks.Count -gt 0 -and (Get-Random -Minimum 1 -Maximum 4) -le 2) { $availableWorks = $cardWorks }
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
    # 直近2回に出たワークはなるべく避ける。避けきれないときは、条件をゆるめて選ぶ
    if ($try -lt 40 -and @($cand | Where-Object { $_ -in $lastTwoWorks }).Count -gt 0) { continue }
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

# 紹介回の材料。冒頭の場面（hook）は、その媒体の年代に合うほうだけを渡す
$introOut = @($null, $null)
for ($i = 0; $i -lt 2; $i++) {
    if ($contentModes[$i] -ne 'journaling_intro') { continue }
    $n = $intros[$i]
    $introOut[$i] = [ordered]@{
        id = $n.id; kind = $n.kind; title = $n.title
        hook = $(if ($generations[$i] -eq '大学生' -and $n.hook_campus) { $n.hook_campus } elseif ($generations[$i] -in @('高校生','大学生')) { $n.hook_student } else { $n.hook_adult })
        fact = $n.fact; limit = $n.limit; steps = @($n.steps); starter = $n.starter; source = $n.source; url = $n.url
    }
}

# --- 各軸を重複なしで抽選。人物は配信ごとに新しく作る ---
$bmiPool  = @(18.5, 20, 22, 24, 26) | Sort-Object { Get-Random }
$genders  = @('男子','女子','中性的') | Sort-Object { Get-Random }
for ($i = 0; $i -lt 2; $i++) { if ($generations[$i] -ne '高校生') { $genders[$i] = @{ '男子'='男性'; '女子'='女性'; '中性的'='中性的' }[$genders[$i]] } }
$mbtis    = @($MBTI | Sort-Object { Get-Random } | Select-Object -First 2)
$faces    = Draw-Distinct 100 2
# 顔13軸は2人で全軸異なる値にする
$faceDraws = [ordered]@{}
foreach ($axis in $FACE_AXES.Keys) { $faceDraws[$axis] = @(Draw-TwoDistinctValues $FACE_AXES[$axis]) }
# 年代ごとのカタログから、題材 → 家族 → 日中の過ごし方 → 部屋 → 年齢 の順に、食い違わないものだけを残して引く
$ages = @(); $rooms = @(); $families = @(); $clubs = @()
for ($i = 0; $i -lt 2; $i++) {
    $g = $GENERATION[$generations[$i]]
    $topicId = $(if ($generations[$i] -ne '高校生' -and $sources[$i] -eq $g.source) { [int]$concerns[$i] } else { 0 })
    $family = Get-Random -InputObject @($g.family | Where-Object {
        $f = $_
        (Test-FitFamily $topicId $f) -and @($g.club | Where-Object { (Test-FitClub $topicId $f $_) -and @(Get-FitAges $g.age $topicId $f $_).Count -gt 0 }).Count -gt 0
    })
    $club = Get-Random -InputObject @($g.club | Where-Object { (Test-FitClub $topicId $family $_) -and @(Get-FitAges $g.age $topicId $family $_).Count -gt 0 })
    $families += $family; $clubs += $club
    $rooms += (Get-Random -InputObject @($g.room | Where-Object { Test-FitRoom $family $_ }))
    $ages += $(if ($generations[$i] -eq '高校生') { 15 + $grades[$i] } else { Get-Random -InputObject @(Get-FitAges $g.age $topicId $family $club) })
}
$marks = @()
for ($i = 0; $i -lt 2; $i++) {
    $marks += ,@(Select-Marks $faceDraws['hair_silhouette'][$i] $faceDraws['brow_shape'][$i] $bmiPool[$i] @($marks | ForEach-Object { $_ }) $generations[$i])
}
$papers   = Draw-Distinct 8 2
$borders  = Draw-Distinct 10 2
$accents  = Draw-Distinct 10 2
$themes = @()
for ($i = 0; $i -lt 2; $i++) {
    $themePool = @(1..50 | Where-Object { $_ -notin $themes })
    $themes += (Select-FreshByMap $themePool $themeLastUsed)
}
$mechanicalPencils = @()
for ($i = 0; $i -lt 2; $i++) {
    $pencilIds = $(if ($platforms[$i] -eq 'TikTok') { @(1..$MECHANICAL_PENCIL.Count) } else { $ADULT_PENCILS })
    $mechanicalPencilPool = @($pencilIds | Where-Object { $_ -notin $mechanicalPencils })
    $mechanicalPencils += (Select-FreshByMap $mechanicalPencilPool $mechanicalPencilLastUsed)
}
# --- 表紙の向き（view_patterns.json）。顔の向きと目線は、2人の間でも、同じ媒体の直前の回とも必ず変える ---
# 顔の向き3×目線3の9通りがすべてカタログにあるので、候補は必ず1つ以上残る。カメラの高さは、選べるときだけ変える
$views = Get-Content (Join-Path $dir 'view_patterns.json') -Raw -Encoding utf8 | ConvertFrom-Json
$coverViews = @(); $noteViews = @()
for ($i = 0; $i -lt 2; $i++) {
    $pf = $platforms[$i]
    $avoid = @($views.cover_views | Where-Object { $_.id -eq $lastView[$pf] }) + $coverViews
    $viewPool = @($views.cover_views | Where-Object { $_.facing -notin $avoid.facing -and $_.gaze -notin $avoid.gaze })
    if ($viewPool.Count -eq 0) { throw '表紙の向きを選べませんでした。view_patterns.json を見直してください。' }
    $otherHeight = @($viewPool | Where-Object { $_.camera -notin $avoid.camera })
    if ($otherHeight.Count -gt 0) { $viewPool = $otherHeight }
    $viewId = Select-FreshByMap @($viewPool.id) $viewLastUsed[$pf]
    $coverViews += @($views.cover_views | Where-Object { $_.id -eq $viewId })
    $noteViews += (Get-Random -InputObject @($views.note_views | Where-Object { $_.id -ne $lastNoteView[$pf] -and $_.id -notin $noteViews.id }))
}
# 一人称だけを保ち、語尾・感情・脱線は場面から書く。
$vPerson = Draw-Distinct 6 2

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
    # D群とE群（今日の日記）には説明ページがないため、本人ノートを1枚足してプロンプト総数を3-4本に保つ。
    if ($grp -in @('D','E')) { $n = $n + 1 }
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

# --- なにげない動作（鼻にペンをのせる など）。たまに入れる: 直前の回に入れたら休み、4回続けて無ければ必ず入れる ---
# platforms のある動作は、その媒体だけで使う（鼻にペンをのせるのはTikTokだけ。2026-12-27 本人指定）。
# 表紙の向きに合う動作だけから引く。気持ちの重い回（感情強度が高）に、ふざけて見える動作は出さない
$coverGestures = @($null, $null)
for ($i = 0; $i -lt 2; $i++) {
    $gap = $gestureGap[$platforms[$i]]
    $neverUsed = $gestureLastUsed.Count -eq 0 -and $gap -gt 0
    if (-not ($neverUsed -or $gap -ge 4 -or ($gap -ge 1 -and (Get-Random -Minimum 1 -Maximum 4) -eq 1))) { continue }
    $used = @($coverGestures | Where-Object { $_ } | ForEach-Object { $_.id })
    $gesturePool = @($views.cover_gestures | Where-Object { $coverViews[$i].id -in $_.views -and $_.id -notin $used -and ($null -eq $_.platforms -or $platforms[$i] -in $_.platforms) -and -not ($_.playful -and $emotions[$i] -eq '高') })
    $gestureId = Select-FreshByMap @($gesturePool | ForEach-Object { $_.id }) $gestureLastUsed
    $chosen = $views.cover_gestures | Where-Object { $_.id -eq $gestureId }
    $coverGestures[$i] = [ordered]@{ id = $chosen.id; name = $chosen.name; direction = $chosen.direction }
}

$monthCal = $calendar.months.([string]$month)
$profiles = @()
for ($i = 0; $i -lt 2; $i++) {
    $g = $(if ($grades[$i]) { $grades[$i] } else { $null })
    $p = [ordered]@{
        person       = $i + 1
        platform     = $platforms[$i]
        generation   = $generations[$i]
        post_type    = $(if ($works[$i] -eq 15) { '今日の日記' } else { $postTypes[$i] })
        content_mode = $contentModes[$i]
        intro        = $introOut[$i]
        grade        = $g
        age          = $ages[$i]
        gender       = $genders[$i]
        mbti         = $mbtis[$i]
        bmi_internal = $bmiPool[$i]
        distinctive_marks = @($marks[$i])
        face         = $faces[$i]
    }
    foreach ($axis in $FACE_AXES.Keys) { $p[$axis] = $faceDraws[$axis][$i] }
    $p['room']         = $rooms[$i]
    $p['family']       = $families[$i]
    $p['club']         = $clubs[$i]
    $p['season_events'] = $(if ($generations[$i] -eq '高校生') { @(@($monthCal.common) + @($monthCal.grade.([string]$g))) } elseif ($generations[$i] -eq '大学生') { @($monthCal.campus) } else { @($monthCal.adult) })
    $p['concern_category'] = $catNames[$i]
    $p['concern']          = $concerns[$i]
    $p['concern_source']   = $sources[$i]
    $p['concern_key']      = $topicKeys[$i]
    $p['topic_family']     = $topicFamily[$topicKeys[$i]]
    $p['moment_kind']      = $momentKinds[$i]
    $p['work']         = $works[$i]
    $p['work_name']    = $WORK_NAME[$works[$i]]
    $p['group']        = $GROUP[$works[$i]]
    $p['note_type']    = $NOTE_TYPE[$mbtis[$i]]
    $p['emotion']      = $emotions[$i]
    $p['paper']        = $papers[$i]
    $p['rule']         = $rules[$i]
    $p['border']       = $borders[$i]
    $p['head']         = $heads[$i]
    $p['motif']        = $motifs[$i]
    $p['accent']       = $accents[$i]
    $p['theme']        = $themes[$i]
    $p['mechanical_pencil'] = $mechanicalPencils[$i]
    $p['mechanical_pencil_design'] = $MECHANICAL_PENCIL[$mechanicalPencils[$i] - 1]
    $p['cover_view'] = $coverViews[$i]
    $p['cover_gesture'] = $coverGestures[$i]
    $p['note_view']  = $noteViews[$i]
    $p['voice_person'] = $vPerson[$i]
    $p['pronoun']      = $PRONOUN[$genders[$i]][$vPerson[$i] - 1]
    # 紹介回は、表紙・知る・やり方・書いてみた、の4枚に固定する
    $p['note_pages']   = $(if ($introOut[$i]) { 2 } else { Get-NotePages $mbtis[$i] $emotions[$i] $GROUP[$works[$i]] })
    $isPlay = $GROUP[$works[$i]] -eq 'D'
    $p['stickers']     = $(if ($generations[$i] -eq '高校生') { if ($isPlay) { Get-Random -Minimum 6 -Maximum 11 } else { Get-Random -Minimum 3 -Maximum 7 } }
                           elseif ($platforms[$i] -eq 'TikTok') { if ($isPlay) { Get-Random -Minimum 4 -Maximum 8 } else { Get-Random -Minimum 1 -Maximum 5 } }
                           elseif ($isPlay) { Get-Random -Minimum 3 -Maximum 6 } else { Get-Random -Minimum 0 -Maximum 3 })
    $profiles += $p
}

$out = [ordered]@{
    schema_version = 6
    date          = $today.ToString('yyyy-MM-dd')
    run           = 'regular'
    random_method = 'PowerShell Get-Random'
    month         = $month
    content_modes = $contentModes
    selection_order = @('content_mode','post_type','generation','grade','intro','topic','work','person','distinctive_marks','notebook_theme','mechanical_pencil','cover_view','note_view','cover_gesture')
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
