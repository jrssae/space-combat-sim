#!/usr/bin/env bash
# Readies a folder of release files for upload (M9-T17, AC14): refuses a file GitHub would not take (2 GB or more), then writes
# SHA256SUMS over the rest, by bare name so `sha256sum -c` works beside the downloads. Usage: release_checksums.sh <dir>
set -euo pipefail
(( $# == 1 )) || { echo "usage: release_checksums.sh <dir>" >&2; exit 2; }
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib_release.sh"
cd "$1"
rm -f SHA256SUMS
shopt -s nullglob
files=(*)
(( ${#files[@]} > 0 )) || { echo "release_checksums.sh: no files in $1" >&2; exit 1; }
for f in "${files[@]}"; do
    size="$(stat -c %s "${f}")"
    echo "release_checksums.sh: ${f}: ${size} bytes"
    if (( size >= RELEASE_SIZE_LIMIT )); then
        echo "release_checksums.sh: ${f} is ${size} bytes; a release file must be under ${RELEASE_SIZE_LIMIT}" >&2
        exit 1
    fi
done
sha256sum "${files[@]}" > SHA256SUMS
cat SHA256SUMS
