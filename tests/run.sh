#!/usr/bin/env bash
# Runs the Kromish tests in isolated virtual sessions: the user's desktop is never touched.
# Usage: tests/run.sh [lint] [plugin] [tasks] [attention] [status] [tray] [shell] [popups] [keys] [rescue] [uninstall] [screenshots]   (no argument: all but screenshots)
# Screenshots and logs are kept in tests/.out/<test>/.
set -euo pipefail

TESTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$TESTS")"
export KROMISH_REPO="$REPO" KROMISH_TESTS="$TESTS"

for tool in cmake ninja kwin_wayland dbus-run-session plasmashell spectacle wl-copy wl-paste gdbus curl python3; do
    command -v "$tool" >/dev/null || { echo "Missing tool: $tool" >&2; exit 2; }
done

echo "==> Building the plugin"
export KROMISH_QML="$TESTS/.build/qml"
cmake -S "$REPO/plugins/kromish-tray" -B "$TESTS/.build/plugin" -G Ninja -DCMAKE_INSTALL_PREFIX="$KROMISH_QML" -Wno-dev >/dev/null 2>&1
cmake --build "$TESTS/.build/plugin" >/dev/null
cmake --install "$TESTS/.build/plugin" >/dev/null

failed=0
all=0
[ $# -gt 0 ] || { all=1; set -- lint plugin tasks attention status tray shell popups keys rescue uninstall; }
for test in "$@"; do
    if [ ! -x "$TESTS/$test/run.sh" ]; then
        echo "Unknown test: $test. Available: $(cd "$TESTS" && ls -d */run.sh | sed 's#/run.sh##' | tr '\n' ' ')" >&2
        exit 2
    fi
done
for test in "$@"; do
    echo "==> $test"
    export KROMISH_OUT="$TESTS/.out/$test"
    log="$KROMISH_OUT/session.log"
    rm -rf "$KROMISH_OUT"
    mkdir -p "$KROMISH_OUT"
    "$TESTS/lib/session.sh" "$TESTS/$test/run.sh" || true # judged on the results below
    grep -E '^((PASS|FAIL) [^ ]|  (order|clipboard|pixels|active):)' "$log" || true
    # Each test ends with DONE: without it, a crash or a timeout could pass for a success
    if ! grep -q '^DONE' "$log" || ! grep -q '^PASS ' "$log" || grep -q '^FAIL' "$log"; then
        echo "FAILED: $test, see $log"
        failed=1
    fi
done
if [ "$failed" = 0 ]; then
    echo "==> All tests passed"
    # Known to work with these versions of Plasma and Qt: the login check compares with them
    if [ "$all" = 1 ]; then "$REPO/scripts/check-versions.sh" --record; fi
fi
exit "$failed"
