#!/usr/bin/env bash
# One gate for a mission: the lint (MissionLint: each problem as file:line), then the dry run and the skip run
# (tests/integration/test_every_mission.gd) and the mission's own test (tests/integration/test_<id>.gd), each Godot run under
# the read lock. Ends with one PASS or FAIL line; the logs are in reports/mission_check/. A template
# (tests/fixtures/missions/templates/<id>/) is checked the same way, its test beside its scenario.
#
# Usage: scripts/mission_check.sh [--fast] <id>...    the missions data/scenarios/<id>.json, or templates
#        scripts/mission_check.sh [--fast] all        every scenario with a mission script, and every template
# --fast leaves out the mission's own test (the shipped missions' tests take minutes each): lint, dry run and skip run only.
# Environment: GODOT_BIN, SCS_LOCK_LABEL. Exit 0 pass, 1 fail, 2 usage.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
source "${ROOT}/scripts/lib_locks.sh"
GODOT="${GODOT_BIN:-$(godot_default_bin)}"
export SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-mission_check}"
cd "${ROOT}"
TEMPLATES="tests/fixtures/missions/templates"

# scenario_of <id> / test_of <id>: the mission's scenario and its own test, a template's when data/scenarios/ has no such id.
scenario_of() {
    if [[ -f "data/scenarios/$1.json" ]]; then echo "data/scenarios/$1.json"; else echo "${TEMPLATES}/$1/$1.json"; fi
}
test_of() {
    if [[ -f "data/scenarios/$1.json" ]]; then echo "tests/integration/test_$1.gd"; else echo "${TEMPLATES}/$1/test_$1.gd"; fi
}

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
    for template in "${TEMPLATES}"/*/; do
        ids+=("$(basename "${template}")")
    done
else
    ids=("$@")
fi
lint_args=()
for id in "${ids[@]}"; do
    if [[ ! -f "$(scenario_of "${id}")" ]]; then
        echo "mission_check: no data/scenarios/${id}.json or ${TEMPLATES}/${id}/${id}.json" >&2
        exit 2
    fi
    lint_args+=("res://$(scenario_of "${id}")")
done
LOGS="${ROOT}/reports/mission_check"
mkdir -p "${LOGS}"
started=${SECONDS}
failed=0

echo "mission_check: ${ids[*]}"
echo "mission_check: lint"
if "${GODOT_LOCK_SH}" read -- "${GODOT}" --headless --path "${ROOT}" -s scripts/mission_lint.gd -- "${lint_args[@]}" \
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
    elif [[ -f "$(test_of "${id}")" ]]; then
        tests+=",res://$(test_of "${id}")"
    else
        echo "mission_check: ${id} has no $(test_of "${id}")"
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
