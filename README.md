# dotfiles

## Installation

### Ubuntu

```bash
wget -O devbox-bootstrap https://raw.githubusercontent.com/joroy/dotfiles/main/devbox-bootstrap &&
bash ./devbox-bootstrap
```

### macOS

```bash
curl -fsSL https://raw.githubusercontent.com/joroy/dotfiles/main/devbox-bootstrap -o devbox-bootstrap &&
bash ./devbox-bootstrap
```

### Windows

```powershell
Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/joroy/dotfiles/main/devbox-bootstrap.ps1 -OutFile .\devbox-bootstrap.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\devbox-bootstrap.ps1
```

## Clavier macOS · autoriser Karabiner

```bash
open -a "Karabiner-Elements"
```

## VS Code · Git Bash sous Windows

### Sauvegarder

```bash
cd "$(chezmoi execute-template '{{ .chezmoi.workingTree }}')"
./save_actual_vscode
git diff -- vscode/
```

### Appliquer

```bash
cd "$(chezmoi execute-template '{{ .chezmoi.workingTree }}')"
./apply_vscode_profile
```

## GitHub · connexion pour pousser

```bash
gh auth login --web --git-protocol https
gh auth setup-git
```
