#!/usr/bin/env bash
# Safety net: the standard panel replaces a broken Kromish, Kromish comes back, and a change of
# version is noticed.
set -u
source "$KROMISH_TESTS/lib/shell.sh"
export KROMISH_TEST=1 # the scripts must not look for the systemd service of the real session

CONFIG="$XDG_CONFIG_HOME/plasma-org.kde.plasma.desktop-appletsrc"
uses() { grep -q "^plugin=$1" "$CONFIG"; }

# --- Rescue, from a status area and a task bar that no longer load
start_shell
shot kromish
check "The test starts with the Kromish shelf" uses org.kromish.statusarea
before="$(grep -c '^plugin=org.kde.plasma.folder\|^plugin=org.kde.desktopcontainment' "$CONFIG")"
kquitapp6 plasmashell >/dev/null 2>&1
sleep 2
for widget in statusarea tasks; do
    sed -i '1i import org.kde.plasma.private.gone' "$XDG_DATA_HOME/plasma/plasmoids/org.kromish.$widget/contents/ui/main.qml"
done
start_shell
shot broken

"$KROMISH_REPO/secours.sh" > "$KROMISH_OUT/rescue.log" 2>&1
check "The rescue script succeeds" test $? = 0
sleep 6
shot rescued
check "The standard panel is there" uses org.kde.plasma.icontasks
check "Kromish is no longer used" eval '! uses org.kromish'
check "The desktops are kept" test "$(grep -c '^plugin=org.kde.plasma.folder\|^plugin=org.kde.desktopcontainment' "$CONFIG")" = "$before"
check "A second run changes nothing" eval '"$KROMISH_REPO/secours.sh" | grep -q "rien à faire"'

# --- And back, once repaired
cp -r "$KROMISH_REPO"/plasma/plasmoids/* "$XDG_DATA_HOME/plasma/plasmoids/"
"$KROMISH_REPO/secours.sh" --retour >> "$KROMISH_OUT/rescue.log" 2>&1
check "The way back succeeds" test $? = 0
sleep 9
shot back
check "The Kromish shelf is back" eval 'uses org.kromish.statusarea && ! uses org.kde.plasma.icontasks'

# --- Change of version, with a fake Plasma and a fake dialog
mkdir "$KROMISH_SESSION/bin"
printf '#!/bin/sh\necho "plasmashell $(cat %s/version)"\n' "$KROMISH_SESSION" > "$KROMISH_SESSION/bin/plasmashell"
printf '#!/bin/sh\necho "$@" >> %s/dialogs\nexit 1\n' "$KROMISH_SESSION" > "$KROMISH_SESSION/bin/kdialog"
chmod +x "$KROMISH_SESSION"/bin/*
versions() { PATH="$KROMISH_SESSION/bin:$PATH" "$KROMISH_REPO/scripts/check-versions.sh" "$@"; }
asked() { [ -s "$KROMISH_SESSION/dialogs" ]; }

echo 6.8.4 > "$KROMISH_SESSION/version"
versions
check "Nothing is asked before the first tests" eval '! asked'
versions --record
versions
check "Nothing is asked when nothing has changed" eval '! asked'
echo 6.9.0 > "$KROMISH_SESSION/version"
versions
check "A new version of Plasma is noticed, and named" grep -q "Plasma : 6.8.4 → 6.9.0" "$KROMISH_SESSION/dialogs"
rm "$KROMISH_SESSION/dialogs"
versions
check "It is asked again until the tests pass" asked
rm "$KROMISH_SESSION/dialogs"
versions --record
versions
check "Nothing more is asked afterwards" eval '! asked'

echo "DONE"
