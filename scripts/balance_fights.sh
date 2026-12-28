#!/usr/bin/env bash
# Flies the balance fights of tests/balance/fights.json headless and judges them against their bars.
# Usage: scripts/balance_fights.sh [--jobs N] [--seeds K|A-B] [--out DIR] [id ...]     (all fights without an id; one process without --jobs)
#   --seeds  which places of each fight's own list of seeds to fly (all of them by default); 1 flies the first of each: a quick look
#   --out    where the results go: fights-<n>.jsonl, one line a fight and seed, their logs, and fights.csv (default: reports/balance)
# Results already there stay and count; a fight and seed flown again replaces its older line. Delete the folder to start over.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"
jobs=1 seeds="" out="${ROOT}/reports/balance" ids=()
while (( $# )); do
    case "$1" in
        --jobs) jobs="$2"; shift 2 ;;
        --seeds) seeds="$2"; shift 2 ;;
        --out) out="$(mkdir -p "$2" && cd "$2" && pwd)"; shift 2 ;;
        -*) sed -n '2,6p' "${BASH_SOURCE[0]}" >&2; exit 2 ;;
        *) ids+=("$1"); shift ;;
    esac
done
mkdir -p "${out}"
(( ${#ids[@]} )) || mapfile -t ids < <(.venv/bin/python -c 'import json; print("\n".join(f["id"] for f in json.load(open("tests/balance/fights.json"))["fights"]))')
GODOT="${GODOT4_BIN:-${ROOT}/.tools/godot/godot}"
godot() { scripts/godot_lock.sh read -- "${GODOT}" --headless --audio-driver Dummy --path . --fixed-fps 60 -s res://tests/balance/balance_run.gd -- "$@"; }
stamp="$(date +%s)" pids=()
for (( n = 0; n < jobs; n++ )); do
    mine=""
    for (( k = n; k < ${#ids[@]}; k += jobs )); do mine+="${ids[k]},"; done
    [[ -n "${mine}" ]] || continue
    home="$(mktemp -d)"  # each process writes settings and its scenario to a user folder of its own
    ( trap 'rm -rf "${home}"' EXIT; XDG_DATA_HOME="${home}" godot "only=${mine}" "seeds=${seeds}" "out=${out}/fights-${stamp}-${n}.jsonl" > "${out}/fights-${stamp}-${n}.log" 2>&1 ) &
    pids+=($!)
done
failed=0
for pid in "${pids[@]}"; do wait "${pid}" || failed=1; done
godot "table=$(ls "${out}"/fights-*.jsonl | paste -sd,)" "out=${out}/fights.csv" | grep ' | '
exit "${failed}"
