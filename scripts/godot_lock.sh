#!/usr/bin/env bash
# One lock for every Godot run on this machine, so parallel agents overlap where it is safe and queue where it is not.
# Readers (tests, compile check, smokes, renders) share the lock; writers (the import into .godot/, asset builds into
# assets/generated/, the native build) hold it alone. A turnstile gate keeps a waiting writer from being starved by new readers.
# Fixed order, never reversed: gate, Godot lock, GPU lock (/tmp/gpu.lock), its card's lock, bench lock.
# A machine with several identical GPUs has one lock per card (/tmp/gpu.lock.card<N>), so that many GPU runs go at once. Each holds
# /tmp/gpu.lock shared; --bench, an older copy of this script and a bare `flock /tmp/gpu.lock` hold it alone, so they still get the
# whole machine. A second turnstile (/tmp/gpu.lock.gate) keeps a waiting --bench from being starved by new GPU runs.
#
# Usage: scripts/godot_lock.sh <read|write> [--gpu] [--bench] [--timeout SECONDS] [--max-hold SECONDS] -- <command...>
#        scripts/godot_lock.sh status
#   read     shared; any number of readers at once
#   write    exclusive; waits for readers to finish and blocks new ones
#   --gpu    also take the GPU lock (anything that opens a window), after the Godot lock. With several cards: whichever card is
#              free, the default Vulkan device (the one driving the display) first
#   --gpu=N  the same, but wait for card N (/sys/class/drm/card<N>); with one GPU it is plain --gpu
#   --bench  also take the bench lock (timing runs), after the GPU lock; with --gpu it takes every card
#   --timeout  give up waiting after this many seconds (exit 75); the holders are named every 30 s while waiting
#   --max-hold  stop the command after it has held the locks this long (TERM, KILL 10 s later), free them and exit 76 with
#              "held too long" naming the label; 0 = no limit. Default: 900 s for --gpu, 1800 s for --gpu --bench, none otherwise
#              (SCS_GPU_MAX_HOLD, SCS_BENCH_MAX_HOLD, SCS_LOCK_MAX_HOLD override them). A run that needs longer asks for it.
#   status   who holds and who waits right now (how long each has held, and when the limit stops it), and the last 20 lines of the log
# The command's exit code passes through. TERM or INT on the wrapper stops its waits and its command (and everything below it). SCS_NO_LOCK=1 skips locking (CI); so does a missing flock (Git Bash, macOS without Homebrew's flock).
# Hold a lock per command, never around a long script.
# SCS_LOCK_LABEL=<task id> names the run in the waiting messages, in status and in reports/locks.log (one line per finished run).
# The command of a run that holds one of several cards sees SCS_GPU_CARD (card<N>) and SCS_GPU_INDEX (that card's Vulkan index,
# for Godot's --gpu-index; scripts/render_watch.sh and scripts/lib_render.sh pass it). --bench without =N sets no index: Godot
# takes the default device, as on a one-GPU machine.
# Environment: SCS_GODOT_LOCK, SCS_GPU_LOCK, SCS_BENCH_LOCK, SCS_LOCK_LOG override the paths. SCS_GPU_CARDS overrides the
# detected cards as "<card>:<vulkan index> ..." in order of preference (one entry or none: a single GPU lock); SCS_DRM_DIR
# stands in for /sys/class/drm (tests).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "${ROOT}/scripts/lib_proc.sh"
source "${ROOT}/scripts/lib_platform.sh"  # on macOS: Homebrew's bash and GNU tools; flock is Homebrew's `flock` formula
GODOT_LOCK="${SCS_GODOT_LOCK:-/tmp/scs-godot.lock}"
GATE_LOCK="${GODOT_LOCK}.gate"
GPU_LOCK="${SCS_GPU_LOCK:-/tmp/gpu.lock}"
BENCH_LOCK="${SCS_BENCH_LOCK:-/tmp/scs-bench.lock}"
HOLDERS_DIR="${GODOT_LOCK%.lock}.holders"
LOCK_LOG="${SCS_LOCK_LOG:-${ROOT}/reports/locks.log}"
REPORT_EVERY="${SCS_LOCK_REPORT_EVERY:-30}"
KILL_GRACE="${SCS_LOCK_KILL_GRACE:-10}"
EXIT_HELD_TOO_LONG=76

