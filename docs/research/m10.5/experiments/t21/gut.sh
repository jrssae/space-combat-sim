#!/bin/bash
# gut.sh <copy dir> <godot> <log dir>: the copy's whole GUT suite with the slow files, in scripts/gut_shards.py's six shards,
# three at a time, each under its own read lock (T19's runner).
C=$1; G=$2; P=$3; mkdir -p "$P"
export SCS_LOCK_LABEL=M10.5-T21 SCS_TEST_SETTINGS=1 GUT_SLOW=1 GUT_BALANCE=0
run() {
  local files; files=$(cd "$C" && python3 scripts/gut_shards.py files "$1" 6)
  /media/bonnet/Code/space-combat-sim/scripts/godot_lock.sh read -- timeout 5400 "$G" --headless --path "$C" -s addons/gut/gut_cmdln.gd \
      "-gtest=$files" -gexit "-gjunit_xml_file=$P/s$1.xml" > "$P/s$1.log" 2>&1
  echo "gut shard $1 exit $?: $(grep -E '^(Tests|Failing Tests) ' "$P/s$1.log" | tr -s ' ' | tr '\n' ' ')"
}
n=0; for k in 1 2 3 4 5 6; do run "$k" & n=$((n+1)); (( n % 3 == 0 )) && wait; done; wait
