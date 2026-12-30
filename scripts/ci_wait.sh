#!/usr/bin/env bash
# Waits for the CI run of a commit and prints one result line; the only way an agent waits for CI (never a loop of its own).
#
# Usage: scripts/ci_wait.sh <commit> [--timeout MINUTES] [--no-run MINUTES]
#   <commit>     any id git rev-parse knows (short ids are resolved to the full SHA: gh matches only full ones)
#   --timeout    give up after this many minutes (default 180: a full run here takes 1h45 to 2h45) with "timed out"
#   --no-run     give up after this many minutes (default 5) when no run for the commit exists
# Result, one line on stdout; the exit code is 0 only when CI passed:
#   ci_wait: <sha12> passed | failed: <workflow>: <failing jobs> | timed out ... | no run found ... | cancelled ...
#   exit 0 passed, 1 failed, 2 usage, 3 timed out, 4 no run found, 5 gh does not answer, 6 cancelled
# A run still going is checked every minute; a failed job ends the wait at once, and a job queued over 15 minutes is named
# ("no runner assigned"). Run it in the background or under a shell timeout longer than --timeout: one tool call may be shorter.
# Environment (tests): CI_WAIT_GH (the gh command), CI_WAIT_TIMEOUT_S, CI_WAIT_NO_RUN_S, CI_WAIT_POLL_S (seconds), CI_WAIT_QUEUED_S.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
GH="${CI_WAIT_GH:-gh}"
usage() { echo "usage: scripts/ci_wait.sh <commit> [--timeout MINUTES] [--no-run MINUTES]" >&2; exit 2; }

(( $# >= 1 )) || usage
commit="$1"
shift
timeout_s=10800
no_run_s=300
while (( $# > 0 )); do
    case "$1" in
        --timeout) shift; timeout_s=$(( ${1:?--timeout needs minutes} * 60 )) ;;
        --no-run) shift; no_run_s=$(( ${1:?--no-run needs minutes} * 60 )) ;;
        *) usage ;;
    esac
    shift
done
timeout_s="${CI_WAIT_TIMEOUT_S:-${timeout_s}}"
no_run_s="${CI_WAIT_NO_RUN_S:-${no_run_s}}"
poll_s="${CI_WAIT_POLL_S:-60}"

sha="$(cd "${ROOT}" && git rev-parse --verify --quiet "${commit}^{commit}")" || sha=""
if [[ -z "${sha}" && "${commit}" =~ ^[0-9a-f]{40}$ ]]; then sha="${commit}"; fi
if [[ -z "${sha}" ]]; then echo "ci_wait: '${commit}' is not a commit of this repository." >&2; exit 2; fi
short="${sha:0:12}"

sleep_pid=""
trap '[[ -n "${sleep_pid}" ]] && kill "${sleep_pid}" 2> /dev/null; exit 143' TERM INT HUP
nap() { sleep "$1" & sleep_pid=$!; wait "${sleep_pid}"; sleep_pid=""; }

start="$(date +%s)"
gh_errors=0
last_note=""
while true; do
    elapsed=$(( $(date +%s) - start ))
    minutes=$(( elapsed / 60 ))
    if json="$(${GH} run list --commit "${sha}" --limit 20 \
        --json databaseId,status,conclusion,workflowName,headSha,createdAt,url 2> /dev/null)"; then
        gh_errors=0
        IFS=$'\t' read -r state text < <(printf '%s' "${json}" | python3 "${ROOT}/scripts/ci_wait_state.py" "${sha}")
        case "${state}" in
            passed) echo "ci_wait: ${short} passed (${text}, ${minutes} min)"; exit 0 ;;
            failed) echo "ci_wait: ${short} failed: ${text} (after ${minutes} min)"; exit 1 ;;
            cancelled) echo "ci_wait: ${short} cancelled: ${text}"; exit 6 ;;
            pending)
                if [[ "${text}" != "${last_note}" ]]; then echo "ci_wait: ${short} ${minutes} min: ${text}" >&2; last_note="${text}"; fi
                if (( elapsed >= timeout_s )); then
                    echo "ci_wait: ${short} timed out after ${minutes} min, still going: ${text}"
                    exit 3
                fi
                ;;
            none)
                # GitHub's list comes back empty now and then: a run already seen is still going.
                if [[ -n "${last_note}" ]]; then
                    if (( elapsed >= timeout_s )); then
                        echo "ci_wait: ${short} timed out after ${minutes} min, last seen: ${last_note}"
                        exit 3
                    fi
                elif (( elapsed >= no_run_s )); then
                    pushed="not on any remote branch (push it first)"
                    if [[ -n "$(cd "${ROOT}" && git branch -r --contains "${sha}" 2> /dev/null)" ]]; then
                        pushed="pushed, but docs-only commits skip CI (see the paths filter in .github/workflows/ci.yml)"
                    fi
                    echo "ci_wait: ${short} no run found after ${minutes} min: ${pushed}"
                    exit 4
                fi
                ;;
            *) echo "ci_wait: unreadable answer from gh: ${state}" >&2 ;;
        esac
    else
        gh_errors=$(( gh_errors + 1 ))
        if (( gh_errors >= 5 )); then
            echo "ci_wait: ${short} gh does not answer (5 failed calls in a row; is it logged in? gh auth status)"
            exit 5
        fi
    fi
    nap "${poll_s}"
done
