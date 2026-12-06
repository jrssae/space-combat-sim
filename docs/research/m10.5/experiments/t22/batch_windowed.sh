#!/bin/bash
# The windowed runs (oscar): battle 500 and the capital scene per cfg, 2 reps.
E=$(cd "$(dirname "$0")" && pwd); O=${OUT:-/media/bonnet/Code/space-combat-sim/reports/scratch/t22-results}
for rep in 1 2; do for mode in w500 cap; do for cfg in ${CFGS:-base sep}; do
  [[ -f $O/${cfg}_${mode}_r$rep.log ]] || $E/run.sh $cfg $mode $rep
done; done; done
