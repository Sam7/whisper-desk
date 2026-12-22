param(
    [Parameter(Mandatory=$true)][string]$Installer,
    [Parameter(Mandatory=$true)][string]$Version,
    [string]$ReportDirectory = "$PWD\artifacts\installer-smoke",
    [switch]$ExpectModelReuse
)
$ErrorActionPreference = 'Stop'
$expected = [IO.Path]::GetFullPath($Installer)
if ((Split-Path -Leaf $expected) -ne "WhisperDesk-$Version-Setup.exe") { throw 'Installer filename does not match the tag version.' }
$report = [ordered]@{version=$Version; installer=$expected; steps=@()}
New-Item -ItemType Directory -Path $ReportDirectory -Force | Out-Null
$setupLog = Join-Path $ReportDirectory 'setup.log'
$args = @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/CPU=1','/TASKS=clipath',"/LOG=$setupLog")
$setup = Start-Process -FilePath $expected -ArgumentList $args -WindowStyle Hidden -Wait -PassThru
if ($setup.ExitCode -ne 0) {
    $diagnostics = if (Test-Path -LiteralPath $setupLog) {
        (Get-Content -LiteralPath $setupLog -Tail 40) -join [Environment]::NewLine
    } else { 'No Inno Setup log was created.' }
    throw "Unattended installer exited with $($setup.ExitCode). Inno Setup log tail:`n$diagnostics"
}
$keyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{EF14A980-E239-414E-A6F4-ABAB4AF008F2}_is1'
$entry = Get-ItemProperty -LiteralPath $keyPath
if ($entry.DisplayName -ne 'WhisperDesk' -or $entry.DisplayVersion -ne $Version -or $entry.Publisher -ne 'DotSam') {
    throw "Apps & Features metadata mismatch: $($entry.DisplayName) $($entry.DisplayVersion) $($entry.Publisher)"
}
$app = Join-Path $env:LOCALAPPDATA 'Programs\WhisperDesk\WhisperDesk.exe'
$versionOutput = Join-Path $ReportDirectory 'app-version.stdout.txt'
$versionError = Join-Path $ReportDirectory 'app-version.stderr.txt'
$versionProcess = Start-Process -FilePath $app -ArgumentList @('--version') -Wait -PassThru `
    -RedirectStandardOutput $versionOutput -RedirectStandardError $versionError
$actualVersion = if (Test-Path -LiteralPath $versionOutput) {
    (Get-Content -LiteralPath $versionOutput -Raw).Trim()
} else { '' }
if ($versionProcess.ExitCode -ne 0 -or $actualVersion -ne "WhisperDesk $Version") {
    $versionErrorText = if (Test-Path -LiteralPath $versionError) { Get-Content -LiteralPath $versionError -Raw } else { '' }
    throw "Executable version mismatch (exit $($versionProcess.ExitCode)): '$actualVersion'. $versionErrorText"
}
$data = Join-Path $env:LOCALAPPDATA 'WhisperDesk'
if ($ExpectModelReuse) {
    $existing = Get-Content -LiteralPath (Join-Path $data 'setup-existing.json') -Raw | ConvertFrom-Json
    if (!$existing.model_ready -or (Select-String -LiteralPath $setupLog -SimpleMatch 'Downloading locked dependency:')) {
        throw 'Unattended setup did not reuse the verified model from the first install.'
    }
}
$verified = Get-Content (Join-Path $data 'setup-verification.json') -Raw | ConvertFrom-Json
if ($verified.exit_code -ne 0 -or $verified.device -ne 'cpu') { throw 'CPU setup did not complete actual local Whisper inference.' }
$report.steps += [ordered]@{stage='unattended install'; exit_code=$setup.ExitCode; display_name=$entry.DisplayName; display_version=$entry.DisplayVersion; publisher=$entry.Publisher; app_version=$actualVersion; backend=$verified.device; inference_ms=$verified.elapsed_ms}

$installDir = Split-Path $app
$cli = Join-Path $installDir 'WhisperDesk.com'
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if (($userPath -split ';') -notcontains $installDir) { throw 'Setup did not register the CLI in the user PATH.' }
$sourceName = "Disc 1 - $([char]0x8A9E)$([char]0x308A).mp3"
$source = Join-Path $ReportDirectory $sourceName
Copy-Item -LiteralPath "$PSScriptRoot\..\tests\data\jfk.mp3" -Destination $source
$results = Join-Path $ReportDirectory 'CLI results'
$savedPath = $env:Path
$savedOffline = $env:HF_HUB_OFFLINE
try {
    # Current PowerShell predates the registry write. Use the updated user PATH.
    $env:Path = "$userPath;$savedPath"
    $env:HF_HUB_OFFLINE = '1'
    if ((Get-Command whisperdesk).Source -ne $cli) { throw 'whisperdesk did not resolve to the console launcher.' }
    $cliVersion = whisperdesk --version
    if ($LASTEXITCODE -ne 0 -or $cliVersion -ne "WhisperDesk $Version") { throw 'Installed CLI version check failed.' }
    $cliError = Join-Path $ReportDirectory 'cli.stderr.txt'
    $transcribeArgs = @('transcribe', ('"{0}"' -f $source), '--output-format', 'all', '--output-dir', ('"{0}"' -f $results))
    $cliProcess = Start-Process -FilePath $cli -ArgumentList $transcribeArgs -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $ReportDirectory 'cli.stdout.txt') -RedirectStandardError $cliError
    $sampledInference = $false
    while (!$cliProcess.WaitForExit(200)) {
        $cliProcess.Refresh()
        try { $modules = $cliProcess.Modules } catch { if ($cliProcess.HasExited) { break } else { throw } }
        if ($modules | Where-Object ModuleName -Match '^(Qt6|PySide|Shiboken|libportaudio)') {
            throw 'The installed CLI loaded a Qt or microphone library.'
        }
        if ($modules | Where-Object ModuleName -Match '^ctranslate2') { $sampledInference = $true }
    }
    $cliProcess.WaitForExit()
    if ($cliProcess.ExitCode -ne 0) { throw "Installed CLI MP3 transcription failed. $(Get-Content -Raw -Encoding utf8 -LiteralPath $cliError)" }
    if (!$sampledInference) { throw 'Could not inspect the loaded modules during CLI inference.' }
} finally {
    $env:Path = $savedPath
    $env:HF_HUB_OFFLINE = $savedOffline
}
$stem = [IO.Path]::GetFileNameWithoutExtension($sourceName)
foreach ($extension in @('json','srt','vtt','tsv','txt')) {
    if (!(Test-Path -LiteralPath (Join-Path $results "$stem.$extension"))) { throw "Missing CLI output: $extension" }
}
$transcript = Get-Content -Encoding utf8 -LiteralPath (Join-Path $results "$stem.json") -Raw | ConvertFrom-Json
$fellow = $transcript.words | Where-Object { $_.word.Trim() -eq 'fellow' } | Select-Object -First 1
if ($transcript.schema_version -ne 1 -or $transcript.device -ne 'cpu' -or $transcript.language -ne 'en' -or
    $transcript.source -cne $sourceName -or $transcript.duration -lt 10.5 -or $transcript.duration -gt 11.5 -or
    $transcript.text -notmatch 'my fellow Americans' -or $transcript.text -notmatch 'ask what you can do for your country' -or
    $transcript.words.Count -lt 15 -or $transcript.words[0].start -gt 1.2 -or $transcript.words[-1].end -lt 8.5 -or
    !$fellow -or $fellow.start -lt 0.9 -or $fellow.end -gt 1.9 -or $fellow.end -le $fellow.start -or
    $fellow.probability -le 0 -or $fellow.probability -gt 1) {
    throw 'Installed CLI returned unexpected MP3 transcription or timings.'
}
$report.steps += [ordered]@{stage='installed CLI MP3'; backend=$transcript.device; language=$transcript.language; duration=$transcript.duration; words=$transcript.words.Count}

$uninstallLog = Join-Path $ReportDirectory 'uninstall.log'
$uninstaller = Join-Path (Split-Path $app) 'unins000.exe'
$remove = Start-Process -FilePath $uninstaller -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',"/LOG=$uninstallLog") -WindowStyle Hidden -Wait -PassThru
if ($remove.ExitCode -ne 0) { throw "Unattended uninstaller exited with $($remove.ExitCode). Inspect $uninstallLog" }
if ((Test-Path -LiteralPath $app) -or (Test-Path -LiteralPath $keyPath)) { throw 'Uninstall left application files or Apps & Features registration behind.' }
if ((Test-Path -LiteralPath $cli) -or (([Environment]::GetEnvironmentVariable('Path', 'User') -split ';') -contains $installDir)) {
    throw 'Uninstall left the CLI or its PATH entry behind.'
}
if (!(Test-Path (Join-Path $data 'models')) -or !(Test-Path (Join-Path $data 'setup-cache'))) { throw 'Uninstall did not retain model/cache data as designed.' }
$report.steps += [ordered]@{stage='unattended uninstall'; exit_code=$remove.ExitCode; retained_model_cache=$true}
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $ReportDirectory 'report.json') -Encoding utf8
Write-Output "Installer unattended install, CLI MP3 transcription, Apps & Features metadata and uninstall passed. Report: $ReportDirectory\report.json"
