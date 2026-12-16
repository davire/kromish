#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "==> Building & installing ChromeOS Tray QML plugin..."
mkdir -p "$HOME/.local/lib/qml"
cmake -S "$REPO_DIR/plugins/chromeos-tray" -B "$REPO_DIR/plugins/chromeos-tray/build" -G Ninja -DCMAKE_INSTALL_PREFIX="$HOME/.local/lib/qml" >/dev/null
cmake --build "$REPO_DIR/plugins/chromeos-tray/build" >/dev/null
cmake --install "$REPO_DIR/plugins/chromeos-tray/build" >/dev/null

mkdir -p "$HOME/.config/environment.d"
echo "QML_IMPORT_PATH=$HOME/.local/lib/qml" > "$HOME/.config/environment.d/chromeos-qml.conf"
systemctl --user set-environment QML_IMPORT_PATH="$HOME/.local/lib/qml" || true

echo "==> Installing ChromeOS Light & Dark Color Schemes..."
mkdir -p "$HOME/.local/share/color-schemes"
cp -f "$REPO_DIR/color-schemes/ChromeOSLight.colors" "$HOME/.local/share/color-schemes/"
cp -f "$REPO_DIR/color-schemes/ChromeOSDark.colors" "$HOME/.local/share/color-schemes/"

echo "==> Installing ChromeOS-Light & ChromeOS-Dark Plasma Desktop Themes..."
mkdir -p "$HOME/.local/share/plasma/desktoptheme"
rm -rf "$HOME/.local/share/plasma/desktoptheme/ChromeOS-Light" "$HOME/.local/share/plasma/desktoptheme/ChromeOS-Dark"
cp -r "$REPO_DIR/plasma/desktoptheme/ChromeOS-Light" "$HOME/.local/share/plasma/desktoptheme/"
cp -r "$REPO_DIR/plasma/desktoptheme/ChromeOS-Dark" "$HOME/.local/share/plasma/desktoptheme/"
rm -f "$HOME/.cache/plasma_theme_ChromeOS-Light.kcache" "$HOME/.cache/plasma_theme_ChromeOS-Dark.kcache" "$HOME/.cache/ksvg-elements"

echo "==> Installing ChromeOS Look and Feel..."
mkdir -p "$HOME/.local/share/plasma/look-and-feel"
rm -rf "$HOME/.local/share/plasma/look-and-feel/org.chromeos.light"
cp -r "$REPO_DIR/plasma/look-and-feel/org.chromeos.light" "$HOME/.local/share/plasma/look-and-feel/"

echo "==> Installing ChromeOS-Icons Material You Icon Pack..."
mkdir -p "$HOME/.local/share/icons"
rm -rf "$HOME/.local/share/icons/ChromeOS-Icons"
cp -r "$REPO_DIR/icons/ChromeOS-Icons" "$HOME/.local/share/icons/"

install_applet() {
    local applet_dir="$1"
    local applet_id="$2"
    echo "==> Installing plasmoid: $applet_id"
    if kpackagetool6 -t Plasma/Applet -s "$applet_id" >/dev/null 2>&1; then
        kpackagetool6 -t Plasma/Applet -u "$applet_dir"
    else
        kpackagetool6 -t Plasma/Applet -i "$applet_dir"
    fi
}

install_applet "$REPO_DIR/plasma/plasmoids/org.chromeos.launcher" "org.chromeos.launcher"
install_applet "$REPO_DIR/plasma/plasmoids/org.chromeos.statusarea" "org.chromeos.statusarea"
install_applet "$REPO_DIR/plasma/plasmoids/org.chromeos.tasks" "org.chromeos.tasks"

if [[ "${1:-}" == "--apply" ]]; then
    echo "==> Applying ChromeOS Light theme & layout..."
    plasma-apply-colorscheme ChromeOSLight || true
    plasma-apply-desktoptheme ChromeOS-Light || true
    plasma-apply-lookandfeel -a org.chromeos.light --resetLayout || true
    kwriteconfig6 --file kdeglobals --group Icons --key Theme ChromeOS-Icons || true
    kwriteconfig6 --file breezerc --group Common --key OutlineIntensity OutlineOff || true
    kwriteconfig6 --file breezerc --group Windeco --key DrawBackgroundGradient false || true
    kwriteconfig6 --file breezerc --group Windeco --key DrawBorderOnMaximizedWindows false || true
    qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
    echo "==> Restarting plasmashell..."
    systemctl --user restart plasma-plasmashell || true
    echo "==> Done!"
else
    echo ""
    echo "Installation complete!"
    echo "To apply the full ChromeOS look & feel (including the ChromeOS Shelf layout), run:"
    echo "  $0 --apply"
    echo "Or apply individually in KDE System Settings (Appearance & Colors -> ChromeOS Light)."
fi
