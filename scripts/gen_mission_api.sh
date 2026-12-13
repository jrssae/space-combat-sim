#!/usr/bin/env bash
# Regenerates the generated verbs and trigger kinds of docs/missions/api.md from MissionApi's doc comments and TriggerSpec.
# Run it after adding or changing a script verb or a trigger kind;
# tests/unit/test_mission_api_doc.gd fails while the page is stale. Takes the Godot read lock itself.
#
# Usage: scripts/gen_mission_api.sh            Environment: GODOT_BIN.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
GODOT="${GODOT_BIN:-$(godot_default_bin)}"
cd "${ROOT}"
source "${ROOT}/scripts/lib_locks.sh"
SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-gen_mission_api}" "${GODOT_LOCK_SH}" read -- \
    "${GODOT}" --headless --path "${ROOT}" -s scripts/gen_mission_api.gd
