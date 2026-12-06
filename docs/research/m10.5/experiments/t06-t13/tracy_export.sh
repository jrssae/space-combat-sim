#!/bin/bash
# Builds tracy-capture and tracy-csvexport 0.15.0 (CMake + Ninja from pip in the venv) and exports a capture's zone tables.
G=/media/bonnet/Code/space-combat-sim/reports/scratch/godot-src; cd $G/tracy; export PATH=$G/venv/bin:$PATH
for t in capture csvexport; do cmake -S $t -B build-$t -G Ninja -DCMAKE_BUILD_TYPE=Release -DNO_ISA_EXTENSIONS=ON && cmake --build build-$t -j14; done
X=$G/tracy/build-csvexport/tracy-csvexport
$X $G/results/battle500.tracy > $G/results/zones.csv          # inclusive time per zone
$X -e $G/results/battle500.tracy > $G/results/zones_self.csv  # self time per zone
$X -u $G/results/battle500.tracy > $G/results/zones_all.csv   # every zone with its thread (the per-thread busy share)
