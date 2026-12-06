#!/usr/bin/env bash
# usage: t01_run.sh <scene> <variant> [res] [threadmodel]  -> one windowed run, prints the T105RESULT line + VRAM delta
SP=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/4efb72f2-4537-4bc7-b11c-64a5087382a7/scratchpad
S=${SCR:-/media/bonnet/Code/space-combat-sim/reports/scratch/m105_t01}
SH="/media/bonnet/Code/space-combat-sim/references/screenshots/M10.5 experiments"
scene=$1; var=$2; res=${3:-960x540}; tm=${4:-}
LOW="set settings.texture_detail low; set settings.anti_aliasing off; set settings.upscaler fsr1; set settings.upscale_preset performance; set settings.lens_flare false; set settings.motion_blur false; set settings.particle_density 0"
case $var in
  default) pre=""; post="" ;;
  low) pre="$LOW"; post="t105 shadow 2048; t105 splits 2" ;;
  low_lod4) pre="$LOW"; post="t105 shadow 2048; t105 splits 2; t105 lod 4" ;;
  low_lod8) pre="$LOW"; post="t105 shadow 2048; t105 splits 2; t105 lod 8" ;;
  low_lod16) pre="$LOW"; post="t105 shadow 2048; t105 splits 2; t105 lod 16" ;;
  low_noshadow) pre="$LOW"; post="t105 shadow 0" ;;
  settings_only) pre="$LOW"; post="" ;;
  noshadow) pre=""; post="t105 shadow 0" ;;
  shadow2k) pre=""; post="t105 shadow 2048; t105 splits 2" ;;
  native_low) pre="${LOW/set settings.upscaler fsr1; set settings.upscale_preset performance; /}"; post="t105 shadow 2048; t105 splits 2" ;;
  *) echo bad variant; exit 2 ;;
esac
case $scene in
  tut) go="play tutorial 1; wait 1200" ;;
  bay) go="play station_launch 1; wait 240" ;;
  cap) go="play combat_sandbox 1; wait 600; capital spawn ea_omega 1800; capital spawn ea_nova 900; spawn raider; spawn raider; spawn raider; spawn ally; spawn ally; wait 420" ;;
  *) echo bad scene; exit 2 ;;
esac
tag="${scene}_${var}_${res}${tm:+_tm$tm}"
if [[ -n "$tm" ]]; then printf '[autoload]\n\nT105Tweaks="*res://t105/t105_tweaks.gd"\n\n[debug]\n\ngdscript/warnings/untyped_declaration=0\n\n[rendering]\n\ndriver/threads/thread_model=%s\n' "$tm" > $S/override.cfg
else printf '[autoload]\n\nT105Tweaks="*res://t105/t105_tweaks.gd"\n\n[debug]\n\ngdscript/warnings/untyped_declaration=0\n' > $S/override.cfg; fi
EXEC="${pre:+$pre; }$go; overlay off; ${post:+$post; }wait 120; state render; t105 info; screenshot \"$SH/t01_$tag.png\"; t105 measure 12 $tag quit"
RES=$res TMO=${TMO:-420} $SP/run.sh M10.5-T01 $S $tag "$EXEC" --display-driver x11 --disable-vsync > /dev/null
base=$(head -1 $SP/runs/$tag.vram | awk '{print int($2/1048576)}'); peak=$(awk '{print int($2/1048576)}' $SP/runs/$tag.vram | sort -n | tail -1)
r=$(grep -a "T105RESULT" $SP/runs/$tag.log | head -1)
echo "${r:-NORESULT $tag} card1_base=${base} card1_peak=${peak} delta=$((peak-base))"
grep -a "SCRIPT ERROR\|^ERROR" $SP/runs/$tag.log | sort | uniq -c | head -3
