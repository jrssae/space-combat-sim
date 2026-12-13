#!/usr/bin/env bash
# Opt-in: installs Godot's Linux x86_64 export templates into .tools/godot/templates/ so the game can be measured as a
# release build (editor builds are slower at GDScript). Not part of setup_godot.sh or CI. Idempotent; the 1.35 GB archive is
# downloaded to a temporary folder, verified by SHA-512, and deleted again. Only the two Linux x86_64 templates are kept (on Windows,
# the two windows_*_x86_64.exe templates and their _console.exe wrappers; on macOS, macos.zip, whose .app template has had the arm64
# binaries an arm64 preset asks for since 4.8). Usage: setup_export_templates.sh [--windows]; --windows, on Linux, also keeps the
# Windows templates, for the Windows zip built here (build_release.sh --windows).
#
# Repeat a release run (M4-T03r). A template cannot open a project folder (it rejects --path), so measure an export:
#   1. Snapshot the commit so working-tree edits never reach the numbers: git archive <commit> | tar -x -C <snap>, copy
#      assets/generated/ into it, then .tools/godot/godot --headless --path <snap> --import.
#   (scripts/build_release.sh, M8-T15, does the export itself from the committed export_presets.cfg; steps 2-3 below are the
#   hand recipe for a snapshot.)
#   2. In <snap>, an export_presets.cfg with one preset, name="Linux release", platform="Linux", export_filter="all_resources",
#      include_filter="*.json,*.f32,*.txt,*.cfg,*.obj,*.mtl",
#      exclude_filter="tests/*, docs/*, tools/*, scripts/*, addons/gut/*, reports/*", binary_format/embed_pck=true, and
#      custom_template/release set to this script's linux_release.x86_64 as an absolute path.
#   3. .tools/godot/godot --headless --path <snap> --export-release "Linux release" <build>/scs_release.x86_64
#   4. An export's bench writes to user://reports/perf/ (res:// is the pack; BenchPaths, M8-T14), so link
#      ~/.local/share/godot/app_userdata/space-combat-sim/reports to <snap>/reports for the scripts to find the runs.
#   5. For scripts/bench_quick.sh, set GODOT_BIN to a wrapper that drops "--path <dir>" and execs the export with the rest:
#        args=(); while (( $# )); do [[ $1 == --path ]] && { shift 2; continue; }; args+=("$1"); shift; done
#        exec <build>/scs_release.x86_64 "${args[@]}"
#      and run the snapshot's copy: GODOT_BIN=<wrapper> <snap>/scripts/bench_quick.sh <label>.
#   6. For scripts/fullscreen_check.sh (M4-T44): a template does not honour -s, so scripts/measure_fight.gd never runs. Export a
#      second snapshot whose project.godot sets run/main_scene to a scene holding scripts/measure_fight_node.gd, with
#      exclude_filter "tests/unit/*, tests/integration/*, ..." (the measure node needs tests/fixtures/fake_input_source.gd), and a
#      wrapper that also drops "-s <script>". A release print is flushed only at exit, so a run killed by its timeout logs nothing.
#   The runtime GLSL ships by itself since M4-T44 (kept .glsl files and addons/scs_export), so include_filter needs no *.glsl.
set -euo pipefail

GODOT_VERSION="4.8-stable"
TPZ="Godot_v${GODOT_VERSION}_export_templates.tpz"
TPZ_URL="https://github.com/godotengine/godot-builds/releases/download/${GODOT_VERSION}/${TPZ}"
TPZ_SHA512="1a9f118018565249d83751c9278940b08c1c00bf5c02951a55741a122cefed497fe7178832ec3818b3887f7adab03b0e4f07b0526080325292d2a08679f7e307"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
WINDOWS_TEMPLATES=(windows_release_x86_64.exe windows_debug_x86_64.exe windows_release_x86_64_console.exe windows_debug_x86_64_console.exe)
if is_windows; then
    KEEP=("${WINDOWS_TEMPLATES[@]}")
elif is_macos; then
    KEEP=(macos.zip)
else
    KEEP=(linux_release.x86_64 linux_debug.x86_64)
fi
for arg in "$@"; do
    case "${arg}" in
        --windows) is_windows || is_macos || KEEP+=("${WINDOWS_TEMPLATES[@]}") ;;
        *) echo "usage: setup_export_templates.sh [--windows]" >&2; exit 2 ;;
    esac
done
DEST="${ROOT}/.tools/godot/templates"

have_all() {
    local t
    for t in "${KEEP[@]}"; do
        [[ -x "${DEST}/${t}" ]] || return 1
    done
    if is_macos; then unzip -l "${DEST}/macos.zip" | grep -q "godot_macos_release.arm64$" || return 1; fi
    grep -qx "${GODOT_VERSION}" "${DEST}/version.txt" 2> /dev/null
}

if have_all; then
    echo "Export templates ${GODOT_VERSION} already installed at ${DEST}"
    exit 0
fi

mkdir -p "${DEST}"
# The archive is 1.35 GB, too big for a tmpfs /tmp, so it is staged beside the templates.
TMP="$(mktemp -d "${ROOT}/.tools/templates-dl.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT

echo "Downloading ${TPZ_URL} (1.35 GB)"
curl -fsSL --retry 4 --retry-delay 2 -o "${TMP}/${TPZ}" "${TPZ_URL}"
echo "${TPZ_SHA512}  ${TMP}/${TPZ}" | sha512sum -c -
for t in "${KEEP[@]}"; do
    unzip_member "${TMP}/${TPZ}" "${DEST}" "templates/${t}"
    chmod +x "${DEST}/${t}"
done
echo "${GODOT_VERSION}" > "${DEST}/version.txt"
is_macos || "${DEST}/${KEEP[0]}" --version || true
echo "Installed export templates ${GODOT_VERSION} at ${DEST}"
