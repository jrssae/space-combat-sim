#!/bin/bash
# timing.sh <rep>: every scene on every build, one windowed run per exclusive lock, load below 2 first.
R=/media/bonnet/Code/space-combat-sim
S=/tmp/claude-1000/-media-bonnet-Code-space-combat-sim/29b80840-6d9d-4b92-bf34-498f72c33e90/scratchpad
OUT=$S/timing; mkdir -p $OUT; REP=${1:-1}
G47=$R/.tools/godot/godot; G48=$R/reports/scratch/godot48/bin/Godot_v4.8-rc2_linux.x86_64
declare -A SCENE SETTLE WINDOW
SCENE[tut]="play tutorial 1"; SETTLE[tut]=20; WINDOW[tut]=12
SCENE[bay]="play station_launch 1; wait 240; launch skip"; SETTLE[bay]=25; WINDOW[bay]=12
SCENE[cap]="play combat_sandbox 1; wait 120; capital spawn ea_omega 1800; capital spawn ea_nova 900"; SETTLE[cap]=25; WINDOW[cap]=12
SCENE[b200]="play combat_sandbox 1; wait 60; bench battle 200 90 warmup=5 seed=1 label=t19/b200"; SETTLE[b200]=45; WINDOW[b200]=15
SCENE[b500]="play combat_sandbox 1; wait 60; bench battle 500 120 warmup=5 seed=1 label=t19/b500"; SETTLE[b500]=60; WINDOW[b500]=15
for scene in ${SCENES:-tut bay cap b200 b500}; do
  for build in 47 48 48s; do
    G=$G48; [[ $build == 47 ]] && G=$G47
    C=$R/reports/scratch/t19-$build
    until awk '{exit !($1 < 2.0)}' /proc/loadavg; do sleep 15; done
    f=$OUT/${scene}_${build}_r$REP
    T19_OUT=$f.json T19_SETTLE=${SETTLE[$scene]} T19_WINDOW=${WINDOW[$scene]} SCS_TEST_SETTINGS=1 SCS_LOCK_LABEL=M10.5-T19 \
      $R/scripts/godot_lock.sh write --gpu -- timeout 420 $G --path $C --resolution 960x540 --display-driver x11 --disable-vsync \
      --audio-driver Dummy -- --console-exec="${SCENE[$scene]}" > $f.log 2>&1
    echo "$scene $build exit $? load $(cut -d' ' -f1 /proc/loadavg) $( [[ -f $f.json ]] && python3 -c "import json;d=json.load(open('$f.json'));print('fps %.1f med %.1f p99 %.1f vram %.0f tex %.0f' % (d['fps'],d['ms_med'],d['ms_p99'],d['vram_mb'],d['tex_mb']))")"
  done
done
