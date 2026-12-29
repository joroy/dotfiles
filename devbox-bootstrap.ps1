#Requires -Version 5.1

[CmdletBinding()]
param(
    [Alias('as-admin')]
    [switch]$AsAdmin
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repo = 'https://github.com/joroy/dotfiles.git'
$sshRepo = 'git@github.com:joroy/dotfiles.git'
$minimumChezmoiVersion = '2.75.0' # Keep in sync with .chezmoiversion.
$portableToolsRoot = Join-Path $env:LOCALAPPDATA 'Programs\dotfiles'
$winGetChezmoiPath = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages\twpayne.chezmoi_Microsoft.Winget.Source_8wekyb3d8bbwe\chezmoi.exe'

function Invoke-Checked {
    param([string]$Executable, [string[]]$Arguments)
    Write-Verbose ('{0} {1}' -f $Executable, ($Arguments -join ' '))
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable $($Arguments -join ' ') a retourné le code $LASTEXITCODE."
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

function Add-UserToolPath {
    param([string]$Directory)
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $otherPaths = @($userPath -split ';' | Where-Object { $_ -and $_ -ne $Directory })
    $updatedPath = (@($Directory) + $otherPaths) -join ';'
    if ($updatedPath -ne $userPath) {
        [Environment]::SetEnvironmentVariable('Path', $updatedPath, 'User')
    }
    $env:Path = "$Directory;$env:Path"
    Update-ProcessPath
}

function Install-WinGetTool {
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
        '--scope', 'user', '--no-upgrade', '--silent', '--disable-interactivity'
        '--accept-package-agreements', '--accept-source-agreements'
    )
    & winget.exe @installArgs
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 0x8A150061) {
        throw "WinGet n'a pas pu installer $PackageId (code $LASTEXITCODE)."
    }
    Update-ProcessPath
    Get-Command $Executable -CommandType Application | Out-Null
}

function Install-PortableTool {
    param(
        [string]$Executable,
        [string]$Repository,
        [string]$ArchiveName,
        [hashtable]$Architectures,
        [string]$ReleaseTag
    )
    if (-not $ReleaseTag -and (Get-Command $Executable -CommandType Application -ErrorAction SilentlyContinue)) {
        return
    }

    $toolName = [IO.Path]::GetFileNameWithoutExtension($Executable)
    if ($ReleaseTag) {
        $toolName += "-$ReleaseTag"
    }
    $toolDirectory = Join-Path $portableToolsRoot $toolName
    $installedExecutable = Join-Path $toolDirectory $Executable
    if (-not (Test-Path -LiteralPath $installedExecutable -PathType Leaf)) {
        $architecture = $env:PROCESSOR_ARCHITEW6432
        if (-not $architecture) {
            $architecture = $env:PROCESSOR_ARCHITECTURE
        }
        if (-not $architecture -or -not $Architectures.ContainsKey($architecture)) {
            throw "Architecture Windows non prise en charge pour $Executable ($architecture)."
        }

        Write-Host "Installation de $Executable pour le compte courant"
        $ProgressPreference = 'SilentlyContinue'
        $releasePath = if ($ReleaseTag) { "tags/$ReleaseTag" } else { 'latest' }
        $release = Invoke-RestMethod -UseBasicParsing -Uri "https://api.github.com/repos/$Repository/releases/$releasePath"
        $name = $ArchiveName -f ($release.tag_name -replace '^v'), $Architectures[$architecture]
        $asset = $release.assets | Where-Object { $_.name -eq $name } | Select-Object -First 1
        if (-not $asset) {
            throw "Archive $name introuvable dans la publication de $Repository."
        }

        $staging = Join-Path $portableToolsRoot ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path $staging -Force | Out-Null
        try {
            $archive = Join-Path $staging $name
            Invoke-WebRequest -UseBasicParsing -Uri $asset.browser_download_url -OutFile $archive
            if ($asset.digest -and $asset.digest -ne "sha256:$((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash)") {
                throw "Somme SHA-256 invalide pour $name."
            }

            $expanded = Join-Path $staging 'expanded'
            Expand-Archive -LiteralPath $archive -DestinationPath $expanded
            $binary = Get-ChildItem -LiteralPath $expanded -Recurse -File -Filter $Executable | Select-Object -First 1
            if (-not $binary) {
                throw "Impossible de trouver $Executable dans $name."
            }

            try {
                [IO.Directory]::Move($binary.DirectoryName, $toolDirectory)
            } catch [IO.IOException] {
                if (-not (Test-Path -LiteralPath $installedExecutable -PathType Leaf)) {
                    throw
                }
            }
        } finally {
            Remove-Item -LiteralPath $staging -Recurse -Force
        }
    }

    Add-UserToolPath $toolDirectory
    Get-Command $Executable -CommandType Application | Out-Null
}

