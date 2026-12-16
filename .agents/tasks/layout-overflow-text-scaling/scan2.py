#!/usr/bin/env python3
"""Paren-balanced sweep: find widget invocations whose own subtree contains
text but whose box cannot grow, and Rows whose text children are inflexible.

Heuristic, not a verdict: every hit must be read by hand.

Usage: scan2.py [fixedheight|rowtext]
"""
import os
import re
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..'))
LIB = os.path.join(ROOT, 'lib')

TEXTISH = re.compile(r'(?<![A-Za-z_])(Text|RichText|SelectableText)\s*\(')
FLEXIBLE = re.compile(r'(?<![A-Za-z_])(Expanded|Flexible|Wrap|Spacer)\s*\(')
HEIGHT = re.compile(r'(?<![A-Za-z_])height:\s*(\d+(?:\.\d+)?)\s*[,)]')


def strip_comments(src):
    out = []
    for line in src.split('\n'):
        s = line.split('//')[0] if line.lstrip().startswith('//') else line
        out.append(s)
    return '\n'.join(out)


def find_calls(src, name):
    """Yield (start_index, end_index) of every `name(` call, paren-balanced."""
    for m in re.finditer(r'(?<![A-Za-z_\.])' + name + r'\s*\(', src):
        i = m.end() - 1
        depth = 0
        j = i
        while j < len(src):
            c = src[j]
            if c == '(':
                depth += 1
            elif c == ')':
                depth -= 1
                if depth == 0:
                    yield (m.start(), j + 1)
                    break
            elif c in '\'"':
                q = c
                j += 1
                while j < len(src) and src[j] != q:
                    if src[j] == '\\':
                        j += 1
                    j += 1
            j += 1


def line_of(src, idx):
    return src.count('\n', 0, idx) + 1


def walk():
    for dirpath, _d, filenames in os.walk(LIB):
        for fn in sorted(filenames):
            if fn.endswith('.dart'):
                yield os.path.join(dirpath, fn)


mode = sys.argv[1] if len(sys.argv) > 1 else 'fixedheight'

for path in sorted(walk()):
    rel = os.path.relpath(path, ROOT)
    src = strip_comments(open(path, encoding='utf-8').read())
    out = []
    if mode == 'fixedheight':
        # A Container/SizedBox with a literal height whose subtree has text.
        for widget in ('Container', 'SizedBox'):
            for a, b in find_calls(src, widget):
                body = src[a:b]
                hm = HEIGHT.search(body)
                if not hm:
                    continue
                # only the box's own height arg, not a nested one
                if not TEXTISH.search(body):
                    continue
                out.append(f'  L{line_of(src, a)} {widget} height:{hm.group(1)}')
    elif mode == 'rowtext':
        # A Row with a direct textish child and no Expanded/Flexible/Wrap at all.
        for a, b in find_calls(src, 'Row'):
            body = src[a:b]
            if TEXTISH.search(body) and not FLEXIBLE.search(body):
                out.append(f'  L{line_of(src, a)} Row with inflexible text')
    if out:
        print(rel)
        for o in out:
            print(o)
