#!/usr/bin/env bash
# Dictation. The daemon is tested with fake engines, a fake microphone and a fake keyboard; the
# widget, with a fake daemon. Nothing here listens to the microphone or types into a window: the
# real keyboard device (/dev/uinput) belongs to the user's own session, not to this private one.
set -u

if python3 "$KROMISH_REPO/tests/dictation/test_daemon.py" >"$KROMISH_OUT/dictation.log" 2>&1; then
    echo "PASS Dictation daemon, hardware tiers, glossary and Unix socket"
else
    echo "FAIL Dictation daemon, hardware tiers, glossary and Unix socket"
    sed 's/^/  active: /' "$KROMISH_OUT/dictation.log"
fi

source "$KROMISH_TESTS/lib/shell.sh"
changed() { python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/$1.png" "$KROMISH_OUT/$2.png" "${@:3}"; }
export PATH="$KROMISH_TESTS/dictation/bin:$PATH"

python3 "$KROMISH_TESTS/dictation/fake_daemon.py" > "$KROMISH_OUT/fake_daemon.log" 2>&1 &
daemon=$!
for _ in $(seq 50); do [ -S "$XDG_RUNTIME_DIR/kromish-dictation.sock" ] && break; sleep 0.1; done
plasmawindowed org.kromish.dictation > "$KROMISH_OUT/widget.log" 2>&1 &
widget=$!
sleep 3
settle 15
input move:566,468 rclick sleep:1 move:1300,800 # the right button on the microphone opens the view
settle 10
shot view_idle
kill -USR2 "$daemon" # the engine loads: the microphone says so, with an arc that turns
sleep 1
shot icon_loading
sleep 0.4
shot icon_loading_later
check "The microphone shows that the engine is loading" changed view_idle icon_loading 550,452,32,32 0.2
check "The loading arc turns" changed icon_loading icon_loading_later 550,452,32,32 0.01
kill -USR1 "$daemon"
settle 10
shot view_heard # "Heard (not typed…)": the final sentence, then the words still changing
check "The view shows what is heard, final and still changing" changed view_idle view_heard 0,0,1600,900 0.003

# Alt+Shift+D stops the dictation in progress: the fake daemon goes back to idle
input key:56+42+32 sleep:1.5
check "The shortcut stops the dictation" grep -q '"cmd": *"toggle"' "$KROMISH_OUT/fake_daemon.log"
check "No QML error in the widget" bash -c '! grep -E "\.qml:[0-9]+.*(Error|is not defined|Cannot|Unable)" "$1"' _ "$KROMISH_OUT/widget.log"

kill "$widget" "$daemon" 2>/dev/null
echo "DONE"
