#!/usr/bin/env bash
# Regenerates docs/catalogue/ai-profiles.md and factions.md from assets/ai, data/factions.json and the ship catalogue.
# Run it after changing a profile, a faction or a catalogue entry;
# tests/unit/test_catalogue_docs.gd fails while a page is stale. Takes the Godot read lock itself.
#
# Usage: scripts/gen_catalogue_docs.sh            Environment: GODOT_BIN.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-${ROOT}/.tools/godot/godot}"
cd "${ROOT}"
source "${ROOT}/scripts/lib_locks.sh"
SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-gen_catalogue_docs}" "${GODOT_LOCK_SH}" read -- \
    "${GODOT}" --headless --path "${ROOT}" -s scripts/gen_catalogue_docs.gd
