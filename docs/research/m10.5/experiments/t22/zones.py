# zones.py <self.csv> [seconds]: a Tracy self-time export grouped by where the time goes (ms per second of capture).
import csv, sys, collections
rows = list(csv.DictReader(open(sys.argv[1]))); secs = float(sys.argv[2]) if len(sys.argv) > 2 else 10.0
c = collections.Counter()
for x in rows:
    f = x['src_file'].split('/')[-1]; n = x['name']; v = int(x['total_ns']) / 1e6 / secs
    if n == 'threads::chunk': k = 'pool chunks (workers)'
    elif n.startswith('threads::'): k = 'step thread'
    elif f.endswith('.rs'): k = 'native, main'
    elif f.endswith('.gd'): k = 'GDScript, main'
    elif 'render' in f or 'rendering' in f or 'draw' in n.lower(): k = 'render'
    else: k = 'engine other'
    c[k] += v
for k, v in c.most_common(): print(f'{k:22} {v:7.1f} ms/s')
rows.sort(key=lambda x: -int(x['total_ns']))
for x in rows[:int(sys.argv[3]) if len(sys.argv) > 3 else 15]:
    print(f"  {int(x['total_ns']) / 1e6 / secs:6.1f} ms/s {int(x['counts']):7} {x['name'][:50]}")
