#!/usr/bin/env bash
# The Babylon 5 models side by side on this machine's GPU (scripts/station_ab_node.gd): frame and GPU time, draw calls, triangles
# and video memory along one camera path and the docking approach, and pictures of six views, at the same metres from each hull.
#
# Usage: scripts/station_ab.sh <out dir> [--models <a,b,...>] [--smoke] [--project <dir>]
#   --models   settings.station_model names, a column each (procgen_scaled,reference; add procgen for the 8 km station)
#   --smoke    a few frames a view in a small window: checks that it runs, its times mean nothing
#   --project  run another copy of the game (a scratch project with its own assets)
# Writes station_ab.json, station_ab.md, the pictures and one sheet_<view>.jpg a view. A model that is not generated is left out.
# Environment: AB_RES (1920x1080), AB_SETTLE (60 frames), AB_FRAMES (120), AB_TIMEOUT (900 s a model),
# AB_DISPLAY (x11: Wayland holds frames to the screen's rate), GODOT_BIN.
# It takes the Godot (read), GPU and bench locks itself.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_render.sh"
source "${ROOT}/scripts/lib_locks.sh"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
PROJECT="${ROOT}"
MODELS="procgen_scaled,reference"
OUT=""
RES="${AB_RES:-1920x1080}"
SETTLE="${AB_SETTLE:-60}"
FRAMES="${AB_FRAMES:-120}"
while (( $# > 0 )); do
    case "$1" in
        --smoke) RES="${AB_RES:-960x540}"; SETTLE=6; FRAMES=6 ;;
        --models) MODELS="${2:?--models needs a list}"; shift ;;
        --project) PROJECT="$(realpath "${2:?--project needs a folder}")"; shift ;;
        *) OUT="$(realpath -m "$1")" ;;
    esac
    shift
done
[[ -n "${OUT}" ]] || { echo "usage: scripts/station_ab.sh <out dir> [--models <a,b,...>] [--smoke] [--project <dir>]" >&2; exit 2; }
mkdir -p "${OUT}"
for model in ${MODELS//,/ }; do
    : > "${OUT:?}/${model:?}.json"  # an earlier run's numbers never pass for this one's
    status=0
    "${GODOT_LOCK_SH}" read --gpu --bench -- "${RENDER_WATCH}" -- timeout "${AB_TIMEOUT:-900}" "${GODOT}" --path "${PROJECT}" --resolution "${RES}" \
        --rendering-method forward_plus --display-driver "${AB_DISPLAY:-x11}" --disable-vsync --audio-driver Dummy -s res://scripts/station_ab.gd -- \
        out="${OUT}" model="${model}" settle="${SETTLE}" frames="${FRAMES}" > "${OUT}/${model}.log" 2>&1 || status=$?
    grep -E '^\[station_ab\]|SCRIPT ERROR|^ERROR' "${OUT}/${model}.log" || true
    if (( status != 0 )) || [[ ! -s "${OUT}/${model}.json" ]]; then
        echo "station_ab.sh: the ${model} run exited ${status} (124 is the timeout); see ${OUT}/${model}.log" >&2
        exit 1
    fi
done
PYTHON="${ROOT}/.venv/bin/python"
[[ -x "${PYTHON}" ]] || PYTHON=python3
"${PYTHON}" "${ROOT}/scripts/station_ab_report.py" "${OUT}" "${MODELS}"
