#!/usr/bin/env python3
"""Measure glyph contrast over a NOISY ground (a photograph behind a scrim).

`textscan.py` needs a flat panel, and `boxscan.py` needs the ground to be the
box's modal colour. Neither holds on the daily-quote card: the ground there is
a photograph, where no single colour repeats more than ~10 times across a
960 px row, while the ink repeats 60+ times — so the modal colour of a glyph
row is the INK, and boxscan reports ink-vs-ink at 1.00:1.

This script splits each row on luminance instead of on frequency: the top 0.5%
of pixels by luminance are the glyph body, the rest are the ground. Two ground
figures are printed, because the quote card's ground is not one colour: its
median (the scrim the glyphs actually sit on for most of their length) and its
brightest decile (the warm ornament and the lit edge of the photograph behind
the scrim, which a few glyph pixels overlap). Both contrast ratios are given
rather than one averaged number.

Usage: quotescan.py IMAGE x0 y0 x1 y1 [row_step]
"""
import sys

from PIL import Image

from sample import contrast, luma


def main():
    im = Image.open(sys.argv[1]).convert('RGB')
    x0, y0, x1, y1 = (int(v) for v in sys.argv[2:6])
    step = int(sys.argv[6]) if len(sys.argv) > 6 else 1
    px = im.load()

    for y in range(y0, y1, step):
        row = [px[x, y] for x in range(x0, x1)]
        row.sort(key=luma)
        ink = row[int(len(row) * 0.995)]
        ground = row[: int(len(row) * 0.90)]
        if not ground:
            continue
        mid = ground[len(ground) // 2]
        hi = ground[-1]
        if luma(ink) - luma(hi) < 0.05:
            continue  # no glyph in this row, only ground
        print(
            'row %4d  ink=#%02X%02X%02X  on scrim #%02X%02X%02X %.2f:1  '
            '| on brightest ground #%02X%02X%02X %.2f:1'
            % (y, *ink, *mid, contrast(ink, mid), *hi, contrast(ink, hi))
        )


main()
