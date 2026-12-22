$whisperDeskOwnerFile = Join-Path $PSScriptRoot 'install-owner.sid'
$whisperDeskUninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{EF14A980-E239-414E-A6F4-ABAB4AF008F2}_is1'

function Get-WhisperDeskInstallOwner {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    if ($sid -in @('S-1-5-18', 'S-1-5-19', 'S-1-5-20')) {
        throw 'WhisperDesk requires a named Windows user profile. Run Chocolatey as the account that will use WhisperDesk.'
    }
    if ((Test-Path -LiteralPath $whisperDeskOwnerFile) -and
        (Get-Content -LiteralPath $whisperDeskOwnerFile -Raw).Trim() -ne $sid) {
        throw 'Run Chocolatey as the same Windows account that installed WhisperDesk.'
    }
    return $sid
}
