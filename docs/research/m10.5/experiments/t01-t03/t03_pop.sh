#!/usr/bin/env bash
# usage: t03_pop.sh <tag> <spawn_ahead_m> <gt|importer>: still camera, still hull, one screenshot, for a handover pair
SP=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad
S=/media/bonnet/Code/space-combat-sim/reports/scratch/m105_t03
SH="/media/bonnet/Code/space-combat-sim/references/screenshots/M10.5 experiments"
tag=$1; ahead=$2; mode=$3
gt=""; [[ $mode == gt ]] && gt="t105g gt ea_nova hull 300000 0; "
EXEC="play combat_sandbox 1; wait 600; t105g dense ea_nova hull 300000; capital spawn ea_nova $ahead; wait 120; ${gt}overlay off; set settings.show_hud false; wait 240; t105 info; screenshot \"$SH/t03_pop_$tag.png\"; wait 30; t105g stats; quit"
RES=${RES:-960x540} TMO=${TMO:-240} $SP/run.sh M10.5-T03 $S t03_pop_$tag "$EXEC" --display-driver x11 --disable-vsync > /dev/null
grep -a "^T105G \|SCRIPT ERROR" $SP/runs/t03_pop_$tag.log | tail -2 | cut -c1-200
