#!/usr/bin/env bash
# Remplace la barre Kromish par le panneau standard de KDE, par exemple quand une mise à jour de
# Plasma l'a cassée. Le bureau, les fonds d'écran et les réglages de Kromish sont conservés.
#
#   ./secours.sh            panneau standard
#   ./secours.sh --retour   remet la barre Kromish telle qu'elle était
#
# Plasma ne répond plus du tout ? Ce script marche aussi depuis un terminal (Ctrl+Alt+T) ou KRunner.
set -euo pipefail

CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/plasma-org.kde.plasma.desktop-appletsrc"
SAVED="${XDG_STATE_HOME:-$HOME/.local/state}/kromish/secours-appletsrc"

# Plasma réécrit sa configuration en s'arrêtant : il doit être arrêté pendant qu'on la modifie.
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

if [ "${1:-}" = "--retour" ]; then
    [ -e "$SAVED" ] || { echo "Aucune barre Kromish mise de côté."; exit 1; }
    stop_shell
    cp "$CONFIG" "$SAVED.panneau-standard"
    mv "$SAVED" "$CONFIG"
    start_shell
    echo "La barre Kromish est de retour."
    exit 0
elif [ $# -gt 0 ]; then
    echo "Usage : $0 [--retour]" >&2
    exit 2
fi

has_kromish || { echo "La barre Kromish n'est pas utilisée : rien à faire."; exit 0; }

mkdir -p "$(dirname "$SAVED")"
stop_shell
trap start_shell EXIT # quoi qu'il arrive, ne jamais laisser le bureau sans Plasma
cp "$CONFIG" "$SAVED"

# Retire les panneaux qui contiennent un widget Kromish, et rien d'autre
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

# Plasma met quelques secondes à répondre
for _ in $(seq 30); do
    sleep 1
    if ask_shell 'loadTemplate("org.kde.plasma.desktop.defaultPanel")' >/dev/null 2>&1; then
        echo "Le panneau standard de KDE est en place."
        echo "Pour revenir à Kromish une fois réparé : $0 --retour"
        exit 0
    fi
done
echo "Plasma ne répond pas. La barre Kromish est retirée ; ajoute un panneau par un clic droit sur le bureau." >&2
exit 1
