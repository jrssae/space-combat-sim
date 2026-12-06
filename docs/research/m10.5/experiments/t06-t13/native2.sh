#!/bin/bash
G=/media/bonnet/Code/space-combat-sim/reports/scratch/godot-src
export PATH=$HOME/.cargo/bin:$PATH
cd /media/bonnet/Code/space-combat-sim/reports/scratch/t06/native
s=$SECONDS; CARGO_TARGET_DIR=$G/nt-lto CARGO_PROFILE_RELEASE_LTO=fat nice cargo build --release -j8 --features godot/lazy-function-tables > $G/native_lazy.log 2>&1 && cp $G/nt-lto/release/libscs_native.so $G/bin/native/lto_lazy.so; echo "lto_lazy $? $((SECONDS-s)) s" >> $G/native_times.log
s=$SECONDS; CARGO_TARGET_DIR=$G/nt-pgo CARGO_PROFILE_RELEASE_LTO=fat nice cargo pgo build -- -j8 > $G/native_pgo_instr.log 2>&1; cp $G/nt-pgo/x86_64-unknown-linux-gnu/release/libscs_native.so $G/bin/native/pgo_instr.so; echo "pgo_instr $? $((SECONDS-s)) s" >> $G/native_times.log
