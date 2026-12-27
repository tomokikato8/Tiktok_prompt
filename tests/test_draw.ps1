param([int]$Runs = 120)
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$drawScript = Join-Path $repoRoot 'draw.ps1'
$testDir = Join-Path ([System.IO.Path]::GetTempPath()) ('tiktok-draw-test-' + [guid]::NewGuid())
[void][System.IO.Directory]::CreateDirectory($testDir)
$testHistory = Join-Path $testDir 'history.jsonl'
$testOutput = Join-Path $testDir 'result.json'
function Assert-True($condition, $message) { if (-not $condition) { throw $message } }

# Syntax and function extraction do not execute the production delivery workflow.
$parseTokens = $null; $parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($drawScript, [ref]$parseTokens, [ref]$parseErrors)
Assert-True ($parseErrors.Count -eq 0) 'PowerShell parse failed'
foreach ($definition in $ast.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst]}, $true)) {
    Invoke-Expression $definition.Extent.Text
}

# Malformed lines warn, valid legacy records remain usable, previous D prevents D.
'{"works":[4,11],"concerns":["concerns:21","concerns:83"],"themes":[1,2]}' | Set-Content $testHistory -Encoding UTF8
Add-Content $testHistory '{invalid' -Encoding UTF8
$historyBefore = [System.IO.File]::ReadAllBytes($testHistory)
$capturedWarnings = @()
& $drawScript -HistoryPath $testHistory -OutputPath $testOutput -WarningVariable capturedWarnings -WarningAction SilentlyContinue | Out-Null
$sample = Get-Content $testOutput -Raw -Encoding UTF8 | ConvertFrom-Json
Assert-True ($capturedWarnings.Count -eq 1) 'Malformed history must be reported'
Assert-True (-not $sample.play_included) 'Previous D must prevent consecutive D'
Assert-True ([Convert]::ToBase64String($historyBefore) -eq [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($testHistory))) 'Draw must not mutate history'

