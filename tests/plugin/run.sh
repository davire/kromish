#!/usr/bin/env bash
# Plugin test: fake D-Bus services and a fake, slow nmcli.
export PATH="$KROMISH_TESTS/plugin/bin:$PATH"
python3 "$KROMISH_TESTS/plugin/test_plugin.py"
