"""Summarize captures/*.log with the field layout in docs/protocol.md."""
import glob, os
from collections import Counter
for f in sorted(glob.glob(os.path.join(os.path.dirname(__file__), '..', 'captures', '*.log'))):
    R = []
    for l in open(f):
        p = l.split(); R.append((float(p[0]), p[1], [int(x, 16) for x in p[2:]]))
    print(f'\n== {os.path.basename(f)} n={len(R)} ids={dict(Counter((r[1], len(r[2])) for r in R))}')
    if not R: continue
    dt = sorted(b[0]-a[0] for a, b in zip(R, R[1:]))
    print('median gap ms', round(dt[len(dt)//2]*1000, 1))
    D = [r for r in R if len(r[2]) >= 15]
    w = lambda b, i: b[i] << 8 | b[i+1]
    for name, i in (('x', 1), ('y', 3), ('raw', 5), ('b7', 7)):
        v = [w(r[2], i) for r in D]; print(name, min(v), max(v), end='; ')
    print('\nb9', dict(Counter(hex(r[2][9]) for r in D)), 'b10', dict(Counter(hex(r[2][10]) for r in D).most_common(6)))
    runs, prev = [], None
    for t, _, b in D:
        k = (b[9], b[11], b[12], w(b, 5) < 1450)
        if k != prev: runs.append(f'{t:.2f}s b9={b[9]:x} b11={b[11]:02x} b12={b[12]:02x} down={k[3]} x={w(b,1)} y={w(b,3)} raw={w(b,5)}'); prev = k
    print(f'{len(runs)} state changes'); print('\n'.join(runs[:45]))
