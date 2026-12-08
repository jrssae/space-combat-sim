#!/usr/bin/env bash
# Opt-in: installs Godot's Linux x86_64 export templates into .tools/godot/templates/ so the game can be measured as a
# release build (editor builds are slower at GDScript). Not part of setup_godot.sh or CI. Idempotent; the 1.28 GB archive is
# downloaded to a temporary folder, verified by SHA-512, and deleted again. Only the two Linux x86_64 templates are kept (on Windows,
# the two windows_*_x86_64.exe templates and their _console.exe wrappers; on macOS, macos.zip, the universal .app template, with
# its arm64 slices added, M9-T28).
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

GODOT_VERSION="4.7.2-stable"
TPZ="Godot_v${GODOT_VERSION}_export_templates.tpz"
TPZ_URL="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/${TPZ}"
TPZ_SHA512="ca4d71c4d7b81dfc15d1a98baa07534aa95b03fdda78a0075b06672e1648d2e5f40980c9adc28d23e1b92e732ee7bf3461997aa804af74ec2fcd7a93ccb84079"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
if is_windows; then
    KEEP=(windows_release_x86_64.exe windows_debug_x86_64.exe windows_release_x86_64_console.exe windows_debug_x86_64_console.exe)
elif is_macos; then
    KEEP=(macos.zip)
else
    KEEP=(linux_release.x86_64 linux_debug.x86_64)
fi
DEST="${ROOT}/.tools/godot/templates"

have_all() {
    local t
    for t in "${KEEP[@]}"; do
        [[ -x "${DEST}/${t}" ]] || return 1
    done
    if is_macos; then unzip -l "${DEST}/macos.zip" | grep -q "godot_macos_release.arm64$" || return 1; fi
    grep -qx "${GODOT_VERSION}" "${DEST}/version.txt" 2> /dev/null
}

# add_macos_arm64 <macos.zip>: Godot's macOS template is universal only, but an arm64 preset asks for godot_macos_<target>.arm64
# (M9-T28, Q13: Apple Silicon only), so the arm64 slices of the verified universal binaries are added beside them.
add_macos_arm64() {
    local zip="$1" work t dir="macos_template.app/Contents/MacOS"
    work="$(mktemp -d "${ROOT}/.tools/templates-arm64.XXXXXX")"
    for t in release debug; do
        unzip -q -o "${zip}" "${dir}/godot_macos_${t}.universal" -d "${work}"
        lipo -thin arm64 "${work}/${dir}/godot_macos_${t}.universal" -output "${work}/${dir}/godot_macos_${t}.arm64"
        rm -f "${work}/${dir}/godot_macos_${t}.universal"
    done
    (cd "${work}" && zip -q "${zip}" "${dir}/godot_macos_release.arm64" "${dir}/godot_macos_debug.arm64")
    rm -rf "${work}"
}

if have_all; then
    echo "Export templates ${GODOT_VERSION} already installed at ${DEST}"
    exit 0
fi

mkdir -p "${DEST}"
# The archive is 1.28 GB, too big for a tmpfs /tmp, so it is staged beside the templates.
TMP="$(mktemp -d "${ROOT}/.tools/templates-dl.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT

echo "Downloading ${TPZ_URL} (1.28 GB)"
curl -fsSL --retry 4 --retry-delay 2 -o "${TMP}/${TPZ}" "${TPZ_URL}"
echo "${TPZ_SHA512}  ${TMP}/${TPZ}" | sha512sum -c -
for t in "${KEEP[@]}"; do
    unzip_member "${TMP}/${TPZ}" "${DEST}" "templates/${t}"
    chmod +x "${DEST}/${t}"
done
is_macos && add_macos_arm64 "${DEST}/macos.zip"
echo "${GODOT_VERSION}" > "${DEST}/version.txt"
is_macos || "${DEST}/${KEEP[0]}" --version || true
echo "Installed export templates ${GODOT_VERSION} at ${DEST}"
