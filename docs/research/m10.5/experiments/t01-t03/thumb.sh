#!/usr/bin/env bash
# usage: thumb.sh <width> <name...>   (names in the M10.5 screenshot folder, without .png) -> scratchpad/thumbs/<name>.png
SP=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad; SH="/media/bonnet/Code/space-combat-sim/references/screenshots/M10.5 experiments"
mkdir -p $SP/thumbs; w=$1; shift; args=()
for n in "$@"; do args+=("$SH/$n.png" "$SP/thumbs/$n.png"); done
/media/bonnet/Code/space-combat-sim/.tools/godot/godot --headless --path $SP/thumbproj -s thumb.gd -- $w "${args[@]}" > /dev/null 2>&1
