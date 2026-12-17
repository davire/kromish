#!/usr/bin/env python3
"""Check whether a region of a screenshot holds vivid red, orange or green.

Usage: colorful.py IMAGE X,Y,WIDTH,HEIGHT red|orange|green|none
"""

import sys

from PIL import Image

MIN_PIXELS = 40


def main():
    """Exit with an error, and say why, when the region does not hold exactly what is expected."""
    x, y, width, height = map(int, sys.argv[2].split(","))
    pixels = list(Image.open(sys.argv[1]).convert("RGB").crop((x, y, x + width, y + height)).getdata())
    found = {
        "red": sum(r - max(g, b) > 90 and g < 85 for r, g, b in pixels),
        "orange": sum(r - b > 130 and 85 <= g <= 190 for r, g, b in pixels),
        "green": sum(g - max(r, b) > 70 for r, g, b in pixels),
    }
    present = [name for name, count in found.items() if count >= MIN_PIXELS] or ["none"]
    if present != [sys.argv[3]]:
        print(f"  pixels: {found}, expected {sys.argv[3]}")
        sys.exit(1)


if __name__ == "__main__":
    main()
