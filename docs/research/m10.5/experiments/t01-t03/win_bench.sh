#!/usr/bin/env bash
# usage: win_bench.sh <layout> <n> <variant: default|low|low_lod16> [threadmodel] -> windowed bench run, prints the summary's key lines
SP=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad
S=/media/bonnet/Code/space-combat-sim/reports/scratch/m105_t01
layout=$1; n=$2; var=$3; tm=${4:-}
LOW="set settings.texture_detail low; set settings.anti_aliasing off; set settings.upscaler fsr1; set settings.upscale_preset performance; set settings.lens_flare false; set settings.motion_blur false; set settings.particle_density 0"
case $var in default) pre=""; post="" ;; low) pre="$LOW; "; post="t105 shadow 2048; t105 splits 2; " ;; low_lod16) pre="$LOW; "; post="t105 shadow 2048; t105 splits 2; t105 lod 16; " ;; esac
if [[ -n "$tm" ]]; then printf '[autoload]\n\nT105Tweaks="*res://t105/t105_tweaks.gd"\n\n[debug]\n\ngdscript/warnings/untyped_declaration=0\n\n[rendering]\n\ndriver/threads/thread_model=%s\n' "$tm" > $S/override.cfg
else printf '[autoload]\n\nT105Tweaks="*res://t105/t105_tweaks.gd"\n\n[debug]\n\ngdscript/warnings/untyped_declaration=0\n' > $S/override.cfg; fi
label="oscar_win/${layout}_${n}_${var}${tm:+_tm$tm}"
rm -rf $S/reports/perf/$label
TMO=${TMO:-900} $SP/run.sh M10.5-T01 $S win_${layout}_${n}_${var}${tm:+_tm$tm} "${pre}scenario combat_sandbox; wait 30; ${post}overlay off; bench $layout $n 8 warmup=2 seed=1 label=$label; quit" --display-driver x11 --disable-vsync >/dev/null
f=$S/reports/perf/$label/summary.json
if [[ -f $f ]]; then python3 -c "
import json,sys
d=json.load(open('$f')); s=d['stages']; r=d.get('render',{})
fps=d['ticks']/d['wall_s'] if d.get('wall_s') else 0
print('$label', 'ticks/s=%.1f'%fps, 'tick_med=%.2f'%(s['tick']['median_us']/1000), 'p99=%.2f'%(s['tick']['p99_us']/1000), 'flight=%.2f'%(s.get('flight',{}).get('mean_us',0)/1000), 'hit=%.2f'%(s.get('hit',{}).get('mean_us',0)/1000), 'phys=%.2f'%(s.get('physics',{}).get('mean_us',0)/1000), 'win=', {k:round(v,1) for k,v in r.get('window',{}).items()}, 'ships_max', d.get('ships_max'))
"; else echo "$label NO SUMMARY"; fi
base=$(head -1 $SP/runs/win_${layout}_${n}_${var}${tm:+_tm$tm}.vram | awk '{print int($2/1048576)}'); peak=$(awk '{print int($2/1048576)}' $SP/runs/win_${layout}_${n}_${var}${tm:+_tm$tm}.vram | sort -n | tail -1); echo "  card1 base=$base peak=$peak"
