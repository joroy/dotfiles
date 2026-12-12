#!/bin/bash
set -euo pipefail

nvm_dir=${NVM_DIR:-$HOME/.nvm}
if [[ -z ${NVM_DIR:-} && ! -d "$nvm_dir" ]]; then
    xdg_nvm_dir=${XDG_CONFIG_HOME:-$HOME/.config}/nvm
    if [[ -d "$xdg_nvm_dir" ]]; then
        nvm_dir=$xdg_nvm_dir
    elif command -v brew >/dev/null && brew_prefix=$(brew --prefix) &&
        [[ -s "${NVM_HOMEBREW:-$brew_prefix/opt/nvm}/nvm.sh" ]]; then
        exit 0
    fi
fi

if [[ -s "$nvm_dir/nvm.sh" ]]; then
    exit 0
fi

version=v0.42.0
mkdir -p -- "$nvm_dir"
staging_dir=$(mktemp -d "$nvm_dir/.install.XXXXXX")
trap 'rm -rf -- "$staging_dir"' EXIT

curl --fail --silent --show-error --location --output "$staging_dir/nvm.tar.gz" \
    "https://github.com/nvm-sh/nvm/archive/refs/tags/$version.tar.gz"
release_dir="nvm-${version#v}"
tar -xzf "$staging_dir/nvm.tar.gz" -C "$staging_dir" \
    "$release_dir/nvm.sh" "$release_dir/nvm-exec" "$release_dir/bash_completion"
chmod +x "$staging_dir/$release_dir/nvm-exec"
mv -- "$staging_dir/$release_dir/nvm-exec" "$staging_dir/$release_dir/bash_completion" "$nvm_dir/"
mv -- "$staging_dir/$release_dir/nvm.sh" "$nvm_dir/"
