#!/bin/bash
# Native variants from the T06 copy's sources: stock profile, fat LTO.
G=/media/bonnet/Code/space-combat-sim/reports/scratch/godot-src
export PATH=$HOME/.cargo/bin:$PATH
cd /media/bonnet/Code/space-combat-sim/reports/scratch/t06/native
mkdir -p $G/bin/native
s=$SECONDS; CARGO_TARGET_DIR=$G/nt-stock nice cargo build --release -j8 > $G/native_stock.log 2>&1 && cp $G/nt-stock/release/libscs_native.so $G/bin/native/stock.so; echo "stock $? $((SECONDS-s)) s" >> $G/native_times.log
s=$SECONDS; CARGO_TARGET_DIR=$G/nt-lto CARGO_PROFILE_RELEASE_LTO=fat nice cargo build --release -j8 > $G/native_lto.log 2>&1 && cp $G/nt-lto/release/libscs_native.so $G/bin/native/lto.so; echo "lto $? $((SECONDS-s)) s" >> $G/native_times.log
