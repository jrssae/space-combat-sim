#!/usr/bin/env bash
# Runs the Linux release in the Arch, CachyOS and Mint distroboxes (M9-T15, AC11): its glibc floor against the box's glibc, the
# headless release smoke, then a windowed run under Wayland and one under X11 (XWayland) that print `state render` (at 10
# and at 310 ticks, the second is the steady fps) and `state joypads` and save a screenshot. A wireless pad must be switched on
# beforehand, or `joypads.count` is 0 on the host too. Linux only, on the maintainer's machine (the boxes come from distrobox_setup.sh).
# Usage: distro_smoke.sh [arch|cachyos|mint|all] [--no-stage]   (box defaults to all)
#   --no-stage  uses the copy already in reports/distro/release/ instead of copying build/release/ again
# The release is copied to reports/distro/release/ and made read-only, so a box never reads or writes the checkout's build/.
# The boxes see the host's home directory at the same path, so the copy is reached by its host path; a true read-only mount
# would need the boxes recreated with --volume, which waits for the maintainer.
# Each Godot run in a box takes the host's Godot lock (the windowed ones also the GPU lock), as CLAUDE.md asks.
# Output: reports/distro/<box>/ (logs, summary.txt); screenshots: references/screenshots/M9-T15 distros/<box>/.
# Exit 0 only when every box that ran passed every step; a box whose glibc is below the release's floor fails with the
# loader's message recorded once, and its windowed runs are skipped.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "${ROOT}"
SRC="${ROOT}/build/release"
STAGE="${ROOT}/reports/distro/release"
BIN_NAME="space-combat-sim.x86_64"
LIB_NAME="libscs_native.so"
SHOT_ROOT="${ROOT}/references/screenshots/M9-T15 distros"
ALL_BOXES=(arch cachyos mint)
export SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-M9-T15}"
export TMPDIR="${TMPDIR:-${ROOT}/reports/tmp}"
mkdir -p "${TMPDIR}"

die() { echo "distro_smoke.sh: $*" >&2; exit 1; }
usage() { echo "usage: distro_smoke.sh [arch|cachyos|mint|all] [--no-stage]" >&2; exit 2; }

# Copies build/release/ to the staging directory (unless it already matches) and strips write permission.
stage_release() {
    [[ -x "${SRC}/${BIN_NAME}" ]] || die "no release at ${SRC}; run scripts/build_release.sh first"
    if [[ -f "${STAGE}/${BIN_NAME}" ]] && cmp -s "${SRC}/${LIB_NAME}" "${STAGE}/${LIB_NAME}" \
        && [[ "$(stat -c %s "${SRC}/${BIN_NAME}")" == "$(stat -c %s "${STAGE}/${BIN_NAME}")" ]] \
        && [[ "$(stat -c %Y "${SRC}/${BIN_NAME}")" == "$(stat -c %Y "${STAGE}/${BIN_NAME}")" ]]; then
        echo "distro_smoke.sh: staged release is current"
        return
    fi
    if [[ -d "${STAGE}" ]]; then chmod -R u+w "${STAGE}"; rm -rf "${STAGE}"; fi
    mkdir -p "${STAGE}"
    cp -a "${SRC}/." "${STAGE}/"
    chmod -R a-w "${STAGE}"
    echo "distro_smoke.sh: staged ${SRC#"${ROOT}"/} in ${STAGE#"${ROOT}"/}, read-only"
}

# The highest GLIBC_ version a binary imports, as "2.43".
glibc_floor() { objdump -T "$1" | grep -o 'GLIBC_[0-9.]*' | sed 's/^GLIBC_//' | sort -uV | tail -1; }

# Runs a command inside a box under the Godot lock; the arguments reach it unsplit.
in_box() {
    local box="$1" mode="$2"
    shift 2
    local gpu=()
    [[ "${mode}" == gpu ]] && gpu=(--gpu)
    "${ROOT}/scripts/godot_lock.sh" read "${gpu[@]}" -- distrobox enter "scs-${box}" -- bash -c 'exec "$@"' _ "$@"
}

