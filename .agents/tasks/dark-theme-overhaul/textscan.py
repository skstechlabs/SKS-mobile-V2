#!/usr/bin/env python3
"""Locate text bands and their foreground/background colours without viewing the image.

For each row the modal colour is taken as the local background; rows where a small
minority of pixels depart strongly from it are text rows. Contiguous text rows are
grouped into bands, and for each band the script prints the band's background colour,
its most extreme foreground pixel, and the WCAG contrast ratio between the two.

Usage: textscan.py IMAGE [y_from] [y_to] [x_from] [x_to]
"""
import sys
from collections import Counter

from PIL import Image

from sample import contrast, luma


def main():
    im = Image.open(sys.argv[1]).convert('RGB')
    y0 = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    y1 = int(sys.argv[3]) if len(sys.argv) > 3 else im.height
    x0 = int(sys.argv[4]) if len(sys.argv) > 4 else 0
    x1 = int(sys.argv[5]) if len(sys.argv) > 5 else im.width
    px = im.load()

    rows = []
    for y in range(y0, y1):
        line = [px[x, y] for x in range(x0, x1)]
        bg, bg_n = Counter(line).most_common(1)[0]
        bl = luma(bg)
        far = [(abs(luma(c) - bl), c, x) for x, c in enumerate(line, start=x0)]
        far.sort(reverse=True, key=lambda t: t[0])
        ink_frac = sum(1 for d, _, _ in far if d > 0.15) / len(line)
        rows.append((y, bg, bg_n / len(line), ink_frac, far[0]))

    band = None
    for y, bg, bg_frac, ink_frac, top in rows:
        is_text = 0.002 < ink_frac < 0.35 and bg_frac > 0.4
        if is_text:
            if band is None:
                band = [y, y, bg, top]
            else:
                band[1] = y
                if top[0] > band[3][0]:
                    band[3] = top
                    band[2] = bg
        elif band is not None:
            emit(band)
            band = None
    if band is not None:
        emit(band)


def emit(band):
    ytop, ybot, bg, (_, fg, fx) = band
    if ybot - ytop < 6:
        return
    print('rows %4d-%4d  panel=#%02X%02X%02X  ink=#%02X%02X%02X @x=%d  contrast=%.2f:1'
          % (ytop, ybot, bg[0], bg[1], bg[2], fg[0], fg[1], fg[2], fx, contrast(fg, bg)))


if __name__ == '__main__':
    main()