$categories = Get-Content (Join-Path $repoRoot 'topic_families.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$mapping = @{}
foreach ($category in $categories.PSObject.Properties) {
    foreach ($source in @('concerns','moments')) {
        foreach ($id in $category.Value.$source) { $mapping[$source + ':' + $id] = $category.Name }
    }
}
Assert-True ($mapping.Count -eq 230) 'Every topic must have a family'
Assert-True ($mapping['concerns:21'] -eq $mapping['concerns:83']) 'Equivalent reply topics must share a family'
Assert-True ($mapping['concerns:25'] -eq $mapping['concerns:86']) 'Equivalent comparison topics must share a family'

# Sequential draws against isolated legacy-shaped history exercise real constraints.
[System.IO.File]::WriteAllText($testHistory, '')
$recentPairs = @(); $previousPlay = $false; $playCount = 0
$allFamilies = @{}; $workCoverage = @{}; $pencilCoverage = @{}
$retiredFields = @('voice_ending','voice_doubt','voice_rewrite','voice_detail','voice_tempo','emotion_kind','emotion_body','emotion_arc','use_emotion_word','use_body','stray_line','entry_style')
$faceAxes = @('face_shape','eye_shape','eye_size','eye_spacing','eyelid','eye_tail','iris_visibility','brow_shape','nose_shape','mouth_shape','skin_tone','hair_silhouette','smile_style')
$calendar = Get-Content (Join-Path $repoRoot 'school_calendar.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$introCatalog = @((Get-Content (Join-Path $repoRoot 'journaling_intros.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })
foreach ($n in $introCatalog) {
    Assert-True ($n.id -and $n.title -and $n.fact -and $n.limit -and $n.starter -and @($n.steps).Count -le 3 -and $n.kind -in @('研究','やり方')) "Incomplete intro: $($n.id)"
    Assert-True ($n.kind -ne '研究' -or ($n.source -and $n.url -like 'https://doi.org/*')) "Research without a source: $($n.id)"
    foreach ($pf in @($n.platforms)) { Assert-True ([bool]$(if ($pf -eq 'TikTok') { $n.hook_student } else { $n.hook_adult })) "Missing hook: $($n.id)" }
}
$sinceIntro = @{ TikTok=0; Instagram=0 }; $introKinds = @{}; $introIds = @{}
$viewCatalog = Get-Content (Join-Path $repoRoot 'view_patterns.json') -Raw -Encoding UTF8 | ConvertFrom-Json
Assert-True (@($viewCatalog.cover_views | ForEach-Object { $_.facing + $_.gaze } | Sort-Object -Unique).Count -eq 9) 'Every facing and gaze pair must exist'
$previousView = @{}; $previousNoteView = @{}; $viewCoverage = @{ TikTok=@{}; Instagram=@{} }
foreach ($v in $viewCatalog.cover_views) {
    Assert-True (@($viewCatalog.cover_gestures | Where-Object { $v.id -in $_.views -and -not $_.playful -and $null -eq $_.platforms }).Count -ge 1) "Too few gestures for view $($v.id)"
}
$sinceGesture = @{ TikTok=$null; Instagram=$null }; $gestureCoverage = @{}; $gestureCount = 0
$markCoverage = @{}; $generationCount = @{}; $ageCoverage = @{}; $topicCoverage = @{}; $previousGeneration = @{}
# 年代ごとに使ってよいID・年齢・媒体
$expected = @{
    '高校生' = @{ platform='TikTok';    age=16..18; topics=@(1..90);    room=1..50;    family=1..20;    club=1..50 }
    '大学生' = @{ platform='TikTok';    age=18..22; topics=@(151..170); room=121..130; family=121..127; club=131..142 }
    '20代'   = @{ platform='TikTok';    age=22..29; topics=@(171..190); room=131..140; family=131..138; club=143..154 }
    '社会人' = @{ platform='Instagram'; age=30..49; topics=@(101..125); room=101..110; family=101..110; club=101..115 }
    '50代'   = @{ platform='Instagram'; age=50..59; topics=@(126..150); room=111..120; family=111..120; club=116..130 }
}
for ($runIndex = 0; $runIndex -lt $Runs; $runIndex++) {
    # Walk through the 2026 school year so seasonal filtering and every month are exercised.
    $runDate = ([datetime]'2026-04-01').AddDays(($runIndex * 6) % 365)
    & $drawScript -HistoryPath $testHistory -OutputPath $testOutput -Date $runDate.ToString('yyyy-MM-dd') | Out-Null
    $sample = Get-Content $testOutput -Raw -Encoding UTF8 | ConvertFrom-Json
    $people = @($sample.profiles)
    Assert-True ($sample.schema_version -eq 6 -and $people.Count -eq 2) 'Schema or profile count mismatch'
    Assert-True (@($people | Where-Object group -eq 'A').Count -le 1) 'Too many A'
    Assert-True (@($people | Where-Object { $_.group -in @('B','E') }).Count -ge 1) 'B or E is missing'
    Assert-True (@($people | Where-Object group -eq 'D').Count -le 1) 'Too many D'
    Assert-True (-not ($previousPlay -and $sample.play_included)) 'Consecutive D'
    $pair = (($people.work | Sort-Object) -join ',')
    Assert-True ($pair -notin $recentPairs) 'Repeated recent work pair'
    $recentPairs = @(@($recentPairs) + $pair | Select-Object -Last 3)
    Assert-True ($sample.month -eq $runDate.Month) 'Wrong month'
    Assert-True ($null -eq $sample.cast_file -and $null -eq $sample.school_year) 'Cast ledger output leaked'
    foreach ($axis in @('gender','work','bmi_internal','face','room','family','club','paper','border','accent','theme','mechanical_pencil','mbti') + $faceAxes) {
        Assert-True ($people[0].$axis -ne $people[1].$axis) "Duplicate axis: $axis"
    }
    Assert-True ($people[0].platform -eq 'TikTok' -and $people[1].platform -eq 'Instagram') 'Wrong platform order'
    foreach ($person in $people) {
        $want = $expected[$person.generation]
        Assert-True ($want.platform -eq $person.platform) "Generation on the wrong platform: $($person.generation)"
        Assert-True ($person.age -in $want.age) "Wrong age: $($person.generation) $($person.age)"
        foreach ($axis in @('room','family','club')) { Assert-True ($person.$axis -in $want.$axis) "Wrong catalog for $($person.generation): $axis $($person.$axis)" }
        if ($person.concern_key -like 'concerns:*') { Assert-True ($person.concern -in $want.topics) "Topic from the wrong generation: $($person.generation) $($person.concern)" }
        Assert-True ($previousGeneration[$person.platform] -ne $person.generation) "Same generation twice in a row: $($person.platform)"
        $previousGeneration[$person.platform] = $person.generation
        $generationCount[$person.generation]++; $topicCoverage[$person.concern_key] = $true
        if ($person.generation -eq '高校生') { Assert-True ($person.grade -in @(1,2,3) -and $person.age -eq 15 + $person.grade) 'Wrong student grade or age' }
        else { Assert-True ($null -eq $person.grade -and $person.gender -in @('男性','女性','中性的')) 'Grade or school gender label on an adult' }
    }
    $allMarks = @($people | ForEach-Object { @($_.distinctive_marks) })
    Assert-True ($allMarks.Count -eq 4 -and @($allMarks | Sort-Object -Unique).Count -eq 4) 'Distinctive marks must be 2 per person without overlap'
    Assert-True ($people[0].cover_view.facing -ne $people[1].cover_view.facing -and $people[0].cover_view.gaze -ne $people[1].cover_view.gaze) 'Two covers share a direction'
    Assert-True ($people[0].note_view.id -ne $people[1].note_view.id) 'Two notebooks share a view'
    foreach ($person in $people) {
        $pf = $person.platform
        Assert-True ([bool]$person.cover_view.direction -and [bool]$person.note_view.direction) 'Missing view direction'
        if ($previousView[$pf]) {
            Assert-True ($person.cover_view.facing -ne $previousView[$pf].facing -and $person.cover_view.gaze -ne $previousView[$pf].gaze) "Same direction twice in a row: $pf"
            Assert-True ($person.note_view.id -ne $previousNoteView[$pf]) "Same notebook view twice in a row: $pf"
        } else { Assert-True ($person.cover_view.facing -ne '右' -and $person.cover_view.gaze -ne '下') 'The first draw must leave the old composition' }
        $previousView[$pf] = $person.cover_view; $previousNoteView[$pf] = $person.note_view.id
        $viewCoverage[$pf][[string]$person.cover_view.id] = $true
        if ($null -ne $person.cover_gesture) {
            $gestureEntry = $viewCatalog.cover_gestures | Where-Object { $_.id -eq $person.cover_gesture.id }
            Assert-True ($person.cover_view.id -in $gestureEntry.views -and [bool]$person.cover_gesture.direction) 'Gesture does not fit the view'
            Assert-True (-not ($gestureEntry.playful -and $person.emotion -eq '高')) 'Playful gesture on a heavy day'
            Assert-True ($pf -eq 'TikTok' -or $person.cover_gesture.id -ne 1) 'Pen on the nose is TikTok only'
            Assert-True ($sinceGesture[$pf] -ne 0) "Gesture twice in a row: $pf"
            $sinceGesture[$pf] = 0; $gestureCount++; $gestureCoverage[[string]$person.cover_gesture.id] = $true
        } else {
            $sinceGesture[$pf] = 1 + [int]$sinceGesture[$pf]
            Assert-True ($sinceGesture[$pf] -le 4) "No gesture for too long: $pf"
        }
        if ($sinceIntro[$pf] -ge 3) {
            Assert-True ($person.content_mode -eq 'journaling_intro' -and $null -ne $person.intro) "Every fourth day must be an intro: $pf"
            $entry = $introCatalog | Where-Object { $_.id -eq $person.intro.id }
            Assert-True ($pf -in $entry.platforms -and $person.work -in $entry.works) 'Intro does not fit the platform or work'
            Assert-True ($person.intro.hook -and $person.note_pages -eq 2 -and $person.group -ne 'D') 'Invalid intro output'
            Assert-True ($introKinds[$pf] -ne $person.intro.kind) 'Research and how-to must alternate'
            $introKinds[$pf] = $person.intro.kind; $introIds[$person.intro.id] = $true; $sinceIntro[$pf] = 0
        } else {
            Assert-True ($person.content_mode -eq 'story' -and $null -eq $person.intro) "Unexpected intro: $pf"
            $sinceIntro[$pf]++
        }
        Assert-True ($person.topic_family -eq $mapping[$person.concern_key]) 'Wrong semantic family'
        Assert-True ($null -eq $person.cast_id -and $null -eq $person.name) 'Cast fields leaked'
        foreach ($m in @($person.distinctive_marks)) { $markCoverage[[string]$m] = $true }
        if ('がっしりした肩' -in @($person.distinctive_marks)) { Assert-True ($person.bmi_internal -ge 22) 'Broad shoulders on a slim body' }
        if ('かなり細身' -in @($person.distinctive_marks)) { Assert-True ($person.bmi_internal -le 18.5) 'Very slim on a non-slim body' }
        $adult = $person.generation -ne '高校生'
        if ($adult -and $person.concern_key -like 'moments:*') { Assert-True ($person.concern -notin @(1..15) -and $person.concern -notin @(23,25,26,28,32,34,41,46,49,50)) 'School moment for an adult' }
        if ($adult) {
            $topicId = $(if ($person.concern_key -like 'concerns:*') { [int]$person.concern } else { 0 })
            $ageCoverage[[string][math]::Floor($person.age / 10)] = $true
            if ($topicId -eq 111 -or $person.family -eq 105) { Assert-True ($person.age -lt 40) 'Age does not fit the topic or family' }
            if ($topicId -eq 134) { Assert-True ($person.family -in @(112,113,114,118,119)) 'Child topic without a child' }
            if ($person.club -eq 141) { Assert-True ($person.age -le 20 -and $topicId -notin @(151,155,166,167,168)) 'Vocational student in a university scene' }
            if ($person.club -eq 142) { Assert-True ($person.age -ge 21) 'Job hunting too early' }
            if ($topicId -eq 170) { Assert-True ($person.age -eq 20) 'Twentieth birthday at another age' }
            if ($topicId -eq 161) { Assert-True ($person.family -eq 121) 'Living alone topic with someone else' }
            if ($person.family -eq 119) { Assert-True ($person.club -eq 130 -and $person.room -eq 118) 'Solo posting mismatch' }
        }
        $months = $calendar.topic_months.($person.concern_key)
        if ($null -ne $months) { Assert-True ($runDate.Month -in @($months)) "Out-of-season topic: $($person.concern_key) in month $($runDate.Month)" }
        Assert-True (@($person.season_events).Count -gt 0) 'Missing season events'
        Assert-True ($person.mechanical_pencil -ge 1 -and $person.mechanical_pencil -le 30) 'Invalid pencil ID'
        Assert-True (-not [string]::IsNullOrWhiteSpace($person.mechanical_pencil_design)) 'Missing pencil design'
        $pencilCoverage[[string]$person.mechanical_pencil] = $true
        if ($person.concern_key -like 'moments:*') {
            switch ($person.moment_kind) {
                '発見' { Assert-True ($person.work -in @(7,15)) 'Observation must not invent a strength' }
                '笑い' { Assert-True ($person.work -in @(4,5,15)) 'Incompatible work for funny moment' }
                '温かい' { Assert-True ($person.work -in @(4,5,15)) 'Incompatible work for warm moment' }
                '無' { Assert-True ($person.work -in @(11,12,13)) 'Incompatible work for neutral moment' }
                default { throw 'Unknown moment tag' }
            }
        }
        Assert-True (@($person.PSObject.Properties.Name | Where-Object { $_ -in $retiredFields }).Count -eq 0) 'Retired writing controls leaked'
        if ($person.work -eq 14) { Assert-True ($person.concern_key -in @('concerns:24','concerns:32','concerns:45')) 'Forgiveness work on an unsuitable topic' }
        if ($person.concern_key -like 'concerns:*' -and $person.concern -ge 51 -and $person.concern -le 80) {
            Assert-True ([math]::Floor(($person.concern - 51) / 10) + 1 -eq $person.grade) 'Wrong grade-specific topic'
        }
        if ($person.group -eq 'D') {
            Assert-True ($person.note_pages -in @(3,4) -and $person.moment_kind -eq '無') 'Invalid D pages or topic'
        } elseif ($person.work -eq 15) {
            Assert-True ($person.group -eq 'E' -and $person.note_pages -in @(3,4) -and $person.post_type -eq '今日の日記' -and $null -eq $person.intro) 'Invalid plain diary'
        } else { Assert-True ($person.note_pages -in @(2,3)) 'Invalid normal page count' }
        Assert-True (($person.work -eq 15) -eq ($person.post_type -eq '今日の日記')) 'Post type does not match the plain diary'
        $allFamilies[$person.topic_family] = $true
        $workCoverage[[string]$person.work] = $true
    }
    $previousPlay = $sample.play_included
    if ($previousPlay) { $playCount++ }
    @{date=$runDate.ToString('yyyy-MM-dd'); content_modes=@($people.content_mode); intros=@($people | ForEach-Object { if ($_.intro) { $_.intro.id } else { $null } }); generations=@($people.generation); works=@($people.work); concerns=@($people.concern_key); themes=@($people.theme); mechanical_pencils=@($people.mechanical_pencil); cover_views=@($people.cover_view.id); note_views=@($people.note_view.id); cover_gestures=@($people | ForEach-Object { if ($_.cover_gesture) { $_.cover_gesture.id } else { $null } }); distinctive_marks=@($people | ForEach-Object { @($_.distinctive_marks) })} | ConvertTo-Json -Compress | Add-Content $testHistory -Encoding UTF8
}

