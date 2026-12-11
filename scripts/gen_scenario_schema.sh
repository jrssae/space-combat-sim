#!/usr/bin/env bash
# Regenerates the generated word lists of docs/missions/scenario-schema.md from the loaders' constants.
# Run it after changing a word list a scenario may name (a formation, profile, order, fact, action, speaker...);
# tests/unit/test_scenario_schema_doc.gd fails while the page is stale. Takes the Godot read lock itself.
#
# Usage: scripts/gen_scenario_schema.sh            Environment: GODOT_BIN.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
GODOT="${GODOT_BIN:-$(godot_default_bin)}"
cd "${ROOT}"
source "${ROOT}/scripts/lib_locks.sh"
SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-gen_scenario_schema}" "${GODOT_LOCK_SH}" read -- \
    "${GODOT}" --headless --path "${ROOT}" -s scripts/gen_scenario_schema.gd
