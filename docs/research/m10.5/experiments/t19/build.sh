#!/bin/bash
set -e
S=/media/bonnet/Code/space-combat-sim/reports/scratch
export PATH="$HOME/.cargo/bin:$PATH" CARGO_BUILD_JOBS=8
cd $S/t19-47/native; t=$SECONDS
CARGO_TARGET_DIR=$S/t19-47/.native-target cargo build --release --locked -j 8 2>&1 | tail -3
cp $S/t19-47/.native-target/release/libscs_native.so $S/t19-47/bin/libscs_native.so; echo "47 built $((SECONDS-t)) s"
cd $S/t19-48/native; t=$SECONDS
GODOT4_BIN=$S/godot48/bin/Godot_v4.8-rc2_linux.x86_64 CARGO_TARGET_DIR=$S/t19-48/.native-target cargo build --release -j 8 2>&1 | tail -3
cp $S/t19-48/.native-target/release/libscs_native.so $S/t19-48/bin/libscs_native.so; echo "48 built $((SECONDS-t)) s"
