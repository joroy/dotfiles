#Requires -Version 5.1

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repo = 'https://github.com/joroy/dotfiles.git'

function Invoke-Checked {
    param([string]$Executable, [string[]]$Arguments)
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable a retourné le code $LASTEXITCODE."
    }
}

function Update-ProcessPath {
    $paths = @(
        $env:Path
        [Environment]::GetEnvironmentVariable('Path', 'Machine')
        [Environment]::GetEnvironmentVariable('Path', 'User')
        "$env:LOCALAPPDATA\Microsoft\WindowsApps"
        "$env:LOCALAPPDATA\Microsoft\WinGet\Links"
    )
    $env:Path = (($paths -join ';') -split ';' | Where-Object { $_ } | Select-Object -Unique) -join ';'
}

function Install-Tool {
    param([string]$Executable, [string]$PackageId)
    if (Get-Command $Executable -CommandType Application -ErrorAction SilentlyContinue) {
        return
    }

    if (-not (Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue)) {
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe
        Update-ProcessPath
    }

    $installArgs = @(
        'install', '--id', $PackageId, '--exact', '--source', 'winget'
        '--no-upgrade', '--silent', '--disable-interactivity'
        '--accept-package-agreements', '--accept-source-agreements'
    )
    & winget.exe @installArgs
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 0x8A150061) {
        throw "WinGet n'a pas pu installer $PackageId (code $LASTEXITCODE)."
    }
    Update-ProcessPath
    Get-Command $Executable -CommandType Application | Out-Null
}

Write-Host 'Préparation des outils de déploiement'
Update-ProcessPath
Install-Tool 'git.exe' 'Git.Git'
Install-Tool 'gh.exe' 'GitHub.cli'
Install-Tool 'pwsh.exe' 'Microsoft.PowerShell'
Install-Tool 'chezmoi.exe' 'twpayne.chezmoi'

$checkout = & chezmoi.exe execute-template '{{ if stat (joinPath .chezmoi.workingTree ".git") }}{{ if and .chezmoi.configFile (stat .chezmoi.configFile) }}apply{{ else }}init{{ end }}{{ end }}'
if ($LASTEXITCODE -ne 0) {
    throw "Chezmoi n'a pas pu inspecter sa source locale (code $LASTEXITCODE)."
}
if ($checkout -eq 'apply') {
    Invoke-Checked 'chezmoi.exe' @('apply')
    return
}
if ($checkout -eq 'init') {
    Invoke-Checked 'chezmoi.exe' @('init', '--apply', '--promptDefaults')
    return
}

Invoke-Checked 'chezmoi.exe' @('init', '--apply', '--promptDefaults', '--use-builtin-git=false', $repo)
