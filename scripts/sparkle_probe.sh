#!/usr/bin/env bash
# The sparkle check: films hulls from a distance on this machine's GPU (scripts/sparkle_probe_node.gd) and lists the pixels that are much
# brighter than the true picture, with where on the hull they are and why (tools/refview/sparkle.py; needs Pillow and NumPy in .venv).
#
# Usage: scripts/sparkle_probe.sh <out dir> <asset id> [<asset id> ...]
# Environment: SPARKLE_ARGS (more arguments of the camera, as "aa=msaa_4x sizes=200,80"), SPARKLE_BATCH=<n> films n hulls in one start of the
# game (its 14 minutes hold about 8 with passes=lit), SPARKLE_KEEP=1 keeps the films (up to 1 GB each),
# GODOT_BIN. It takes the Godot (read) and GPU locks itself (scripts/godot_lock.sh).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_render.sh"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
cd "${ROOT}"
OUT="$(realpath -m "${1:?usage: scripts/sparkle_probe.sh <out dir> <asset id>...}")"
shift
mkdir -p "${OUT}"
while (($#)); do
    batch=("${@:1:${SPARKLE_BATCH:-1}}")
    shift "${#batch[@]}"
    log="${OUT}/${batch[0]}.log"
    # shellcheck disable=SC2086  # SPARKLE_ARGS is a list of arguments
    nice -n 12 "${ROOT}/scripts/godot_lock.sh" read --gpu --max-hold 900 -- "${RENDER_WATCH}" -- timeout 840 "${GODOT}" --path "${ROOT}" --resolution 640x360 \
        "${RENDER_FLAGS[@]}" --audio-driver Dummy -s res://scripts/sparkle_probe.gd -- "out=${OUT}" "ships=$(IFS=,; echo "${batch[*]}")" ${SPARKLE_ARGS:-} \
        > "${log}" 2>&1 || echo "${batch[*]}: the camera failed, see ${log}"
    for asset in "${batch[@]}"; do
        if [[ -f "${OUT}/${asset}.json" ]]; then
            nice -n 12 "${ROOT}/.venv/bin/python3" -m tools.refview.sparkle "${OUT}/${asset}.json"
            [[ -n "${SPARKLE_KEEP:-}" ]] || rm -f "${OUT:?}/${asset:?}.raw"
        fi
    done
done
