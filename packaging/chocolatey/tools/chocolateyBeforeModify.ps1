$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\whisperdesk-package.ps1"
Get-WhisperDeskInstallOwner | Out-Null
