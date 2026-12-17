#!/usr/bin/env python3
"""Check the filled part of a slider on a screenshot.

Usage: slider.py IMAGE X,Y,WIDTH PERCENT
"""

import sys

from PIL import Image

TOLERANCE = 3


def main():
    """Find where the colour changes along the slider, away from its rounded end."""
    x, y, width = map(int, sys.argv[2].split(","))
    row = Image.open(sys.argv[1]).convert("RGB")
    blueness = [row.getpixel((x + i, y - 15))[2] - row.getpixel((x + i, y - 15))[0] for i in range(width)]
    filled = max((i for i, tone in enumerate(blueness) if tone > 40), default=0)
    # The end is round: 15 pixels above the middle, it stops a little before its tip
    percent = (filled + 8) / width * 100
    if abs(percent - int(sys.argv[3])) > TOLERANCE:
        print(f"  pixels: slider at {percent:.0f} %, expected {sys.argv[3]} %")
        sys.exit(1)


if __name__ == "__main__":
    main()
