#!/bin/bash
set -euo pipefail

if command -v karabiner_cli >/dev/null || [[ -d '/Applications/Karabiner-Elements.app' ]]; then
    exit 0
fi

brew install --cask karabiner-elements
