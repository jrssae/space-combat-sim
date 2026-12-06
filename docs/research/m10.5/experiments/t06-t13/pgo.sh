#!/bin/bash
# PGO for the native library with cargo-pgo 0.3.0 (cargo install cargo-pgo; rustup component add llvm-tools-preview).
# Trained on bench battle 500 and 200 (seed 2; measured on seed 1) in the full_lto template; LTO fat throughout.
G=/media/bonnet/Code/space-combat-sim/reports/scratch/godot-src; P=/media/bonnet/Code/space-combat-sim/reports/scratch/t06
cd $P/native
export CARGO_TARGET_DIR=$G/nt-pgo CARGO_PROFILE_RELEASE_LTO=fat
cargo pgo build -- -j8
cp $G/nt-pgo/x86_64-unknown-linux-gnu/release/libscs_native.so $P/bin/libscs_native.so
for n in 500 200; do
  SCS_LOCK_LABEL=M10.5-T06 /media/bonnet/Code/space-combat-sim/scripts/godot_lock.sh read -- $G/bin/full_lto.x86_64 --headless --path $P -- \
    --console-strict --console-exec="scenario combat_sandbox; wait 30; bench battle $n 20 seed=2 label=t06/pgo_train_$n; quit"
done
cargo pgo optimize build -- -j8   # merges nt-pgo/pgo-profiles/*.profraw and rebuilds
