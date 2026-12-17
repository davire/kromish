#!/usr/bin/env bash
# Colours of the tray icons, in a real plasmashell: grey by default, by choice, and while alerting.
set -u
source "$KROMISH_TESTS/lib/shell.sh"

python3 "$KROMISH_TESTS/tray/fake_tray.py" > "$KROMISH_OUT/tray.log" 2>&1 &
TRAY=$!
sleep 1
start_shell

color_is() { # image, region, red|green|none
    python3 "$KROMISH_TESTS/lib/colorful.py" "$KROMISH_OUT/$1.png" "$2" "$3"
}
PILLS=1180,850,400,36 # the status area
DRAWER=1200,470,390,100 # first row of cards

shot start
check "Icons are grey by default" color_is start $PILLS none

# Each pill has its own tooltip, centred on it
for pill in drawer:1241 clipboard:1357 calendar:1451; do
    input "move:${pill#*:},868" sleep:1.5
    shot "tooltip_${pill%:*}"
    check "The tooltip of the ${pill%:*} pill is centred on it" \
        python3 "$KROMISH_TESTS/lib/centered.py" "$KROMISH_OUT/start.png" "$KROMISH_OUT/tooltip_${pill%:*}.png" "${pill#*:}"
    input move:800,300 sleep:0.8
done

input move:1241,868 click sleep:1.5 move:1260,520 sleep:0.5
shot drawer
check "They are grey in the drawer too" color_is drawer $DRAWER none
input move:1238,487 sleep:0.5
shot drawer_hint
input move:1239,488 click sleep:0.6 move:1000,300 sleep:0.4
shot drawer_colored
check "The palette button puts one icon in colour" color_is drawer_colored $DRAWER green
input key:1 sleep:0.8

# A choice in the menu of an application must reach it, once
events() { grep -oE 'EVENT [0-9]+' "$KROMISH_OUT/tray.log" | cut -d' ' -f2 | tr '\n' ' '; }
events_are() { local got; got="$(events)"; [ "$got" = "$1" ] || { echo "  active: events '$got', expected '$1'"; false; }; }
DOWN=key:108 RIGHT=key:106 UP=key:103 ENTER=key:28
input move:1241,868 click sleep:1.5 move:1260,520 rclick sleep:1
shot menu
input $UP sleep:0.3 $ENTER sleep:1
check "The last entry of a tray menu reaches the application" events_are "4 "
input move:1262,522 rclick sleep:1 $DOWN $DOWN $RIGHT sleep:0.6
shot submenu
input $ENTER sleep:1
check "So does an entry of a submenu" events_are "4 3 "
input key:1 sleep:0.8

kill -USR1 $TRAY # both icons turn red, only the second one asks for attention
sleep 1.5
shot alert
check "An alerting application shows its icon in colour on the shelf" color_is alert $PILLS red
kill -USR2 $TRAY # back to green
sleep 1.5
shot calm
check "The icon leaves the shelf when the alert ends" color_is calm $PILLS none

input move:1241,868 click sleep:1.5 move:1000,300 sleep:0.4
shot drawer_after
check "The choice is kept, and follows the application" color_is drawer_after $DRAWER green
check "No QML error in the shell" eval '! grep -E "org\.kromish.*(TypeError|ReferenceError|is not|Cannot)" "$KROMISH_OUT/plasmashell.log"'
kill $TRAY
echo "DONE"
