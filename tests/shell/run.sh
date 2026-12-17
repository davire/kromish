#!/usr/bin/env bash
# End-to-end test: a real plasmashell with the Kromish layout, driven by key presses and clicks.
set -u

PLASMA="$XDG_DATA_HOME/plasma"
mkdir -p "$PLASMA" "$XDG_DATA_HOME"/{applications,color-schemes,icons}
cp -r "$KROMISH_REPO"/plasma/{plasmoids,desktoptheme,look-and-feel} "$PLASMA/"
cp "$KROMISH_REPO"/color-schemes/* "$XDG_DATA_HOME/color-schemes/"
cp -r "$KROMISH_REPO/icons/Kromish-Icons" "$XDG_DATA_HOME/icons/"
# Sorted first, so always in the first cell of the launcher whatever is installed
MARKER="$KROMISH_SESSION/launched"
sed "s#@MARKER@#$MARKER#" "$KROMISH_TESTS/shell/aaa-kromish-test.desktop" > "$XDG_DATA_HOME/applications/aaa-kromish-test.desktop"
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
input $META_V sleep:2 move:1514,640 sleep:0.3 click sleep:0.6 $RIGHT sleep:0.5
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

input key:1 sleep:0.5 move:610,868 sleep:1.5
shot task_tooltip
input move:800,300 sleep:0.5

# --- A click on a notification leads to its application
active_window() { # class of the active window, as told by a KWin script
    local script="/Scripting" id
    id="$(qdbus6 org.kde.KWin $script org.kde.kwin.Scripting.loadScript "$KROMISH_TESTS/shell/active-window.js" "active$RANDOM")"
    qdbus6 org.kde.KWin "$script/Script$id" org.kde.kwin.Script.run >/dev/null
    sleep 0.5
    grep -oE 'ACTIVE .*' "$KROMISH_OUT/session.log" | tail -1 | cut -d' ' -f2
}
active_is() { local got; got="$(active_window)"; [ "$got" = "$1" ] || { echo "  active: '$got', expected '$1'"; false; }; }
notify() { python3 "$KROMISH_TESTS/shell/notify.py" "$@" > "$KROMISH_OUT/notify.log" 2>&1 & sleep 1.2; }
TOAST=1380,790

kcalc & sleep 2.5
kwrite & sleep 3
check "The last window opened is active" active_is org.kde.kwrite
notify org.kde.kcalc
shot toast
input move:$TOAST click sleep:1
check "Clicking a toast shows the window of its application" active_is org.kde.kcalc
sleep 4
notify org.kde.kwrite default
input move:$TOAST click sleep:1
check "The application's own action comes first" grep -q "invoked default" "$KROMISH_OUT/notify.log"
check "It leaves the choice of the window to the application" active_is org.kde.kcalc
sleep 4
notify org.kde.kwrite
sleep 5
input move:1413,868 click sleep:1
shot notifications
input move:1380,480 click sleep:1
check "Clicking a notification in the list works too" active_is org.kde.kwrite
notify aaa-kromish-test
input move:$TOAST click sleep:2
check "An application that is not running is started" test -e "$MARKER"
kill %kcalc %kwrite 2>/dev/null
sleep 4

# --- Dark theme: every view of the status area must be a readable dark panel
plasma-apply-colorscheme KromishDark >/dev/null 2>&1
plasma-apply-desktoptheme Kromish-Dark >/dev/null 2>&1
input move:800,300 click sleep:2
for view in tote:1279 input:1317 clipboard:1357 phonehub:1397 calendar:1451 quicksettings:1533; do
    input "move:${view#*:},868" click sleep:1.2 move:800,300 sleep:0.3
    shot "dark_${view%:*}"
    check "Dark theme: ${view%:*} is readable" \
        python3 "$KROMISH_TESTS/lib/pixels.py" "$KROMISH_OUT/dark_${view%:*}.png" 1210,480,370,345
done
# Eight months ahead of December 2026 is August 2027, which needs six weeks
input move:1451,868 click sleep:1
for _ in 1 2 3 4 5 6 7 8; do input move:1550,446 click; done
sleep 1
shot dark_calendar_later
input key:1 sleep:0.5

# --- Text from other applications is never interpreted: an image in it must not be fetched
mkdir "$KROMISH_SESSION/www"
python3 -u -m http.server 0 --bind 127.0.0.1 --directory "$KROMISH_SESSION/www" > "$KROMISH_OUT/http.log" 2>&1 &
sleep 1
url="http://127.0.0.1:$(grep -oE 'port [0-9]+' "$KROMISH_OUT/http.log" | cut -d' ' -f2)"
curl -s "$url/control.png" >/dev/null # proves that a request would be seen
wl-copy "<b>copie</b> <img src='$url/clipboard.png'>"
sleep 0.6
input $META_V sleep:1.5
shot html_clipboard
input key:1 sleep:0.5
gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.Notify kromish-test 0 dialog-information \
    "<b>titre</b> <img src='$url/summary.png'>" "corps <img src='$url/body.png'>" '[]' '{}' 5000 >/dev/null
sleep 2
shot html_notification
check "The test server sees requests" grep -q control.png "$KROMISH_OUT/http.log"
check "Outside text triggers no request" eval '! grep -E "(clipboard|summary|body).png" "$KROMISH_OUT/http.log"'

check "No QML error in the shell" eval '! grep -E "org\.kromish.*(TypeError|ReferenceError|is not|Cannot)" "$KROMISH_OUT/plasmashell.log"'

echo "DONE"
