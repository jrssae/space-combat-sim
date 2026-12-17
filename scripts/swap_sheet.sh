#!/usr/bin/env bash
# Ships at their far mesh's swap distance, near and far, side by side (M10-T135): photographs each through the `sheet` command
# (scripts/swap_sheet_node.gd), then lays the shots out with labels (tools/refview/swap_sheet.py; needs Pillow in .venv).
#
# Usage: scripts/swap_sheet.sh <out_jpg> [<asset_id> ...]     default: the Saturn 8, Saturn 4, Panama, Skylark and crew shuttle
# Environment: SHEET_RES (1920x1080), SHEET_SETTLE (60 frames a shot), GODOT_BIN, SHEET_PROJECT (the project to run, default this one).
# Writes the shots beside the sheet in <out_jpg without extension>_shots/. Run it under the GPU lock:
#   scripts/godot_lock.sh read --gpu -- scripts/swap_sheet.sh ...
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="${SHEET_PROJECT:-${ROOT}}"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
cd "${ROOT}"
source "${ROOT}/scripts/lib_render.sh"

OUT="${1:?output jpg}"
shift || true
ASSETS=("$@")
[[ ${#ASSETS[@]} -gt 0 ]] || ASSETS=(saturn_8_transport saturn_4_transport ea_panama skylark_transport ea_shuttle)
SHOTS_DIR="${OUT%.*}_shots"
mkdir -p "${SHOTS_DIR}" "$(dirname "${OUT}")"
SHOTS_DIR="$(realpath "${SHOTS_DIR}")"  # the game process saves by absolute path

# The swap distance of each asset's far mesh is in its manifest (`mesh.lods[0].from_m`).
shots=""
for asset in "${ASSETS[@]}"; do
    from_m="$("${ROOT}/.venv/bin/python3" -c "import json,sys; print(round(json.load(open(sys.argv[1]))['mesh']['lods'][0]['from_m']))" "${PROJECT}/assets/generated/${asset}/manifest.json")"
    for mode in full far; do
        shots+="${asset}_${mode}|${asset}|${from_m}|${mode},"
    done
done
"${RENDER_WATCH}" -- timeout 600 "${GODOT}" --path "${PROJECT}" --resolution "${SHEET_RES:-1920x1080}" "${RENDER_FLAGS[@]}" --audio-driver Dummy \
    -s res://scripts/swap_sheet.gd -- "out=${SHOTS_DIR}" "settle=${SHEET_SETTLE:-60}" "shots=${shots%,}" 2>&1 \
    | grep -E '^\[swap sheet\]|^render_watch:|SCRIPT ERROR' || true
"${ROOT}/.venv/bin/python3" tools/refview/swap_sheet.py "${PROJECT}/assets/generated" "${SHOTS_DIR}" "${OUT}" "${ASSETS[@]}"
