#!/usr/bin/env bash
# Capital hulls near and far, with and without their far meshes, on this machine's GPU (M10-T89; scripts/far_mesh_probe_node.gd).
#
# Usage: scripts/far_mesh_probe.sh <out_dir> [project_dir]
# Environment: PROBE_RES (1920x1080), PROBE_PHASES (the node's `phases`), PROBE_FLEET (the assets of its fleets),
# PROBE_SETTLE and PROBE_FRAMES (frames left out and measured a phase, 60 and 120), GODOT_BIN.
# Prints one line a phase and saves <out_dir>/<phase>.png. Run it under the locks: scripts/godot_lock.sh read --gpu -- scripts/far_mesh_probe.sh ...
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_render.sh"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
OUT="${1:?output folder}"
PROJECT="${2:-${ROOT}}"
RES="${PROBE_RES:-1920x1080}"
mkdir -p "${OUT}"
km_phases() {
    local asset="$1" out=""
    for km in 1 3 15 50; do
        for mode in full auto; do out+="${asset}@${km}@${mode},"; done
    done
    printf '%s' "${out}"
}
PHASES="${PROBE_PHASES:-empty,$(km_phases ea_omega)$(km_phases ea_nova)$(km_phases ea_hyperion)$(km_phases raider_strike_carrier)fleet16@15@full,fleet16@15@auto,fleet16@25@full,fleet16@25@auto}"
"${RENDER_WATCH}" -- timeout 900 "${GODOT}" --path "${PROJECT}" --resolution "${RES}" --display-driver x11 --disable-vsync --audio-driver Dummy -s res://scripts/far_mesh_probe.gd -- \
    "out=${OUT}" "settle=${PROBE_SETTLE:-60}" "frames=${PROBE_FRAMES:-120}" "phases=${PHASES}" "fleet_assets=${PROBE_FLEET:-ea_omega,ea_nova,ea_hyperion}" 2>&1 | grep -E '^\[far\]|SCRIPT ERROR|ERROR:' || true
