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

# build_commit_write <root> <file>: records what a local build was made from, as two lines: HEAD's full hash, then "clean" or
# "dirty" (a tracked file differed from HEAD; the export packs the working tree, so a dirty build is not HEAD's).
build_commit_write() {
    local root="$1" file="$2" state=clean
    git -C "${root}" diff --quiet HEAD -- || state=dirty
    { git -C "${root}" rev-parse HEAD; echo "${state}"; } > "${file}"
}

# build_commit_problem <root> <file>: prints why the build recorded in file is not HEAD's clean tree; prints nothing when it is.
build_commit_problem() {
    local root="$1" file="$2" head commit state
    head="$(git -C "${root}" rev-parse HEAD)"
    if [[ ! -f "${file}" ]]; then echo "no ${file##*/} records what it was built from"; return; fi
    commit="$(sed -n 1p "${file}")"
    state="$(sed -n 2p "${file}")"
    if [[ "${commit}" != "${head}" ]]; then echo "built from ${commit:-an unknown commit}, not HEAD ${head}"; return; fi
    [[ "${state}" == clean ]] || echo "built from HEAD with a dirty working tree (${state:-no state recorded})"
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
