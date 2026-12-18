#!/usr/bin/env bash
set -u

if python3 "$KROMISH_REPO/tests/dictation/test_daemon.py" >"$KROMISH_OUT/dictation.log" 2>&1; then
    echo "PASS Dictation daemon, hardware tiers, glossary and Unix socket"
else
    echo "FAIL Dictation daemon, hardware tiers, glossary and Unix socket"
    sed 's/^/  active: /' "$KROMISH_OUT/dictation.log"
fi
echo "DONE"
