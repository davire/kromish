#!/usr/bin/env bash
# Task bar shortcuts on French (AZERTY) and US (QWERTY) keyboards: the same physical keys, Meta and
# the number row, must start the pinned apps. Dolphin is the first one.
set -u
source "$KROMISH_TESTS/lib/shell.sh"
start_shell

layout() { # index in the session's list: 0 French, 1 US
    gdbus call --session --dest org.kde.keyboard --object-path /Layouts --method org.kde.KeyboardLayouts.setLayout "$1" >/dev/null
    sleep 1
    echo "LAYOUT $(gdbus call --session --dest org.kde.keyboard --object-path /Layouts --method org.kde.KeyboardLayouts.getLayout)"
}
dolphins_are() { windows_are org.kde.dolphin "$1"; }

# Physical keys: 2 is "1" in QWERTY and "&" in AZERTY
layout 0
input key:125+2 sleep:3
check "AZERTY: Meta and the first key of the number row start the first app" dolphins_are 1
layout 1
input key:125+2 sleep:3
check "QWERTY: the same keys do too" dolphins_are 2
close_windows
sleep 1
layout 0
input key:125+42+2 sleep:3
check "AZERTY: with Shift too, as Meta+1" dolphins_are 1
close_windows
# Set to do as a click, Meta+1 shows the window it has started rather than start another
configure org.kromish.tasks newWindowOnNumberShortcut false
input key:125+2 sleep:3 key:125+2 sleep:2
check "Meta and a number can do as a click" dolphins_are 1
close_windows
configure org.kromish.tasks newWindowOnNumberShortcut true

# Shortcuts of the status area: Alt+Shift+S, N and C open their view, again closes it
panel_changed() { python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/$1.png" "$KROMISH_OUT/$2.png" 1190,380,410,450; }
input move:800,300 sleep:0.3
shot status_closed
for view in quick-settings:31 notifications:49 calendar:46; do
    name="${view%:*}" key="${view#*:}"
    input key:56+42+"$key" sleep:1.5
    shot "status_$name"
    check "Alt+Shift opens the $name" panel_changed status_closed "status_$name"
    input key:56+42+"$key" sleep:1.5
    shot "status_${name}_closed"
    check "and closes it" eval "! panel_changed status_closed status_${name}_closed"
done
# Meta+Shift+Space: the character search, ready to type ("fire" is the same on both layouts)
input key:125+42+57 sleep:1.5
shot characters_open
input key:33 key:23 key:19 key:18 sleep:1.5
shot characters_found
check "Meta+Shift+Space opens the character search, ready to type" python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/characters_open.png" "$KROMISH_OUT/characters_found.png" 1220,560,350,200 0.05 # emojis on light tiles: the change is light
input key:1 sleep:0.8
check "Do not disturb has its shortcut, to choose" eval 'gdbus call --session --dest org.kde.kglobalaccel --object-path /component/kromish_status --method org.kde.kglobalaccel.Component.shortcutNames | grep -q do-not-disturb'

echo "OWNERS $(gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel --method org.kde.KGlobalAccel.getGlobalShortcutsByKey 268435505)"
echo "SHORTCUTS $(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/kromish_tasks --method org.kde.kglobalaccel.Component.allShortcutInfos | grep -oE "'kromish-task-1'[^)]*")"
check "No QML error in the shell" eval '! grep -E "org\.kromish.*(TypeError|ReferenceError|is not|Cannot)" "$KROMISH_OUT/plasmashell.log"'
echo "DONE"
