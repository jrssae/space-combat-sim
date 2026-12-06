#!/usr/bin/env bash
# Keeps a build machine's newer glibc from silently raising the oldest distribution the release runs on (M9-T17; the floor was
# measured in M9-T15). Fails when any binary needs more than <max>. Usage: check_glibc_floor.sh <max, e.g. 2.35> <binary>...
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib_release.sh"
(( $# >= 2 )) || { echo "usage: check_glibc_floor.sh <max> <binary>..." >&2; exit 2; }
max="$1"
shift
status=0
for binary in "$@"; do
    floor="$(glibc_floor "${binary}" 2> /dev/null || true)"
    if [[ -z "${floor}" ]]; then
        echo "check_glibc_floor.sh: ${binary}: no GLIBC_ imports found; not a Linux binary?" >&2
        status=1
    elif [[ "$(printf '%s\n%s\n' "${floor}" "${max}" | sort -V | tail -1)" != "${max}" ]]; then
        echo "check_glibc_floor.sh: ${binary} needs GLIBC_${floor}, above the limit ${max}" >&2
        status=1
    else
        echo "check_glibc_floor.sh: ${binary##*/}: needs GLIBC_${floor} (limit ${max})"
    fi
done
exit "${status}"
