#!/usr/bin/env bash
# The shot check: one shot of every weapon any hull carries, seen from the chase camera of a ship on this machine's GPU
# (scripts/shot_probe_node.gd), measured by tools/refview/shots.py and laid out by tools/refview/shot_sheets.py (both need Pillow and NumPy in .venv).
#
# Usage: scripts/shot_probe.sh <out dir> [far|near|reference ...] [-- more arguments of the camera, as weapons=raider_plasma]
#   far        from the largest ship a player can fly, camera at its farthest: before dark sky, the planet and the ship's own hull
#   near       from the smallest one: before dark sky and the planet, and close by the ship, for what is burnt out
#   reference  the raider's bolt from a Primus at the normal distance, the view its look was approved in
# Environment: SHOT_SIZE (1920x1080), SHOT_LIKE (the out dir of an earlier run: every shot at its place there, to compare two looks), GODOT_BIN.
# It takes the Godot (read) and GPU locks itself.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_render.sh"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
cd "${ROOT}"
OUT="$(realpath -m "${1:?usage: scripts/shot_probe.sh <out dir> [far|near|reference ...] [-- argument=value ...]}")"
shift
SETS=()
while (( $# )) && [[ "$1" != "--" ]]; do SETS+=("$1"); shift; done
(( $# )) && shift
(( ${#SETS[@]} )) || SETS=(reference far near)
for set in "${SETS[@]}"; do
    case "${set}" in
        far) view=(ship=largest distance=farther views=sky,planet,hull) ;;
        near) view=(ship=smallest distance=farther views=sky,planet,close) ;;
        reference) view=(ship=centauri_primus distance=normal views=sky,planet weapons=raider_plasma) ;;
        *) echo "shot_probe.sh: no set ${set}" >&2; exit 2 ;;
    esac
    [[ -z "${SHOT_LIKE:-}" ]] || view+=("like=$(realpath "${SHOT_LIKE}")/${set}/shots.json")
    mkdir -p "${OUT}/${set}"
    touch "${OUT}/.gdignore"  # no import of the pictures
    nice -n 12 "${ROOT}/scripts/godot_lock.sh" read --gpu --max-hold 900 -- "${RENDER_WATCH}" -- timeout 840 "${GODOT}" --path "${ROOT}" \
        --resolution "${SHOT_SIZE:-1920x1080}" --windowed "${RENDER_FLAGS[@]}" --audio-driver Dummy -s res://scripts/shot_probe.gd -- \
        "out=${OUT}/${set}" "${view[@]}" "$@" > "${OUT}/${set}.log" 2>&1 || echo "${set}: the camera failed, see ${OUT}/${set}.log"
    [[ -f "${OUT}/${set}/shots.json" ]] || exit 1
done
