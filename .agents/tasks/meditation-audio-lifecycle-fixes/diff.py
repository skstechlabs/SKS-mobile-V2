#!/usr/bin/env python3
"""Report how much two screenshots differ, so a tap can be judged as landed or
dropped without pulling the images themselves into the transcript.

    ./diff.py a.png b.png
prints the mean absolute difference overall and per horizontal band.
"""
import sys

from PIL import Image, ImageChops, ImageStat

a = Image.open(sys.argv[1]).convert('L')
b = Image.open(sys.argv[2]).convert('L')
d = ImageChops.difference(a, b)
print(f'overall {ImageStat.Stat(d).mean[0]:.2f}')
h = a.size[1]
for i in range(6):
    band = d.crop((0, h * i // 6, a.size[0], h * (i + 1) // 6))
    print(f'band{i} y{h * i // 6}-{h * (i + 1) // 6}: {ImageStat.Stat(band).mean[0]:.2f}')
