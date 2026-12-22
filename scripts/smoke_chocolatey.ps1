param(
    [Parameter(Mandatory=$true)][string]$Package,
    [Parameter(Mandatory=$true)][string]$Version,
    [string]$Installer,
    [string]$ReportDirectory = "$PWD\artifacts\chocolatey-smoke",
    [ValidateSet('cpu','cuda')][string]$ExpectedDevice,
    [switch]$Upgrade,
    [switch]$ExpectUnsupported
)
$ErrorActionPreference = 'Stop'
$Package = (Resolve-Path -LiteralPath $Package).Path
if ((Split-Path -Leaf $Package) -ne "whisperdesk.$Version.nupkg") { throw 'Chocolatey package filename/version mismatch.' }
$ReportDirectory = [IO.Path]::GetFullPath($ReportDirectory)
New-Item -ItemType Directory -Path $ReportDirectory -Force | Out-Null
$source = Split-Path -Parent $Package
$cache = Join-Path $ReportDirectory 'download-cache'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{EF14A980-E239-414E-A6F4-ABAB4AF008F2}_is1'
if ($Installer) {
    # Chocolatey uses the original URL filename when available and its default name
    # when the asset has not been uploaded. The normal checksum guard verifies either.
    $download = Join-Path $cache "whisperdesk\$Version"
    New-Item -ItemType Directory -Path $download -Force | Out-Null
    foreach ($filename in @("WhisperDesk-$Version-Setup.exe", 'whisperdeskInstall.exe')) {
        Copy-Item -LiteralPath $Installer -Destination (Join-Path $download $filename) -Force
    }
}

function Invoke-PackageCommand([string]$Action, [string[]]$ExtraArgs) {
    $stdout = Join-Path $ReportDirectory "$Action.stdout.log"
    $stderr = Join-Path $ReportDirectory "$Action.stderr.log"
    $arguments = @($Action, 'whisperdesk', '--version', $Version, '--yes', '--no-progress',
        ('--cache-location="{0}"' -f $cache)) + $ExtraArgs
    $process = Start-Process -FilePath 'choco.exe' -ArgumentList $arguments -WindowStyle Hidden -Wait -PassThru `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    if ($process.ExitCode -ne 0 -and !$ExpectUnsupported) {
        Get-Content -LiteralPath $stdout,$stderr -Tail 60 | Write-Host
        throw "Chocolatey $Action failed with exit code $($process.ExitCode). Logs: $ReportDirectory"
    }
    return $process.ExitCode
}

$action = if ($Upgrade) { 'upgrade' } else { 'install' }
$exitCode = Invoke-PackageCommand $action @('--source', ('"{0}"' -f $source))
if ($ExpectUnsupported) {
    $log = Get-Content -LiteralPath (Join-Path $ReportDirectory "$action.stdout.log") -Raw
    if ($exitCode -eq 0 -or $log -notmatch 'requires Windows 11 x64 \(build 22000 or later\)' -or
        (Test-Path -LiteralPath $key)) {
        throw "Expected the unsupported-OS failure before any install. Logs: $ReportDirectory"
    }
    Write-Output "Chocolatey rejected the unsupported OS with exit code $exitCode."
    return
}

$entry = Get-ItemProperty -LiteralPath $key
if ($entry.DisplayName -ne 'WhisperDesk' -or $entry.DisplayVersion -ne $Version -or $entry.Publisher -ne 'DotSam') {
    throw 'Chocolatey install Apps & Features metadata mismatch.'
}
$app = Join-Path $entry.InstallLocation 'WhisperDesk.exe'
$cli = Join-Path $entry.InstallLocation 'WhisperDesk.com'
$data = Join-Path $env:LOCALAPPDATA 'WhisperDesk'
$verified = Get-Content -LiteralPath (Join-Path $data 'setup-verification.json') -Raw | ConvertFrom-Json
if ($verified.exit_code -ne 0 -or ($ExpectedDevice -and $verified.device -ne $ExpectedDevice)) {
    throw 'Chocolatey setup did not verify actual inference on the expected backend.'
}
$savedOffline = $env:HF_HUB_OFFLINE
try {
    $env:HF_HUB_OFFLINE = '1'
    & $cli transcribe "$PSScriptRoot\..\tests\data\jfk.mp3" --output-dir $ReportDirectory
    if ($LASTEXITCODE -ne 0) { throw 'Chocolatey-installed CLI could not transcribe the known MP3.' }
} finally {
    $env:HF_HUB_OFFLINE = $savedOffline
}
$transcript = Get-Content -LiteralPath (Join-Path $ReportDirectory 'jfk.json') -Encoding utf8 -Raw | ConvertFrom-Json
if ($transcript.device -ne $verified.device -or $transcript.text -notmatch 'my fellow Americans') {
    throw 'Unexpected transcript or inference backend from Chocolatey-installed CLI.'
}
Invoke-PackageCommand 'uninstall' @() | Out-Null
if ((Test-Path -LiteralPath $app) -or (Test-Path -LiteralPath $cli) -or (Test-Path -LiteralPath $key)) {
    throw 'Chocolatey uninstall left application files or registration behind.'
}
if (!(Test-Path -LiteralPath (Join-Path $data 'models')) -or !(Test-Path -LiteralPath (Join-Path $data 'setup-cache'))) {
    throw 'Chocolatey uninstall did not retain the model and cache.'
}
Write-Output "Generated Chocolatey package passed $action, $($transcript.device) MP3 transcription, and uninstall. Logs: $ReportDirectory"
