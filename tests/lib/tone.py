"""Check whether a point of a screenshot is dark or light.

Usage: tone.py IMAGE X,Y dark|light
"""
import sys

from PIL import Image

image, point, wanted = sys.argv[1], sys.argv[2], sys.argv[3]
x, y = (int(value) for value in point.split(","))
tone = sum(Image.open(image).convert("RGB").getpixel((x, y))) // 3
if (tone < 90) if wanted == "dark" else (tone > 170):
    sys.exit(0)
print(f"  pixels: tone {tone} at {point}, expected {wanted}")
sys.exit(1)
