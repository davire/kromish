#!/usr/bin/env bash
# install.sh then uninstall.sh, in a home folder of the test session: everything installed must go,
# the desktop must keep a working panel, and nothing outside the session may be touched.
set -u
export HOME="$KROMISH_SESSION/home" KROMISH_TEST=1
export KROMISH_QML_DIR="$HOME/.local/lib/qml" QML_IMPORT_PATH="$HOME/.local/lib/qml"
mkdir -p "$HOME"
source "$KROMISH_TESTS/lib/shell.sh"
CONFIG="$XDG_CONFIG_HOME"

installed() { # every file and folder of Kromish, wherever it went
    find "$HOME" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" -xdev \( -iname '*kromish*' -o -path '*/org/kromish' \) \
        -not -path "$XDG_CONFIG_HOME/plasma-org.kde.plasma.desktop-appletsrc*" -not -name kglobalshortcutsrc 2>/dev/null | sort
}

"$KROMISH_REPO/install.sh" > "$KROMISH_OUT/install.log" 2>&1
check "install.sh succeeds" test $? = 0
check "The plugin is installed" test -e "$KROMISH_QML_DIR/org/kromish/tray/qmldir"
check "QML_IMPORT_PATH is completed, not replaced" \
    grep -qxF 'QML_IMPORT_PATH='"$KROMISH_QML_DIR"'${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}' "$CONFIG/environment.d/kromish-qml.conf"
check "KWin runs the input method of Kromish, as no other is set" \
    grep -qx "InputMethod=$XDG_DATA_HOME/applications/org.kromish.inputmethod.desktop" "$CONFIG/kwinrc"
check "Its program is installed" test -x "$XDG_DATA_HOME/kromish/input-method/kromish-input-method"
installed > "$KROMISH_OUT/installed.txt"
echo "  installed: $(wc -l < "$KROMISH_OUT/installed.txt") files and folders"

start_shell
shot installed
check "The Kromish shelf runs from the installed files" grep -q '^plugin=org.kromish.statusarea' "$CONFIG/plasma-org.kde.plasma.desktop-appletsrc"

"$KROMISH_REPO/uninstall.sh" > "$KROMISH_OUT/uninstall.log" 2>&1
check "uninstall.sh succeeds" test $? = 0
sleep 6
shot uninstalled
check "Nothing of Kromish is left" eval '[ -z "$(installed | grep -v "/state/kromish")" ] || { installed | sed "s/^/  active: left /"; false; }'
check "KWin no longer runs it" eval '! grep -q "^InputMethod=" "$CONFIG/kwinrc"'
check "The standard panel is in place" grep -q '^plugin=org.kde.plasma.icontasks' "$CONFIG/plasma-org.kde.plasma.desktop-appletsrc"
check "The Kromish colours are no longer used" eval '! grep -q "^ColorScheme=Kromish" "$CONFIG/kdeglobals"'
check "Plasma still runs" eval 'pgrep -u "$(id -u)" -f "plasmashell --no-respawn" >/dev/null'
check "The shelf configuration is kept for a return" test -e "$XDG_STATE_HOME/kromish/rescue-appletsrc"
echo "DONE"
