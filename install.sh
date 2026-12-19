#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_DIR/scripts/paths.sh"

echo "==> Building & installing the Kromish QML plugin..."
mkdir -p "$QML_DIR"
cmake -S "$REPO_DIR/plugins/kromish-tray" -B "$REPO_DIR/plugins/kromish-tray/build" -G Ninja -DCMAKE_INSTALL_PREFIX="$QML_DIR" -Wno-dev >/dev/null
cmake --build "$REPO_DIR/plugins/kromish-tray/build" >/dev/null
cmake --install "$REPO_DIR/plugins/kromish-tray/build" >/dev/null

# Plasma finds the plugin through QML_IMPORT_PATH, completed rather than replaced
mkdir -p "$(dirname "$ENVIRONMENT_FILE")"
rm -f "$OLD_ENVIRONMENT_FILE"
echo "QML_IMPORT_PATH=$QML_DIR\${QML_IMPORT_PATH:+:\$QML_IMPORT_PATH}" > "$ENVIRONMENT_FILE"
current="$(systemctl --user show-environment 2>/dev/null | sed -n 's/^QML_IMPORT_PATH=//p' || true)"
case ":$current:" in
    *":$QML_DIR:"*) ;;
    *) systemctl --user set-environment QML_IMPORT_PATH="$QML_DIR${current:+:$current}" 2>/dev/null || true ;;
esac

echo "==> Installing Kromish Light & Dark Color Schemes..."
mkdir -p "$DATA/color-schemes"
for scheme in "${COLOR_SCHEMES[@]}"; do cp -f "$REPO_DIR/color-schemes/$scheme.colors" "$DATA/color-schemes/"; done

echo "==> Installing Kromish-Light & Kromish-Dark Plasma Desktop Themes..."
mkdir -p "$DATA/plasma/desktoptheme"
for theme in "${DESKTOP_THEMES[@]}"; do
    rm -rf "$DATA/plasma/desktoptheme/$theme"
    cp -r "$REPO_DIR/plasma/desktoptheme/$theme" "$DATA/plasma/desktoptheme/"
    rm -f "$CACHE/plasma_theme_$theme.kcache"
done
rm -f "$CACHE/ksvg-elements"

echo "==> Installing the Kromish Look and Feel..."
mkdir -p "$DATA/plasma/look-and-feel"
for package in "${LOOK_AND_FEELS[@]}"; do
    rm -rf "$DATA/plasma/look-and-feel/$package"
    cp -r "$REPO_DIR/plasma/look-and-feel/$package" "$DATA/plasma/look-and-feel/"
done

echo "==> Installing the Kromish icons..."
mkdir -p "$DATA/icons"
rm -rf "$DATA/icons/$ICON_THEME"
cp -r "$REPO_DIR/icons/$ICON_THEME" "$DATA/icons/"

echo "==> Installing the Kromish dictation daemon..."
mkdir -p "$DATA/kromish/dictation"
rm -rf "$DATA/kromish/dictation/kromish_dictation"
cp -r "$REPO_DIR/dictation/kromish_dictation" "$DATA/kromish/dictation/"
install -m 755 "$REPO_DIR/dictation/kromish-dictationd" "$DATA/kromish/dictation/kromish-dictationd"
# The next dictation must use the newly installed code. A daemon run by systemd is restarted by
# systemd: asked to exit, it would stay stopped, as Restart=on-failure does not count a clean exit.
# One started by the widget is asked to exit: the widget starts it again (automatically, if set so).
dictation_sock="${XDG_RUNTIME_DIR:-}/kromish-dictation.sock"
[ -n "${XDG_RUNTIME_DIR:-}" ] || dictation_sock="/tmp/kromish-dictation-$(id -u).sock"
if systemctl --user is-active --quiet kromish-dictation.service 2>/dev/null; then
    restart_dictation_service=1
elif [ -S "$dictation_sock" ] && command -v python3 >/dev/null 2>&1; then
    python3 -c 'import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.settimeout(1.5)
s.connect(sys.argv[1])
s.sendall(b"{\"cmd\":\"shutdown\"}\n")
try:
    s.recv(65536)
except OSError:
    pass
s.close()
time.sleep(0.3)' "$dictation_sock" 2>/dev/null || true
fi
mkdir -p "$CONFIG/systemd/user"
cp -f "$REPO_DIR/dictation/kromish-dictation.service" "$CONFIG/systemd/user/kromish-dictation.service"
if command -v ydotoold >/dev/null 2>&1; then
    cp -f "$REPO_DIR/dictation/ydotoold.service" "$CONFIG/systemd/user/ydotoold.service"
    systemctl --user daemon-reload 2>/dev/null || true
    systemctl --user enable --now ydotoold.service 2>/dev/null || true
