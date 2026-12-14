#!/usr/bin/env python3
"""Pick a device-point Y where a drag will reach the Home page's own scroll view.

Home nests several scrollables (the spiritual-calendar card, the Daily Sadhana
card, the horizontal carousels); a drag started inside one of them is claimed by
that card and the page itself does not move. The page's left margin strip is the
one column that belongs to the outer scroll view, so this script scans column
x = 24 px (8 pt) upward from the bottom of the content area and returns the
lowest Y whose colour is still the page background - i.e. a margin pixel with no
card over it.

Usage: pickstart.py IMAGE   -> prints a device-point Y (fallback 700)
"""
import sys

from PIL import Image

# iPhone 17 Pro: 1206 x 2622 px for 402 x 874 pt.
PX_PER_PT = 3
CONTENT_TOP_PT = 200
CONTENT_BOTTOM_PT = 760
COLUMN_PX = 24


def main():
    im = Image.open(sys.argv[1]).convert('RGB')
    px = im.load()
    # The page background is whatever colour dominates that margin column.
    column = [px[COLUMN_PX, y * PX_PER_PT] for y in range(CONTENT_TOP_PT, CONTENT_BOTTOM_PT)]
    bg = max(set(column), key=column.count)
    for y in range(CONTENT_BOTTOM_PT, CONTENT_TOP_PT + 60, -1):
        band = [px[COLUMN_PX, (y - d) * PX_PER_PT] for d in range(0, 40)]
        if all(max(abs(c[i] - bg[i]) for i in range(3)) <= 2 for c in band):
            print(y)
            return
    print(700)


if __name__ == '__main__':
    main()
