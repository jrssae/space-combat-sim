#!/usr/bin/env bash
# What the build, packing and release scripts share (sourced, never run; M9-T17), so each fact is read in one way only.

# project_version [project.godot]: prints application/config/version, which names every release file; fails when there is none.
project_version() {
    local file="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/project.godot}" version
    version="$(tr -d '\r' < "${file}" | sed -n 's/^config\/version="\(.*\)"$/\1/p')"
    if [[ -z "${version}" ]]; then
        echo "${file} has no application/config/version" >&2
        return 1
    fi
    echo "${version}"
}

# glibc_floor <binary>: the newest GLIBC_ version the binary imports, as "2.34": the oldest glibc it can load on.
glibc_floor() { objdump -T "$1" | grep -o 'GLIBC_[0-9.]*' | sed 's/^GLIBC_//' | sort -uV | tail -1; }

# unmount_dmg <mount point>: lets go of a mounted DMG even while Spotlight still reads the fresh volume (detach then says
# "resource busy", M9-T13): a few tries, then forced.
unmount_dmg() {
    local try
    for try in 1 2 3 4 5; do
        hdiutil detach -quiet "$1" 2> /dev/null && return 0
        sleep 2
    done
    hdiutil detach -force -quiet "$1"
}
