#!/usr/bin/env python3
"""Where a row of the dictation view is on a screenshot: x,y to click.

The view opens above or below the microphone, as there is room for it: its rows are found from
the bottom of the view. Usage: view_row.py <screenshot> <pixels above the bottom of the view> [x]
"""

import sys

from PIL import Image

image = Image.open(sys.argv[1]).convert("L")
X = 250  # the middle of the view

def black(y: int) -> bool:
    return image.getpixel((X, y)) < 40  # the empty desktop of the test session


# The bottom of the view: its last light row, followed by the empty desktop or the screen's edge
bottom = None
for y in range(image.height):
    if image.getpixel((X, y)) > 200 and all(black(z) for z in range(y + 1, min(image.height, y + 30))):
        bottom = y
        break
if bottom is None:
    sys.exit("no view on the screenshot")
x = sys.argv[3] if len(sys.argv) > 3 else "112"
print(f"{x},{bottom - int(sys.argv[2])}")
