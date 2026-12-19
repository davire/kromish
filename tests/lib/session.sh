#!/usr/bin/env bash
# Runs a script inside a private session: own D-Bus, own home folders, own virtual KWin (1600x900).
# Usage: session.sh <script>   Output goes to $KROMISH_OUT/session.log
set -u

if [ "${1:-}" != "--inside" ]; then
    SESSION="$(mktemp -d "${TMPDIR:-/tmp}/kromish-test.XXXXXX")"
    export KROMISH_SESSION="$SESSION"
    mkdir -p "$SESSION"/{runtime,config,data,cache,state}
    chmod 700 "$SESSION/runtime"
    printf '[Layout]\nLayoutList=fr,us\nUse=true\n' > "$SESSION/config/kxkbrc"
    # Otherwise KDE's welcome window opens, and takes the focus the tests rely on
    printf '[General]\nLastSeenVersion=99.0\n' > "$SESSION/config/plasma-welcomerc"
    printf '[General]\nColorScheme=BreezeLight\n' > "$SESSION/config/kdeglobals"

    # D-Bus starts helpers (portals, wallet…) that outlive the session: stop exactly those.
    cleanup() {
        local pid
        for pid in $(pgrep -u "$(id -u)"); do
            if tr '\0' '\n' 2>/dev/null < "/proc/$pid/environ" | grep -qxF "XDG_RUNTIME_DIR=$SESSION/runtime"; then
                kill "$pid" 2>/dev/null
            fi
        done
        sleep 0.5
        rm -rf "$SESSION"
    } 2>/dev/null
    trap cleanup EXIT

    env -u DISPLAY -u WAYLAND_DISPLAY -u DBUS_SESSION_BUS_ADDRESS -u QT_QPA_PLATFORM \
        XDG_RUNTIME_DIR="$SESSION/runtime" XDG_CONFIG_HOME="$SESSION/config" \
        XDG_CONFIG_DIRS=/etc/xdg \
        XDG_DATA_HOME="$SESSION/data" XDG_CACHE_HOME="$SESSION/cache" XDG_STATE_HOME="$SESSION/state" \
        KROMISH_CISCO_DIR="$SESSION/cisco" \
        XDG_CURRENT_DESKTOP=KDE KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 \
        QT_FORCE_STDERR_LOGGING=1 QT_QUICK_BACKEND=software LIBGL_ALWAYS_SOFTWARE=1 \
        QT_LOGGING_RULES='kwin_scripting.debug=true;js.debug=true' QML_IMPORT_PATH="$KROMISH_QML" \
        timeout -k 3 240 dbus-run-session -- "${BASH_SOURCE[0]}" --inside "$1" > "$KROMISH_OUT/session.log" 2>&1
    exit $?
fi

# kactivitymanagerd aborts without a Qt platform, and starts before any compositor exists
QT_QPA_PLATFORM=offscreen /usr/lib/x86_64-linux-gnu/libexec/kactivitymanagerd &
# KROMISH_INPUT_METHOD: a program KWin starts as its input method (the test of kromish-input-method)
QT_QPA_PLATFORMTHEME=generic kwin_wayland --virtual --width 1600 --height 900 --no-lockscreen --socket kromish-test \
    ${KROMISH_INPUT_METHOD:+--inputmethod "$KROMISH_INPUT_METHOD"} &
kwin_pid=$!
for _ in $(seq 50); do
    [ -S "$XDG_RUNTIME_DIR/kromish-test" ] && break
    kill -0 "$kwin_pid" 2>/dev/null || break
    sleep 0.2
done
if [ ! -S "$XDG_RUNTIME_DIR/kromish-test" ]; then
    echo "FAIL kwin_wayland did not start"
    kill $(jobs -p) 2>/dev/null
    exit 1
fi
export WAYLAND_DISPLAY=kromish-test QT_QPA_PLATFORM=wayland
# D-Bus-activated services (e.g. xdg-desktop-portal-kde) otherwise start without a display and abort
dbus-update-activation-environment WAYLAND_DISPLAY QT_QPA_PLATFORM >/dev/null 2>&1 || true
sleep 1
# Its socket comes before its D-Bus objects: a desktop created too early is silently not created, and a
# script that then moves a window to it crashes KWin (Window::setDesktops gets a null desktop)
for _ in $(seq 50); do
    qdbus6 org.kde.KWin /VirtualDesktopManager 2>/dev/null | grep -q createDesktop && break
    sleep 0.2
done

"$2"
result=$?

# The applications of the session leave before their compositor. One whose compositor disappears
# tries to reconnect and crashes (kcalc in QWaylandDisplay::reconnect): a core dump on the user's
# system for each test. They are those started once WAYLAND_DISPLAY pointed to this KWin.
session_clients() {
    local pid
    for pid in $(pgrep -u "$(id -u)"); do
        [ "$pid" = "$kwin_pid" ] || [ "$pid" = "$$" ] && continue
        tr '\0' '\n' 2>/dev/null < "/proc/$pid/environ" | grep -qxF "WAYLAND_DISPLAY=kromish-test" \
            && tr '\0' '\n' 2>/dev/null < "/proc/$pid/environ" | grep -qxF "XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR" \
            && echo "$pid"
    done
}
clients="$(session_clients)"
if [ -n "$clients" ]; then
    kill $clients 2>/dev/null
    for _ in $(seq 30); do # 3 s to quit properly, then no more
        alive=""
        for pid in $clients; do kill -0 "$pid" 2>/dev/null && alive="$alive $pid"; done
        [ -z "$alive" ] && break
        sleep 0.1
    done
    [ -n "$alive" ] && kill -KILL $alive 2>/dev/null
fi
kill $(jobs -p) 2>/dev/null
exit "$result"
