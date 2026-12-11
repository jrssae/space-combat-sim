#!/usr/bin/env bash
# Runs CI's Windows release under Proton on the Linux machine (M9-T16, D9.7, AC13): the headless smoke (release_smoke.sh's
# checks), then one window on Vulkan and one on Direct3D 12 (vkd3d-proton), each printing `state render` and `state joypads`
# and saving a screenshot. Then: where user:// landed in the prefix, that nothing of Wine is left running, and how the
# console wrapper behaves (a note, not a check: Windows CI is where it is checked). It proves the zip, the DLL's load, both
# renderers and %APPDATA% minutes after a push; it proves nothing about bit-exact parity with real Windows (Wine's C runtime
# is not Microsoft's).
# Usage: proton_smoke.sh [<run id> | --local <zip> [--any-commit | --check-commit]] [--keep-prefix] [--mute]
#   <run id>       a CI run with a windows-release artifact (default: the latest green CI run on the current branch, else main)
#   --local <zip>  a zip built on this machine instead (build_release.sh --windows); its run id is "local". The commit it was
#                  built from (<zip>.commit, written by build_release.sh) must be HEAD with a clean working tree, unless
#                  --any-commit; --check-commit only checks that and exits (0 when it holds)
#   --keep-prefix  reuses the prefix of an earlier run and leaves it in place afterwards (default: fresh, then removed)
#   --mute         the windows run with --audio-driver Dummy, so the audio driver check is skipped (default: the real driver)
# The Wine prefix is reports/proton/prefix/, never one of Steam's. Output: reports/proton/<run id>/ (zip, release/, logs,
# summary.txt); screenshots: references/screenshots/M9-T16 proton/<run id>/. A switched-off pad is noted, not failed.
# Linux only; needs umu-run, gh (logged in; not for --local), unzip and the pinned Proton below. Exit 0 only when every check
# passed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "${ROOT}"
source "${ROOT}/scripts/lib_release.sh"
# One build, named by version so it never moves under us (the "Latest" folders do). A Proton 11 one: on the Proton 10 builds
# (UMU-Proton-10.0-4, GE-Proton10-34) any Godot Forward+ project crashes at D3D12 start-up (docs/research-notes.md).
PROTON_NAME="GE-Proton11-7-x86_64"
PROTON_DIR="${HOME}/.local/share/Steam/compatibilitytools.d/${PROTON_NAME}"
WORK="${ROOT}/reports/proton"
PREFIX="${WORK}/prefix"
SHOT_ROOT="${ROOT}/references/screenshots/M9-T16 proton"
APPDATA_REL="drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/space-combat-sim"
export SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-M9-T16}"
export TMPDIR="${TMPDIR:-${ROOT}/reports/tmp}"
mkdir -p "${TMPDIR}"

die() { echo "proton_smoke.sh: $*" >&2; exit 1; }
usage() { echo "usage: proton_smoke.sh [<run id> | --local <zip> [--any-commit | --check-commit]] [--keep-prefix] [--mute]" >&2; exit 2; }

require_tools() {
    [[ "$(uname -s)" == Linux ]] || die "Linux only"
    command -v umu-run > /dev/null 2>&1 || die "umu-run is not installed (package umu-launcher)"
    [[ -n "${LOCAL_ZIP}" ]] || command -v gh > /dev/null 2>&1 || die "gh is not installed; it downloads CI's windows-release artifact"
    command -v unzip > /dev/null 2>&1 || die "unzip is not installed"
    [[ -x "${PROTON_DIR}/proton" ]] || die "no ${PROTON_NAME} at ${PROTON_DIR}; install it (e.g. with ProtonUp-Qt)"
}

# The zip to test: the checked-out branch's newest green build (a milestone's merge candidate), or main's when it has none.
latest_green_run() {
    local branch run
    branch="$(git -C "${ROOT}" branch --show-current)"
    for b in ${branch:+"${branch}"} main; do
        run="$(gh run list --branch "${b}" --workflow CI --status success --limit 1 --json databaseId -q '.[0].databaseId')"
        [[ -n "${run}" ]] && { echo "${run}"; return; }
    done
}

