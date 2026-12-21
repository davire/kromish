#!/usr/bin/env bash
# Runs the Kromish tests in isolated virtual sessions: the user's desktop is never touched.
# Usage: tests/run.sh [-j JOBS] [lint] [plugin] [tasks] [attention] [status] [vpn] [touch] [tray] [shell] [popups] [keys] [rescue] [dictation] [inputmethod] [uninstall] [screenshots]
#   No test named: all but screenshots. Each test has its own session, so several run at once:
#   JOBS of them (4 by default, at most half the processors; -j 1 runs one after the other).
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
# Only the inputmethod test needs it, and it needs the Wayland headers: without them, say so and go on
if cmake -S "$REPO/input-method" -B "$TESTS/.build/input-method" -G Ninja -Wno-dev > "$TESTS/.build/input-method.log" 2>&1; then
    cmake --build "$TESTS/.build/input-method" >/dev/null
else
    echo "    The input method is not built (libwayland-dev, wayland-protocols?): see tests/.build/input-method.log"
fi

jobs=$(( $(nproc) / 2 ))
[ "$jobs" -le 4 ] || jobs=4
[ "$jobs" -ge 1 ] || jobs=1
if [ "${1:-}" = "-j" ]; then
    jobs="${2:?-j needs a number}"
    shift 2
fi

failed=0
all=0
# The longest first, so that the others fill the time they take
[ $# -gt 0 ] || { all=1; set -- shell status tray rescue popups attention keys tasks touch vpn plugin lint dictation inputmethod uninstall; }
for test in "$@"; do
    if [ ! -x "$TESTS/$test/run.sh" ]; then
        echo "Unknown test: $test. Available: $(cd "$TESTS" && ls -d */run.sh | sed 's#/run.sh##' | tr '\n' ' ')" >&2
        exit 2
    fi
done
run_one() {
    export KROMISH_OUT="$TESTS/.out/$1"
    rm -rf "$KROMISH_OUT"
    mkdir -p "$KROMISH_OUT"
    local input_method=""
    [ "$1" = inputmethod ] && input_method="$TESTS/.build/input-method/kromish-input-method"
    KROMISH_INPUT_METHOD="$input_method" "$TESTS/lib/session.sh" "$TESTS/$1/run.sh" || true # judged on the results below
}
for test in "$@"; do
    while [ "$(jobs -rp | wc -l)" -ge "$jobs" ]; do wait -n || true; done
    run_one "$test" &
done
wait

# The results, in the order of the tests
for test in "$@"; do
    echo "==> $test"
    log="$TESTS/.out/$test/session.log"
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
