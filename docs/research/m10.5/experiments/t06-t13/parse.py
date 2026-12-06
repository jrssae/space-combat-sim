import json, glob, re, statistics as st, os, sys
R='results'; P='/media/bonnet/Code/space-combat-sim/reports/scratch/t06/reports/perf/t06'
cfgs=['E_stock','F_stock','F_lto','F_pgo','F_lazy','T_lazy','TT_lazy','TT_lazyT']
def bench(tag):
    f=f'{P}/{tag}/summary.json'
    if not os.path.exists(f): return None
    d=json.load(open(f)); s=d['stages']
    return dict(tps=d['ticks']/d['wall_s'], med=s['tick']['median_us']/1000, p99=s['tick']['p99_us']/1000,
                fl=s['flight']['mean_us']/1000, hit=s['hit']['mean_us']/1000, phys=s['physics']['mean_us']/1000)
def cap(tag):
    t=open(f'{R}/{tag}.log').read()
    fps=[float(x) for x in re.findall(r'Project FPS: (\d+)', t)]
    ticks=[int(x) for x in re.findall(r'perf.tick_us = (\d+)', t)]
    if len(fps)<20: return None
    w=fps[-16:-1]  # the last 15 s
    return dict(fps=st.mean(w), ms=1000/st.mean(w), tick=st.median(ticks)/1000 if ticks else float('nan'), n=len(fps))
for mode in ['b200','b500']:
    print(mode)
    for c in cfgs:
        rs=[bench(f'{c}_{mode}_r{r}') for r in (1,2)]
        rs=[r for r in rs if r]
        if not rs: print(c,'missing'); continue
        m={k:st.mean(r[k] for r in rs) for k in rs[0]}
        print(f"{c:9} n={len(rs)} tps {m['tps']:.1f} med {m['med']:.2f} p99 {m['p99']:.2f} flight {m['fl']:.2f} hit {m['hit']:.2f} phys {m['phys']:.2f}  runs med "+' '.join(f"{r['med']:.2f}" for r in rs))
print('cap')
for c in cfgs:
    rs=[cap(f'{c}_cap_r{r}') for r in (1,2)]; rs=[r for r in rs if r]
    if not rs: print(c,'missing'); continue
    print(f"{c:9} fps {st.mean(r['fps'] for r in rs):.1f} frame {st.mean(r['ms'] for r in rs):.1f} tick {st.mean(r['tick'] for r in rs):.2f} runs fps "+' '.join(f"{r['fps']:.1f}" for r in rs))
