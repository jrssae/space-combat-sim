#!/bin/bash
# T22's "after" Tracy timeline (oscar): T13's Tracy engine + Tracy core (lto_lazy_tracy.so, stock code), windowed battle 500 with
# the runtime switches of the mix (perf_step_threads 4, flight_parallel_min 128, render thread Separate). The T22 threaded sweep
# is not in this library. Then the self-time export by zone.
R=/media/bonnet/Code/space-combat-sim; G=$R/reports/scratch/godot-src; P=$R/reports/scratch/t22; O=$R/reports/scratch/t22-results
cp $P/bin/libscs_native.so $O/proto.so; cp $G/bin/native/lto_lazy_tracy.so $P/bin/libscs_native.so
printf '[rendering]\ndriver/threads/thread_model=2\n' > $P/override.cfg
export SCS_LOCK_LABEL=M10.5-T22 SCS_TEST_SETTINGS=1
until awk '{exit !($1 < 2.0)}' /proc/loadavg; do sleep 15; done
( sleep 50; $G/bin/tracy-capture -f -o $O/after.tracy -a 127.0.0.1 -s 10 > $O/capture.log 2>&1 ) &
timeout 400 $R/scripts/godot_lock.sh write --gpu -- $G/bin/trim_lto_tracy.x86_64 --path $P --display-driver x11 --resolution 960x540 --disable-vsync -- \
  --console-strict --console-exec="scenario combat_sandbox; wait 30; set settings.perf_step_threads 4; set core.flight_parallel_min 128; bench battle 500 30 seed=1 label=t22/tracy; quit" > $O/tracy_run.log 2>&1
wait
cp $O/proto.so $P/bin/libscs_native.so; rm -f $P/override.cfg
$G/bin/tracy-csvexport -e $O/after.tracy > $O/after_self.csv
