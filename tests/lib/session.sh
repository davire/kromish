#!/usr/bin/env bash
# Runs a script inside a private session: own D-Bus, own home folders, own virtual KWin (1600x900).
# Usage: session.sh <script>   Output goes to $KROMISH_OUT/session.log
set -u

if [ "${1:-}" != "--inside" ]; then
    SESSION="$(mktemp -d "${TMPDIR:-/tmp}/kromish-test.XXXXXX")"
    export KROMISH_SESSION="$SESSION"
    mkdir -p "$SESSION"/{runtime,config,data,cache,state}
    chmod 700 "$SESSION/runtime"
    printf '[Layout]\nLayoutList=fr\nUse=true\n' > "$SESSION/config/kxkbrc"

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
        XDG_DATA_HOME="$SESSION/data" XDG_CACHE_HOME="$SESSION/cache" XDG_STATE_HOME="$SESSION/state" \
        XDG_CURRENT_DESKTOP=KDE KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 \
        QT_FORCE_STDERR_LOGGING=1 QT_QUICK_BACKEND=software LIBGL_ALWAYS_SOFTWARE=1 \
        QT_LOGGING_RULES='kwin_scripting.debug=true;js.debug=true' QML_IMPORT_PATH="$KROMISH_QML" \
        timeout -k 3 240 dbus-run-session -- "${BASH_SOURCE[0]}" --inside "$1" > "$KROMISH_OUT/session.log" 2>&1
    exit $?
fi

# kactivitymanagerd aborts without a Qt platform, and starts before any compositor exists
QT_QPA_PLATFORM=offscreen /usr/lib/x86_64-linux-gnu/libexec/kactivitymanagerd &
kwin_wayland --virtual --width 1600 --height 900 --no-lockscreen --socket kromish-test &
for _ in $(seq 50); do [ -S "$XDG_RUNTIME_DIR/kromish-test" ] && break; sleep 0.2; done
export WAYLAND_DISPLAY=kromish-test QT_QPA_PLATFORM=wayland
sleep 1

"$2"
result=$?
kill $(jobs -p) 2>/dev/null
exit "$result"