# gpu_cards: "<card>:<vulkan index>" per card that takes its own lock, in order of preference; nothing on a one-GPU machine.
# Only the discrete GPUs of the same model as the first count, so a run never lands on an integrated or weaker GPU.
# Vulkan's order puts the default device first and is what Godot's --gpu-index numbers.
gpu_cards() {
    if [[ -n "${SCS_GPU_CARDS+x}" ]]; then echo "${SCS_GPU_CARDS}"; return 0; fi
    local drm=("${SCS_DRM_DIR:-/sys/class/drm}"/card[0-9])
    (( ${#drm[@]} >= 2 )) && command -v vulkaninfo > /dev/null 2>&1 || return 0
    timeout 20 vulkaninfo 2> /dev/null | awk '
        /^GPU[0-9]+:/ { gpu = substr($1, 4) + 0; on = 1 }
        !on { next }
        $1 == "deviceType" && !(gpu in type) { type[gpu] = $3 }
        $1 == "deviceName" && !(gpu in name) { line = $0; sub(/^[^=]*= /, "", line); name[gpu] = line }
        $1 == "primaryMinor" && !(gpu in card) { card[gpu] = $3 }
        END {
            for (i = 0; i <= gpu; i++) {
                if (type[i] != "PHYSICAL_DEVICE_TYPE_DISCRETE_GPU" || !(i in card)) continue
                if (model == "") model = name[i]
                if (name[i] == model) { out = out (n++ ? " " : "") card[i] ":" i }
            }
            if (n >= 2) print out
        }'
}

usage() {
    echo "usage: scripts/godot_lock.sh <read|write> [--gpu[=CARD]] [--bench] [--timeout SECONDS] [--max-hold SECONDS] -- <command...> | status" >&2
    exit 2
}

# Holder records: one small file per running wrapper (label, mode, command, state, times), so waits can name who is in the way.
# Records of dead wrappers (killed without cleanup) are removed whenever the records are listed.
record_alive() {
    local pid="$1"
    scs_process_command "${pid}" | grep -q "godot_lock.sh"
}

# list_records: prints "pid|state|label|mode|since|cmd" per live record, dropping the stale ones.
list_records() {
    local f pid state label mode since cmd limit card k v
    for f in "${HOLDERS_DIR}"/*; do
        [[ -f "${f}" ]] || continue
        pid="$(basename "${f}")"
        if ! record_alive "${pid}"; then rm -f "${f}"; continue; fi
        state="" label="" mode="" since="" cmd="" limit=0 card=""
        while IFS='=' read -r k v; do
            case "${k}" in
                state) state="${v}" ;; label) label="${v}" ;; mode) mode="${v}" ;; since) since="${v}" ;; limit) limit="${v}" ;; card) card="${v}" ;; cmd) cmd="${v}" ;;
            esac
        done < "${f}"
        echo "${pid}|${state}|${label}|${mode}|${since}|${limit}|${card}|${cmd}"
    done
}

# print_holders: the live records as text, holders first; falls back to lslocks for holders that are not this wrapper.
print_holders() {
    local now pid state label mode since limit card cmd shown=0 pids=" " note
    now="$(date +%s)"
    for state in holding waiting; do
        while IFS='|' read -r pid st label mode since limit card cmd; do
            [[ "${st}" == "${state}" ]] || continue
            pids+="${pid} "
            if [[ "${state}" == "holding" ]]; then
                note="no hold limit"
                (( limit > 0 )) && note="limit ${limit} s, stopped in $(( limit - (now - since) )) s at the latest"
                [[ -n "${card}" ]] && mode+=" on ${card}"
                echo "    holds ${mode} for $(( now - since )) s (${note}): [${label}] ${cmd}"
            else
                note=""
                [[ "${mode}" == write* ]] && note=" (a queued write blocks every later reader until it has run)"
                [[ -n "${card}" ]] && mode+=" for ${card}"
                echo "    queued ${mode} for $(( now - since )) s${note}: [${label}] ${cmd}"
            fi
            shown=1
        done < <(list_records)
    done
    local lpid line locks p
    locks="$(lslocks -n -r -o PID,PATH 2> /dev/null)"  # once: it takes half a second on a busy machine
    for p in "${GODOT_LOCK}" "${GATE_LOCK}" "${GPU_LOCK}.gate" "${GPU_LOCK}" "${GPU_LOCK}".card* "${BENCH_LOCK}"; do
        while read -r lpid; do
            [[ "${pids}" == *" ${lpid} "* ]] && continue
            pids+="${lpid} "
            line="$(scs_process_command "${lpid}" | cut -c1-200)"
            [[ "${line}" == "flock "* ]] && continue  # a wrapper's own waiting flock, already listed through its record
            echo "    other holder of ${p}: pid ${lpid}: ${line:-?}"
            shown=1
        done < <(awk -v p="${p}" '$2 == p {print $1}' <<< "${locks}")
    done
    (( shown == 1 )) || echo "    (nobody found)"
}

if [[ "${1:-}" == "status" ]]; then
    echo "Godot lock ${GODOT_LOCK}, GPU lock ${GPU_LOCK}, bench lock ${BENCH_LOCK}"
    cards="$(gpu_cards)"
    if [[ "${cards}" == *" "* ]]; then
        for entry in ${cards}; do echo "  card${entry%%:*}: Vulkan index ${entry##*:}, lock ${GPU_LOCK}.card${entry%%:*}"; done
    fi
    print_holders | sed 's/^    /  /'
    echo "last 20 lines of ${LOCK_LOG}:"
    if [[ -f "${LOCK_LOG}" ]]; then tail -n 20 "${LOCK_LOG}" | sed 's/^/  /'; else echo "  (no log yet)"; fi
    exit 0
fi

(( $# >= 1 )) || usage
mode="$1"
shift
[[ "${mode}" == "read" || "${mode}" == "write" ]] || usage
want_gpu=0
want_card=""
want_bench=0
timeout_s=0
max_hold=""
while (( $# > 0 )); do
    case "$1" in
        --gpu) want_gpu=1 ;;
        --gpu=*) want_gpu=1; want_card="${1#--gpu=}"; [[ "${want_card}" =~ ^[0-9]+$ ]] || usage ;;
        --bench) want_bench=1 ;;
        --timeout) shift; timeout_s="${1:?--timeout needs seconds}" ;;
        --max-hold) shift; max_hold="${1:?--max-hold needs seconds}" ;;
        --) shift; break ;;
        *) usage ;;
    esac
    shift
done
(( $# >= 1 )) || usage
if [[ -z "${max_hold}" ]]; then
    max_hold="${SCS_LOCK_MAX_HOLD:-0}"
    (( want_gpu == 1 )) && max_hold="${SCS_LOCK_MAX_HOLD:-${SCS_GPU_MAX_HOLD:-900}}"
    (( want_gpu == 1 && want_bench == 1 )) && max_hold="${SCS_LOCK_MAX_HOLD:-${SCS_BENCH_MAX_HOLD:-1800}}"
fi
[[ "${max_hold}" =~ ^[0-9]+$ && "${timeout_s}" =~ ^[0-9]+$ ]] || usage

# No flock (Git Bash on Windows has none; macOS has it only after `brew install flock`): run unlocked, as with SCS_NO_LOCK=1.
if [[ "${SCS_NO_LOCK:-0}" == "1" ]] || ! command -v flock > /dev/null 2>&1; then
    exec "$@"
fi

# A command that runs inside a lock this script already holds must not ask again: a read cannot become a write.
if [[ "${SCS_LOCK_MODE:-}" == "read" && "${mode}" == "write" ]]; then
    echo "godot_lock.sh: a write lock was asked for inside a held read lock; that would deadlock. Take the write lock outside." >&2
    exit 3
fi
have_godot=0
[[ -n "${SCS_LOCK_MODE:-}" ]] && have_godot=1
have_gpu="${SCS_LOCK_GPU:-0}"
have_bench="${SCS_LOCK_BENCH:-0}"
if [[ "${have_godot}" == "0" && ( "${have_gpu}" == "1" || "${have_bench}" == "1" ) ]]; then
    echo "godot_lock.sh: the GPU or bench lock is held without the Godot lock; the order is Godot, then GPU." >&2
    exit 3
fi

# Which cards this run can take: "cards" is empty on a one-GPU machine, where the one GPU lock is all there is.
cards=()
if (( want_gpu == 1 && have_gpu == 0 )); then
    read -r -a cards <<< "$(gpu_cards)"
    (( ${#cards[@]} >= 2 )) || cards=()
    if [[ -n "${want_card}" ]]; then
        if (( ${#cards[@]} == 0 )); then
            echo "godot_lock.sh: one GPU here; --gpu=${want_card} is taken as --gpu." >&2
            want_card=""
        elif [[ " ${cards[*]} " != *" ${want_card}:"* ]]; then
            echo "godot_lock.sh: no card${want_card} here; the cards are: ${cards[*]%%:*}." >&2
            exit 2
        fi
    fi
elif (( want_gpu == 1 )) && [[ -n "${SCS_GPU_CARD:-}" ]]; then
    # Inside a held card: another card, or the whole machine, cannot be added without risking a deadlock.
    if [[ -n "${want_card}" && "${SCS_GPU_CARD}" != *"card${want_card}"* ]]; then
        echo "godot_lock.sh: card${want_card} was asked for inside a lock on ${SCS_GPU_CARD}; ask for it outside." >&2
        exit 3
    fi
    if (( want_bench == 1 && have_bench == 0 )) && [[ "${SCS_GPU_CARD}" != *+* ]]; then
        echo "godot_lock.sh: --bench takes every card; ask for it outside the lock on ${SCS_GPU_CARD}." >&2
        exit 3
    fi
fi
card_text=""
if (( ${#cards[@]} > 0 )); then
    if [[ -n "${want_card}" ]]; then
        card_text="card${want_card}"
    elif (( want_bench == 1 )); then
        card_text="every card"
    else
        card_text="any card"
    fi
fi

label="${SCS_LOCK_LABEL:-?}"
mode_text="${mode}"
(( want_gpu == 1 )) && mode_text+="+gpu"
(( want_bench == 1 )) && mode_text+="+bench"
cmd_text="$(printf '%s ' "$@" | tr '\n\t' '  ')"
cmd_text="${cmd_text% }"
started="$(date +%s)"
acquired=""
log_note=""
record="${HOLDERS_DIR}/$$"

# write_record <state> <since>: replaces this wrapper's record in one rename, so a reader never sees half of it.
write_record() {
    mkdir -p "${HOLDERS_DIR}" 2> /dev/null || return 0
    printf 'state=%s\nlabel=%s\nmode=%s\nsince=%s\nlimit=%s\ncard=%s\ncmd=%s\n' "$1" "${label}" "${mode_text}" "$2" "${max_hold}" "${card_text}" "${cmd_text:0:200}" \
        > "${HOLDERS_DIR}/.$$.tmp" 2> /dev/null && mv -f "${HOLDERS_DIR}/.$$.tmp" "${record}" 2> /dev/null
    return 0
}

# stop_children <grace s>: TERM to everything below this wrapper (a waiting flock, the command and what it started), KILL to what
# still lives after the grace. Without this a TERM on the wrapper would wait for its foreground child.
stop_children() {
    local pids
    pids="$(descendants $$)"
    # shellcheck disable=SC2086
    stop_pids "$1" ${pids}
}

# finish: one log line per run (the line is appended under the log's own lock so parallel runs do not interleave), then the record goes.
finish() {
    local rc=$? now wait hold stamp
    trap - EXIT TERM INT HUP
    stop_children "${KILL_GRACE}"
    now="$(date +%s)"
    wait=$(( ${acquired:-${now}} - started ))
    hold=$(( ${acquired:+${now} - ${acquired}} + 0 ))
    stamp="$(date -Iseconds)"
    mkdir -p "$(dirname "${LOCK_LOG}")" 2> /dev/null
    local where=""
    [[ -n "${acquired}" && -n "${card_text}" ]] && where=" card=${card_text}"
    { flock 9; printf '%s label=%s mode=%s%s wait=%ss hold=%ss exit=%s%s cmd=%s\n' "${stamp}" "${label}" "${mode_text}" "${where}" "${wait}" "${hold}" "${rc}" "${log_note}" "${cmd_text:0:160}" >&9; } 9>> "${LOCK_LOG}" 2> /dev/null
    rm -f "${record}" "${HOLDERS_DIR}/.$$.tmp"
    exit "${rc}"
}

# acquire <fd> <flock mode> <lock file> <label>: waits for the lock, naming the holders every REPORT_EVERY seconds.
acquire() {
    local fd="$1" kind="$2" path="$3" what="$4" waited=0 step flock_pid=""
    while true; do
        step="${REPORT_EVERY}"
        if (( timeout_s > 0 )); then
            (( waited < timeout_s )) || break
            (( timeout_s - waited < step )) && step=$(( timeout_s - waited ))
        fi
        # Backgrounded and waited for, so a TERM or INT on this wrapper acts at once instead of after the flock's step.
        flock -w "${step}" "${kind}" "${fd}" &
        flock_pid=$!
        if wait "${flock_pid}"; then flock_pid=""; return 0; fi
        flock_pid=""
        waited=$(( waited + step ))
        echo "godot_lock.sh: [${label}] waiting ${waited} s for the ${what} lock (${path}); in the way:" >&2
        print_holders >&2
    done
    echo "godot_lock.sh: [${label}] gave up after ${timeout_s} s waiting for the ${what} lock." >&2
    exit 75
}

# acquire_free_card: takes the first of the cards whose lock is free, looking again until one is; sets got_card to its entry.
# flock cannot wait for "either of two", so this looks every half second.
acquire_free_card() {
    local start now waited report="${REPORT_EVERY}" entry fd
    start="$(date +%s)"
    while true; do
        for entry in "${cards[@]}"; do
            exec {fd}> "${GPU_LOCK}.card${entry%%:*}" || exit 1
            if flock -n -x "${fd}"; then got_card="${entry}"; return 0; fi
            exec {fd}>&-
        done
        now="$(date +%s)"
        waited=$(( now - start ))
        if (( timeout_s > 0 && waited >= timeout_s )); then break; fi
        if (( waited >= report )); then
            report=$(( report + REPORT_EVERY ))
            echo "godot_lock.sh: [${label}] waiting ${waited} s for a free GPU card; in the way:" >&2
            print_holders >&2
        fi
        sleep 0.5 &
        wait $!
    done
    echo "godot_lock.sh: [${label}] gave up after ${timeout_s} s waiting for a free GPU card." >&2
    exit 75
}

# acquire_gpu: the GPU lock, then on a machine with several cards one card's lock (or, for --bench, all of them).
acquire_gpu() {
    local entry fd got_card="" gpu_gate_fd=""
    exec {gpu_fd}> "${GPU_LOCK}" || exit 1
    if (( ${#cards[@]} == 0 )); then
        acquire "${gpu_fd}" -x "${GPU_LOCK}" "GPU"
        return 0
    fi
    exec {gpu_gate_fd}> "${GPU_LOCK}.gate" || exit 1
    acquire "${gpu_gate_fd}" -x "${GPU_LOCK}.gate" "GPU queue"
    if (( want_bench == 1 )); then
        acquire "${gpu_fd}" -x "${GPU_LOCK}" "GPU (every card)"
    else
        acquire "${gpu_fd}" -s "${GPU_LOCK}" "GPU"
    fi
    flock -u "${gpu_gate_fd}"
    exec {gpu_gate_fd}>&-
    if (( want_bench == 1 )); then
        # Free by now (every card holder shares the GPU lock); held so the status and a nested run name them.
        card_text=""
        for entry in "${cards[@]}"; do
            exec {fd}> "${GPU_LOCK}.card${entry%%:*}" || exit 1
            acquire "${fd}" -x "${GPU_LOCK}.card${entry%%:*}" "card${entry%%:*}"
            card_text+="${card_text:+ }card${entry%%:*}"
        done
        card_text="${card_text// /+}"
        export SCS_GPU_CARD="${card_text}"
        unset SCS_GPU_INDEX
        if [[ -n "${want_card}" ]]; then
            for entry in "${cards[@]}"; do
                [[ "${entry%%:*}" == "${want_card}" ]] && export SCS_GPU_INDEX="${entry##*:}"
            done
        fi
        return 0
    fi
    if [[ -n "${want_card}" ]]; then
        for entry in "${cards[@]}"; do [[ "${entry%%:*}" == "${want_card}" ]] && got_card="${entry}"; done
        exec {fd}> "${GPU_LOCK}.card${want_card}" || exit 1
        acquire "${fd}" -x "${GPU_LOCK}.card${want_card}" "card${want_card}"
    else
        acquire_free_card
    fi
    card_text="card${got_card%%:*}"
    export SCS_GPU_CARD="${card_text}" SCS_GPU_INDEX="${got_card##*:}"
}

trap finish EXIT
trap 'exit 143' TERM
trap 'exit 130' INT HUP
write_record waiting "${started}"

if (( have_godot == 0 )); then
    exec {gate_fd}> "${GATE_LOCK}" || exit 1
    exec {main_fd}> "${GODOT_LOCK}" || exit 1
    # Everyone passes the gate; a writer keeps it until it has the lock, a reader lets go as soon as it has a share.
    acquire "${gate_fd}" -x "${GATE_LOCK}" "queue"
    if [[ "${mode}" == "write" ]]; then
        acquire "${main_fd}" -x "${GODOT_LOCK}" "Godot (write)"
    else
        acquire "${main_fd}" -s "${GODOT_LOCK}" "Godot (read)"
        flock -u "${gate_fd}"
        exec {gate_fd}>&-
    fi
fi
if (( want_gpu == 1 && have_gpu == 0 )); then
    acquire_gpu
fi
if (( want_bench == 1 && have_bench == 0 )); then
    exec {bench_fd}> "${BENCH_LOCK}" || exit 1
    acquire "${bench_fd}" -x "${BENCH_LOCK}" "bench"
fi
acquired="$(date +%s)"
write_record holding "${acquired}"

# Not exec: this shell keeps the locks until the command is done, and the command passes its status back. The command runs in
# the background with this shell's stdin, so the shell can stop it when the hold limit runs out or when it is told to end.
export SCS_LOCK_MODE="${SCS_LOCK_MODE:-${mode}}"
(( want_gpu == 1 )) && export SCS_LOCK_GPU=1
(( want_bench == 1 )) && export SCS_LOCK_BENCH=1
"$@" <&0 &
cmd_pid=$!
limit_pid=""
(( max_hold > 0 )) && { sleep "${max_hold}" & limit_pid=$!; }
wait -n 2> /dev/null
if kill -0 "${cmd_pid}" 2> /dev/null; then
    # Only the limit's sleep ended: the command has held the locks too long.
    [[ -n "${limit_pid}" ]] && wait "${limit_pid}" 2> /dev/null
    hold_now=$(( $(date +%s) - acquired ))
    echo "godot_lock.sh: [${label}] held too long: ${hold_now} s with the ${mode_text} lock(s), over the ${max_hold} s limit." \
        "Stopping it (TERM, KILL after ${KILL_GRACE} s) and freeing the locks. A run that needs longer: --max-hold SECONDS." >&2
    log_note=" note=held-too-long limit=${max_hold}s"
    stop_children "${KILL_GRACE}"
    wait "${cmd_pid}" 2> /dev/null
    exit "${EXIT_HELD_TOO_LONG}"
fi
wait "${cmd_pid}"
rc=$?
[[ -n "${limit_pid}" ]] && kill "${limit_pid}" 2> /dev/null
exit "${rc}"
