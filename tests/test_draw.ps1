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
Assert-True ($mapping.Count -eq 190) 'Every topic must have a family'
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
    Assert-True (@($viewCatalog.cover_gestures | Where-Object { $v.id -in $_.views -and -not $_.playful }).Count -ge 1) "Too few gestures for view $($v.id)"
}
$sinceGesture = @{ TikTok=$null; Instagram=$null }; $gestureCoverage = @{}; $gestureCount = 0
$markCoverage = @{}; $generationCount = @{}; $ageCoverage = @{}
for ($runIndex = 0; $runIndex -lt $Runs; $runIndex++) {
    # Walk through the 2026 school year so seasonal filtering and every month are exercised.
    $runDate = ([datetime]'2026-04-01').AddDays(($runIndex * 6) % 365)
    & $drawScript -HistoryPath $testHistory -OutputPath $testOutput -Date $runDate.ToString('yyyy-MM-dd') | Out-Null
    $sample = Get-Content $testOutput -Raw -Encoding UTF8 | ConvertFrom-Json
    $people = @($sample.profiles)
    Assert-True ($sample.schema_version -eq 6 -and $people.Count -eq 2) 'Schema or profile count mismatch'
    Assert-True (@($people | Where-Object group -eq 'A').Count -le 1) 'Too many A'
    Assert-True (@($people | Where-Object group -eq 'B').Count -ge 1) 'B is missing'
    Assert-True (@($people | Where-Object group -eq 'D').Count -le 1) 'Too many D'
    Assert-True (-not ($previousPlay -and $sample.play_included)) 'Consecutive D'
    $pair = (($people.work | Sort-Object) -join ',')
    Assert-True ($pair -notin $recentPairs) 'Repeated recent work pair'
    $recentPairs = @(@($recentPairs) + $pair | Select-Object -Last 3)
    Assert-True ($sample.month -eq $runDate.Month) 'Wrong month'
    Assert-True ($null -eq $sample.cast_file -and $null -eq $sample.school_year) 'Cast ledger output leaked'
    foreach ($axis in @('grade','gender','work','bmi_internal','face','room','family','club','paper','border','accent','theme','mechanical_pencil','mbti') + $faceAxes) {
        Assert-True ($people[0].$axis -ne $people[1].$axis) "Duplicate axis: $axis"
    }
    Assert-True ($people[0].platform -eq 'TikTok' -and $people[0].generation -eq '高校生' -and $people[0].grade -in @(1,2,3)) 'TikTok must be a student'
    Assert-True ($people[1].platform -eq 'Instagram' -and $people[1].generation -in @('社会人','50代') -and $null -eq $people[1].grade) 'Instagram must be an adult'
    $generationCount[$people[1].generation]++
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
        foreach ($axis in @('room','family','club')) { Assert-True (($person.$axis -gt 100) -eq $adult) "Wrong catalog for generation: $axis" }
        if ($person.concern_key -like 'concerns:*') {
            Assert-True (($person.concern -gt 100) -eq $adult) 'Topic from the wrong generation'
            if ($adult) { Assert-True (($person.concern -le 125) -eq ($person.generation -eq '社会人')) 'Topic from the wrong adult group' }
        } elseif ($adult) { Assert-True ($person.concern -notin @(1..15) -and $person.concern -notin @(23,25,26,28,32,34,41,46,49,50)) 'School moment for an adult' }
        if ($adult) {
            $topicId = $(if ($person.concern_key -like 'concerns:*') { [int]$person.concern } else { 0 })
            $ageCoverage[[string][math]::Floor($person.age / 10)] = $true
            if ($topicId -eq 111 -or $person.family -eq 105) { Assert-True ($person.age -lt 40) 'Age does not fit the topic or family' }
            if ($topicId -eq 134) { Assert-True ($person.family -in @(112,113,114,118,119)) 'Child topic without a child' }
            if ($person.family -eq 119) { Assert-True ($person.club -eq 130 -and $person.room -eq 118) 'Solo posting mismatch' }
        }
        switch ($person.generation) {
            '高校生'   { Assert-True ($person.age -eq 15 + $person.grade) 'Wrong student age' }
            '社会人'   { Assert-True ($person.age -ge 24 -and $person.age -le 49) 'Wrong age' }
            '50代' { Assert-True ($person.age -ge 50 -and $person.age -le 59) 'Wrong age' }
        }
        $months = $calendar.topic_months.($person.concern_key)
        if ($null -ne $months) { Assert-True ($runDate.Month -in @($months)) "Out-of-season topic: $($person.concern_key) in month $($runDate.Month)" }
        Assert-True (@($person.season_events).Count -gt 0) 'Missing season events'
        Assert-True ($person.mechanical_pencil -ge 1 -and $person.mechanical_pencil -le 30) 'Invalid pencil ID'
        Assert-True (-not [string]::IsNullOrWhiteSpace($person.mechanical_pencil_design)) 'Missing pencil design'
        $pencilCoverage[[string]$person.mechanical_pencil] = $true
        if ($person.concern_key -like 'moments:*') {
            switch ($person.moment_kind) {
                '発見' { Assert-True ($person.work -eq 7) 'Observation must not invent a strength' }
                '笑い' { Assert-True ($person.work -in @(4,5)) 'Incompatible work for funny moment' }
                '温かい' { Assert-True ($person.work -in @(4,5)) 'Incompatible work for warm moment' }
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
        } else { Assert-True ($person.note_pages -in @(2,3)) 'Invalid normal page count' }
        $allFamilies[$person.topic_family] = $true
        $workCoverage[[string]$person.work] = $true
    }
    $previousPlay = $sample.play_included
    if ($previousPlay) { $playCount++ }
    @{date=$runDate.ToString('yyyy-MM-dd'); content_modes=@($people.content_mode); intros=@($people | ForEach-Object { if ($_.intro) { $_.intro.id } else { $null } }); generations=@($people.generation); works=@($people.work); concerns=@($people.concern_key); themes=@($people.theme); mechanical_pencils=@($people.mechanical_pencil); cover_views=@($people.cover_view.id); note_views=@($people.note_view.id); cover_gestures=@($people | ForEach-Object { if ($_.cover_gesture) { $_.cover_gesture.id } else { $null } }); distinctive_marks=@($people | ForEach-Object { @($_.distinctive_marks) })} | ConvertTo-Json -Compress | Add-Content $testHistory -Encoding UTF8
}

