#!/usr/bin/env bash
# Fails a GPU render that stops drawing: stops the command, with a clear message, when the game has drawn no first frame in time or
# no new frame for a while. A window the compositor hides (the default Wayland window, or a vsynced XWayland one) leaves Godot
# asleep at 0% CPU, holding the GPU lock for half an hour (2026-12-15); the game cannot report that itself because its main loop
# is the thing that sleeps.
#
# Usage: scripts/render_watch.sh [--first-frame SECONDS] [--stall SECONDS] -- <command...>
#   --first-frame  the first frame is due this long after the start (default 120, or SCS_FIRST_FRAME_S)
#   --stall        a drawn frame is due at least this often afterwards (default 120, or SCS_FRAME_STALL_S)
#   0 turns a limit off (for a project from before the beacon existed, whose frames this cannot see).
# The game writes the file named by SCS_FRAME_BEACON once a frame is drawn, then every second its main loop runs
# (src/perf/load_watch.gd); this watches that file. Run it inside the locks:
#   scripts/godot_lock.sh read --gpu -- scripts/render_watch.sh -- timeout 300 godot ...      (scripts/lib_render.sh has the flags)
# Prints "render_watch: first frame after N s: <display> <renderer> <adapter> frames=N" on success.
# On a machine with several cards, scripts/godot_lock.sh names the locked one in SCS_GPU_INDEX: the Godot command gets
# --gpu-index for it, unless it names one itself.
# Exit: the command's own code; 77 when it stopped drawing (the command is stopped, TERM then KILL).
# Only a command that starts the game gets frames; a command that exits before one is left alone.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "${ROOT}/scripts/lib_proc.sh"

limit="${SCS_FIRST_FRAME_S:-120}"
stall="${SCS_FRAME_STALL_S:-120}"
while [[ "${1:-}" == --first-frame || "${1:-}" == --stall ]]; do
    if [[ "$1" == --first-frame ]]; then limit="${2:?--first-frame needs seconds}"; else stall="${2:?--stall needs seconds}"; fi
    shift 2
done
usage="usage: scripts/render_watch.sh [--first-frame SECONDS] [--stall SECONDS] -- <command...>"
[[ "${1:-}" == "--" ]] || { echo "${usage}" >&2; exit 2; }
shift
(( $# >= 1 )) || { echo "${usage}" >&2; exit 2; }

# Godot draws on the default device unless told: hand it the locked card. A command typed by hand cannot expand the variable
# itself, since the lock sets it after the shell has read the line.
command=("$@")
if [[ -n "${SCS_GPU_INDEX:-}" && " $* " != *" --gpu-index "* ]]; then
    for i in "${!command[@]}"; do
        case "${command[i]##*/}" in
            [Gg]odot*)
                command=("${command[@]:0:i+1}" --gpu-index "${SCS_GPU_INDEX}" "${command[@]:i+1}")
                break ;;
        esac
    done
fi

beacon="$(mktemp "${TMPDIR:-/tmp}/scs-frame-beacon.XXXXXX")"
rm -f "${beacon}"
export SCS_FRAME_BEACON="${beacon}"
cmd_pid=""
cleanup() { [[ -n "${cmd_pid}" ]] && stop_tree 5 "${cmd_pid}"; rm -f "${beacon}"; }
trap 'cleanup; exit 143' TERM INT HUP
trap 'rm -f "${beacon}"' EXIT

hint="The window is probably hidden or its vsync stalled: run on X11 without vsync (--display-driver x11 --disable-vsync), or at a visible desktop."
fail() {
    echo "render_watch: $1; stopping the render. ${hint}" >&2
    stop_tree 5 "${cmd_pid}"
    wait "${cmd_pid}" 2> /dev/null
    cmd_pid=""
    exit 77
}

start="$(date +%s)"
"${command[@]}" <&0 &
cmd_pid=$!
last=""
changed="${start}"
while kill -0 "${cmd_pid}" 2> /dev/null; do
    now="$(date +%s)"
    cur="$(cat "${beacon}" 2> /dev/null)"
    if [[ -z "${last}" && -n "${cur}" ]]; then
        echo "render_watch: first frame after $(( now - start )) s: ${cur}" >&2
    fi
    if [[ -z "${cur}" ]]; then
        (( limit > 0 && now - start >= limit )) && fail "no frame drawn within ${limit} s of the start"
    elif [[ "${cur}" != "${last}" ]]; then
        changed="${now}"
    elif (( stall > 0 && now - changed >= stall )); then
        fail "no new frame for ${stall} s (last: ${cur})"
    fi
    last="${cur}"
    sleep 0.5
done
wait "${cmd_pid}"
rc=$?
cmd_pid=""
exit "${rc}"
