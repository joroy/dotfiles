#!/bin/bash
set -euo pipefail

if ! command -v gsettings >/dev/null ||
    ! gsettings list-keys org.gnome.desktop.input-sources >/dev/null 2>&1; then
    exit 0
fi

python3 - <<'PY'
import ast
import subprocess

setting = ["org.gnome.desktop.input-sources", "xkb-options"]


def read_options():
    value = subprocess.check_output(["gsettings", "get", *setting], text=True).strip()
    return ast.literal_eval(value[4:] if value.startswith("@as ") else value)


conflicting_options = {
    "ctrl:aa_ctrl",
    "ctrl:ac_ctrl",
    "ctrl:lctrl_meta",
    "ctrl:nocaps",
    "ctrl:swap_lalt_lctl",
    "ctrl:swap_lalt_lctl_lwin",
    "ctrl:swap_lwin_lctl",
    "ctrl:swapcaps_and_switch_layout",
    "ctrl:swapcaps_hyper",
    "grp:lctrl_toggle",
    "grp:shift_caps_toggle",
}
conflicting_prefixes = ("caps:", "compose:caps", "compose:lctrl", "grp:caps_", "lv3:caps_", "lv5:caps_")
options = read_options()
updated = [
    option for option in options
    if option not in conflicting_options and not option.startswith(conflicting_prefixes)
]
if "ctrl:swapcaps" not in updated:
    updated.append("ctrl:swapcaps")

if updated != options:
    subprocess.run(["gsettings", "set", *setting, repr(updated)], check=True)
    if read_options() != updated:
        raise SystemExit("Impossible de confirmer la permutation dans GNOME.")
PY
