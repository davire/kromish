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

# Meta+D belongs to KWin ("Peek at Desktop") in a standard KDE: the dictation leaves it alone and
# answers to Alt+Shift+D, which stops the dictation in progress.
toggles() { grep -c '"cmd": *"toggle"' "$KROMISH_OUT/fake_daemon.log"; }
probe() { QT_QPA_PLATFORM=offscreen timeout 10 qml6 "$KROMISH_TESTS/dictation/probe_shortcut.qml" -- "$@" 2>&1 | grep SHORTCUT; }
input key:125+32 sleep:1.5
check "Meta+D is not taken from the action that holds it" test "$(toggles)" = 0
input key:125+32 sleep:1 # KWin showed the desktop, as asked: the same key brings the windows back
input key:56+42+32 sleep:1.5
check "Alt+Shift+D stops the dictation" test "$(toggles)" = 1
probe > "$KROMISH_OUT/probe_before.log"
check "The settings name who holds Meta+D" grep -q 'before known=true held=false holder=..*' "$KROMISH_OUT/probe_before.log"

# The settings move the key when asked: Meta+D then starts the dictation
probe claim > "$KROMISH_OUT/probe_claim.log"
check "The settings give Meta+D to the dictation" grep -q 'after known=true held=true holder=$' "$KROMISH_OUT/probe_claim.log"
input key:125+32 sleep:1.5
check "Meta+D starts the dictation once it was given" test "$(toggles)" = 2
input key:56+42+32 sleep:1.5
check "Alt+Shift+D still works" test "$(toggles)" = 3

# The view at rest, then with the engine part unfolded, in both themes
input move:566,468 rclick sleep:1 move:1300,800
settle 10
shot view_rest
row() { python3 "$KROMISH_TESTS/dictation/view_row.py" "$KROMISH_OUT/view_rest.png" "$@"; }
# Not installed, the corrector says what it would download; its switch asks for it (the fake
# daemon downloads nothing)
input move:"$(row 143 385)" click sleep:1 move:1300,880
check "The switch of the corrector asks to install it" grep -q '"install_corrector"' "$KROMISH_OUT/fake_daemon.log"
input move:"$(row 91)" click sleep:1 move:1300,880 # "Engine" unfolds
settle 10
shot view_engine
check "The engine part unfolds" changed view_rest view_engine 0,0,500,900 0.02
plasma-apply-colorscheme KromishDark >/dev/null 2>&1
plasma-apply-desktoptheme Kromish-Dark >/dev/null 2>&1
settle 10
shot view_dark
check "The view follows the dark theme" changed view_engine view_dark 0,0,500,900 0.2
check "No QML error in the widget" bash -c '! grep -E "\.qml:[0-9]+.*(Error|is not defined|Cannot|Unable)" "$1"' _ "$KROMISH_OUT/widget.log"

kill "$widget" "$daemon" 2>/dev/null
echo "DONE"
