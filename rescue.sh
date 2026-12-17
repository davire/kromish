#!/usr/bin/env bash
# Replaces the Kromish shelf with the standard KDE panel, e.g. when a Plasma update breaks it.
# The desktop, wallpapers, and Kromish settings are preserved.
#
#   ./rescue.sh            switch to standard KDE panel
#   ./rescue.sh --restore  restore the Kromish shelf as it was
#
# Plasma completely unresponsive? This script also works from a terminal (Ctrl+Alt+T) or KRunner.
set -euo pipefail

CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/plasma-org.kde.plasma.desktop-appletsrc"
SAVED="${XDG_STATE_HOME:-$HOME/.local/state}/kromish/rescue-appletsrc"

# Plasma rewrites its configuration on exit, so it must be stopped while editing it.
by_systemd() { [ -z "${KROMISH_TEST:-}" ] && systemctl --user cat plasma-plasmashell >/dev/null 2>&1; }

stop_shell() {
    if by_systemd; then
        systemctl --user stop plasma-plasmashell
    else
        kquitapp6 plasmashell >/dev/null 2>&1 || true
        sleep 2
    fi
}

start_shell() {
    if by_systemd; then
        systemctl --user reset-failed plasma-plasmashell 2>/dev/null || true
        systemctl --user start plasma-plasmashell
    else
        setsid plasmashell --no-respawn >/dev/null 2>&1 &
    fi
}

ask_shell() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }

has_kromish() { grep -q '^plugin=org\.kromish\.' "$CONFIG"; }

if [ "${1:-}" = "--restore" ]; then
    [ -e "$SAVED" ] || { echo "No saved Kromish shelf found."; exit 1; }
    stop_shell
    cp "$CONFIG" "$SAVED.standard-panel"
    mv "$SAVED" "$CONFIG"
    start_shell
    echo "The Kromish shelf is back."
    exit 0
elif [ $# -gt 0 ]; then
    echo "Usage: $0 [--restore]" >&2
    exit 2
fi

has_kromish || { echo "Kromish shelf is not in use: nothing to do."; exit 0; }

mkdir -p "$(dirname "$SAVED")"
stop_shell
trap start_shell EXIT # never leave the desktop without Plasma
cp "$CONFIG" "$SAVED"

# Remove panels that contain a Kromish widget, and nothing else
python3 - "$CONFIG" <<'EOF'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
groups = re.split(r"(?m)^(?=\[)", path.read_text(encoding="utf-8"))
kromish = {
    re.match(r"\[Containments\]\[(\d+)\]\[Applets\]", group).group(1)
    for group in groups
    if re.match(r"\[Containments\]\[\d+\]\[Applets\]", group) and re.search(r"(?m)^plugin=org\.kromish\.", group)
}
kept = [g for g in groups if not ((m := re.match(r"\[Containments\]\[(\d+)\]", g)) and m.group(1) in kromish)]
path.write_text("".join(kept), encoding="utf-8")
EOF

trap - EXIT
start_shell

# Plasma takes a few seconds to respond
for _ in $(seq 30); do
    sleep 1
    if ask_shell 'loadTemplate("org.kde.plasma.desktop.defaultPanel")' >/dev/null 2>&1; then
        echo "The standard KDE panel is in place."
        echo "To return to Kromish once fixed: $0 --restore"
        exit 0
    fi
done
echo "Plasma is not responding. The Kromish shelf has been removed; add a panel by right-clicking the desktop." >&2
exit 1