function Get-ChezmoiVersion {
    param([string]$Executable)
    try {
        $version = (Invoke-Checked $Executable @('--version')) -join ' '
    } catch {
        Write-Verbose "Impossible de vérifier '$Executable'. $($_.Exception.Message)"
        return
    }

    Write-Verbose $version
    if ($version -match '\bversion v?(\d+\.\d+\.\d+)(?:,|\s|$)') {
        return [version]$Matches[1]
    }
}

function Get-ChezmoiInstallations {
    $portablePaths = @(Get-ChildItem -LiteralPath $portableToolsRoot -Directory -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match '^chezmoi-v\d+\.\d+\.\d+$' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint)
    } | ForEach-Object { Join-Path $_.FullName 'chezmoi.exe' })
    $availablePaths = @($winGetChezmoiPath) + $portablePaths + @(Get-Command chezmoi.exe -CommandType Application -All -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
    foreach ($path in ($availablePaths | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $version = Get-ChezmoiVersion $path
            if ($version) {
                [pscustomobject]@{
                    Path = $path
                    Version = $version
                    WinGet = $path -eq $winGetChezmoiPath
                    Portable = $path -in $portablePaths
                }
            }
        }
    }
}

function Remove-OtherChezmoiInstallations {
    param($Selected, [object[]]$Installations)
    $removedDirectories = @()
    foreach ($installation in $Installations) {
        if ($installation.Path -eq $Selected.Path) {
            continue
        }
        try {
            if ($installation.Portable) {
                Write-Host "Suppression de la copie portable de chezmoi $($installation.Version)"
                Remove-Item -LiteralPath $installation.Path -Force
                $removedDirectories += Split-Path -Parent $installation.Path
            } elseif ($installation.WinGet) {
                Write-Host "Désinstallation de chezmoi $($installation.Version) pour le compte courant via WinGet"
                Invoke-Checked 'winget.exe' @('uninstall', '--id', 'twpayne.chezmoi', '--exact', '--source', 'winget', '--scope', 'user', '--version', $installation.Version.ToString(), '--silent', '--disable-interactivity', '--accept-source-agreements')
            }
        } catch {
            Write-Warning "Impossible de retirer '$($installation.Path)'. $($_.Exception.Message)"
        }
    }
    if ($removedDirectories) {
        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        $updatedPath = ($userPath -split ';' | Where-Object { $_ -notin $removedDirectories }) -join ';'
        if ($updatedPath -ne $userPath) {
            [Environment]::SetEnvironmentVariable('Path', $updatedPath, 'User')
        }
        $env:Path = ($env:Path -split ';' | Where-Object { $_ -notin $removedDirectories }) -join ';'
    }
}

function Enable-GitHubSsh {
    param([string]$Chezmoi)
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
        Write-Verbose 'Configuration SSH ignorée hors terminal interactif.'
        return
    }

    # A Go raw string survives Windows PowerShell 5.1 native argument passing.
    $workingTree = Invoke-Checked $Chezmoi @('execute-template', '{{ if and (hasKey . `headless`) (not (or .headless .ephemeral .live_ubuntu)) (eq .chezmoi.destDir .chezmoi.homeDir) }}{{ .chezmoi.workingTree }}{{ end }}')
    if (-not $workingTree) {
        Write-Verbose 'La configuration de ce poste ne prévoit pas la connexion SSH.'
        return
    }

    $ErrorActionPreference = 'Continue'
    $origin = & git.exe -C $workingTree remote get-url origin 2>$null
    if ($LASTEXITCODE -ne 0 -or $origin -notin @($repo, ($repo -replace '\.git$'))) {
        return
    }

    if (-not (Get-Command ssh-keygen.exe -CommandType Application -ErrorAction SilentlyContinue)) {
        $git = Get-Command git.exe -CommandType Application
        $gitRoot = Split-Path -Parent (Split-Path -Parent $git.Path)
        $env:Path += ';' + (Join-Path $gitRoot 'usr\bin')
    }

    & git.exe -C $workingTree -c 'core.sshCommand=ssh -o BatchMode=yes -o ConnectTimeout=5' ls-remote --exit-code $sshRepo HEAD 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        & gh.exe auth login --hostname github.com --web --git-protocol ssh
        if ($LASTEXITCODE -ne 0) {
            Write-Warning 'Connexion GitHub interrompue. Le dépôt utilise HTTPS.'
            return
        }
    }

    & git.exe -C $workingTree ls-remote --exit-code $sshRepo HEAD | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Invoke-Checked 'git.exe' @('-C', $workingTree, 'remote', 'set-url', 'origin', $sshRepo)
        Write-Host 'Dépôt de dotfiles configuré en SSH.'
    } else {
        Write-Warning 'Connexion SSH à GitHub indisponible. Le dépôt utilise HTTPS.'
    }
}

