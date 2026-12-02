# The default runs the first voyage. Select a stage with -Suite, or discover every test with -All.
[CmdletBinding(DefaultParameterSetName = 'FirstVoyage')]
param(
    [string]$Godot = $(if ($env:GODOT_BIN) { $env:GODOT_BIN } else { "godot" }),
    [Parameter(Mandatory, ParameterSetName = 'All')]
    [switch]$All,
    [Parameter(Mandatory, ParameterSetName = 'Suite')]
    [ValidateSet('Ship', 'Navigation', 'Surface')]
    [string]$Suite,
    [string]$LegacyDir,
    [ValidateNotNullOrEmpty()]
    [string]$OutputRoot = [IO.Path]::GetTempPath()
)
$ErrorActionPreference = 'Stop'
$engine = (Get-Command $Godot -CommandType Application -ErrorAction Stop).Source
$project = (Resolve-Path (Join-Path $PSScriptRoot '../newg')).Path
$testDir = Join-Path $project 'tests'
$stageTests = @{
    Ship = @(
        'construction_test', 'ship_duties_test', 'crew_traffic_test', 'door_passage_test',
        'blueprint_test', 'workshop_test', 'refit_test', 'floating_panels_test', 'chapter_command_ui_test',
        'shipboard_work_test', 'ship_terminal_ui_test', 'blank_ship_ui_test'
    )
    Navigation = @(
        'sandbox_test', 'course_ui_test', 'contact_test', 'voyage_test', 'dev_activity_test', 'ship_signal_test',
        'navigation_clock_test', 'calendar_time_test'
    )
    Surface = @(
        'planet_survey_test', 'landing_team_test', 'field_mission_test', 'field_ops_test',
        'medical_recovery_test', 'turnaround_ui_test', 'freight_contracts_test', 'freight_decision_test',
        'freight_voyage_ui_test', 'first_contract_guide_ui_test', 'endless_round_ui_test'
    )
}
if ($All) {
    $scripts = @(Get-ChildItem -LiteralPath $testDir -Filter '*.gd' -File | Sort-Object Name)
} else {
    $names = if ($Suite) { $stageTests[$Suite] } else { 'first_voyage_ui_test' }
    $scripts = @(foreach ($name in $names) {
        Get-Item -LiteralPath (Join-Path $testDir "$name.gd") -ErrorAction Stop
    })
}
if ($scripts.Count -eq 0) { throw "No tests found in $testDir" }
$rootPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
$evidenceRoot = [IO.Directory]::CreateDirectory($rootPath).FullName
$runDir = (New-Item -ItemType Directory -Path (Join-Path $evidenceRoot ("StarDrifter-first-voyage-" + [guid]::NewGuid()))).FullName
$selection = if ($Suite) { $stageTests.Keys | Where-Object { $_ -eq $Suite } } else { $PSCmdlet.ParameterSetName }
$summary = [ordered]@{
    schema = 1
    selection = $selection
    status = 'failed'
    total = $scripts.Count
    passed = 0
    import = [ordered]@{ status = 'not_run'; log = 'import.log' }
    tests = @(foreach ($script in $scripts) {
        [ordered]@{ name = $script.Name; status = 'not_run'; log = "$($script.BaseName)/test.log" }
    })
    error = $null
}
$currentStep = $summary.import
$savedEnv = @{}
try {
    foreach ($key in 'APPDATA','LOCALAPPDATA','XDG_DATA_HOME','XDG_CONFIG_HOME','XDG_CACHE_HOME','STAR_DRIFTER_QA_PROFILE') {
        $savedEnv[$key] = [Environment]::GetEnvironmentVariable($key)
        [Environment]::SetEnvironmentVariable($key,$runDir)
    }
    $importLog = Join-Path $runDir 'import.log'
    & $engine --headless --editor --path $project --import --log-file $importLog
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $importLog -PathType Leaf) -or
        (Select-String -LiteralPath $importLog -Pattern 'SCRIPT ERROR|^ERROR:' -Quiet)) {
        throw "Godot import failed (exit $LASTEXITCODE). See $importLog"
    }
    $currentStep.status = 'passed'
    for ($index = 0; $index -lt $scripts.Count; $index++) {
        $script = $scripts[$index]
        $currentStep = $summary.tests[$index]
        $profile = (New-Item -ItemType Directory -Path (Join-Path $runDir $script.BaseName)).FullName
        foreach ($key in $savedEnv.Keys) { [Environment]::SetEnvironmentVariable($key,$profile) }
        $log = Join-Path $profile 'test.log'
        $extra = @()
        if ($script.BaseName -eq 'voyage_test' -and $LegacyDir) {
            $extra = @('--',('--legacy=' + (Resolve-Path -LiteralPath $LegacyDir).Path))
        }
        & $engine --headless --path $project --fixed-fps 60 --log-file $log --script "res://tests/$($script.Name)" --quit-after 15000 @extra
        if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $log -PathType Leaf) -or
            (Select-String -LiteralPath $log -Pattern 'SCRIPT ERROR|^ERROR:|^FAIL|, [1-9]\d* failures?$' -Quiet) -or
            -not (Select-String -LiteralPath $log -Pattern '^PASS |, 0 failures$' -Quiet)) {
            throw "$($script.Name) failed (exit $LASTEXITCODE). See $log"
        }
        $currentStep.status = 'passed'
        $summary.passed++
    }
    $summary.status = 'passed'
    Write-Output "$(@($scripts).Count) regression(s) passed. Logs and isolated saves: $runDir"
} catch {
    $summary.error = $_.Exception.Message
    $currentStep.status = 'failed'
    $failureLog = Join-Path $runDir $currentStep.log
    if (!(Test-Path -LiteralPath $failureLog) -and (Test-Path -LiteralPath (Split-Path -Parent $failureLog) -PathType Container)) {
        [IO.File]::WriteAllText($failureLog, "Runner error: $($summary.error)")
    }
    throw
} finally {
    foreach ($key in $savedEnv.Keys) {
        if ($null -eq $savedEnv[$key]) { [Environment]::SetEnvironmentVariable($key,[NullString]::Value) }
        else { [Environment]::SetEnvironmentVariable($key,$savedEnv[$key]) }
    }
    $summaryPath = Join-Path $runDir 'summary.json'
    [IO.File]::WriteAllText($summaryPath, ($summary | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
}
