#!/usr/bin/env python3
"""Static sweep for layout-overflow / text-scaling risks across lib/**.dart.

Pure heuristics; every hit is a candidate to be read by hand, not a verdict.
"""
import os
import re
import sys
from collections import defaultdict

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..')
LIB = os.path.normpath(os.path.join(ROOT, 'lib'))

# (rule id, description, compiled regex)
RULES = [
    ('FIXEDH', 'fixed pixel height on a Container/SizedBox', re.compile(r'^\s*height:\s*\d+(\.\d+)?\s*,')),
    ('POSBOT', 'Positioned/padding anchored to a hardcoded bottom offset', re.compile(r'bottom:\s*(\d{2,})')),
    ('ELLIPSIS', 'TextOverflow.ellipsis', re.compile(r'TextOverflow\.ellipsis')),
    ('FADE', 'TextOverflow.fade/clip', re.compile(r'TextOverflow\.(fade|clip)')),
    ('MAXLINES', 'maxLines on a Text', re.compile(r'maxLines:\s*\d')),
    ('FITTED', 'FittedBox shrink-to-fit', re.compile(r'FittedBox')),
    ('SAFEAREA', 'SafeArea', re.compile(r'SafeArea\(')),
    ('MQBOT', 'reads MediaQuery bottom padding/viewInsets', re.compile(r'padding\.bottom|viewInsets\.bottom|viewPadding\.bottom')),
    ('SCROLL', 'scroll view', re.compile(r'SingleChildScrollView|ListView|CustomScrollView|GridView|PageView')),
    ('NOSCROLLCOL', 'Column with mainAxisAlignment spaceBetween/spaceAround/spaceEvenly', re.compile(r'mainAxisAlignment:\s*MainAxisAlignment\.space')),
    ('EXPANDED', 'Expanded/Flexible', re.compile(r'Expanded\(|Flexible\(')),
    ('ROW', 'Row(', re.compile(r'Row\(')),
    ('TEXTW', 'Text(', re.compile(r'(?<![A-Za-z])Text\(|RichText\(')),
    ('ASPECT', 'AspectRatio', re.compile(r'AspectRatio\(')),
    ('STACKEXP', 'Stack(fit: StackFit.expand)', re.compile(r'StackFit\.expand')),
    ('RESIZE', 'resizeToAvoidBottomInset', re.compile(r'resizeToAvoidBottomInset')),
    ('EXTENDBODY', 'extendBody', re.compile(r'extendBody')),
    ('BOTTOMNAVBAR', 'bottomNavigationBar', re.compile(r'bottomNavigationBar')),
]

counts = defaultdict(lambda: defaultdict(int))
hits = defaultdict(list)
files = []
for dirpath, _dirnames, filenames in os.walk(LIB):
    for fn in sorted(filenames):
        if fn.endswith('.dart'):
            files.append(os.path.join(dirpath, fn))

for path in sorted(files):
    rel = os.path.relpath(path, ROOT)
    with open(path, encoding='utf-8') as fh:
        lines = fh.readlines()
    for i, line in enumerate(lines, 1):
        if line.lstrip().startswith('//'):
            continue
        for rid, _desc, rx in RULES:
            if rx.search(line):
                counts[rel][rid] += 1
                hits[(rel, rid)].append(i)

mode = sys.argv[1] if len(sys.argv) > 1 else 'summary'

if mode == 'summary':
    print(f'files scanned: {len(files)}')
    hdr = ['file'] + [r[0] for r in RULES]
    print('\t'.join(hdr))
    for rel in sorted(counts):
        row = [rel] + [str(counts[rel][r[0]]) or '0' for r in RULES]
        print('\t'.join(row))
elif mode == 'rule':
    rid = sys.argv[2]
    for (rel, r), ls in sorted(hits.items()):
        if r == rid:
            print(f'{rel}: {ls}')
