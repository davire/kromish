#!/usr/bin/env bash
# Every popup of the shelf opens with a click on its button, and closes with a click on an empty
# part of the shelf.
set -u
source "$KROMISH_TESTS/lib/shell.sh"
start_shell

EMPTY=400,868 # between the activity switcher and the task icons
input move:800,300 sleep:0.5
shot closed
popup_open() { python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/closed.png" "$KROMISH_OUT/$1.png" "$2"; } # screenshot, region of the popup

# name, button, region where the popup opens
while read -r name button region; do
    input "move:$button,868" click sleep:1.5 move:800,300 sleep:0.4
    shot "${name}_open"
    check "The $name popup opens" popup_open "${name}_open" "$region"
    input "move:$EMPTY" sleep:0.3 move:401,867 click sleep:1 move:800,300 sleep:0.4
    shot "${name}_closed"
    check "A click on the shelf closes the $name popup" eval "! popup_open ${name}_closed $region"
done <<'EOF'
launcher 40 20,200,350,300
activities 105 20,630,360,190
clipboard 1357 1220,300,350,350
EOF

# The switcher also opens from the keyboard
input key:125+30 sleep:1.5 move:800,300 sleep:0.4
shot activities_keyboard_open
check "Meta+Q opens the activity switcher" popup_open activities_keyboard_open 20,630,360,190
input "move:$EMPTY" sleep:0.3 move:401,867 click sleep:1 move:800,300 sleep:0.4
shot activities_keyboard_closed
check "A click on the shelf closes it too" eval '! popup_open activities_keyboard_closed 20,630,360,190'
check "No QML error in the shell" eval '! grep -E "org\.kromish.*(TypeError|ReferenceError|is not|Cannot)" "$KROMISH_OUT/plasmashell.log"'
echo "DONE"
