# Export the current project for Windows and cold-start both builds in fresh local profiles.
# TemplateDataRoot is the directory containing Godot/export_templates (an APPDATA root).
[CmdletBinding()]
param(
    [string]$Godot = $(if ($env:GODOT_BIN) { $env:GODOT_BIN } else { 'godot' }),
    [string]$OutputRoot = (Join-Path $PSScriptRoot '../build/.qa/ai-stages/exports'),
    [string]$TemplateDataRoot
)
$ErrorActionPreference = 'Stop'
$engine = (Get-Command $Godot -CommandType Application -ErrorAction Stop).Source
$project = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../newg')).Path
$settings = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $project 'project.godot')
$versionMatch = [regex]::Match($settings, '(?m)^config/version="([^"]+)"')
$version = $versionMatch.Groups[1].Value
if ($version -notmatch '^(\d+(?:\.\d+){1,3})(?:[-+].*)?$') { throw "Invalid project version: $version" }
$parts = @($Matches[1].Split('.')) + @('0', '0')
$windowsVersion = $parts[0..3] -join '.'
$userDir = [regex]::Match($settings, '(?m)^config/custom_user_dir_name="([^"]+)"').Groups[1].Value
if (!$userDir) { throw 'Missing application/config/custom_user_dir_name in project.godot.' }
$engineVersion = (& $engine --version | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $engineVersion -notmatch '^(\d+\.\d+(?:\.\d+)?\.[a-zA-Z0-9]+)') {
    throw "Cannot identify engine template version: $engineVersion"
}
$templateVersion = $Matches[1]
$sources = if ($TemplateDataRoot) { $TemplateDataRoot } else { (Join-Path $PSScriptRoot '../build/.qa'), $env:APPDATA }
$templates = $null
foreach ($source in $sources) {
    if (!$source) { continue }
    $candidate = Join-Path $source "Godot/export_templates/$templateVersion"
    if (Test-Path -LiteralPath (Join-Path $candidate 'windows_debug_x86_64.exe')) {
        $templates = (Resolve-Path -LiteralPath $candidate).Path
        break
    }
}
if (!$templates) { throw "Windows templates missing for $templateVersion. Set -TemplateDataRoot to the directory containing Godot/export_templates." }
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
$evidenceRoot = [IO.Directory]::CreateDirectory($root).FullName
$run = (New-Item -ItemType Directory -Path (Join-Path $evidenceRoot ("pc-review-" + [guid]::NewGuid()))).FullName
Write-Output "Windows export review: $run"
$editor = Join-Path $run 'editor-profile'
$staged = [IO.Directory]::CreateDirectory((Join-Path $editor "Godot/export_templates/$templateVersion")).FullName
foreach ($file in @('version.txt', 'windows_debug_x86_64.exe', 'windows_release_x86_64.exe',
                    'windows_debug_x86_64_console.exe', 'windows_release_x86_64_console.exe')) {
    $original = Join-Path $templates $file
    if ($file -like '*_console.exe' -and !(Test-Path -LiteralPath $original)) { continue }
    $target = Join-Path $staged $file
    try { New-Item -ItemType HardLink -Path $target -Value $original -ErrorAction Stop | Out-Null }
    catch { Copy-Item -LiteralPath $original -Destination $target }
}

$envNames = 'APPDATA','LOCALAPPDATA','XDG_DATA_HOME','XDG_CONFIG_HOME','XDG_CACHE_HOME','STAR_DRIFTER_QA_PROFILE'
$savedEnv = @{}
foreach ($key in $envNames) { $savedEnv[$key] = [Environment]::GetEnvironmentVariable($key) }
function Set-ReviewProfile([string]$path) {
    foreach ($key in $envNames) { [Environment]::SetEnvironmentVariable($key, $path) }
}
function Assert-Run([int]$code, [string]$log) {
    if ($code -ne 0 -or !(Test-Path -LiteralPath $log -PathType Leaf) -or
        (Select-String -LiteralPath $log -Pattern '^ERROR:|SCRIPT ERROR|Export failed' -Quiet)) {
        throw "Failed with exit code $code. See $log"
    }
}
try {
    $packages = @(foreach ($build in 'Dev','Release') {
        Set-ReviewProfile $editor
        $flag = if ($build -eq 'Dev') { '--export-debug' } else { '--export-release' }
        $exe = Join-Path $run "StarDrifter-$build.exe"
        $exportLog = Join-Path $run "export-$build.log"
        & $engine --headless --path $project $flag 'Windows Desktop' $exe --log-file $exportLog | Out-Null
        Assert-Run $LASTEXITCODE $exportLog
        $binary = Get-Item -LiteralPath $exe
        $info = $binary.VersionInfo
        if ($info.ProductVersion -ne $windowsVersion -or $info.FileVersion -ne $windowsVersion) {
            throw "$build EXE version mismatch. Expected $windowsVersion, got product $($info.ProductVersion), file $($info.FileVersion). Check export_presets.cfg."
        }

        $profile = (New-Item -ItemType Directory -Path (Join-Path $run "profile-$build")).FullName
        Set-ReviewProfile $profile
        $startup = Join-Path $profile 'startup.log'
        & $exe --headless --fixed-fps 60 --quit-after 15 --log-file $startup | Out-Null
        Assert-Run $LASTEXITCODE $startup
        $trace = Join-Path $profile "$userDir/dev_activity"
        $traceFile = $null
        if ($build -eq 'Dev') {
            $logs = @(Get-ChildItem -File -LiteralPath $trace -Filter '*.jsonl')
            if ($logs.Count -ne 1) { throw "Unexpected development activity files under $trace." }
            $records = @(Get-Content -Encoding UTF8 -LiteralPath $logs[0].FullName | ForEach-Object { ConvertFrom-Json $_ })
            $first = $records[0]; $last = $records[-1]
            if ($records.Count -lt 2 -or $first.kind -ne 'session' -or $first.event -ne 'start' -or
                $first.data.version -ne $version -or $last.kind -ne 'session' -or $last.event -ne 'end' -or
                !$first.session -or $first.session -ne $last.session) { throw "Incomplete development session in $trace" }
            $traceFile = "profile-$build/$userDir/dev_activity/$($logs[0].Name)"
        } elseif (Test-Path -LiteralPath $trace) {
            throw "Release unexpectedly created $trace"
        }
        [ordered]@{ build=$build; file=$binary.Name; bytes=$binary.Length; sha256=(Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash
            product_version=$info.ProductVersion; file_version=$info.FileVersion; export_log="export-$build.log"
            cold_start="profile-$build/startup.log"; dev_activity=$traceFile }
    })
    $manifest = Join-Path $run 'manifest.json'
    [ordered]@{ project_version=$version; engine=$engineVersion; verified_utc=[DateTime]::UtcNow.ToString('o'); packages=$packages } |
        ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $manifest -Encoding UTF8
    Write-Output "PASS Dev and Release cold starts. Manifest: $manifest"
} finally {
    foreach ($key in $envNames) {
        if ($null -eq $savedEnv[$key]) {
            [Environment]::SetEnvironmentVariable($key, [NullString]::Value)
        } else {
            [Environment]::SetEnvironmentVariable($key, $savedEnv[$key])
        }
    }
}
