#!/usr/bin/env bash
/home/david/code/chromeos/install.sh && systemctl --user restart plasma-plasmashell && sleep 3 && journalctl --user -u plasma-plasmashell -n 15 --no-pager
