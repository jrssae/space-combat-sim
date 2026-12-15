#!/usr/bin/env bash
# Process-tree helpers (sourced, never run): scripts/godot_lock.sh and scripts/render_watch.sh stop a command and everything it started.

# descendants <pid>: every process below it (children first, then their own children).
descendants() {
    local child
    for child in $(pgrep -P "$1" 2> /dev/null); do
        echo "${child}"
        descendants "${child}"
    done
}

# stop_pids <grace s> <pid...>: TERM, then KILL for what still lives after the grace.
stop_pids() {
    local grace="$1" waited=0 p alive
    shift
    (( $# > 0 )) || return 0
    kill -TERM "$@" 2> /dev/null
    while (( waited < grace * 5 )); do
        alive=0
        for p in "$@"; do kill -0 "${p}" 2> /dev/null && alive=1; done
        (( alive == 0 )) && return 0
        sleep 0.2
        waited=$(( waited + 1 ))
    done
    kill -KILL "$@" 2> /dev/null
    return 0
}

# stop_tree <grace s> <pid>: stops a process and everything below it.
stop_tree() {
    local grace="$1" pid="$2" pids
    # Listed first: once the parent dies its children are re-parented and no longer found.
    pids="$(descendants "${pid}")"
    # shellcheck disable=SC2086
    stop_pids "${grace}" "${pid}" ${pids}
}