# Downloads and unpacks the run's zip, once; a second call for the same run reuses it. A local zip is copied in each time.
fetch_release() {
    local run="$1" outdir="$2" zips=()
    if [[ -n "${LOCAL_ZIP}" ]]; then
        rm -rf "${outdir}/download"
        mkdir -p "${outdir}/download"
        cp "${LOCAL_ZIP}" "${outdir}/download/"
    fi
    shopt -s nullglob
    zips=("${outdir}"/download/*.zip)
    if (( ${#zips[@]} != 1 )); then
        rm -rf "${outdir}/download"
        gh run download "${run}" --name windows-release --dir "${outdir}/download" || die "no windows-release artifact on run ${run}"
        zips=("${outdir}"/download/*.zip)
    fi
    shopt -u nullglob
    (( ${#zips[@]} == 1 )) || die "expected one zip in ${outdir}/download, found ${#zips[@]}"
    ZIP="${zips[0]}"
    rm -rf "${outdir}/release"
    mkdir -p "${outdir}/release"
    unzip -q "${ZIP}" -d "${outdir}/release"
    local exe
    for exe in B5-Space-Combat-Sim.exe B5-Space-Combat-Sim.console.exe scs_native.dll; do
        [[ -f "${outdir}/release/${exe}" ]] || die "the zip has no ${exe}"
    done
}

# Wine shows the Linux file system as drive Z:.
wine_path() { local p="Z:$1"; echo "${p//\//\\}"; }

# A stand-in "binary" that runs a Windows exe under Proton, so release_smoke.sh and the windowed runs treat it like any
# other build. The exe is named by its Z: path: given a Unix path, Proton's launcher drops the game's output. Under Wine the
# game exe prints to a redirect itself, and the console wrapper never returns (see wrapper_note), so the runs use the game exe.
write_launcher() {
    local launcher="$1" exe="$2"
    {
        echo '#!/usr/bin/env bash'
        printf 'export WINEPREFIX=%q PROTONPATH=%q\n' "${PREFIX}" "${PROTON_DIR}"
        # No per-game fixes and no runtime self-update: the same stock Proton every time.
        echo 'export GAMEID=umu-default PROTONFIXES_DISABLE=1 UMU_RUNTIME_UPDATE=0'
        printf 'exec umu-run %q "$@"\n' "$(wine_path "${exe}")"
    } > "${launcher}"
    chmod +x "${launcher}"
}

# Every live process whose environment points at our prefix, as "pid name". Steam's and other prefixes never match.
prefix_processes() {
    local dir pid
    for dir in /proc/[0-9]*; do
        pid="${dir#/proc/}"
        grep -qzE "^(WINEPREFIX|STEAM_COMPAT_DATA_PATH)=${PREFIX}(/|\$)" "${dir}/environ" 2> /dev/null || continue
        echo "${pid} $(tr '\0' ' ' < "${dir}/cmdline" 2> /dev/null | cut -c1-120)"
    done
}

# Gives Wine's helpers a short while to leave after the game quit; whatever stays is reported, then killed.
check_nothing_left() {
    local what="$1" left="" i
    for i in $(seq 1 30); do
        left="$(prefix_processes)"
        [[ -z "${left}" ]] && { echo "  after quit (${what}): no process of the prefix left"; return 0; }
        read -r -t 1 <> <(:) || true
    done
    echo "  after quit (${what}): FAILED, still running 30 s later:"
    sed 's/^/    /' <<< "${left}"
    kill_prefix
    return 1
}

kill_prefix() {
    local pids
    pids="$(prefix_processes | awk '{print $1}')"
    [[ -z "${pids}" ]] || kill -9 ${pids} 2> /dev/null || true
}

headless_smoke() {
    local outdir="$1" log="${1}/smoke_headless.log" code=0 result=0 start="${SECONDS}"
    "${ROOT}/scripts/godot_lock.sh" read -- "${ROOT}/scripts/release_smoke.sh" "${outdir}/proton_launcher.sh" > "${log}" 2>&1 || code=$?
    if (( code == 0 )); then
        echo "headless smoke: $(tail -1 "${log}") ($((SECONDS - start)) s)"
    else
        echo "headless smoke: FAILED (see ${log#"${ROOT}"/})"
        tail -15 "${log}" | sed 's/^/    /'
        result=1
    fi
    check_nothing_left headless || result=1
    return "${result}"
}

# One window under the given rendering driver; the driver `state render` reports must be the one asked for.
windowed_run() {
    local driver="$1" outdir="$2" shot="$3"
    local log="${outdir}/windowed_${driver}.log" code=0 ok=1 why="" start="${SECONDS}" audio=()
    (( MUTE )) && audio=(--audio-driver Dummy)
    rm -f "${shot}"
    "${ROOT}/scripts/godot_lock.sh" read --gpu -- timeout 240 "${outdir}/proton_launcher.sh" --rendering-driver "${driver}" "${audio[@]}" -- \
        "--console-exec=wait 10; state render; wait 300; state render; state joypads; screenshot \"Z:${shot}\"; quit" \
        > "${log}" 2>&1 || code=$?
    local elapsed=$((SECONDS - start))
    (( code == 0 )) || { ok=0; why="exit ${code}"; }
    [[ -s "${shot}" ]] || { ok=0; why="${why} no screenshot"; }
    if grep -q "ERROR:" "${log}"; then ok=0; why="${why} ERROR line"; fi
    # The runs keep the real audio driver unless muted: Godot only warns when it cannot start one.
    if (( ! MUTE )) && grep -qi "audio drivers failed" "${log}"; then ok=0; why="${why} no audio driver"; fi
    grep -qE "render\.driver *= *\"?${driver}\b" "${log}" || { ok=0; why="${why} state render does not name ${driver}"; }
    grep -qE "render\.gpu *=.*6950" "${log}" || { ok=0; why="${why} not on the RX 6950 XT"; }
    if (( ok )); then echo "${driver} window: ok (${elapsed} s)"; else echo "${driver} window: FAILED (${why# }; ${log#"${ROOT}"/})"; fi
    grep -E "Forward\+|render\.(renderer|driver|fps|display|gpu)|joypads\.(count|names|guids|unmapped)|WARNING|ERROR" "${log}" \
        | tr -d '\r' | sed 's/^/    /' | head -30 || true
    if grep -qE "joypads\.count *= *0\b" "${log}"; then
        echo "  pad: not checked (off): joypads.count = 0"
    elif grep -qE "joypads\.count *= *[1-9]" "${log}"; then
        echo "  pad: seen"
    else
        echo "  pad: FAILED, no joypads.count in the log"
        ok=0
    fi
    check_nothing_left "${driver}" || ok=0
    (( ok ))
}

# user:// must be the prefix's %APPDATA%, with the game's log in it; the settings file shows that writes work too.
check_user_dir() {
    local outdir="$1" dir="${PREFIX}/${APPDATA_REL}" log="${1}/user_dir.log" result=0
    rm -f "${dir}/settings.cfg"  # a kept prefix must not pass on an earlier run's file
    "${ROOT}/scripts/godot_lock.sh" read -- timeout 240 "${outdir}/proton_launcher.sh" --headless -- --console-strict \
        "--console-exec=wait 10; save; quit" > "${log}" 2>&1 || { echo "user://: FAILED to run (${log#"${ROOT}"/})"; result=1; }
    if [[ -f "${dir}/settings.cfg" && -f "${dir}/logs/godot.log" ]]; then
        echo "user://: ok, in the prefix at ${APPDATA_REL} (settings.cfg, logs/godot.log)"
        cp "${dir}/logs/godot.log" "${outdir}/appdata_godot.log"
    else
        echo "user://: FAILED, no settings.cfg and logs/godot.log under ${APPDATA_REL}"
        find "${PREFIX}/drive_c/users" -name 'settings.cfg' -o -name 'godot.log' 2> /dev/null | head -5 | sed 's/^/    /'
        result=1
    fi
    check_nothing_left "user dir" || result=1
    return "${result}"
}

# Records whether the console wrapper returns once its game has quit. Never fails the run: under Wine it is a known hang,
# and a Proton or Godot change that cures it should show here.
wrapper_note() {
    local outdir="$1" log="${1}/console_wrapper.log" code=0
    write_launcher "${outdir}/proton_console.sh" "${outdir}/release/B5-Space-Combat-Sim.console.exe"
    "${ROOT}/scripts/godot_lock.sh" read -- timeout 60 "${outdir}/proton_console.sh" --headless -- --console-strict \
        "--console-exec=wait 10; quit" > "${log}" 2>&1 || code=$?
    local printed="no output"
    grep -q "\[console\] > quit" "${log}" && printed="printed the game's output"
    if (( code == 124 )); then
        echo "console wrapper (note): ${printed}, did not return within 60 s of starting; killed"
    else
        echo "console wrapper (note): ${printed}, returned with exit ${code}"
    fi
    kill_prefix
}

LOCAL_ZIP=""
MUTE=0
ANY_COMMIT=0
CHECK_COMMIT=0
LOCAL_COMMIT=""

main() {
    local run="" keep=0
    while (( $# )); do
        case "$1" in
            --keep-prefix) keep=1 ;;
            --mute) MUTE=1 ;;
            --any-commit) ANY_COMMIT=1 ;;
            --check-commit) CHECK_COMMIT=1 ;;
            --local)
                [[ -f "${2:-}" ]] || die "--local takes the path of a zip"
                LOCAL_ZIP="$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")"
                run=local
                shift
                ;;
            [0-9]*) run="$1" ;;
            *) usage ;;
        esac
        shift
    done
    [[ -n "${LOCAL_ZIP}" && "${run}" != local ]] && usage
    (( ANY_COMMIT || CHECK_COMMIT )) && [[ -z "${LOCAL_ZIP}" ]] && usage
    (( ANY_COMMIT && CHECK_COMMIT )) && usage
    if [[ -n "${LOCAL_ZIP}" ]]; then
        local problem
        problem="$(build_commit_problem "${ROOT}" "${LOCAL_ZIP}.commit")"
        LOCAL_COMMIT="$(sed -n 1p "${LOCAL_ZIP}.commit" 2> /dev/null || true)"
        LOCAL_COMMIT="${LOCAL_COMMIT:0:8}${problem:+ (${problem})}"
        if [[ -n "${problem}" ]] && (( ! ANY_COMMIT )); then
            die "the zip is not HEAD's clean build: ${problem}; rebuild it from a clean checkout (build_release.sh --windows) or pass --any-commit"
        fi
        if (( CHECK_COMMIT )); then echo "proton_smoke.sh: the zip is HEAD's clean build (${LOCAL_COMMIT})"; exit 0; fi
    fi
    require_tools
    [[ -n "${run}" ]] || run="$(latest_green_run)"
    [[ -n "${run}" ]] || die "no green CI run on this branch or main"
    local outdir="${WORK}/${run}" shotdir="${SHOT_ROOT}/${run}" result=0
    mkdir -p "${outdir}" "${shotdir}"
    [[ -z "$(prefix_processes)" ]] || die "processes of ${PREFIX} are already running"
    (( keep )) || rm -rf "${PREFIX}"
    mkdir -p "${PREFIX}"
    fetch_release "${run}" "${outdir}"
    write_launcher "${outdir}/proton_launcher.sh" "${outdir}/release/B5-Space-Combat-Sim.exe"
    trap kill_prefix EXIT
    {
        local commit
        if [[ -n "${LOCAL_ZIP}" ]]; then
            commit="${LOCAL_COMMIT:-unknown}"
            echo "== Windows release under ${PROTON_NAME}, local zip ${LOCAL_ZIP#"${ROOT}"/} ($(date -Is)) =="
        else
            commit="$(gh run view "${run}" --json headSha -q '.headSha[0:8]')"
            echo "== Windows release under ${PROTON_NAME}, CI run ${run} ($(date -Is)) =="
        fi
        echo "zip: $(basename "${ZIP}"), $(stat -c %s "${ZIP}") bytes; commit ${commit}"
        # Making the prefix takes a while and prints much; done apart so the smoke's log holds only the game.
        if WINEPREFIX="${PREFIX}" PROTONPATH="${PROTON_DIR}" GAMEID=umu-default PROTONFIXES_DISABLE=1 UMU_RUNTIME_UPDATE=0 \
            timeout 600 umu-run wineboot -u > "${outdir}/prefix_init.log" 2>&1; then
            echo "prefix: ready (${PREFIX#"${ROOT}"/})"
        else
            echo "prefix: FAILED to initialise (${outdir#"${ROOT}"/}/prefix_init.log)"
            tail -5 "${outdir}/prefix_init.log" | sed 's/^/    /'
            result=1
        fi
        check_nothing_left "prefix init" || result=1
        headless_smoke "${outdir}" || result=1
        local driver
        for driver in vulkan d3d12; do
            windowed_run "${driver}" "${outdir}" "${shotdir}/${driver}.png" || result=1
        done
        check_user_dir "${outdir}" || result=1
        wrapper_note "${outdir}"
        if (( result )); then echo "RESULT: FAILED"; else echo "RESULT: ok"; fi
    } 2>&1 | tee "${outdir}/summary.txt"
    (( keep )) || rm -rf "${PREFIX}"
    grep -q "^RESULT: ok" "${outdir}/summary.txt"
}

main "$@"
