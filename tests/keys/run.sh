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

echo "OWNERS $(gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel --method org.kde.KGlobalAccel.getGlobalShortcutsByKey 268435505)"
echo "SHORTCUTS $(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/kromish_tasks --method org.kde.kglobalaccel.Component.allShortcutInfos | grep -oE "'kromish-task-1'[^)]*")"
check "No QML error in the shell" eval '! grep -E "org\.kromish.*(TypeError|ReferenceError|is not|Cannot)" "$KROMISH_OUT/plasmashell.log"'
echo "DONE"
