# Use the Godot editor binary as a test driver for the Windows package's embedded resources.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Exe,
    [Parameter(Mandatory)][string]$Godot,
    [Parameter(Mandatory)][string]$OutputRoot,
    [ValidateSet('1280x720','896x504')][string]$Resolution = '1280x720'
)
$ErrorActionPreference = 'Stop'
$binary = Get-Item -LiteralPath $Exe
$test = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../newg/tests/ship_terminal_ui_test.gd')).Path
$path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
$profile = [IO.Directory]::CreateDirectory((Join-Path $path ($Resolution + '-' + [guid]::NewGuid()))).FullName
$shots = [IO.Directory]::CreateDirectory((Join-Path $profile 'frames')).FullName
$engineLog = Join-Path $profile 'engine.log'
$options = [Diagnostics.ProcessStartInfo]::new()
$options.FileName = (Get-Command $Godot -CommandType Application -ErrorAction Stop).Source
$options.UseShellExecute = $false
$options.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
$options.CreateNoWindow = $true
foreach ($key in 'APPDATA','LOCALAPPDATA','STAR_DRIFTER_QA_PROFILE') { $options.Environment[$key] = $profile }
$options.Environment['STAR_DRIFTER_HUD_SMALL'] = if ($Resolution -eq '896x504') { '1' } else { '0' }
$options.Environment['STAR_DRIFTER_HUD_SHOTS'] = $shots
foreach ($arg in '--main-pack',$binary.FullName,'--resolution',$Resolution,'--position','-4000,-2000','--disable-vsync','--fixed-fps','60','--audio-driver','Dummy','--log-file',$engineLog,'--script',$test,'--quit-after','15000') {
    $options.ArgumentList.Add($arg)
}
$client = [Diagnostics.Process]::Start($options)
Write-Output "Testing $($binary.Name) at $Resolution. Evidence $profile"
try {
    if (!$client.WaitForExit(180000)) { $client.Kill(); throw 'Timed out waiting for this QA client.' }
    $screens = @(Get-ChildItem -LiteralPath $shots -Filter '*.png')
    if ($client.ExitCode -ne 0 -or $screens.Count -ne 5 -or
        !(Select-String -LiteralPath $engineLog -Pattern '^PASS ship terminal' -Quiet) -or
        (Select-String -LiteralPath $engineLog -Pattern '^ERROR:|SCRIPT ERROR|^FAIL ' -Quiet)) {
        throw "Windows interaction replay failed. See $engineLog"
    }
    $session = @(Get-ChildItem -LiteralPath (Join-Path $profile 'StarDrifter/dev_activity') -Filter '*.jsonl')
    if ($session.Count -eq 0) { throw 'No developer activity recorded.' }
    $records = @(foreach ($segment in $session) {
        Get-Content -LiteralPath $segment.FullName -Encoding utf8 | ForEach-Object { ConvertFrom-Json $_ }
    })
    $jobs = @(foreach ($id in 'low-fuel','oxygen-filter') {
        $starts = @($records | Where-Object { $_.event -eq 'work.assigned' -and $_.data.order -eq $id })
        $finishes = @($records | Where-Object { $_.event -eq 'work.completed' -and $_.data.order -eq $id })
        if ($starts.Count -ne 1 -or $finishes.Count -ne 1 -or !$starts[0].data.instance_id -or
            $starts[0].data.instance_id -ne $finishes[0].data.instance_id) {
            throw "Missing or ambiguous dispatch/completion pair for $id"
        }
        $finishes[0].data
    })
    $receipt = @($records | Where-Object { $_.event -eq 'freight.delivered' })
    if ($receipt.Count -ne 1 -or $receipt[0].data.material -ne 'silica' -or $receipt[0].data.quantity -le 0) {
        throw 'Expected exactly one silica receipt from the signal buyer.'
    }
    [ordered]@{ resolution=$Resolution; version=$binary.VersionInfo.ProductVersion
        sha256=(Get-FileHash -LiteralPath $binary.FullName -Algorithm SHA256).Hash
        screenshots=@($screens.Name); activity=@($session.Name); jobs=$jobs; receipt=$receipt[0].data; result='passed' } |
        ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $profile 'result.json') -Encoding utf8
    Write-Output "PASS $Resolution window, five rendered screenshots, activity log and result.json"
} finally { $client.Dispose() }
