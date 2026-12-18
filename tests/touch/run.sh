#!/usr/bin/env bash
# Touch: a finger swipes a notification away, and scrolls the calendar from week to week.
set -u
source "$KROMISH_TESTS/lib/shell.sh"
start_shell

notify() { # summary. From KCalc, so that a tap would start it: a swipe must not
    gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
        --method org.freedesktop.Notifications.Notify test 0 dialog-information "$1" "Corps" '[]' \
        "{'desktop-entry': <'org.kde.kcalc'>}" 1500 >/dev/null
}
ALT_SHIFT_N=key:56+42+49

notify "Premier"
sleep 0.3
notify "Second"
sleep 4 # both toasts have gone: the notifications wait in the list
input $ALT_SHIFT_N sleep:1.5 move:800,300
settle 5 1190,400,410,440
shot list
changed() { python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/$1.png" "$KROMISH_OUT/$2.png" "${@:3}"; }
FIRST_CARD=1222,430,345,92 # its text changes, not its colour
SECOND_CARD=1222,533,345,92

input swipe:1300,490,1370,490 sleep:1 move:800,300 sleep:0.3
shot swiped_short
check "A short swipe brings the card back" eval '! changed list swiped_short "$FIRST_CARD" 0.002' # to a shade of opacity
input swipe:1260,490,1560,490 sleep:1 move:800,300 sleep:0.3
shot swiped
check "A finger swipes a notification away" changed list swiped "$SECOND_CARD" 0.008 # the second card moves up
input drag:1500,490,1240,490 sleep:1 move:800,300 sleep:0.3
shot dragged
check "So does the pointer, its button held, the other way" changed swiped dragged "$FIRST_CARD" 0.008
input key:1 sleep:2
check "Swiping does not open the application" windows_are org.kde.kcalc 0

ALT_SHIFT_C=key:56+42+46
input $ALT_SHIFT_C sleep:1.5 move:800,300
settle 5 1190,300,410,540
shot calendar # a thin line steps between the months
TITLE=1215,480,170,30
input swipe:1500,740,1500,560 sleep:1.5 move:800,300 sleep:0.3
shot calendar_swiped
check "A finger scrolls the calendar to the next month" changed calendar calendar_swiped "$TITLE" 0.05
input key:1 sleep:0.5
echo DONE
