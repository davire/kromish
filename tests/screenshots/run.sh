#!/usr/bin/env bash
# Takes the screenshots that show the network, in a test session with made-up network names, so
# that nobody's own Wi-Fi or VPN ends up in the documentation.
# Not part of the default suite:  tests/run.sh screenshots  then copy them from tests/.out/screenshots
# to docs/screenshots.
set -u
source "$KROMISH_TESTS/lib/shell.sh"

mkdir -p "$KROMISH_SESSION/bin"
cat > "$KROMISH_SESSION/bin/nmcli" <<'EOF'
#!/bin/sh
case "$*" in
    *"connection show --active"*) echo "802-11-wireless:Home Wi-Fi" ;;
    *"NAME,TYPE,STATE connection show"*) echo "Home Wi-Fi:802-11-wireless:activated"; echo "Work VPN:vpn:" ;;
    *"wifi list"*) echo "yes:80:WPA2:Home Wi-Fi" ;;
esac
EOF
chmod +x "$KROMISH_SESSION/bin/nmcli"
export PATH="$KROMISH_SESSION/bin:$PATH"

start_shell
input move:1533,868 click sleep:2 move:800,300 sleep:0.5
shot desktop-light
python3 - "$KROMISH_OUT" <<'EOF'
import sys
from PIL import Image

folder = sys.argv[1]
Image.open(f"{folder}/desktop-light.png").crop((1180, 300, 1600, 900)).save(f"{folder}/quicksettings.png")
EOF
echo "PASS Screenshots taken"
echo "DONE"
