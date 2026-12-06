#!/usr/bin/env bash
# usage: t03_run.sh <tag> <tris|base> <mode: importer|gt> <near_m> <hulls 1|3|5> [spin_deg_s] [extra console before measure]
SP=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad
S=/media/bonnet/Code/space-combat-sim/reports/scratch/m105_t03
SH="/media/bonnet/Code/space-combat-sim/references/screenshots/M10.5 experiments"
tag=$1; tris=$2; mode=$3; near=$4; hulls=$5; spin=${6:-0}; extra=${7:-}
dense=""; [[ "$tris" != base ]] && dense="t105g dense ea_nova hull $tris; "
spawns="capital spawn ea_nova ${AHEAD:-900}; "
[[ $hulls -ge 3 ]] && spawns+="capital spawn ea_nova -900; capital spawn ea_nova 2600; "
[[ $hulls -ge 5 ]] && spawns+="capital spawn ea_nova -2600; capital spawn ea_nova 4300; "
gt=""; [[ $mode == gt ]] && gt="t105g gt ea_nova hull $tris $near; "
EXEC="play combat_sandbox 1; wait 600; ${dense}${spawns}wait 120; capital helm 15 20; ${gt}t105g spin $spin; overlay off; wait 300; ${extra}t105 info; screenshot \"$SH/t03_$tag.png\"; t105 measure 12 $tag; wait 760; t105g stats; state render; quit"
RES=${RES:-960x540} TMO=${TMO:-480} $SP/run.sh M10.5-T03 $S t03_$tag "$EXEC" --display-driver x11 --disable-vsync > /dev/null
base=$(head -1 $SP/runs/t03_$tag.vram | awk '{print int($2/1048576)}'); peak=$(awk '{print int($2/1048576)}' $SP/runs/t03_$tag.vram | sort -n | tail -1)
r=$(grep -a "T105RESULT" $SP/runs/t03_$tag.log | head -1 | sed 's/ rcpu_med=[0-9.]*//; s/ lod=.*//')
g=$(grep -a "^T105G " $SP/runs/t03_$tag.log | tail -1)
echo "${r:-NORESULT $tag} card1_peak_delta=$((peak-base)) | ${g}"
grep -a "SCRIPT ERROR\|godotite on\|dense x\|in the cache" $SP/runs/t03_$tag.log | sort | uniq -c | head -4 | cut -c1-200
