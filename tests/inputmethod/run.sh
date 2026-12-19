#!/usr/bin/env bash
# kromish-input-method: KWin of the private session starts it as its input method (tests/run.sh
# passes --inputmethod for this test). A fake daemon dictates into a Qt text field: the words still
# changing show as text being composed and are replaced, then only the final sentence is written.
set -u
source "$KROMISH_TESTS/lib/shell.sh"
dir="$KROMISH_TESTS/inputmethod"

python3 "$dir/fake_daemon.py" > "$KROMISH_OUT/daemon.log" 2>&1 &
for _ in $(seq 50); do [ -S "$XDG_RUNTIME_DIR/kromish-dictation.sock" ] && break; sleep 0.1; done

check "KWin starts the input method" pgrep -u "$(id -u)" -f "kromish-input-method"

qml6 "$dir/field.qml" > "$KROMISH_OUT/field.log" 2>&1 &
for _ in $(seq 80); do grep -q PREEDIT_DONE "$KROMISH_OUT/daemon.log" && break; sleep 0.1; done
shot composing
for _ in $(seq 80); do grep -q COMMIT_DONE "$KROMISH_OUT/daemon.log" && break; sleep 0.1; done
sleep 1
shot written

check "The input method says the field takes text" grep -q '"active": true' "$KROMISH_OUT/daemon.log"
check "The words still changing are composed in the field" grep -qF 'PREEDIT[bonjour tout le monde]' "$KROMISH_OUT/field.log"
check "Nothing is written while they change" eval '! grep -qE "TEXT\[.*bonjour" "$KROMISH_OUT/field.log"'
check "Only the final sentence is written" grep -qxF 'qml: TEXT[Bonjour, tout le monde.]' "$KROMISH_OUT/field.log"
check "Nothing stays composed after it" eval 'grep "PREEDIT\[" "$KROMISH_OUT/field.log" | tail -1 | grep -qF "PREEDIT[]"'
echo DONE
