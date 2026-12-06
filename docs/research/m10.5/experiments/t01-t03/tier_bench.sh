#!/usr/bin/env bash
# usage: tier_bench.sh <radius_m> <n...> : headless battle runs, ships placed, tier radius set; prints tick and tier counts
S=/media/bonnet/Code/space-combat-sim/reports/scratch/m105_t01
r=$1; shift
cd /media/bonnet/Code/space-combat-sim
for n in "$@"; do
  label=oscar_tier/r${r}_battle_${n}
  rm -rf $S/reports/perf/$label
  t0=$(date +%s)
  SCS_LOCK_LABEL=M10.5-T01 timeout 2400 scripts/godot_lock.sh read -- .tools/godot/godot --headless --path $S -- --console-exec="set settings.tier_radius_m $r; scenario combat_sandbox; wait 30; bench battle $n 8 warmup=3 seed=1 arrive=placed label=$label; state tier; quit" > /tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad/runs/tier_${r}_${n}.log 2>&1
  f=$S/reports/perf/$label/summary.json
  if [[ -f $f ]]; then python3 -c "
import json
d=json.load(open('$f')); s=d['stages']; e=d['entities']
fps=d['ticks']/d['wall_s'] if d.get('wall_s') else 0
top=sorted([(v.get('mean_us',0),k) for k,v in s.items() if k!='tick'],reverse=True)[:4]
print('r=$r n=$n ticks/s=%.1f tick_med=%.2f p99=%.2f'%(fps,s['tick']['median_us']/1000,s['tick']['p99_us']/1000), 'near=%d far=%d tierF=%d caps=%d tierC=%d bolts=%d'%(e['fighters_near'],e['fighters_far'],e['tier_fighters'],e['capitals'],e['tier_capitals'],e['bolts']), 'top:', ', '.join('%s %.2f'%(k,us/1000) for us,k in top), 'ships_max', d.get('ships_max'), 'wall', $(( $(date +%s) - t0 )))
"; else echo "r=$r n=$n NO SUMMARY ($(( $(date +%s) - t0 )) s)"; tail -3 /tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad/runs/tier_${r}_${n}.log; fi
done
