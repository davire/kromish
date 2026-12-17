#!/usr/bin/env bash
# End-to-end test: a real plasmashell with the Kromish layout, driven by key presses and clicks.
set -u

PLASMA="$XDG_DATA_HOME/plasma"
mkdir -p "$PLASMA" "$XDG_DATA_HOME"/{applications,color-schemes,icons}
cp -r "$KROMISH_REPO"/plasma/{plasmoids,desktoptheme,look-and-feel} "$PLASMA/"
cp "$KROMISH_REPO"/color-schemes/* "$XDG_DATA_HOME/color-schemes/"
cp -r "$KROMISH_REPO/icons/Kromish-Icons" "$XDG_DATA_HOME/icons/"
# Sorted first, so always in the first cell of the launcher whatever is installed
cp "$KROMISH_TESTS/shell/aaa-kromish-test.desktop" "$XDG_DATA_HOME/applications/"
kwriteconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage org.kromish.light
kwriteconfig6 --file kdeglobals --group General --key ColorScheme KromishLight
kwriteconfig6 --file kdeglobals --group Icons --key Theme Kromish-Icons
kwriteconfig6 --file plasmarc --group Theme --key name Kromish-Light
kbuildsycoca6 --noincremental >/dev/null 2>&1

plasmashell --no-respawn > "$KROMISH_OUT/plasmashell.log" 2>&1 &
sleep 9

input() { python3 "$KROMISH_TESTS/lib/fakeinput.py" "$@"; }
shot() { spectacle -b -n -f -o "$KROMISH_OUT/$1.png" >/dev/null 2>&1; sleep 0.6; }
clipboard() { timeout 2 wl-paste -n; }
pinned() { grep '^launchers=' "$XDG_CONFIG_HOME/plasma-org.kde.plasma.desktop-appletsrc" | grep -q aaa-kromish-test; }
check() { # label, command...
    local label="$1"; shift
    if "$@"; then echo "PASS $label"; else echo "FAIL $label"; fi
}
clipboard_is() { local got; got="$(clipboard)"; [ "$got" = "$1" ] || { echo "  clipboard: '$got', expected '$1'"; false; }; }

META_V=key:125+47 UP=key:103 DOWN=key:108 LEFT=key:105 RIGHT=key:106 ENTER=key:28

# --- Clipboard from the keyboard
for text in un deux trois; do wl-copy "$text"; sleep 0.6; done
input $META_V sleep:1 $DOWN sleep:0.2 $ENTER sleep:0.8
check "Meta+V, Down, Enter copies the second entry" clipboard_is deux

input $META_V sleep:1 $RIGHT sleep:0.5
shot clipboard_no_favorites
input $LEFT sleep:0.5 $DOWN sleep:0.2 $ENTER sleep:0.8
check "Left comes back from an empty favourites list" clipboard_is trois

# History is now: trois, deux, un. Star the last one, then pick it from the favourites.
input $META_V sleep:1 move:1514,640 click sleep:0.4 $RIGHT sleep:0.5
shot clipboard_favorites
input $ENTER sleep:0.8
check "Right, Enter copies the favourite" clipboard_is un

input $META_V sleep:1 $LEFT sleep:0.5 $DOWN sleep:0.2 $ENTER sleep:0.8
check "Left, Down, Enter copies from the history again" clipboard_is trois

# --- Pinning from the launcher
input move:40,868 click sleep:1.5 move:90,320 rclick sleep:0.8
shot launcher_menu
input move:185,410 click sleep:3
check "The launcher menu pins an app" pinned
input move:90,320 rclick sleep:0.8
shot launcher_menu_pinned
input move:185,410 click sleep:3
check "The launcher menu unpins it" eval '! pinned'

check "No QML error in the shell" eval '! grep -E "org\.kromish.*(TypeError|ReferenceError|is not|Cannot)" "$KROMISH_OUT/plasmashell.log"'

echo "DONE"
