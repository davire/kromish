#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "==> Building & installing ChromeOS Tray QML plugin..."
mkdir -p "$HOME/.local/lib/qml"
cmake -S "$REPO_DIR/plugins/kromish-tray" -B "$REPO_DIR/plugins/kromish-tray/build" -G Ninja -DCMAKE_INSTALL_PREFIX="$HOME/.local/lib/qml" >/dev/null
cmake --build "$REPO_DIR/plugins/kromish-tray/build" >/dev/null
cmake --install "$REPO_DIR/plugins/kromish-tray/build" >/dev/null

mkdir -p "$HOME/.config/environment.d"
echo "QML_IMPORT_PATH=$HOME/.local/lib/qml" > "$HOME/.config/environment.d/chromeos-qml.conf"
systemctl --user set-environment QML_IMPORT_PATH="$HOME/.local/lib/qml" || true

echo "==> Installing Kromish Light & Dark Color Schemes..."
mkdir -p "$HOME/.local/share/color-schemes"
cp -f "$REPO_DIR/color-schemes/KromishLight.colors" "$HOME/.local/share/color-schemes/"
cp -f "$REPO_DIR/color-schemes/KromishDark.colors" "$HOME/.local/share/color-schemes/"

echo "==> Installing Kromish-Light & Kromish-Dark Plasma Desktop Themes..."
mkdir -p "$HOME/.local/share/plasma/desktoptheme"
rm -rf "$HOME/.local/share/plasma/desktoptheme/Kromish-Light" "$HOME/.local/share/plasma/desktoptheme/Kromish-Dark"
cp -r "$REPO_DIR/plasma/desktoptheme/Kromish-Light" "$HOME/.local/share/plasma/desktoptheme/"
cp -r "$REPO_DIR/plasma/desktoptheme/Kromish-Dark" "$HOME/.local/share/plasma/desktoptheme/"
rm -f "$HOME/.cache/plasma_theme_Kromish-Light.kcache" "$HOME/.cache/plasma_theme_Kromish-Dark.kcache" "$HOME/.cache/ksvg-elements"

echo "==> Installing ChromeOS Look and Feel..."
mkdir -p "$HOME/.local/share/plasma/look-and-feel"
rm -rf "$HOME/.local/share/plasma/look-and-feel/org.kromish.light"
cp -r "$REPO_DIR/plasma/look-and-feel/org.kromish.light" "$HOME/.local/share/plasma/look-and-feel/"

echo "==> Installing Kromish-Icons Material You Icon Pack..."
mkdir -p "$HOME/.local/share/icons"
rm -rf "$HOME/.local/share/icons/Kromish-Icons"
cp -r "$REPO_DIR/icons/Kromish-Icons" "$HOME/.local/share/icons/"

echo "==> Installing the check for Plasma updates..."
mkdir -p "$HOME/.config/autostart"
cat > "$HOME/.config/autostart/kromish-check-versions.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Kromish: check for Plasma updates
Exec="$REPO_DIR/scripts/check-versions.sh"
NoDisplay=true
OnlyShowIn=KDE;
X-KDE-autostart-phase=2
EOF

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

install_applet "$REPO_DIR/plasma/plasmoids/org.kromish.launcher" "org.kromish.launcher"
install_applet "$REPO_DIR/plasma/plasmoids/org.kromish.activities" "org.kromish.activities"
install_applet "$REPO_DIR/plasma/plasmoids/org.kromish.statusarea" "org.kromish.statusarea"
install_applet "$REPO_DIR/plasma/plasmoids/org.kromish.tasks" "org.kromish.tasks"

if [ -d "$REPO_DIR/po" ]; then
    echo "==> Installing translations..."
    LOCALE_BASE="${XDG_DATA_HOME:-$HOME/.local/share}/locale"
    for lang_dir in "$REPO_DIR/po"/*; do
        [ -d "$lang_dir" ] || continue
        lang="$(basename "$lang_dir")"
        mkdir -p "$LOCALE_BASE/$lang/LC_MESSAGES"
        for po in "$lang_dir"/*.po; do
            [ -e "$po" ] || continue
            mo="$LOCALE_BASE/$lang/LC_MESSAGES/$(basename "$po" .po).mo"
            if command -v msgfmt >/dev/null 2>&1; then
                msgfmt -o "$mo" "$po"
            else
                python3 "$REPO_DIR/scripts/compile_po.py" "$po" "$mo"
            fi
        done
    done
fi

if [[ "${1:-}" == "--apply" ]]; then
    echo "==> Applying Kromish Light theme & layout..."
    plasma-apply-colorscheme KromishLight || true
    plasma-apply-desktoptheme Kromish-Light || true
    plasma-apply-lookandfeel -a org.kromish.light --resetLayout || true
    kwriteconfig6 --file kdeglobals --group Icons --key Theme Kromish-Icons || true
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
    echo "To apply the full ChromeOS look & feel (including the Kromish Shelf layout), run:"
    echo "  $0 --apply"
    echo "Or apply individually in KDE System Settings (Appearance & Colors -> Kromish Light)."
fi
