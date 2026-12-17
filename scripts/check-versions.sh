#!/usr/bin/env bash
# Warns when Plasma or Qt has changed since the last time all the tests passed. Run at login.
#
#   check-versions.sh            compare, and offer to run the tests if something has changed
#   check-versions.sh --record   remember the current versions as working (done by tests/run.sh)
#
# A window rather than a notification: Kromish shows the notifications, and it may be what is broken.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TESTED="${XDG_STATE_HOME:-$HOME/.local/state}/kromish/tested-versions"

current() {
    echo "Plasma $(plasmashell --version | awk '{print $2}')"
    echo "Qt $(/usr/lib/qt6/bin/qtpaths --qt-version)"
}

if [ "${1:-}" = "--record" ]; then
    mkdir -p "$(dirname "$TESTED")"
    current > "$TESTED"
    exit 0
fi

# Never tested on this computer: nothing to compare with
[ -e "$TESTED" ] || exit 0
now="$(current)"
[ "$now" != "$(cat "$TESTED")" ] || exit 0

# diff reports a difference as an error
changes="$({ diff <(cat "$TESTED") <(echo "$now") || true; } | awk '
    /^</ { old[$2] = $3 }
    /^>/ { printf "%s : %s → %s\n", $2, old[$2], $3 }')"

if kdialog --title "Kromish" --yes-label "Tester maintenant" --no-label "Plus tard" --yesno \
    "KDE a été mis à jour depuis les derniers tests de Kromish.

$changes

Les tests durent quelques minutes et ne touchent pas à ton bureau. Ils diront ce qu'il faut réparer.

Si la barre est inutilisable : $REPO/secours.sh"; then
    exec konsole --hold -e "$REPO/tests/run.sh"
fi
