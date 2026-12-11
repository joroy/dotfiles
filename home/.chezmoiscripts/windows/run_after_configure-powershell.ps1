$ErrorActionPreference = 'Stop'

$profilePath = $PROFILE.CurrentUserAllHosts
if (-not (Test-Path -LiteralPath $profilePath)) {
    [System.IO.Directory]::CreateDirectory((Split-Path -Parent $profilePath)) | Out-Null
    New-Item -Path $profilePath -ItemType File -Value '. "$HOME/.config/powershell/profile.ps1"' | Out-Null
}
