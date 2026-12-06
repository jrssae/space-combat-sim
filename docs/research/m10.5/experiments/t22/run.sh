#!/bin/bash
# run.sh <cfg> <b200|b500|w500|cap> <rep>: one T22 timing run on the t22 copy (oscar). Log and probe json in $OUT.
# The t22 copy needs private bin/ src/ native/ tests/ (scratch_project.sh without --staged symlinks them to the main checkout).
# cfg is '+'-joined: base, st0|st4|st8 (perf_step_threads), f128|f256 (core.flight_parallel_min), sep (render thread
# Separate), phys (physics on its own thread). Windowed runs use t22_probe.gd (T19 probe, wall-clock frames) as an autoload.
R=/media/bonnet/Code/space-combat-sim; P=$R/reports/scratch/t22; E=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-$R/reports/scratch/t22-results}; mkdir -p $OUT
cfg=$1; mode=$2; rep=$3; tag=${cfg}_${mode}_r$rep
G=${GODOT:-$R/.tools/godot/godot}
cp $E/t22_probe.gd $P/t22_probe.gd
pre=""; ov="[autoload]
T22Probe=\"*res://t22_probe.gd\"
"
for c in ${cfg//+/ }; do case $c in
  st*) pre+="set settings.perf_step_threads ${c#st}; " ;;
  f*) pre+="set core.flight_parallel_min ${c#f}; " ;;
  sw*) pre+="set core.sweep_parallel_min ${c#sw}; " ;;  # needs the T22 prototype library (t22-sweep.patch)
  pr) ;;  # a tag only: the run used the T22 prototype library
  sep) ov+="[rendering]
driver/threads/thread_model=2
" ;;
  phys) ov+="[physics]
3d/run_on_separate_thread=true
" ;;
esac; done
printf '%s' "$ov" > $P/override.cfg
post="get core.threads; get core.flight_parallel_min; get core.parallel_passes; get core.sweep_parallel_passes; get settings.perf_step_threads; quit"
until awk '{exit !($1 < 2.0)}' /proc/loadavg; do sleep 15; done
echo "load $(cut -d' ' -f1-3 /proc/loadavg)" > $OUT/$tag.log
export SCS_LOCK_LABEL=M10.5-T22 SCS_TEST_SETTINGS=1
case $mode in
  b200|b500)
    $R/scripts/godot_lock.sh write --gpu -- timeout 400 $G --headless --path $P -- --console-strict \
      --console-exec="scenario combat_sandbox; wait 30; $pre bench battle ${mode#b} 10 seed=1 label=t22/$tag; $post" >> $OUT/$tag.log 2>&1 ;;
  w500)
    T19_OUT=$OUT/$tag.json T19_SETTLE=60 T19_WINDOW=15 $R/scripts/godot_lock.sh write --gpu -- timeout 420 $G --path $P \
      --resolution 960x540 --display-driver x11 --disable-vsync --audio-driver Dummy -- \
      --console-exec="play combat_sandbox 1; wait 60; $pre bench battle 500 120 warmup=5 seed=1 label=t22/$tag; $post" >> $OUT/$tag.log 2>&1 ;;
  cap)
    T19_OUT=$OUT/$tag.json T19_SETTLE=25 T19_WINDOW=12 $R/scripts/godot_lock.sh write --gpu -- timeout 420 $G --path $P \
      --resolution 960x540 --display-driver x11 --disable-vsync --audio-driver Dummy -- \
      --console-exec="play combat_sandbox 1; wait 120; $pre capital spawn ea_omega 1800; capital spawn ea_nova 900" >> $OUT/$tag.log 2>&1 ;;
esac
echo "exit $?" >> $OUT/$tag.log
rm -f $P/override.cfg