# 高校生以外のすべての題材で、家族・日中の過ごし方・部屋・年齢の候補が必ず残ることを総当たりで確かめる
$source = Get-Content $drawScript -Raw -Encoding UTF8
foreach ($table in @('TOPIC_FAMILY','TOPIC_CLUB','AGE_LIMIT')) {
    Assert-True ($source -match ('(?s)(\$' + $table + ' = @\{.*?\n\})')) "Table not found: $table"
    Invoke-Expression $Matches[1]
}
foreach ($name in @($expected.Keys | Where-Object { $_ -ne '高校生' })) {
    $e = $expected[$name]; $range = @($e.age[0], $e.age[-1])
    $usedRooms = @{}; $usedFamilies = @{}; $usedClubs = @{}
    foreach ($topic in @(0) + $e.topics) {
        $okFamilies = 0
        foreach ($f in @($e.family | Where-Object { Test-FitFamily $topic $_ })) {
            $okClubs = @($e.club | Where-Object { (Test-FitClub $topic $f $_) -and @(Get-FitAges $range $topic $f $_).Count -gt 0 })
            if ($okClubs.Count -eq 0) { continue }
            $okFamilies++; $usedFamilies[$f] = $true; foreach ($c in $okClubs) { $usedClubs[$c] = $true }
            $okRooms = @($e.room | Where-Object { Test-FitRoom $f $_ })
            Assert-True ($okRooms.Count -gt 0) "No room for family $f"
            foreach ($r in $okRooms) { $usedRooms[$r] = $true }
        }
        Assert-True ($okFamilies -gt 0) "No family for topic $topic"
    }
    Assert-True ($usedFamilies.Count -eq $e.family.Count -and $usedClubs.Count -eq $e.club.Count -and $usedRooms.Count -eq $e.room.Count) "Unreachable catalog entry: $name"
}
# どの月でも、紹介回のどの項目にも、大学生と20代の題材が残る
$monthsOf = @{}; foreach ($t in $calendar.topic_months.PSObject.Properties) { $monthsOf[$t.Name] = @($t.Value) }
Assert-True ($source -match '(?s)(\$TOPIC_WORK = @\{.*?\n\})') 'Table not found: TOPIC_WORK'
Invoke-Expression $Matches[1]
foreach ($name in @('大学生','20代')) {
    foreach ($t in $expected[$name].topics) { Assert-True (@($TOPIC_WORK[$t]).Count -ge 2) "Too few works for topic $t" }
    foreach ($m in 1..12) {
        $open = @($expected[$name].topics | Where-Object { -not $monthsOf.ContainsKey("concerns:$_") -or $m -in $monthsOf["concerns:$_"] })
        Assert-True ($open.Count -ge 10) "Too few topics: $name in month $m"
        foreach ($n in @($introCatalog | Where-Object { 'TikTok' -in $_.platforms })) {
            Assert-True (@($open | Where-Object { @($TOPIC_WORK[$_] | Where-Object { $_ -in $n.works }).Count -gt 0 }).Count -gt 0) "No topic for intro $($n.id): $name in month $m"
        }
    }
}
foreach ($pf in @('TikTok','Instagram')) {
    $counts = @($expected.Keys | Where-Object { $expected[$_].platform -eq $pf } | ForEach-Object { [int]$generationCount[$_] })
    Assert-True (($counts | Measure-Object -Maximum).Maximum - ($counts | Measure-Object -Minimum).Minimum -le 1) "Generations must take turns: $pf"
}
foreach ($decade in @('1','2','3','4','5')) { Assert-True ($ageCoverage.ContainsKey($decade)) "No adult in their ${decade}0s" }
Assert-True ($pencilCoverage.Count -eq 30) 'Freshness should use all 30 pencils over sequential runs'
foreach ($pf in @('TikTok','Instagram')) { Assert-True ($viewCoverage[$pf].Count -eq 12) "Not every cover view appeared: $pf $($viewCoverage[$pf].Count)" }
Assert-True ($gestureCoverage.Count -eq 9) "Not every gesture appeared: $($gestureCoverage.Count)"
Assert-True ($gestureCount / (2 * $Runs) -gt 0.2 -and $gestureCount / (2 * $Runs) -lt 0.45) "Gestures must be occasional: $gestureCount"
Assert-True ($markCoverage.Count -ge 12) "Freshness should bring out the distinctive marks: $($markCoverage.Count)"

