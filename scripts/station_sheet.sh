#!/usr/bin/env bash
# The Babylon 5 station's look sheet shots (M7-T04): the station on this machine's GPU from 50 m off a Cobra bay and off the
# docking aperture, 200 m, 1 km, 10 km and 100 km, lit from over the camera's shoulder, each shot with the `render` provider's
# numbers (scripts/station_sheet_node.gd). The station's maps are measured first (their bytes and the card's VRAM delta).
#
# Usage: scripts/station_sheet.sh <out dir>        Environment: SHEET_RES (1920x1080), SHEET_SETTLE (90 frames), SHEET_VIEWS
# (t19, fly or doors: M7-T19's sets; t05, cargo, strip or markers: M7-T05's; t21, t22: M7-T21's, M7-T22's; t02: M8-T02's (the sawtooth doors shut, half open, open and mid-ripple); t25, t25tunnel, t25seq: M7-T25's (the docking bay, its mouth close up, and live its doors and traffic); t32: M7-T32's (the cargo bay); t24: M7-T24's (the surfaces at the views a player sees); empty: the look sheet), SHEET_DETAIL (low or high: the texture set; empty: the setting's), SHEET_DISPLAY, SHEET_TIMEOUT (180 s), GODOT_BIN.
# It takes the Godot (read) and GPU locks itself (scripts/godot_lock.sh).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
cd "${ROOT}"
source "${ROOT}/scripts/lib_render.sh"
OUT="$(realpath -m "${1:?usage: scripts/station_sheet.sh <out dir>}")"
mkdir -p "${OUT}"
"${ROOT}/scripts/godot_lock.sh" read --gpu -- "${RENDER_WATCH}" -- timeout "${SHEET_TIMEOUT:-180}" "${GODOT}" --path . --resolution "${SHEET_RES:-1920x1080}" --fullscreen "${RENDER_FLAGS[@]}" -s res://scripts/station_sheet.gd -- \
    out="${OUT}" settle="${SHEET_SETTLE:-90}" views="${SHEET_VIEWS:-}" detail="${SHEET_DETAIL:-}" 2>&1 | tee "${OUT}/sheet.log" | grep -E '^\[station_sheet\]|^render_watch:|SCRIPT ERROR|ERROR' || true