Write-Host 'Préparation des outils de déploiement'
Write-Verbose "Script $PSCommandPath"
$argumentMode = if ($PSNativeCommandArgumentPassing) { $PSNativeCommandArgumentPassing } else { 'Legacy' }
Write-Verbose "PowerShell $($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion), passage des arguments natifs $argumentMode."
Update-ProcessPath
Install-WinGetTool 'git.exe' 'Git.Git'
Install-PortableTool 'gh.exe' 'cli/cli' 'gh_{0}_windows_{1}.zip' @{ AMD64 = 'amd64'; ARM64 = 'arm64'; x86 = '386' }
Install-PortableTool 'pwsh.exe' 'PowerShell/PowerShell' 'PowerShell-{0}-win-{1}.zip' @{ AMD64 = 'x64'; ARM64 = 'arm64'; x86 = 'x86' }

$installations = @(Get-ChezmoiInstallations | Sort-Object -Property Version, WinGet, Portable -Descending)
$selected = $installations | Select-Object -First 1
if (-not $selected -or $selected.Version -lt [version]$minimumChezmoiVersion) {
    Write-Host "Sélection de chezmoi $minimumChezmoiVersion pour les modèles du dépôt"
    Install-PortableTool 'chezmoi.exe' 'twpayne/chezmoi' 'chezmoi_{0}_windows_{1}.zip' `
        @{ AMD64 = 'amd64'; ARM64 = 'arm64'; x86 = 'i386' } -ReleaseTag "v$minimumChezmoiVersion"
    $installations = @(Get-ChezmoiInstallations | Sort-Object -Property Version, WinGet, Portable -Descending)
    $selected = $installations | Select-Object -First 1
    if (-not $selected -or $selected.Version -lt [version]$minimumChezmoiVersion) {
        throw "Chezmoi $minimumChezmoiVersion ou plus récent est requis. Relance avec -Verbose pour voir les exécutables vérifiés."
    }
}

$chezmoi = $selected.Path
Write-Verbose "Exécutable chezmoi $($selected.Version) sélectionné '$chezmoi'."
if ($selected.Portable) {
    Add-UserToolPath (Split-Path -Parent $chezmoi)
}

Write-Host 'Inspection du dépôt local chezmoi'
$workingTree = Invoke-Checked $chezmoi @('execute-template', '{{ .chezmoi.workingTree }}')
$configFile = Invoke-Checked $chezmoi @('execute-template', '{{ .chezmoi.configFile }}')
if (-not $workingTree) {
    throw 'Chezmoi a retourné un chemin vide pour son dépôt local.'
}

$hasCheckout = Test-Path -LiteralPath (Join-Path $workingTree '.git')
$hasConfig = $configFile -and (Test-Path -LiteralPath $configFile -PathType Leaf)
Write-Verbose "Dépôt local '$workingTree' (.git présent $hasCheckout)."
Write-Verbose "Fichier de configuration '$configFile' (présent $hasConfig)."

# Older clones still have an unconditional keyboard script.
if ($hasCheckout -and -not $AsAdmin) {
    $sourceDir = Invoke-Checked $chezmoi @('execute-template', '{{ .chezmoi.sourceDir }}')
    $legacyKeyboardScript = Join-Path $sourceDir '.chezmoiscripts\windows\run_after_swap-caps-ctrl.ps1'
    if (Test-Path -LiteralPath $legacyKeyboardScript -PathType Leaf) {
        Write-Host 'Mise à jour du dépôt local pour rendre le remappage du clavier facultatif'
        Invoke-Checked 'git.exe' @('-C', $workingTree, 'pull', '--no-rebase', '--ff-only')
        if (Test-Path -LiteralPath $legacyKeyboardScript -PathType Leaf) {
            throw "Le clone contient encore l'ancien script de remappage qui demande une élévation. Mets le dépôt local à jour, puis relance le bootstrap."
        }
    }
}

$previousAsAdmin = $env:DOTFILES_AS_ADMIN
$env:DOTFILES_AS_ADMIN = if ($AsAdmin) { '1' } else { '0' }
try {
    if ($hasCheckout -and $hasConfig) {
        Write-Host 'Application des dotfiles depuis le dépôt local'
        Invoke-Checked $chezmoi @('apply')
    } elseif ($hasCheckout) {
        Write-Host 'Initialisation de chezmoi depuis le dépôt local'
        Invoke-Checked $chezmoi @('init', '--apply', '--promptDefaults')
    } else {
        Write-Host "Clonage et application du dépôt $repo"
        Invoke-Checked $chezmoi @('init', '--apply', '--promptDefaults', '--use-builtin-git=false', $repo)
    }
} finally {
    $env:DOTFILES_AS_ADMIN = $previousAsAdmin
}

Remove-OtherChezmoiInstallations $selected $installations
Enable-GitHubSsh $chezmoi
