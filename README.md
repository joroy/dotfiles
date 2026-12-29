# dotfiles

## Ubuntu

```bash
wget -O devbox-bootstrap https://raw.githubusercontent.com/joroy/dotfiles/main/devbox-bootstrap &&
bash ./devbox-bootstrap
```

## macOS

```bash
curl -fsSL https://raw.githubusercontent.com/joroy/dotfiles/main/devbox-bootstrap -o devbox-bootstrap &&
bash ./devbox-bootstrap
```

### Clavier · autoriser Karabiner

```bash
open -a "Karabiner-Elements"
```

## Windows

```powershell
Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/joroy/dotfiles/main/devbox-bootstrap.ps1 -OutFile .\devbox-bootstrap.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\devbox-bootstrap.ps1
```

### Clavier · permuter Verr. Maj et Ctrl gauche

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\devbox-bootstrap.ps1 -as-admin
```

## VS Code

### Sauvegarder

Sous Windows, exécute ces commandes dans Git Bash.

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

## GitHub

```bash
gh auth login --web --git-protocol https
gh auth setup-git
```
