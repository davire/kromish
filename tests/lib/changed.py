#!/usr/bin/env python3
"""Check that a region differs between two screenshots.

Usage: changed.py BEFORE AFTER X,Y,WIDTH,HEIGHT
"""

import sys

from PIL import Image, ImageChops


def main():
    """Exit with 0 when at least a third of the region has changed."""
    x, y, width, height = map(int, sys.argv[3].split(","))
    before, after = (Image.open(path).convert("L").crop((x, y, x + width, y + height)) for path in sys.argv[1:3])
    changed = sum(ImageChops.difference(before, after).histogram()[24:])
    sys.exit(0 if changed > width * height / 3 else 1)


if __name__ == "__main__":
    main()