# すべての大人の題材で、家族・仕事・部屋の候補が必ず残ることを総当たりで確かめる
$block = (Get-Content $drawScript -Raw -Encoding UTF8) -match '(?s)(\$TOPIC_FAMILY = @\{.*?\n\})'
Invoke-Expression $Matches[1]
foreach ($topic in @(0) + @(101..150)) {
    foreach ($young in $(if ($topic -eq 0) { @($true,$false) } else { @($topic -le 125) })) {
        $fs = $(if ($young) { 101..110 } else { 111..120 }); $cs = $(if ($young) { 101..115 } else { 116..130 })
        $ok = @($fs | Where-Object { Test-AdultFamily $topic $_ })
        Assert-True ($ok.Count -gt 0) "No family for topic $topic"
        foreach ($f in $ok) {
            Assert-True (@($cs | Where-Object { Test-AdultClub $topic $f $_ }).Count -gt 0) "No daytime for topic $topic family $f"
            Assert-True (@($fs | Where-Object { Test-AdultRoom $f $_ }).Count -gt 0) "No room for family $f"
        }
    }
}
Assert-True ([math]::Abs($generationCount['社会人'] - $generationCount['50代']) -le 1) 'Adult generations must alternate'
foreach ($decade in @('2','3','4','5')) { Assert-True ($ageCoverage.ContainsKey($decade)) "No adult in their ${decade}0s" }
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
Write-Output "PASS: $Runs sequential draws; D=$playCount; intros=$($introIds.Count)/$($introCatalog.Count); families=$($allFamilies.Count); works=$($workCoverage.Count); pencils=$($pencilCoverage.Count); marks=$($markCoverage.Count); gestures=$gestureCount/$(2 * $Runs); weighted fresh picks=$freshPicks/1000. Fixtures: $testDir"
