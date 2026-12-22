$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\whisperdesk-package.ps1"
Get-WhisperDeskInstallOwner | Out-Null
if (!(Test-Path -LiteralPath $whisperDeskUninstallKey)) {
    Write-Host 'WhisperDesk is already removed from this Windows user profile.'
    return
}
$entry = Get-ItemProperty -LiteralPath $whisperDeskUninstallKey
$uninstaller = $entry.UninstallString.Trim('"')
if ((Split-Path -Leaf $uninstaller) -notmatch '^unins[0-9]{3}\.exe$' -or
    (Split-Path -Parent $uninstaller) -ne $entry.InstallLocation.TrimEnd('\') -or
    !(Test-Path -LiteralPath $uninstaller -PathType Leaf)) {
    throw 'WhisperDesk uninstall registration is incomplete. Run the WhisperDesk installer again to repair it.'
}
$log = Join-Path $env:TEMP 'WhisperDesk-Uninstall.log'
$arguments = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG="{0}"' -f $log
$process = Start-Process -FilePath $uninstaller -ArgumentList $arguments -WindowStyle Hidden -Wait -PassThru
if ($process.ExitCode -ne 0 -or (Test-Path -LiteralPath $whisperDeskUninstallKey)) {
    throw "WhisperDesk uninstall did not complete (exit $($process.ExitCode)). See $log."
}
