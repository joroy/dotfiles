#!/bin/bash
set -euo pipefail

if command -v code >/dev/null || [[ -x '/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code' ]]; then
    exit 0
fi

brew install --cask visual-studio-code
