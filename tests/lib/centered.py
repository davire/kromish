#!/usr/bin/env python3
"""Check that what appeared between two screenshots is centred on a given column.

Usage: centered.py BEFORE AFTER X   Only the area above the shelf is compared.
"""

import sys

from PIL import Image, ImageChops

SHELF_TOP = 840
TOLERANCE = 6
MIN_CHANGE = 24


def main():
    """Exit with an error, and say why, when nothing appeared or it is off-centre."""
    before, after = (Image.open(path).convert("L").crop((0, 0, 1600, SHELF_TOP)) for path in sys.argv[1:3])
    box = ImageChops.difference(before, after).point(lambda tone: 255 if tone > MIN_CHANGE else 0).getbbox()
    expected = int(sys.argv[3])
    center = (box[0] + box[2]) / 2 if box else None
    if center is None or abs(center - expected) > TOLERANCE:
        print(f"  pixels: new content {box}, centre {center}, expected {expected}")
        sys.exit(1)


if __name__ == "__main__":
    main()
