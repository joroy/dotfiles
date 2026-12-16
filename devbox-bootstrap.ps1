#Requires -Version 5.1

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repo = 'https://github.com/joroy/dotfiles.git'
$sshRepo = 'git@github.com:joroy/dotfiles.git'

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
        [hashtable]$Architectures
    )
    if (Get-Command $Executable -CommandType Application -ErrorAction SilentlyContinue) {
        return
    }

    $toolRoot = Join-Path $env:LOCALAPPDATA 'Programs\dotfiles'
    $toolDirectory = Join-Path $toolRoot ([IO.Path]::GetFileNameWithoutExtension($Executable))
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
        $release = Invoke-RestMethod -UseBasicParsing -Uri "https://api.github.com/repos/$Repository/releases/latest"
        $name = $ArchiveName -f ($release.tag_name -replace '^v'), $Architectures[$architecture]
        $asset = $release.assets | Where-Object { $_.name -eq $name } | Select-Object -First 1
        if (-not $asset) {
            throw "Archive $name introuvable dans la publication de $Repository."
        }

        $staging = Join-Path $toolRoot ([guid]::NewGuid().ToString())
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

    $userPath = @([Environment]::GetEnvironmentVariable('Path', 'User') -split ';' | Where-Object { $_ })
    if ($toolDirectory -notin $userPath) {
        [Environment]::SetEnvironmentVariable('Path', (($userPath + $toolDirectory) -join ';'), 'User')
    }
    Update-ProcessPath
    Get-Command $Executable -CommandType Application | Out-Null
}

function Enable-GitHubSsh {
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
        return
    }

    $workingTree = & chezmoi.exe execute-template '{{ if and (hasKey . "headless") (not (or .headless .ephemeral .live_ubuntu)) (eq .chezmoi.destDir .chezmoi.homeDir) }}{{ .chezmoi.workingTree }}{{ end }}'
    if ($LASTEXITCODE -ne 0) {
        throw "Chezmoi n'a pas pu lire les réglages du poste (code $LASTEXITCODE)."
    }
    if (-not $workingTree) {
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
Update-ProcessPath
Install-WinGetTool 'git.exe' 'Git.Git'
Install-PortableTool 'gh.exe' 'cli/cli' 'gh_{0}_windows_{1}.zip' @{ AMD64 = 'amd64'; ARM64 = 'arm64'; x86 = '386' }
Install-PortableTool 'pwsh.exe' 'PowerShell/PowerShell' 'PowerShell-{0}-win-{1}.zip' @{ AMD64 = 'x64'; ARM64 = 'arm64'; x86 = 'x86' }
Install-WinGetTool 'chezmoi.exe' 'twpayne.chezmoi'

$checkout = & chezmoi.exe execute-template '{{ if stat (joinPath .chezmoi.workingTree ".git") }}{{ if and .chezmoi.configFile (stat .chezmoi.configFile) }}apply{{ else }}init{{ end }}{{ end }}'
if ($LASTEXITCODE -ne 0) {
    throw "Chezmoi n'a pas pu inspecter sa source locale (code $LASTEXITCODE)."
}
if ($checkout -eq 'apply') {
    Invoke-Checked 'chezmoi.exe' @('apply')
} elseif ($checkout -eq 'init') {
    Invoke-Checked 'chezmoi.exe' @('init', '--apply', '--promptDefaults')
} else {
    Invoke-Checked 'chezmoi.exe' @('init', '--apply', '--promptDefaults', '--use-builtin-git=false', $repo)
}

Enable-GitHubSsh
