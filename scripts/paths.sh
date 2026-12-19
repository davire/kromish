# Where Kromish is installed, for install.sh and uninstall.sh. Follows the XDG base directories.
# shellcheck shell=bash

DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}"
QML_DIR="${KROMISH_QML_DIR:-$HOME/.local/lib/qml}"

PLASMOIDS=(org.kromish.launcher org.kromish.activities org.kromish.dictation org.kromish.statusarea org.kromish.tasks)
DESKTOP_THEMES=(Kromish-Light Kromish-Dark)
COLOR_SCHEMES=(KromishLight KromishDark)
LOOK_AND_FEEL=org.kromish.light # applied by --apply
LOOK_AND_FEELS=(org.kromish.light org.kromish.dark) # KDE's dark mode switches between them
ICON_THEME=Kromish-Icons

ENVIRONMENT_FILE="$CONFIG/environment.d/kromish-qml.conf"
OLD_ENVIRONMENT_FILE="$CONFIG/environment.d/chromeos-qml.conf" # name used before 2026-12
AUTOSTART_FILE="$CONFIG/autostart/kromish-check-versions.desktop"
# The input method that writes the dictation into text fields, and the file KWin knows it by
INPUT_METHOD_DIR="$DATA/kromish/input-method"
INPUT_METHOD_DESKTOP="$DATA/applications/org.kromish.inputmethod.desktop"
APPLETS_CONFIG="$CONFIG/plasma-org.kde.plasma.desktop-appletsrc"
