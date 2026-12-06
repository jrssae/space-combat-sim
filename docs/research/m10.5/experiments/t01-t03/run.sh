#!/usr/bin/env bash
# usage: run.sh <label> <scratchdir> <outname> <console-exec> [extra godot args...]
set -u
LABEL=$1; SCR=$2; OUT=$3; EXEC=$4; shift 4
SP=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad/runs
ROOT=/media/bonnet/Code/space-combat-sim
GODOT=${GODOT:-$ROOT/.tools/godot/godot}
RES=${RES:-960x540}
cd $ROOT
( while true; do echo "$(date +%s) $(cat /sys/class/drm/card1/device/mem_info_vram_used) $(cat /sys/class/drm/card0/device/mem_info_vram_used)"; sleep 1; done ) > $SP/$OUT.vram &
VP=$!
SCS_LOCK_LABEL=$LABEL timeout ${TMO:-300} scripts/godot_lock.sh read --gpu -- $GODOT --path $SCR --resolution $RES "$@" -- --console-exec="$EXEC" > $SP/$OUT.log 2>&1
echo "exit=$?"
kill $VP
