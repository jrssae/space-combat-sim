#!/bin/bash
# One Tracy timeline of a windowed bench battle 500 on oscar: the Tracy engine build + the core with the tracy feature.
R=/media/bonnet/Code/space-combat-sim; G=$R/reports/scratch/godot-src; P=$R/reports/scratch/t06
cp $G/bin/native/lto_lazy_tracy.so $P/bin/libscs_native.so
export SCS_LOCK_LABEL=M10.5-T13
( sleep 45; $G/tracy/build-capture/tracy-capture -f -o $G/results/battle500.tracy -a 127.0.0.1 -s 10 > $G/results/capture.log 2>&1 ) &
timeout 400 $R/scripts/godot_lock.sh write --gpu -- $G/bin/trim_lto_tracy.x86_64 --path $P --display-driver x11 --resolution 960x540 --disable-vsync -- \
  --console-strict --console-exec="scenario combat_sandbox; wait 30; bench battle 500 30 seed=1 label=t06/tracy; quit" > $G/results/tracy_run.log 2>&1
wait
