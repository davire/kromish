#!/usr/bin/env bash
# Task bar test: the real main.qml in a plain window, with real clicks, two activities and two desktops.
set -u

APP="$KROMISH_SESSION/tasks"
python3 "$KROMISH_TESTS/tasks/standalone.py" "$KROMISH_REPO/plasma/plasmoids/org.kromish.tasks/contents/ui" "$APP/app"
cp "$KROMISH_TESTS/tasks/tst_tasks.qml" "$APP/"

qdbus6 org.kde.ActivityManager /ActivityManager/Activities AddActivity Other >/dev/null
qdbus6 org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.createDesktop 1 Deux
kcalc &
kate -n &
sleep 3
# A second Kate, more recent, on the other desktop
kate -n &
sleep 3
script="$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$KROMISH_TESTS/tasks/second-desktop.js" second)"
qdbus6 org.kde.KWin "/Scripting/Script$script" org.kde.kwin.Script.run >/dev/null
sleep 1
cd "$KROMISH_OUT"
/usr/lib/qt6/bin/qmltestrunner -input "$APP/tst_tasks.qml" 2>&1 \
    | sed -E -e 's/^QDEBUG : [^ ]+ qml: (PASS|FAIL) /\1 /' -e 's/^Totals:/DONE &/'