# 日数の数え方: 旧履歴（generationsなし）と1人分の記録も、正しい媒体で数える
function Get-Modes($lines) {
    $f = Join-Path $testDir 'cadence.jsonl'
    [System.IO.File]::WriteAllLines($f, [string[]]$lines)
    & $drawScript -HistoryPath $f -OutputPath $testOutput -Date '2026-12-26' | Out-Null
    return (@((Get-Content $testOutput -Raw -Encoding UTF8 | ConvertFrom-Json).profiles.content_mode) -join ',')
}
$legacy = @(1..3 | ForEach-Object { '{"date":"2026-12-0' + $_ + '","works":[4]}' })
Assert-True ((Get-Modes $legacy) -eq 'journaling_intro,story') 'Legacy records must count as TikTok'
Assert-True ((Get-Modes $legacy[0..1]) -eq 'story,story') 'Two days are not enough'
Assert-True ((Get-Modes @($legacy[0], $legacy[0], $legacy[0])) -eq 'story,story') 'The same day must count once'
Assert-True ((Get-Modes (@($legacy) + '{"date":"2026-12-05","works":[3],"generations":["高校生"],"content_modes":["journaling_intro"],"intros":["m_private"]}')) -eq 'story,story') 'An intro must reset the count'
$adults = @(1..3 | ForEach-Object { '{"date":"2026-12-1' + $_ + '","works":[4],"generations":["50代"],"content_modes":["story"]}' })
Assert-True ((Get-Modes $adults) -eq 'story,journaling_intro') 'Single adult records must count as Instagram'

