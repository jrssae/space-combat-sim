#!/usr/bin/env bash
# One gate for a mission: the lint (MissionLint: each problem as file:line), then the dry run and the skip run
# (tests/integration/test_every_mission.gd) and the mission's own test (tests/integration/test_<id>.gd), each Godot run under
# the read lock. Ends with one PASS or FAIL line; the logs are in reports/mission_check/.
#
# Usage: scripts/mission_check.sh [--fast] <id>...    the missions data/scenarios/<id>.json
#        scripts/mission_check.sh [--fast] all        every scenario with a mission script
# --fast leaves out the mission's own test (the shipped missions' tests take minutes each): lint, dry run and skip run only.
# Environment: GODOT_BIN, SCS_LOCK_LABEL. Exit 0 pass, 1 fail, 2 usage.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
source "${ROOT}/scripts/lib_locks.sh"
GODOT="${GODOT_BIN:-$(godot_default_bin)}"
export SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-mission_check}"
cd "${ROOT}"

fast=0
if [[ "${1:-}" == --fast ]]; then
    fast=1
    shift
fi
if [[ $# -lt 1 ]]; then
    echo "usage: scripts/mission_check.sh [--fast] <id>... | all" >&2
    exit 2
fi
ids=()
if [[ "$1" == all ]]; then
    for scenario in data/scenarios/*.json; do
        if grep -q '"script"' "${scenario}"; then ids+=("$(basename "${scenario}" .json)"); fi
    done
else
    ids=("$@")
fi
for id in "${ids[@]}"; do
    if [[ ! -f "data/scenarios/${id}.json" ]]; then
        echo "mission_check: no data/scenarios/${id}.json" >&2
        exit 2
    fi
done
LOGS="${ROOT}/reports/mission_check"
mkdir -p "${LOGS}"
started=${SECONDS}
failed=0

echo "mission_check: ${ids[*]}"
echo "mission_check: lint"
if "${GODOT_LOCK_SH}" read -- "${GODOT}" --headless --path "${ROOT}" -s scripts/mission_lint.gd -- "${ids[@]}" \
        > "${LOGS}/lint.log" 2>&1; then
    lint_ok=1
else
    lint_ok=0
    failed=1
fi
grep -E '^mission_lint: |: (loads|steps|dialog|words|cinematics|actors|anchor): |SCRIPT ERROR|Parse Error' "${LOGS}/lint.log" || true
if [[ ${lint_ok} -eq 0 ]] && ! grep -q '^mission_lint: ' "${LOGS}/lint.log"; then
    echo "mission_check: the lint did not run; see ${LOGS}/lint.log"
fi

tests="res://tests/integration/test_every_mission.gd"
for id in "${ids[@]}"; do
    if [[ ${fast} -eq 1 ]]; then
        continue
    elif [[ -f "tests/integration/test_${id}.gd" ]]; then
        tests+=",res://tests/integration/test_${id}.gd"
    else
        echo "mission_check: ${id} has no tests/integration/test_${id}.gd"
        failed=1
    fi
done
joined="$(IFS=,; echo "${ids[*]}")"
if [[ ${lint_ok} -eq 0 ]]; then
    echo "mission_check: the runs wait until the lint passes"
else
    echo "mission_check: dry run, skip run and tests (${tests//res:\/\/tests\/integration\//})"
    if SCS_MISSIONS="${joined}" "${GODOT_LOCK_SH}" read -- "${GODOT}" --headless --path "${ROOT}" --audio-driver Dummy \
            -s addons/gut/gut_cmdln.gd -gtest="${tests}" -gexit > "${LOGS}/tests.log" 2>&1 \
            && ! grep -q 'Nothing was run' "${LOGS}/tests.log"; then
        grep -E 'Passing Tests|Failing Tests' "${LOGS}/tests.log" || true
    else
        failed=1
        grep -E -B1 '\[Failed\]' "${LOGS}/tests.log" || true
        grep -E 'SCRIPT ERROR|Parse Error|Nothing was run|Passing Tests|Failing Tests' "${LOGS}/tests.log" | head -20 || true
        echo "mission_check: the whole run is in ${LOGS}/tests.log"
    fi
fi

if [[ ${failed} -eq 0 ]]; then
    echo "mission_check: PASS ${ids[*]} ($((SECONDS - started)) s)"
else
    echo "mission_check: FAIL ${ids[*]} ($((SECONDS - started)) s)"
fi
exit "${failed}"
