#!/bin/bash
# gut.sh <copy> <godot> <tag> <shards...>: GUT shards of one copy, three at a time, each under its own read lock.
R=/media/bonnet/Code/space-combat-sim; C=$R/reports/scratch/$1; G=$2; TAG=$3; shift 3
P=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/29b80840-6d9d-4b92-bf34-498f72c33e90/scratchpad/gut_$TAG
mkdir -p $P; export SCS_LOCK_LABEL=M10.5-T19 SCS_TEST_SETTINGS=1 GUT_SLOW=${GUT_SLOW:-1} GUT_BALANCE=0
run() {
  local k=$1 files; files=$(cd $C && python3 scripts/gut_shards.py files $k 6)
  $R/scripts/godot_lock.sh read -- timeout 5400 $G --headless --path $C -s addons/gut/gut_cmdln.gd "-gtest=$files" -gexit -gjunit_xml_file=$P/s$k.xml > $P/s$k.log 2>&1
  echo "shard $k exit $?"
}
n=0; for k in "$@"; do run $k & n=$((n+1)); if (( n % 3 == 0 )); then wait; fi; done; wait
