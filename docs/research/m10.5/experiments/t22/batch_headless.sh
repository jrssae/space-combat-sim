#!/bin/bash
# The headless switch sweep: every cfg x battle 200/500 x 2 reps (oscar), then the physics-thread check once.
E=$(cd "$(dirname "$0")" && pwd)
for rep in 1 2; do for mode in b200 b500; do for cfg in ${CFGS:-base st0 st4 st8 f256 f128}; do
  [[ -f ${OUT:-/media/bonnet/Code/space-combat-sim/reports/scratch/t22-results}/${cfg}_${mode}_r$rep.log ]] || $E/run.sh $cfg $mode $rep
done; done; done
