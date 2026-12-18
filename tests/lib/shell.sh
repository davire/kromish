# Sourced by the tests that need a real plasmashell with the Kromish layout.
# Call start_shell once the session is prepared.

PLASMA="$XDG_DATA_HOME/plasma"
mkdir -p "$PLASMA" "$XDG_DATA_HOME"/{applications,color-schemes,icons}
cp -r "$KROMISH_REPO"/plasma/{plasmoids,desktoptheme,look-and-feel} "$PLASMA/"
cp "$KROMISH_REPO"/color-schemes/* "$XDG_DATA_HOME/color-schemes/"
cp -r "$KROMISH_REPO/icons/Kromish-Icons" "$XDG_DATA_HOME/icons/"
kwriteconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage org.kromish.light
kwriteconfig6 --file kdeglobals --group KDE --key DefaultLightLookAndFeel org.kromish.light # as install.sh does
kwriteconfig6 --file kdeglobals --group KDE --key DefaultDarkLookAndFeel org.kromish.dark
kwriteconfig6 --file kdeglobals --group General --key ColorScheme KromishLight
kwriteconfig6 --file kdeglobals --group Icons --key Theme Kromish-Icons
kwriteconfig6 --file plasmarc --group Theme --key name Kromish-Light
kbuildsycoca6 --noincremental >/dev/null 2>&1

input() { python3 "$KROMISH_TESTS/lib/fakeinput.py" "$@"; }
shot() { spectacle -b -n -f -o "$KROMISH_OUT/$1.png" >/dev/null 2>&1; sleep 0.6; }
# Waits until the screen, or a region of it, stays the same over three screenshots, for at most
# MAX seconds: a fixed wait is either too long, or too short when the machine is busy.
settle() { # [MAX [X,Y,WIDTH,HEIGHT]]
    local end=$((SECONDS + ${1:-10})) still=0
    shot .settle-a
    while [ $SECONDS -lt $end ]; do
        shot .settle-b
        if python3 "$KROMISH_TESTS/lib/same.py" "$KROMISH_OUT/.settle-a.png" "$KROMISH_OUT/.settle-b.png" ${2:+"$2"}; then
            still=$((still + 1))
            [ $still -ge 2 ] && break
        else
            still=0
        fi
        mv "$KROMISH_OUT/.settle-b.png" "$KROMISH_OUT/.settle-a.png"
    done
    rm -f "$KROMISH_OUT"/.settle-*.png
}
# Changes a setting of a widget while the shell runs, as its settings window would
configure() { # plugin, key, value (a JavaScript value)
    gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell --method org.kde.PlasmaShell.evaluateScript \
        "panels().forEach(p => p.widgets('$1').forEach(w => { w.currentConfigGroup = ['General']; w.writeConfig('$2', $3) }))" >/dev/null
    sleep 0.8
}
# The shell is ready once its widgets are drawn and stop moving
start_shell() {
    plasmashell --no-respawn >> "$KROMISH_OUT/plasmashell.log" 2>&1 &
    SHELL_PID=$! # the shell of this session, for a test that restarts it
    sleep 3
    settle 20
}
clipboard() { timeout 2 wl-paste -n; }
check() { # label, command...
    local label="$1"; shift
    if "$@"; then echo "PASS $label"; else echo "FAIL $label"; fi
}
clipboard_is() { local got; got="$(clipboard)"; [ "$got" = "$1" ] || { echo "  clipboard: '$got', expected '$1'"; false; }; }

run_in_kwin() { # runs a KWin script, whose output goes to the session log
    local id
    id="$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$1" "test$RANDOM")"
    qdbus6 org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run >/dev/null
    sleep 0.5
}
windows_are() { # class, count
    local got
    run_in_kwin "$KROMISH_TESTS/lib/list-windows.js"
    got="$(grep -oE 'WINDOWS .*' "$KROMISH_OUT/session.log" | tail -1 | grep -ow "$1" | wc -l)"
    [ "$got" = "$2" ] || { echo "  active: $got windows of $1, expected $2"; false; }
}
close_windows() { run_in_kwin "$KROMISH_TESTS/lib/close-windows.js"; sleep 1; }

META_V=key:125+47 UP=key:103 DOWN=key:108 LEFT=key:105 RIGHT=key:106 ENTER=key:28

active_window() { # class of the active window, or its identifier with "3", as told by a KWin script
    run_in_kwin "$KROMISH_TESTS/lib/active-window.js"
    grep -oE 'ACTIVE .*' "$KROMISH_OUT/session.log" | tail -1 | cut -d' ' -f"${1:-2}"
}
active_is() { local got; got="$(active_window)"; [ "$got" = "$1" ] || { echo "  active: '$got', expected '$1'"; false; }; }
