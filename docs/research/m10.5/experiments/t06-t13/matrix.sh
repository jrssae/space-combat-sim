#!/bin/bash
cd /media/bonnet/Code/space-combat-sim/reports/scratch/godot-src
E=/media/bonnet/Code/space-combat-sim/.tools/godot/godot; B=bin; N=bin/native
declare -A CFG=(
 [E_stock]="$E $N/stock.so"
 [F_stock]="$B/full_lto.x86_64 $N/stock.so"
 [F_lto]="$B/full_lto.x86_64 $N/lto.so"
 [F_pgo]="$B/full_lto.x86_64 $N/lto_pgo.so"
 [F_lazy]="$B/full_lto.x86_64 $N/lto_lazy.so"
 [T_lazy]="$B/trim_lto.x86_64 $N/lto_lazy.so"
 [TT_lazy]="$B/trim_lto_tracy.x86_64 $N/lto_lazy.so"
 [TT_lazyT]="$B/trim_lto_tracy.x86_64 $N/lto_lazy_tracy.so"
)
for rep in 1 2; do for mode in b500 b200 cap; do for c in E_stock F_stock F_lto F_pgo F_lazy T_lazy TT_lazy TT_lazyT; do
  ./run.sh $(echo ${CFG[$c]} | cut -d' ' -f1) $(realpath $(echo ${CFG[$c]} | cut -d' ' -f2)) $mode ${c}_${mode}_r$rep
done; done; done
echo done > matrix.done
