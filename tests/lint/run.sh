#!/usr/bin/env bash
# Looks for properties that do not exist. QML reads them as "undefined" without any error, so a control
# can look fine and do nothing: volume, brightness and "do not disturb" were in that state.
set -u

# Known to exist, though qmllint cannot tell: widget settings, and what a delegate declares, as it only
# sees the generic type of delegates taken from a list
known='KConfigPropertyMap|not found on type "QObject"|Member "model" not found on type "QQuickItem"'

cd "$KROMISH_REPO" || exit 1
found="$(/usr/lib/qt6/bin/qmllint -I "$KROMISH_QML" plasma/plasmoids/*/contents/ui/*.qml 2>&1 | grep '\[missing-property\]' | grep -vE "$known")"
if [ -z "$found" ]; then
    echo "PASS Every property used exists"
else
    echo "FAIL Every property used exists"
    sed -E 's#^.*contents/ui/#  active: #' <<< "$found"
fi

# Every text has its French translation, and the templates for translators are up to date
if found="$("$KROMISH_REPO/scripts/extract-messages.sh" --check)"; then
    echo "PASS Translations are complete"
else
    echo "FAIL Translations are complete"
    sed 's/^/  active: /' <<< "$found"
fi
echo "DONE"