# 若い世代だけの記録も、TikTokとして数える
$young = @('大学生','20代','高校生' | ForEach-Object -Begin { $d = 10 } -Process { $d++; '{"date":"2026-12-' + $d + '","works":[4],"generations":["' + $_ + '"],"content_modes":["story"]}' })
Assert-True ((Get-Modes $young) -eq 'journaling_intro,story') 'Young records must count as TikTok'
Assert-True (@((Get-Content $testOutput -Raw -Encoding UTF8 | ConvertFrom-Json).profiles)[0].generation -eq '大学生') 'The oldest generation must come next'

# 2人とも紹介回の日が続いても、抽選が止まらない（履歴を積みながら引く）
$bothHistory = Join-Path $testDir 'both.jsonl'
[System.IO.File]::WriteAllText($bothHistory, '')
foreach ($n in 1..25) {
    & $drawScript -HistoryPath $bothHistory -OutputPath $testOutput -Mode intro | Out-Null
    $both = @((Get-Content $testOutput -Raw -Encoding UTF8 | ConvertFrom-Json).profiles)
    Assert-True ($both[0].intro.id -ne $both[1].intro.id) 'The same intro on both platforms'
    @{date="2026-01-$n"; works=@($both.work); concerns=@($both.concern_key); generations=@($both.generation); content_modes=@($both.content_mode); intros=@($both.intro.id)} | ConvertTo-Json -Compress | Add-Content $bothHistory -Encoding UTF8
}

