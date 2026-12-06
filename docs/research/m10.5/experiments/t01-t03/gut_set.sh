#!/usr/bin/env bash
# usage: gut_set.sh <label> <godot> <project> <outdir>  — each file of parity_files.txt in its own GUT run
SP=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad
LABEL=$1; G=$2; P=$3; OUT=$4; mkdir -p $OUT
cd /media/bonnet/Code/space-combat-sim
while read f; do
  n=$(basename $f .gd); t0=$(date +%s)
  SCS_LOCK_LABEL=$LABEL scripts/godot_lock.sh read -- timeout 900 $G --headless --path $P -s addons/gut/gut_cmdln.gd -gtest=res://$f -gexit > $OUT/$n.log 2>&1
  rc=$?
  pass=$(grep -a -o "Passing Tests *[0-9]*" $OUT/$n.log | grep -o "[0-9]*$" | tail -1)
  fail=$(grep -a -o "Failing Tests *[0-9]*" $OUT/$n.log | grep -o "[0-9]*$" | tail -1)
  risky=$(grep -a -o "Risky/Pending *[0-9]*" $OUT/$n.log | grep -o "[0-9]*$" | tail -1)
  echo "$n rc=$rc pass=${pass:-?} fail=${fail:-0} pending=${risky:-0} secs=$(( $(date +%s) - t0 ))" | tee -a $OUT/summary.txt
done < $SP/parity_files.txt