else
    systemctl --user daemon-reload 2>/dev/null || true
    echo "    Note: 'ydotool' and 'ydotoold' are required for Wayland dictation typing on KWin 6 (falling back to wl-copy)."
fi
# After daemon-reload, so a changed unit file is used too
if [ -n "${restart_dictation_service:-}" ]; then
    systemctl --user restart kromish-dictation.service 2>/dev/null || true
fi

echo "==> Installing the Kromish input method..."
# It writes the dictation into the text field: the words still changing show underlined and are
# replaced, and only the final sentence is written. KWin runs one input method only: Kromish's is
# chosen only if none is (fcitx5, ibus, the virtual keyboard…). Without it, the dictation pastes.
if cmake -S "$REPO_DIR/input-method" -B "$REPO_DIR/input-method/build" -G Ninja \
        -DCMAKE_INSTALL_PREFIX="$INPUT_METHOD_DIR" -Wno-dev >/dev/null 2>&1 \
    && cmake --build "$REPO_DIR/input-method/build" >/dev/null 2>&1 \
    && cmake --install "$REPO_DIR/input-method/build" >/dev/null 2>&1; then
    mkdir -p "$(dirname "$INPUT_METHOD_DESKTOP")"
    # X-KDE-Wayland-VirtualKeyboard: listed in System Settings > Keyboard > Virtual Keyboard,
    # where it can be replaced by another one or switched off
    cat > "$INPUT_METHOD_DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Kromish dictation
Comment=Writes the dictation into text fields
Exec=$INPUT_METHOD_DIR/kromish-input-method
Icon=audio-input-microphone
X-KDE-Wayland-VirtualKeyboard=true
NoDisplay=true
EOF
    current_im="$(kreadconfig6 --file kwinrc --group Wayland --key InputMethod 2>/dev/null || true)"
    if [ -z "$current_im" ] || [ "$current_im" = "$INPUT_METHOD_DESKTOP" ]; then
        # --notify: KWin starts it at once
        kwriteconfig6 --notify --file kwinrc --group Wayland --key InputMethod "$INPUT_METHOD_DESKTOP" || true
    else
        echo "    Note: another input method is in use ($current_im): the dictation pastes its text."
    fi
else
    echo "    Note: the input method was not built (wayland-client and wayland-protocols headers are"
    echo "    needed): the dictation pastes its text."
fi

echo "==> Installing the check for Plasma updates..."
mkdir -p "$(dirname "$AUTOSTART_FILE")"
cat > "$AUTOSTART_FILE" <<EOF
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

for plasmoid in "${PLASMOIDS[@]}"; do install_applet "$REPO_DIR/plasma/plasmoids/$plasmoid" "$plasmoid"; done

if [ -d "$REPO_DIR/po" ]; then
    echo "==> Installing translations..."
    LOCALE_BASE="$DATA/locale"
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

# KDE's dark mode switch moves between a light and a dark look-and-feel: Kromish's ones while Kromish is in use
if [[ "${1:-}" == "--apply" ]] || grep -q '^LookAndFeelPackage=org\.kromish\.' "$CONFIG/kdeglobals" 2>/dev/null; then
    kwriteconfig6 --file kdeglobals --group KDE --key DefaultLightLookAndFeel org.kromish.light || true
    kwriteconfig6 --file kdeglobals --group KDE --key DefaultDarkLookAndFeel org.kromish.dark || true
fi

if [[ "${1:-}" == "--apply" ]]; then
    backup="$STATE/kromish/before-apply-$(date +%Y%m%d-%H%M%S)"
    echo "==> Saving your Plasma configuration in $backup..."
    mkdir -p "$backup"
    for file in plasma-org.kde.plasma.desktop-appletsrc plasmashellrc kdeglobals plasmarc breezerc kwinrc ksplashrc; do
        [ -e "$CONFIG/$file" ] && cp -a "$CONFIG/$file" "$backup/"
    done
    echo "==> Applying Kromish Light theme & layout..."
    plasma-apply-colorscheme KromishLight || true
    plasma-apply-desktoptheme Kromish-Light || true
    plasma-apply-lookandfeel -a org.kromish.light --resetLayout || true
    # What the replaced widgets held: the time zones of the clock, the applications pinned to the task bar
    carry="$(python3 "$REPO_DIR/scripts/carry-over.py" "$backup/plasma-org.kde.plasma.desktop-appletsrc" 2>/dev/null || true)"
    if [ -n "$carry" ]; then
        echo "==> Carrying over the time zones and pinned applications of the replaced panel..."
        qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$carry" >/dev/null 2>&1 || true
        sleep 2 # Plasma writes the settings down before the restart below
    fi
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
    echo "To apply the full Kromish look & feel (including the Kromish Shelf layout), run:"
    echo "  $0 --apply"
    echo "Or apply individually in KDE System Settings (Appearance & Colors -> Kromish Light)."
fi
