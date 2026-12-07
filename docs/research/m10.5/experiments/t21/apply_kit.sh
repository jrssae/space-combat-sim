#!/usr/bin/env bash
# M10.5-T21: apply the kit's patches, in order, to a --staged scratch copy (real files, not symlinks) and switch the copy's
# already built assets to streamed sidecars with T19's converter (assets rebuilt from the patched generators need none).
# Usage: apply_kit.sh <scratch copy> <patch dir>
set -euo pipefail
COPY="$1"; P="$2"
[[ -L "${COPY}/src" || -L "${COPY}/native" ]] && { echo "not a --staged copy: src or native is a symlink" >&2; exit 1; }
for f in "${P}"/t21-[1-5]-*.patch; do (cd "${COPY}" && git apply --check "${f}") || exit 1; done
for f in "${P}"/t21-[1-5]-*.patch; do (cd "${COPY}" && git apply "${f}") && echo "applied $(basename "${f}")"; done
python3 "$(dirname "$0")/../t19/stream_sidecars.py" "${COPY}/assets/generated" | tail -1
