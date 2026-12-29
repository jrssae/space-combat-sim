#!/usr/bin/env bash
# The broken-pixel check: starts a ship's engines from rest many times on this machine's GPU (scripts/pixel_probe_node.gd) and prints every
# frame and render pass with a pixel that is no number, infinite or too bright: the glow makes a white flash with a black middle of one.
#
# Usage: scripts/pixel_probe.sh [argument=value ...]     (ship=ea_hyperion starts=12 limit=200 exec="..."; see the script)
# Environment: PROBE_SIZE (1920x1080), PROBE_CARD (a card of several, 1), PROBE_FIXED= (empty) flies by the clock instead of 60 even frames a second, GODOT_BIN.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_render.sh"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
cd "${ROOT}"
nice -n 12 "${ROOT}/scripts/godot_lock.sh" read "--gpu${PROBE_CARD:+=${PROBE_CARD}}" --max-hold 900 -- "${RENDER_WATCH}" -- timeout 840 "${GODOT}" --path "${ROOT}" \
    --resolution "${PROBE_SIZE:-1920x1080}" ${PROBE_FIXED---fixed-fps 60} "${RENDER_FLAGS[@]}" --audio-driver Dummy -s res://scripts/pixel_probe.gd -- \
    "$@" 2>&1 | grep -E "^\[pixels\]|ERROR|render_watch|held too long"
