#!/usr/bin/env python3
"""Sample pixel colours at given coordinates from a screenshot.

Usage: sample.py IMAGE x,y [x,y ...]
"""
import sys

from PIL import Image


def luma(rgb):
    def lin(c):
        c = c / 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(v) for v in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = luma(a) + 0.05, luma(b) + 0.05
    return max(la, lb) / min(la, lb)


if __name__ == '__main__':
    im = Image.open(sys.argv[1]).convert('RGB')
    for spec in sys.argv[2:]:
        x, y = (int(v) for v in spec.split(','))
        rgb = im.getpixel((x, y))
        print('%s (%4d,%4d) rgb=%-16s hex=#%02X%02X%02X relLuma=%.4f'
              % (sys.argv[1].split('/')[-1], x, y, rgb, rgb[0], rgb[1], rgb[2], luma(rgb)))
