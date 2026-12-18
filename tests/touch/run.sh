#!/usr/bin/env bash
# Touch and touchpad: swipes remove notifications, toasts and clipboard entries, scroll the calendar,
# go back from a page of the quick settings and open views from the shelf; a finger held opens a menu;
# tablet mode makes small buttons bigger. Only harmless tiles are touched: the system is the real one.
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
PANEL=1190,380,410,450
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

# --- The shelf: a finger held on an icon opens its menu, a finger swiped up opens a view
settle 5
shot shelf
input hold:636,868,1.5 sleep:1 move:800,300 sleep:0.3
shot task_held
check "A finger held on a task opens its menu" changed shelf task_held 560,600,300,240 0.02
input key:1 sleep:1
check "It starts nothing" windows_are org.kde.dolphin 0
input swipe:1533,868,1533,700 sleep:1.5 move:800,300 sleep:0.3
shot swiped_up
check "A finger swiped up from the time opens the quick settings" changed shelf swiped_up "$PANEL" 0.2
input key:1 sleep:1
input swipe:40,868,40,700 sleep:1.5 move:800,300 sleep:0.3
shot launcher_swiped_up
check "From the launcher button, the launcher" changed shelf launcher_swiped_up 0,300,700,540 0.2
input hold:84,315,1.5 sleep:1 move:800,300 sleep:0.3 # the first application
shot app_held
check "A finger held on an application of the launcher opens its menu" changed launcher_swiped_up app_held 40,280,300,240 0.05
input key:1 sleep:0.5 key:1 sleep:0.5

# --- Two fingers sideways on a touchpad swipe a notification of the list away
notify "Pavé"
sleep 4
input $ALT_SHIFT_N sleep:1.5 move:1390,480 sleep:0.3 move:1392,482 sleep:0.3
shot touchpad_list
input hwheel:30 sleep:1 move:800,300 sleep:0.3
shot touchpad_swiped
check "Two fingers on a touchpad swipe a notification away" changed touchpad_list touchpad_swiped "$FIRST_CARD" 0.008
input key:1 sleep:0.5

# --- A toast swiped away
notify "Toast"
sleep 0.8
shot toast
input swipe:1250,790,1560,790 sleep:1 move:800,300 sleep:0.3
shot toast_swiped
check "A finger swipes a toast away" changed toast toast_swiped 1230,720,370,120 0.02
input $ALT_SHIFT_N sleep:1.5 move:800,300 sleep:0.3
shot toast_list
check "Its notification is closed too" eval '! changed dragged toast_list "$PANEL" 0.005'
input key:1 sleep:0.5

# --- An entry of the clipboard swiped away
for text in "Un" "Deux"; do wl-copy "$text"; sleep 1; done
input $META_V sleep:1.2 move:800,300 sleep:0.3
shot clipboard
input swipe:1260,532,1560,532 sleep:1 move:800,300 sleep:0.3
shot clipboard_swiped
check "A finger swipes an entry of the clipboard away" changed clipboard clipboard_swiped 1222,500,345,120 0.004 # its text, under the chips
input key:1 sleep:0.5

# --- Back from a page of the quick settings
ALT_SHIFT_S=key:56+42+31
# The arrow of the Focus tile: the network and Bluetooth tiles would change the real system
FOCUS_ARROW=1547,603
input $ALT_SHIFT_S sleep:1.5 move:$FOCUS_ARROW click sleep:1 move:800,300 sleep:0.3
shot subpage
input swipe:1222,620,1360,620 sleep:1 move:800,300 sleep:0.3
shot subpage_back
check "A finger swiped from the left edge goes back to the main page" changed subpage subpage_back "$PANEL" 0.1
input move:$FOCUS_ARROW click sleep:1 move:1400,620 sleep:0.3 move:1402,622 sleep:0.3 hwheel:20 sleep:1 move:800,300 sleep:0.3
shot subpage_touchpad
check "So do two fingers swiped right on a touchpad" changed subpage subpage_touchpad "$PANEL" 0.1
input key:1 sleep:0.5

# --- Tablet mode: small buttons grow to the size of a finger
input $ALT_SHIFT_S sleep:1.5 move:800,300 sleep:0.3
shot desktop_mode
input key:1 sleep:0.5
# KWin does not change its mode while it runs: the shell is restarted with Kirigami's own switch
kill "$SHELL_PID"
wait "$SHELL_PID" 2>/dev/null
KDE_KIRIGAMI_TABLET_MODE=true start_shell
input $ALT_SHIFT_S sleep:1.5 move:800,300 sleep:0.3
shot tablet_mode
check "The buttons of the quick settings grow" changed desktop_mode tablet_mode "$PANEL" 0.03 # the page is laid out anew
input key:1 sleep:0.5
echo DONE
