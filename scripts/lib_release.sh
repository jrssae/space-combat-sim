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

# The size a GitHub release file must stay under.
RELEASE_SIZE_LIMIT=2000000000

# fetch_pinned <url> <sha256> <file>: downloads next to the file and moves it into place only once the hash matches; a file
# already there with that hash is kept.
fetch_pinned() {
    local url="$1" want="$2" file="$3" part="$3.part" got
    if [[ -f "${file}" ]] && [[ "$(sha256sum "${file}" | cut -d' ' -f1)" == "${want}" ]]; then return 0; fi
    curl -fsSL --retry 3 -o "${part}" "${url}" || return 1
    got="$(sha256sum "${part}" | cut -d' ' -f1)"
    if [[ "${got}" != "${want}" ]]; then
        rm -f "${part}"
        echo "${url} has SHA-256 ${got}, expected ${want}" >&2
        return 1
    fi
    mv -f "${part}" "${file}"
}

# build_tree_state <root>: prints "<HEAD's full hash> clean|dirty". Dirty: a tracked file differs from HEAD, or an untracked
# file git does not ignore exists; the export packs the working tree, both kinds included, so a dirty build is not HEAD's.
build_tree_state() {
    local root="$1" state=clean
    [[ -z "$(git -C "${root}" status --porcelain --untracked-files=normal)" ]] || state=dirty
    echo "$(git -C "${root}" rev-parse HEAD) ${state}"
}

# build_commit_write <root> <file> [<earlier build_tree_state>]: records what a local build was made from, as two lines: HEAD's
# full hash, then "clean" or "dirty". Dirty when the tree is dirty now, was in the earlier sample, or HEAD moved since it.
build_commit_write() {
    local root="$1" file="$2" earlier="${3:-}" now
    now="$(build_tree_state "${root}")"
    if [[ "${now}" != *" clean" ]] || [[ -n "${earlier}" && "${earlier}" != "${now}" ]]; then now="${now% *} dirty"; fi
    { echo "${now% *}"; echo "${now##* }"; } > "${file}"
}

# build_commit_problem <root> <file>: prints why the build recorded in file is not HEAD's clean tree; prints nothing when it is.
build_commit_problem() {
    local root="$1" file="$2" head commit state
    head="$(git -C "${root}" rev-parse HEAD)"
    if [[ ! -f "${file}" ]]; then echo "no ${file##*/} records what it was built from"; return; fi
    commit="$(sed -n 1p "${file}" | tr -d '\r')"
    state="$(sed -n 2p "${file}" | tr -d '\r')"
    if [[ -n "${commit}" && -z "${state}" ]]; then echo "this zip predates the commit check (no clean or dirty line); rebuild it"; return; fi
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
