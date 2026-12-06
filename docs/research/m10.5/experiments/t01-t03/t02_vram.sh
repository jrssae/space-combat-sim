#!/usr/bin/env bash
# usage: t02_vram.sh <copy> <godot> <tag> <none|near|far>
SP=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad
S=/media/bonnet/Code/space-combat-sim/reports/scratch/$1; G=$2; tag=$3; where=$4
SH="/media/bonnet/Code/space-combat-sim/references/screenshots/M10.5 experiments"
case $where in none) sp="" ;; near) sp="capital spawn ea_nova 900; " ;; far) sp="capital spawn ea_nova 6000; " ;; esac
s=""; [[ -f $S/t105/t105_stream.gd ]] && s="t105s; "
EXEC="play combat_sandbox 1; wait 600; ${sp}wait 600; overlay off; set settings.show_hud false; wait 120; ${s}screenshot \"$SH/t02_$tag.png\"; t105 measure 4 $tag; wait 300; ${s}quit"
GODOT=$G RES=960x540 TMO=400 $SP/run.sh M10.5-T02 $S t02_$tag "$EXEC" --display-driver x11 --disable-vsync > /dev/null
base=$(head -1 $SP/runs/t02_$tag.vram | awk '{print int($2/1048576)}'); end=$(tail -3 $SP/runs/t02_$tag.vram | head -1 | awk '{print int($2/1048576)}')
echo "$tag $(grep -a T105RESULT $SP/runs/t02_$tag.log | grep -o 'fps=[0-9.]*\|vmem_mb=[0-9]*\|tex_mb=[0-9]*\|buf_mb=[0-9]*' | tr '\n' ' ') card1_delta_at_end=$((end-base)) | $(grep -a '^T105S' $SP/runs/t02_$tag.log | tail -1)"
grep -a "SCRIPT ERROR" $SP/runs/t02_$tag.log | sort -u | head -2
