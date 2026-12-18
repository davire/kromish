"""Exit 0 when two screenshots are the same, in a region or as a whole.

Usage: same.py BEFORE AFTER [X,Y,WIDTH,HEIGHT]
"""
import sys

from PIL import Image, ImageChops

before, after = (Image.open(path).convert("RGB") for path in sys.argv[1:3])
if len(sys.argv) > 3:
    x, y, width, height = (int(value) for value in sys.argv[3].split(","))
    before, after = (image.crop((x, y, x + width, y + height)) for image in (before, after))
sys.exit(0 if ImageChops.difference(before, after).getbbox() is None else 1)
