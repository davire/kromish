#!/usr/bin/env bash
# Task bar test: the real main.qml in a plain window, with real clicks, two activities and two apps.
set -u

APP="$KROMISH_SESSION/tasks"
python3 "$KROMISH_TESTS/tasks/standalone.py" "$KROMISH_REPO/plasma/plasmoids/org.kromish.tasks/contents/ui" "$APP/app"
cp "$KROMISH_TESTS/tasks/tst_tasks.qml" "$APP/"

qdbus6 org.kde.ActivityManager /ActivityManager/Activities AddActivity Other >/dev/null
kcalc &
kwrite &
sleep 4
/usr/lib/qt6/bin/qmltestrunner -input "$APP/tst_tasks.qml" 2>&1 \
    | sed -E -e 's/^QDEBUG : [^ ]+ qml: (PASS|FAIL) /\1 /' -e 's/^Totals:/DONE &/'
