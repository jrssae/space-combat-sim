#!/bin/bash
# Headless battle benches on 4.7.2 and 4.8 (streaming does not matter headless): sim ticks/s and stage times.
R=/media/bonnet/Code/space-combat-sim
G47=$R/.tools/godot/godot; G48=$R/reports/scratch/godot48/bin/Godot_v4.8-rc2_linux.x86_64
for rep in 1 2; do for n in 200 500; do for build in 47 48; do
  G=$G48; [[ $build == 47 ]] && G=$G47; C=$R/reports/scratch/t19-$build
  until awk '{exit !($1 < 2.0)}' /proc/loadavg; do sleep 15; done
  rm -rf $C/reports/perf/t19/hb_${n}_r$rep
  SCS_TEST_SETTINGS=1 SCS_LOCK_LABEL=M10.5-T19 $R/scripts/godot_lock.sh write --gpu -- timeout 600 $G --headless --path $C -- --console-strict \
    --console-exec="scenario combat_sandbox; wait 30; bench battle $n 10 warmup=3 seed=1 label=t19/hb_${n}_r$rep; quit" > /dev/null 2>&1
  echo "hb $n $build r$rep exit $? $(ls $C/reports/perf/t19/hb_${n}_r$rep/summary.json 2>/dev/null)"
done; done; done
