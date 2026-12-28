#!/usr/bin/env bash
# The flash check: flies a ship by hand on this machine's GPU (scripts/flash_probe_node.gd), films every frame and lists what is bright
# for a few frames only, with pictures (tools/refview/flashes.py; needs Pillow and NumPy in .venv).
#
# Usage: scripts/flash_probe.sh <out dir> <name of the film> <ship type> [more arguments of the flight, as turn=90 off=glint]
# Environment: FLASH_SIZE (1920x1080), FLASH_FIXED= (empty) flies by the clock instead of 60 even frames a second, FLASH_ROUND="300 300"
# searches only that far round the ship, FLASH_KEEP=1 keeps the film (6 MB a frame), GODOT_BIN. It takes the Godot (read) and GPU locks itself.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_render.sh"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
cd "${ROOT}"
OUT="$(realpath -m "${1:?usage: scripts/flash_probe.sh <out dir> <name> <ship type> [argument=value ...]}")"
NAME="${2:?the name of the film}"
SHIP="${3:?the ship type}"
shift 3
mkdir -p "${OUT}"
nice -n 12 "${ROOT}/scripts/godot_lock.sh" read --gpu --max-hold 900 -- "${RENDER_WATCH}" -- timeout 840 "${GODOT}" --path "${ROOT}" \
    --resolution "${FLASH_SIZE:-1920x1080}" ${FLASH_FIXED---fixed-fps 60} "${RENDER_FLAGS[@]}" --audio-driver Dummy -s res://scripts/flash_probe.gd -- \
    "out=${OUT}" "name=${NAME}" "ship=${SHIP}" "$@" > "${OUT}/${NAME}.log" 2>&1 || echo "${NAME}: the flight failed, see ${OUT}/${NAME}.log"
[[ -f "${OUT}/${NAME}.json" ]] || exit 1
nice -n 12 "${ROOT}/.venv/bin/python3" -m tools.refview.flashes "${OUT}/${NAME}.json" ${FLASH_ROUND:-}
[[ -n "${FLASH_KEEP:-}" ]] || rm -f "${OUT:?}/${NAME:?}.raw"
