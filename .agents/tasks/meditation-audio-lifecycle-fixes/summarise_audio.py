#!/usr/bin/env python3
"""Turns a watch_audio.sh sample file into per-player 'started' runs.

A run is a contiguous stretch of samples where one piid reports state:started.
Its length is the playback duration AudioFlinger observed, which is what
identifies a cue: 41 s = English start, 2 s = English end, 43 s = Telugu start,
9 s = Telugu end, and 8000 Hz = the silent keep-alive rather than a cue at all.

Usage: summarise_audio.py <samples.tsv>
"""
import sys
from collections import defaultdict

path = sys.argv[1]
rows = []
with open(path) as fh:
    for line in fh:
        if line.startswith('#') or line.startswith('epoch'):
            continue
        parts = line.rstrip('\n').split('\t')
        if len(parts) < 7:
            continue
        rows.append({
            't': float(parts[1]), 'piid': parts[2], 'state': parts[3],
            'sr': parts[4], 'cm': parts[5], 'focus': parts[6],
        })

by_piid = defaultdict(list)
for r in rows:
    by_piid[r['piid']].append(r)

print(f'{"piid":>6} {"kind":<12} {"from":>7} {"to":>7} {"len":>6}  states')
for piid, samples in sorted(by_piid.items(), key=lambda kv: int(kv[0])):
    runs, cur = [], None
    for s in samples:
        if s['state'] == 'started':
            if cur is None:
                cur = {'from': s['t'], 'to': s['t'], 'sr': s['sr'], 'cm': s['cm']}
            else:
                cur['to'] = s['t']
                if s['sr'] != '0':
                    cur['sr'] = s['sr']
        elif cur is not None:
            runs.append(cur)
            cur = None
    if cur is not None:
        runs.append(cur)
    for run in runs:
        kind = 'keep-alive' if run['sr'] == '8000' else (
            'cue(48k)' if run['sr'] == '48000' else f'?({run["sr"]})')
        print(f'{piid:>6} {kind:<12} {run["from"]:>7.1f} {run["to"]:>7.1f} '
              f'{run["to"] - run["from"]:>6.1f}')
    if not runs:
        states = sorted({s['state'] for s in samples})
        print(f'{piid:>6} {"-":<12} {"":>7} {"":>7} {"":>6}  {",".join(states)}')

focus = [(r['t'], r['focus']) for r in rows]
if focus:
    changes = [focus[0]]
    for t, f in focus[1:]:
        if f != changes[-1][1]:
            changes.append((t, f))
    print('\nfocus-stack entries for com.spiritual.app over time:')
    for t, f in changes:
        print(f'  t={t:>6.1f}  {f}')