# 指定したときは、日数に関係なく紹介回・通常回にできる
foreach ($forced in @('intro','story')) {
    & $drawScript -HistoryPath $testHistory -OutputPath $testOutput -Mode $forced | Out-Null
    $sample = Get-Content $testOutput -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-True (@($sample.profiles | Where-Object { ($null -ne $_.intro) -eq ($forced -eq 'intro') }).Count -eq 2) "Mode $forced failed"
}

# Missing history is explicit and does not create a history file.
$missingHistory = Join-Path $testDir 'missing.jsonl'
$capturedWarnings = @()
& $drawScript -HistoryPath $missingHistory -OutputPath $testOutput -WarningVariable capturedWarnings -WarningAction SilentlyContinue | Out-Null
Assert-True ($capturedWarnings.Count -eq 1 -and -not (Test-Path $missingHistory)) 'Missing history handling failed'

# Behavioral check: a heavily repeated family becomes less likely, but stays possible.
$lastUsed = @{}; $topicFamily = @{}; $familyCounts = @{frequent=14; fresh=0}
foreach ($id in 1..9) { $topicFamily['test:' + $id] = 'frequent' }
$topicFamily['test:9'] = 'fresh'
$null = Get-Random -SetSeed 20261016
$freshPicks = 0
for ($iteration = 0; $iteration -lt 1000; $iteration++) {
    if ((Select-Fresh @(1..9) 'test:') -eq 9) { $freshPicks++ }
}
Assert-True ($freshPicks -gt 200 -and $freshPicks -lt 450) 'Family weighting did not reduce repetition'

# The semantic weighting must not bypass the existing oldest-third protection.
foreach ($id in 1..9) { $lastUsed['test:' + $id] = $id }
for ($iteration = 0; $iteration -lt 50; $iteration++) {
    Assert-True ((Select-Fresh @(1..9) 'test:') -in @(1,2,3)) 'Freshness priority regressed'
}
# Asterismのカードにある7つは、必ず回ってくる
foreach ($card in @(1,2,3,4,5,15,16)) { Assert-True ($workCoverage.ContainsKey([string]$card)) "Asterism card never drawn: $card" }
Write-Output "PASS: $Runs sequential draws; D=$playCount; intros=$($introIds.Count)/$($introCatalog.Count); families=$($allFamilies.Count); topics=$($topicCoverage.Count); generations=$((@($generationCount.Keys | Sort-Object | ForEach-Object { $_ + $generationCount[$_] })) -join '/'); works=$($workCoverage.Count); pencils=$($pencilCoverage.Count); marks=$($markCoverage.Count); gestures=$gestureCount/$(2 * $Runs); weighted fresh picks=$freshPicks/1000. Fixtures: $testDir"
