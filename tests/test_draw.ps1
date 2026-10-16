param([int]$Runs = 60)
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
Assert-True ($mapping.Count -eq 140) 'Every topic must have a family'
Assert-True ($mapping['concerns:21'] -eq $mapping['concerns:83']) 'Equivalent reply topics must share a family'
Assert-True ($mapping['concerns:25'] -eq $mapping['concerns:86']) 'Equivalent comparison topics must share a family'

# Sequential draws against isolated legacy-shaped history exercise real constraints.
[System.IO.File]::WriteAllText($testHistory, '')
$recentPairs = @(); $previousPlay = $false; $playCount = 0
$allFamilies = @{}; $workCoverage = @{}; $pencilCoverage = @{}
$retiredFields = @('voice_ending','voice_doubt','voice_rewrite','voice_detail','voice_tempo','emotion_kind','emotion_body','emotion_arc','use_emotion_word','use_body','stray_line','entry_style')
$faceAxes = @('face_shape','eye_shape','eye_size','eye_spacing','eyelid','eye_tail','iris_visibility','brow_shape','nose_shape','mouth_shape','skin_tone','hair_silhouette','smile_style')
$cast = @((Get-Content (Join-Path $repoRoot 'cast_2026.json') -Raw -Encoding UTF8 | ConvertFrom-Json).cast)
$calendar = Get-Content (Join-Path $repoRoot 'school_calendar.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$castCoverage = @{}
for ($runIndex = 0; $runIndex -lt $Runs; $runIndex++) {
    # Walk through the 2026 school year so seasonal filtering and every month are exercised.
    $runDate = ([datetime]'2026-04-01').AddDays(($runIndex * 6) % 365)
    & $drawScript -HistoryPath $testHistory -OutputPath $testOutput -Date $runDate.ToString('yyyy-MM-dd') | Out-Null
    $sample = Get-Content $testOutput -Raw -Encoding UTF8 | ConvertFrom-Json
    $people = @($sample.profiles)
    Assert-True ($sample.schema_version -eq 3 -and $people.Count -eq 2) 'Schema or profile count mismatch'
    Assert-True (@($people | Where-Object group -eq 'A').Count -le 1) 'Too many A'
    Assert-True (@($people | Where-Object group -eq 'B').Count -ge 1) 'B is missing'
    Assert-True (@($people | Where-Object group -eq 'D').Count -le 1) 'Too many D'
    Assert-True (-not ($previousPlay -and $sample.play_included)) 'Consecutive D'
    $pair = (($people.work | Sort-Object) -join ',')
    Assert-True ($pair -notin $recentPairs) 'Repeated recent work pair'
    $recentPairs = @(@($recentPairs) + $pair | Select-Object -Last 3)
    Assert-True ($sample.month -eq $runDate.Month -and $sample.school_year -eq 2026) 'Wrong month or school year'
    foreach ($axis in @('cast_id','grade','gender','work','bmi_internal','paper','border','accent','theme','mechanical_pencil','mbti')) {
        Assert-True ($people[0].$axis -ne $people[1].$axis) "Duplicate axis: $axis"
    }
    $faceDiff = @($faceAxes | Where-Object { $people[0].$_ -ne $people[1].$_ }).Count
    Assert-True ($faceDiff -ge 9) "Faces too similar: $faceDiff axes differ"
    foreach ($person in $people) {
        Assert-True ($person.topic_family -eq $mapping[$person.concern_key]) 'Wrong semantic family'
        $member = $cast | Where-Object id -eq $person.cast_id
        Assert-True ($null -ne $member) 'Unknown cast member'
        foreach ($field in @('name','grade','gender','mbti','pronoun','mechanical_pencil','room','family','club') + $faceAxes) {
            Assert-True ([string]$person.$field -eq [string]$member.$field) "Cast field changed: $field"
        }
        $castCoverage[$person.cast_id] = $true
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
    @{works=@($people.work); concerns=@($people.concern_key); themes=@($people.theme); mechanical_pencils=@($people.mechanical_pencil); cast=@($people.cast_id)} | ConvertTo-Json -Compress | Add-Content $testHistory -Encoding UTF8
}

Assert-True ($castCoverage.Count -eq $cast.Count) 'Freshness should bring out every cast member over sequential runs'

# A school year without a cast file must stop instead of inventing people.
$failed = $false
try { & $drawScript -HistoryPath $testHistory -OutputPath $testOutput -Date '2031-05-01' -ErrorAction Stop | Out-Null } catch { $failed = $true }
Assert-True $failed 'Missing cast file must stop the draw'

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
Write-Output "PASS: $Runs sequential draws; D=$playCount; families=$($allFamilies.Count); works=$($workCoverage.Count); cast=$($castCoverage.Count); weighted fresh picks=$freshPicks/1000. Fixtures: $testDir"
