#!/usr/bin/env python3
"""Check that a region of a screenshot is a readable dark panel.

Usage: pixels.py IMAGE X,Y,WIDTH,HEIGHT
A light card left in a dark theme raises the average; dark text on a dark background leaves no light pixel.
"""

import sys

from PIL import Image

MAX_AVERAGE = 90
MIN_TEXT = 180


def main():
    """Exit with an error, and say why, when the region is not a readable dark panel."""
    x, y, width, height = map(int, sys.argv[2].split(","))
    region = Image.open(sys.argv[1]).convert("L").crop((x, y, x + width, y + height))
    histogram = region.histogram()
    total = width * height
    average = sum(tone * count for tone, count in enumerate(histogram)) / total
    light = sum(histogram[MIN_TEXT:]) / total
    if average > MAX_AVERAGE or not 0.001 < light < 0.15:
        print(f"  pixels: average {average:.0f} (max {MAX_AVERAGE}), light pixels {light:.1%}")
        sys.exit(1)


if __name__ == "__main__":
    main()
