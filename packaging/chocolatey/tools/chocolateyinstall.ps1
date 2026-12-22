$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\whisperdesk-package.ps1"
$owner = Get-WhisperDeskInstallOwner
$windows = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$build = [int]$windows.CurrentBuildNumber
$architecture = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
if ($build -lt 22000 -or $architecture -ne 'AMD64') {
    throw "WhisperDesk requires Windows 11 x64 (build 22000 or later). Detected Windows build $build ($architecture)."
}
$setupLog = Join-Path $env:TEMP 'WhisperDesk-Setup.log'
Write-Host "WhisperDesk installs for the current Windows account. Setup log: $setupLog"
$packageArgs = @{
    PackageName = 'whisperdesk'
    FileType = 'exe'
    SilentArgs = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /LOG="{0}"' -f $setupLog
    Url64bit = '__INSTALLER_URL__'
    Checksum64 = '__INSTALLER_SHA256__'
    ChecksumType64 = 'sha256'
    ValidExitCodes = @(0)
}
try {
    Install-ChocolateyPackage @packageArgs
} catch {
    if (Test-Path -LiteralPath $setupLog) { Get-Content -LiteralPath $setupLog -Tail 40 | Write-Host }
    throw
}
Set-Content -LiteralPath $whisperDeskOwnerFile -Value $owner -Encoding ascii