# One windowed run under the given display driver; the log keeps the state output and the engine's own lines.
windowed_run() {
    local box="$1" driver="$2" outdir="$3" shot="$4"
    local log="${outdir}/windowed_${driver}.log" code=0 extra=()
    rm -f "${shot}"
    # XWayland holds a vsynced Vulkan window to about 1 fps on the host itself (a compositor throttle, not a distribution
    # fault), so the X11 run turns vsync off to measure the distribution and not that throttle.
    [[ "${driver}" == x11 ]] && extra=(--disable-vsync)
    in_box "${box}" gpu timeout 180 "${STAGE}/${BIN_NAME}" --display-driver "${driver}" "${extra[@]}" -- \
        "--console-exec=wait 10; state render; wait 300; state render; state joypads; screenshot \"${shot}\"; quit" > "${log}" 2>&1 || code=$?
    local ok=1 why=""
    (( code == 0 )) || { ok=0; why="exit ${code}"; }
    [[ -s "${shot}" ]] || { ok=0; why="${why} no screenshot"; }
    if grep -q "ERROR:" "${log}"; then ok=0; why="${why} ERROR line"; fi
    if (( ok )); then echo "${driver}: ok"; else echo "${driver}: FAILED (${why# })"; fi
    echo "  render/pad lines (${log#"${ROOT}"/}):"
    grep -E "render\.(renderer|driver|fps|display)|joypads\.count|Joypads|RenderStatus|WARNING" "${log}" | sed 's/^/    /' | head -24 || true
    (( ok ))
}

run_box() {
    local box="$1" outdir="${ROOT}/reports/distro/$1" shotdir="${SHOT_ROOT}/$1" result=0
    mkdir -p "${outdir}" "${shotdir}"
    local summary="${outdir}/summary.txt"
    {
        echo "== scs-${box} ($(date -Is)) =="
        local box_glibc floor_bin floor_lib floor
        box_glibc="$(in_box "${box}" none bash -c "ldd --version | head -1 | grep -oE '[0-9]+\.[0-9]+\$'" 2> /dev/null || true)"
        floor_bin="$(glibc_floor "${STAGE}/${BIN_NAME}")"
        floor_lib="$(glibc_floor "${STAGE}/${LIB_NAME}")"
        floor="$(printf '%s\n%s\n' "${floor_bin}" "${floor_lib}" | sort -V | tail -1)"
        echo "glibc: box ${box_glibc}; release floor ${floor} (${BIN_NAME} ${floor_bin}, ${LIB_NAME} ${floor_lib})"
        in_box "${box}" none bash -c "vulkaninfo --summary 2> /dev/null | grep -E 'deviceName|driverName|driverInfo' | head -6; pacman -Q mesa 2> /dev/null; dpkg-query -W -f='mesa-vulkan-drivers \${Version}\n' mesa-vulkan-drivers 2> /dev/null" || true
        if [[ "$(printf '%s\n%s\n' "${floor}" "${box_glibc}" | sort -V | tail -1)" != "${box_glibc}" ]]; then
            echo "glibc floor ${floor} is above the box's ${box_glibc}: the release cannot load here; showing the loader's message once"
            in_box "${box}" none timeout 60 "${STAGE}/${BIN_NAME}" --headless --quit 2>&1 | head -8 | sed 's/^/    /' || true
            echo "smoke: SKIPPED (glibc floor above the box)"
            echo "RESULT: FAILED"
            return 1
        fi
        # The headless smoke needs only the box's user space; release_smoke.sh writes its log under reports/tmp/.
        if in_box "${box}" none "${ROOT}/scripts/release_smoke.sh" "${STAGE}/${BIN_NAME}" > "${outdir}/smoke_headless.log" 2>&1; then
            echo "smoke: $(tail -1 "${outdir}/smoke_headless.log")"
        else
            echo "smoke: FAILED (see ${outdir#"${ROOT}"/}/smoke_headless.log)"
            tail -5 "${outdir}/smoke_headless.log" | sed 's/^/    /'
            result=1
        fi
        local driver
        for driver in wayland x11; do
            windowed_run "${box}" "${driver}" "${outdir}" "${shotdir}/${driver}.png" || result=1
        done
        if (( result )); then echo "RESULT: FAILED"; else echo "RESULT: ok"; fi
    } 2>&1 | tee "${summary}"
    grep -q "^RESULT: ok" "${summary}"
}

main() {
    [[ "$(uname -s)" == Linux ]] || die "Linux only"
    command -v distrobox > /dev/null 2>&1 || die "distrobox is not installed"
    local target="all" stage=1 arg boxes=() failed=0
    for arg in "$@"; do
        case "${arg}" in
            arch | cachyos | mint | all) target="${arg}" ;;
            --no-stage) stage=0 ;;
            *) usage ;;
        esac
    done
    if [[ "${target}" == all ]]; then boxes=("${ALL_BOXES[@]}"); else boxes=("${target}"); fi
    if (( stage )); then stage_release; else [[ -x "${STAGE}/${BIN_NAME}" ]] || die "no staged release"; fi
    local box
    for box in "${boxes[@]}"; do
        podman container exists "scs-${box}" || die "scs-${box} is missing; run scripts/distrobox_setup.sh create ${box}"
        run_box "${box}" || failed=1
    done
    exit "${failed}"
}

main "$@"
