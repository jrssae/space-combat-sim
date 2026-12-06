# parse.py: T22's runs -> one line per cfg and mode (means of the reps). Headless: bench summary; windowed: probe json.
import json, glob, os, re, statistics as st, collections
R = '/media/bonnet/Code/space-combat-sim/reports/scratch'
OUT = os.environ.get('OUT', R + '/t22-results'); PERF = R + '/t22/reports/perf/t22'
rows = collections.defaultdict(list)
for log in sorted(glob.glob(OUT + '/*.log')):
    tag = os.path.basename(log)[:-4]; cfg, mode, rep = tag.rsplit('_', 2)
    t = open(log).read(); errs = len(re.findall(r'^(ERROR|SCRIPT ERROR)', t, re.M))
    if mode in ('b200', 'b500'):
        f = f'{PERF}/{tag}/summary.json'
        if not os.path.exists(f): continue
        d = json.load(open(f)); s = d['stages']
        rows[(mode, cfg)].append(dict(tps=d['ticks'] / d['wall_s'], med=s['tick']['median_us'] / 1e3, p99=s['tick']['p99_us'] / 1e3,
            fl=s['flight']['mean_us'] / 1e3, hit=s['hit']['mean_us'] / 1e3, phys=s['physics']['mean_us'] / 1e3,
            ai=s['ai']['mean_us'] / 1e3, err=errs))
    else:
        f = f'{OUT}/{tag}.json'
        if not os.path.exists(f): continue
        d = json.load(open(f)); rows[(mode, cfg)].append(dict(fps=d['fps'], tps=d.get('tps', 0), med=d['ms_med'], p95=d['ms_p95'], vram=d.get('vram_mb', 0), err=errs))
for (mode, cfg), rs in sorted(rows.items()):
    m = {k: st.mean(r[k] for r in rs) for k in rs[0]}
    print(f'{mode:4} {cfg:14} n={len(rs)} ' + ' '.join(f'{k} {v:.2f}' for k, v in m.items()))
