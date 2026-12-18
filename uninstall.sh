#!/usr/bin/env bash
# Removes Kromish: the standard KDE panel replaces the shelf, the Breeze themes replace the Kromish
# ones if they are in use, then every installed file is deleted. Your Plasma settings are kept.
#
#   ./uninstall.sh
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_DIR/scripts/paths.sh"

uses() { [ -e "$1" ] && grep -q "$2" "$1"; }

# The shelf first: Plasma must never be left with widgets that no longer exist
if uses "$APPLETS_CONFIG" '^plugin=org\.kromish\.'; then
    echo "==> Replacing the Kromish shelf with the standard KDE panel..."
    "$REPO_DIR/rescue.sh"
fi

echo "==> Switching back to Breeze where Kromish themes are in use..."
uses "$CONFIG/kdeglobals" '^ColorScheme=Kromish' && { plasma-apply-colorscheme BreezeLight || true; }
uses "$CONFIG/plasmarc" '^name=Kromish' && { plasma-apply-desktoptheme default || true; }
uses "$CONFIG/kdeglobals" "^Theme=$ICON_THEME" && { kwriteconfig6 --file kdeglobals --group Icons --key Theme breeze || true; }
uses "$CONFIG/kdeglobals" "^LookAndFeelPackage=$LOOK_AND_FEEL" && \
    { kwriteconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage org.kde.breeze.desktop || true; }

echo "==> Removing the widgets..."
for plasmoid in "${PLASMOIDS[@]}"; do
    kpackagetool6 -t Plasma/Applet -r "$plasmoid" >/dev/null 2>&1 || true
    rm -rf "$DATA/plasma/plasmoids/$plasmoid"
done

echo "==> Removing the themes, icons and plugin..."
for theme in "${DESKTOP_THEMES[@]}"; do
    rm -rf "$DATA/plasma/desktoptheme/$theme"
    rm -f "$CACHE/plasma_theme_$theme.kcache"
done
for scheme in "${COLOR_SCHEMES[@]}"; do rm -f "$DATA/color-schemes/$scheme.colors"; done
rm -rf "$DATA/plasma/look-and-feel/$LOOK_AND_FEEL" "$DATA/icons/$ICON_THEME" "$QML_DIR/org/kromish"
rm -f "$DATA"/locale/*/LC_MESSAGES/plasma_applet_org.kromish.*.mo
rm -f "$AUTOSTART_FILE" "$ENVIRONMENT_FILE" "$OLD_ENVIRONMENT_FILE"

echo ""
echo "Kromish is removed. It is gone completely after you log out and back in."
echo "Kept: your Plasma settings, and the shelf configuration in $STATE/kromish: ./install.sh then"
echo "./rescue.sh --restore bring it back."
