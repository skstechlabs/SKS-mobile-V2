#!/usr/bin/env python3
"""Screenshot comparison helper for the dark-theme runtime verification.

Usage:
  compare.py diff A.png B.png [--crop-top N]   -> identical / differing-pixel count
  compare.py stats A.png [...]                 -> mean luminance per image
"""
import sys

from PIL import Image, ImageChops


def load(path, crop_top=0):
    im = Image.open(path).convert('RGB')
    if crop_top:
        im = im.crop((0, crop_top, im.width, im.height))
    return im


def cmd_diff(args):
    crop_top = 0
    if '--crop-top' in args:
        i = args.index('--crop-top')
        crop_top = int(args[i + 1])
        args = args[:i] + args[i + 2:]
    a, b = load(args[0], crop_top), load(args[1], crop_top)
    if a.size != b.size:
        print('SIZE MISMATCH %s vs %s' % (a.size, b.size))
        return
    diff = ImageChops.difference(a, b)
    bbox = diff.getbbox()
    total = a.width * a.height
    if bbox is None:
        print('IDENTICAL (%dx%d, %d px)' % (a.width, a.height, total))
        return
    # count pixels that differ at all, and those differing by more than 8/255
    differing = sum(1 for px in diff.getdata() if px != (0, 0, 0))
    strong = sum(1 for px in diff.getdata() if max(px) > 8)
    print('DIFFERS: %d/%d px any (%.4f%%), %d px >8/255 (%.4f%%), bbox=%s'
          % (differing, total, 100.0 * differing / total,
             strong, 100.0 * strong / total, bbox))


def cmd_stats(args):
    for path in args:
        im = load(path)
        g = im.convert('L')
        px = list(g.getdata())
        mean = sum(px) / len(px)
        print('%-52s mean_luma=%6.2f  min=%3d max=%3d' % (path, mean, min(px), max(px)))


if __name__ == '__main__':
    {'diff': cmd_diff, 'stats': cmd_stats}[sys.argv[1]](sys.argv[2:])
