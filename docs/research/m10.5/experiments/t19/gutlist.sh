#!/bin/bash
# gutlist.sh <copy> <godot> <tag> <list file> [groups]: the listed GUT files in N parallel groups, each under a read lock.
R=/media/bonnet/Code/space-combat-sim; C=$R/reports/scratch/$1; G=$2; TAG=$3; LIST=$4; N=${5:-3}
P=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/29b80840-6d9d-4b92-bf34-498f72c33e90/scratchpad/gut_$TAG
rm -rf $P; mkdir -p $P; export SCS_LOCK_LABEL=M10.5-T19 SCS_TEST_SETTINGS=1 GUT_SLOW=${GUT_SLOW:-1} GUT_BALANCE=0
for ((k=0;k<N;k++)); do
  files=$(awk -v k=$k -v n=$N 'NR%n==k' $LIST | paste -sd,)
  ( $R/scripts/godot_lock.sh read -- timeout 5400 $G --headless --path $C -s addons/gut/gut_cmdln.gd "-gtest=$files" -gexit -gjunit_xml_file=$P/s$k.xml > $P/s$k.log 2>&1; echo "group $k exit $?" ) &
done; wait
