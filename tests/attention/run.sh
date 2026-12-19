#!/usr/bin/env bash
# What the task bar points out: an app asking for attention, and an app to be noticed when in front.
set -u
source "$KROMISH_TESTS/lib/shell.sh"
qdbus6 org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.createDesktop 1 Deux
start_shell

color_is() { python3 "$KROMISH_TESTS/lib/colorful.py" "$KROMISH_OUT/$1.png" "$2" "$3"; } # image, region, colour
KCALC=807,868 # fourth icon of five: Dolphin, Konsole, System Settings, KCalc, Kate
ICON=785,846,44,44
EDGE=100,842,300,6 # top of the shelf

kcalc & A=$!
sleep 3
run_in_kwin "$KROMISH_TESTS/tasks/second-desktop.js"
kate -n & B=$!
sleep 3
shot before
check "Nothing is pointed out at first" color_is before $ICON none
run_in_kwin "$KROMISH_TESTS/attention/call.js"
sleep 1
shot calling
check "An app asking for attention gets an orange ring" color_is calling $ICON orange
input move:$KCALC click sleep:1.5 move:300,300 sleep:0.3
shot answered
check "A click leads to it, on its desktop" active_is org.kde.kcalc
check "The ring is gone once it has been seen" color_is answered $ICON none

check "The shelf has no outline by default" color_is answered $EDGE none
input move:$KCALC rclick sleep:1
shot menu
input move:770,728 click sleep:1 move:300,300 sleep:0.3 # "Highlight in red", under the header of the menu
shot signaled
check "A signalled app in front outlines the shelf in red" color_is signaled $EDGE red
input move:857,868 click sleep:1.5 move:300,300 sleep:0.3
shot other_app
check "The outline goes away with another app" color_is other_app $EDGE none
check "No QML error in the shell" eval '! grep -E "org\.kromish.*(TypeError|ReferenceError|is not|Cannot)" "$KROMISH_OUT/plasmashell.log"'
kill $A $B
echo "DONE"
