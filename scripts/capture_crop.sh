#!/usr/bin/env bash
set -euo pipefail

# Usage: capture_crop.sh <output_png> <x_offset_from_left_or_neg_from_right> <y_offset_from_top_or_neg_from_bottom> <width> <height>
OUT="${1:?output path required}"
X_OFF="${2:--640}"
Y_OFF="${3:--240}"
CROP_W="${4:-640}"
CROP_H="${5:-240}"

export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/1000}"

TMP_FULL="/tmp/chromeos_screen.png"
spectacle -b -n -o "$TMP_FULL"

python3 - "$TMP_FULL" "$OUT" "$X_OFF" "$Y_OFF" "$CROP_W" "$CROP_H" <<'EOF'
import sys
from PIL import Image

src, dst, x_off, y_off, cw, ch = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
im = Image.open(src)
w, h = im.size
x1 = (w + x_off) if x_off < 0 else x_off
y1 = (h + y_off) if y_off < 0 else y_off
x2 = min(w, x1 + cw) if cw > 0 else w
y2 = min(h, y1 + ch) if ch > 0 else h
im.crop((max(0, x1), max(0, y1), x2, y2)).save(dst)
EOF
