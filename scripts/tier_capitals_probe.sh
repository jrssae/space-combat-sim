#!/usr/bin/env bash
# Capitals at the low-attention tier's edge, on this machine's GPU (scripts/tier_capitals_probe_node.gd): the handover's
# pictures and what 16 and 60 far capitals cost.
#
# Usage: scripts/tier_capitals_probe.sh <out_dir> [project_dir]
# Environment: PROBE_RES (1920x1080), PROBE_PHASES (the node's `phases`), PROBE_ARGS (more of the node's arguments), GODOT_BIN.
# Run it under the locks: scripts/godot_lock.sh read --gpu -- scripts/tier_capitals_probe.sh ...
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_render.sh"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
OUT="${1:?output folder}"
PROJECT="${2:-${ROOT}}"
mkdir -p "${OUT}"
PHASES="${PROBE_PHASES:-ea_omega@10.5@70,ea_omega@10.5@15,ea_nova@10.5@70,ea_nova@10.5@15,centauri_primus@10.5@70,centauri_primus@10.5@15,ea_asimov@10.5@70,ea_asimov@10.5@15,empty,fleet16@10.5-20,fleet60@10.5-20}"
# shellcheck disable=SC2086  # PROBE_ARGS is a list of words
"${RENDER_WATCH}" -- timeout "${PROBE_TIMEOUT:-600}" "${GODOT}" --path "${PROJECT}" --resolution "${PROBE_RES:-1920x1080}" "${RENDER_FLAGS[@]}" --audio-driver Dummy \
    -s res://scripts/tier_capitals_probe.gd -- "out=${OUT}" "phases=${PHASES}" ${PROBE_ARGS:-} 2>&1 | grep -E '^\[tier\]|SCRIPT ERROR|ERROR:|render_watch|   at:|WARNING' || true
