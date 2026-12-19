#!/usr/bin/env bash
# Extracts the texts to translate into po/<domain>.pot, one template per widget, and brings every
# translation (po/<language>/<domain>.po) up to date with it.
#
#   scripts/extract-messages.sh           extract and update the translations
#   scripts/extract-messages.sh --check   change nothing; fail if a template is out of date or a
#                                          translation is incomplete
set -euo pipefail
export LC_ALL=C.UTF-8 # xgettext garbles non-ASCII texts otherwise

for tool in xgettext msgmerge msgattrib; do
    command -v "$tool" >/dev/null 2>&1 || { echo "Missing tool: $tool (install gettext)"; exit 1; }
done

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="${1:-}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
status=0

for widget in "$REPO"/plasma/plasmoids/*/; do
    id="$(basename "$widget")"
    domain="plasma_applet_$id"
    pot="$REPO/po/$domain.pot"
    mapfile -t sources < <(cd "$REPO" && find "plasma/plasmoids/$id" -name '*.qml' -o -name '*.js' | sort)

    # KDE's keywords; QML is read as JavaScript. KDE has its own placeholders (%1): they are no
    # JavaScript formats, which a strict check would refuse.
    (cd "$REPO" && xgettext --from-code=UTF-8 --language=JavaScript --sort-by-file --package-name=Kromish \
        --msgid-bugs-address=https://github.com/davire/kromish/issues --no-wrap --add-location=file \
        -ki18n:1 -ki18nc:1c,2 -ki18np:1,2 -ki18ncp:1c,2,3 \
        --flag=i18n:1:no-javascript-format --flag=i18nc:2:no-javascript-format --flag=i18np:1:no-javascript-format --flag=i18np:2:no-javascript-format \
        --flag=i18ncp:2:no-javascript-format --flag=i18ncp:3:no-javascript-format \
        -o "$WORK/$domain.pot" "${sources[@]}" 2> "$WORK/xgettext.log") || { cat "$WORK/xgettext.log" >&2; exit 1; }
    [ -e "$WORK/$domain.pot" ] || continue # nothing to translate

    if [ "$CHECK" = "--check" ]; then
        # The creation date always differs
        if ! diff -q -I '^"POT-Creation-Date:' "$WORK/$domain.pot" "$pot" >/dev/null 2>&1; then
            echo "Out of date: po/$domain.pot (run scripts/extract-messages.sh)"
            status=1
        fi
    else
        cp "$WORK/$domain.pot" "$pot"
    fi

    for po in "$REPO"/po/*/"$domain.po"; do
        [ -e "$po" ] || continue
        lang="$(basename "$(dirname "$po")")"
        msgmerge --quiet --no-fuzzy-matching --sort-by-file --add-location=file -o "$WORK/merged.po" "$po" "$WORK/$domain.pot"
        missing="$(msgattrib --untranslated --no-obsolete "$WORK/merged.po" | grep -c '^msgid "..*"' || true)"
        if [ "$CHECK" = "--check" ]; then
            if [ "$missing" != 0 ]; then
                echo "Incomplete: po/$lang/$domain.po, $missing text(s) not translated:"
                msgattrib --untranslated --no-obsolete "$WORK/merged.po" | grep '^msgid "..*"' | sed 's/^/  /'
                status=1
            fi
        else
            msgattrib --no-obsolete -o "$po" "$WORK/merged.po"
            [ "$missing" = 0 ] || echo "po/$lang/$domain.po: $missing text(s) to translate"
        fi
    done
done
exit "$status"
