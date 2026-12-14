#!/usr/bin/env python3
"""Measure glyph-pixel vs local-background contrast inside one box.

textscan.py needs a flat panel behind the text: it takes each row's modal colour
as the background and skips rows where no single colour dominates. The daily
quote sits on a photograph behind a scrim, so no row has a dominant colour and
textscan reports nothing there.

This script takes the box's modal colour as the background (on a text line that
is the scrim/panel the glyphs sit on, since glyph pixels are a minority of the
area) and the pixel at the given luminance percentile - far tail, i.e. glyph
body - as the ink, then reports the WCAG ratio between the two. Pass a box that
covers one text line, not a whole card, or the percentile picks up whatever else
is bright in the box.

Usage: boxscan.py IMAGE x0 y0 x1 y1 [percentile]   (default 99 = light ink)
       a percentile below 50 measures dark ink on a light background
"""
import sys

from collections import Counter

from PIL import Image

from sample import contrast, luma


def main():
    im = Image.open(sys.argv[1]).convert('RGB')
    x0, y0, x1, y1 = (int(v) for v in sys.argv[2:6])
    pct = float(sys.argv[6]) if len(sys.argv) > 6 else 99.0
    px = im.load()

    pixels = [px[x, y] for y in range(y0, y1) for x in range(x0, x1)]
    bg = Counter(pixels).most_common(1)[0][0]
    ordered = sorted(pixels, key=luma)
    ink = ordered[min(len(ordered) - 1, int(len(ordered) * pct / 100.0))]
    print('box (%d,%d)-(%d,%d)  modal-bg=#%02X%02X%02X  p%g-ink=#%02X%02X%02X'
          '  contrast=%.2f:1'
          % (x0, y0, x1, y1, bg[0], bg[1], bg[2], pct,
             ink[0], ink[1], ink[2], contrast(ink, bg)))


if __name__ == '__main__':
    main()
