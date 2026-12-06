#!/bin/bash
# build.sh <src dir> <name> [extra scons args...]: a template_release with LTO and path overrides, logged to <name>.log
cd "$(dirname "$0")/$1"; name=$2; shift 2
start=$SECONDS
nice -n 10 ../venv/bin/scons platform=linuxbsd target=template_release arch=x86_64 production=yes lto=full disable_path_overrides=no progress=no -j14 "$@" > ../$name.log 2>&1
rc=$?
echo "exit $rc after $((SECONDS-start)) s" >> ../$name.log
[ $rc = 0 ] && cp bin/godot.linuxbsd.template_release.x86_64 ../bin/$name.x86_64
