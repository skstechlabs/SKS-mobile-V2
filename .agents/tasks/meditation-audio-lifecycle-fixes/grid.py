#!/usr/bin/env python3
"""Overlay a device-pixel coordinate grid on a simulator screenshot.

Reading a tap target off a raw screenshot by eye is guesswork; this draws
labelled grid lines in *device pixels* (the same unit ios_ui.sh tap takes) and
downscales the result so it is cheap to look at.

    ./grid.py shot.png out.png [x0 y0 x1 y1] [step]
"""
import sys

from PIL import Image, ImageDraw

src, out = sys.argv[1], sys.argv[2]
img = Image.open(src).convert('RGB')
box = [int(v) for v in sys.argv[3:7]] if len(sys.argv) >= 7 else [0, 0, *img.size]
step = int(sys.argv[7]) if len(sys.argv) >= 8 else 100
x0, y0, x1, y1 = box
crop = img.crop((x0, y0, x1, y1))
d = ImageDraw.Draw(crop)
for x in range(x0 - x0 % step, x1, step):
    d.line([(x - x0, 0), (x - x0, y1 - y0)], fill=(255, 0, 0), width=2)
    d.text((x - x0 + 4, 4), str(x), fill=(255, 0, 0))
for y in range(y0 - y0 % step, y1, step):
    d.line([(0, y - y0), (x1 - x0, y - y0)], fill=(0, 0, 255), width=2)
    d.text((4, y - y0 + 4), str(y), fill=(0, 0, 255))
w = 520
crop.resize((w, int((y1 - y0) * w / (x1 - x0)))).save(out)
print(f'{out} {box} step={step}')
