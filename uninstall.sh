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
uses "$CONFIG/kdeglobals" "^LookAndFeelPackage=org\.kromish\." && \
    { kwriteconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage org.kde.breeze.desktop || true; }
# KDE's dark mode switch back to its own pair
for key in DefaultLightLookAndFeel DefaultDarkLookAndFeel; do
    uses "$CONFIG/kdeglobals" "^$key=org\.kromish\." && { kwriteconfig6 --file kdeglobals --group KDE --key "$key" --delete || true; }
done
uses "$CONFIG/ksplashrc" '^Theme=org\.kromish\.' && \
    { kwriteconfig6 --file ksplashrc --group KSplash --key Theme org.kde.breeze.desktop || true; }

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
for package in "${LOOK_AND_FEELS[@]}"; do rm -rf "$DATA/plasma/look-and-feel/$package"; done
systemctl --user disable --now kromish-dictation.service ydotoold.service 2>/dev/null || true
# A daemon started directly by the widget is not managed by systemd: ask it to exit over its socket.
dictation_sock="${XDG_RUNTIME_DIR:-}/kromish-dictation.sock"
[ -n "${XDG_RUNTIME_DIR:-}" ] || dictation_sock="/tmp/kromish-dictation-$(id -u).sock"
if [ -S "$dictation_sock" ] && command -v python3 >/dev/null 2>&1; then
    python3 -c 'import socket, sys; s = socket.socket(socket.AF_UNIX); s.settimeout(1.0); s.connect(sys.argv[1]); s.sendall(b"{\"cmd\":\"shutdown\"}\n"); s.close()' "$dictation_sock" 2>/dev/null || true
fi
# KWin stops the input method when it is no longer the one configured
if [ "$(kreadconfig6 --file kwinrc --group Wayland --key InputMethod 2>/dev/null || true)" = "$INPUT_METHOD_DESKTOP" ]; then
    kwriteconfig6 --notify --file kwinrc --group Wayland --key InputMethod --delete || true
fi
rm -f "$INPUT_METHOD_DESKTOP"
rm -rf "$DATA/icons/$ICON_THEME" "$QML_DIR/org/kromish" "$DATA/kromish/dictation" "$INPUT_METHOD_DIR"
rmdir "$DATA/kromish" 2>/dev/null || true # left empty by the line above, unless something else lives there
rm -f "$CONFIG/systemd/user/kromish-dictation.service" "$CONFIG/systemd/user/ydotoold.service"
systemctl --user daemon-reload 2>/dev/null || true
rm -f "$DATA"/locale/*/LC_MESSAGES/plasma_applet_org.kromish.*.mo
rm -f "$AUTOSTART_FILE" "$ENVIRONMENT_FILE" "$OLD_ENVIRONMENT_FILE"

echo ""
echo "Kromish is removed. It is gone completely after you log out and back in."
echo "Kept: your Plasma settings, and the shelf configuration in $STATE/kromish: ./install.sh then"
echo "./rescue.sh --restore bring it back."
