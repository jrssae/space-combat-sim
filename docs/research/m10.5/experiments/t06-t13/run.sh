#!/bin/bash
# run.sh <godot binary> <native .so> <cap|b200|b500> <tag>: one timing run on the T06 copy, log in results/<tag>.log
R=/media/bonnet/Code/space-combat-sim; G=$R/reports/scratch/godot-src; P=$R/reports/scratch/t06
bin=$1; lib=$2; mode=$3; tag=$4
cp "$(realpath $lib)" $P/bin/libscs_native.so
# Quiet machine: wait for the 1-minute load under 2.
while awk '{exit !($1 >= 2.0)}' /proc/loadavg; do sleep 15; done
echo "load $(cut -d' ' -f1-3 /proc/loadavg)" > $G/results/$tag.log
export SCS_LOCK_LABEL=M10.5-T06
case $mode in
  cap)
    timeout 300 $R/scripts/godot_lock.sh write --gpu -- "$bin" --path $P --display-driver x11 --resolution 960x540 --print-fps --disable-vsync -- --console-strict \
      --console-exec="scenario combat_sandbox; wait 300; capital spawn ea_omega 2500; capital spawn ea_nova 1200; wait 1200; perf on; wait 180; state perf; wait 180; state perf; wait 180; state perf; wait 180; state perf; wait 180; state perf; state render; quit" >> $G/results/$tag.log 2>&1 ;;
  b200|b500)
    n=${mode#b}
    timeout 400 $R/scripts/godot_lock.sh write --gpu -- "$bin" --headless --path $P -- --console-strict \
      --console-exec="scenario combat_sandbox; wait 30; bench battle $n 10 seed=1 label=t06/$tag; quit" >> $G/results/$tag.log 2>&1 ;;
esac
echo "exit $?" >> $G/results/$tag.log
