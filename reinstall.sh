#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"$SCRIPT_DIR/install.sh" && systemctl --user restart plasma-plasmashell && sleep 3 && journalctl --user -u plasma-plasmashell -n 15 --no-pager
