#!/usr/bin/env bash
# Builds the release export into build/ and smoke-tests it: Linux x86_64 into build/release/ (M8-T15, Q9), or under Git Bash on
# Windows the zip folder of Q3 (M9-T07): build/windows/ holds B5-Space-Combat-Sim.exe, B5-Space-Combat-Sim.console.exe, the .pck and
# scs_native.dll, and B5-Space-Combat-Sim-<version>-windows-x86_64.zip (the version is application/config/version). On macOS
# (M9-T28, Q13) build/macos/ holds the arm64 "B5 Space Combat Sim.app" (its executable keeps the project name; the library in Contents/Frameworks) and, from
# scripts/sign_macos.sh, the signed, notarized and stapled B5-Space-Combat-Sim-<version>-macos-arm64.dmg; the smoke runs the app
# copied out of that DMG. Exit 3 on macOS: the DMG is built and signed but not notarized (no notarytool profile yet); exit 4:
# nothing is signed, the keychain has not let codesign use the key (sign_macos.sh says what to do).
# Steps: pinned export templates (SHA-512, setup_export_templates.sh), native library (release), generated assets, import, export,
# then a headless run of the exported binary that plays the tutorial's opening and quits.
# Usage: build_release.sh [--no-smoke] [--no-gen] [--unsigned] [--windows]   (--no-gen reuses the assets already in assets/generated/,
# which take most of the time; --unsigned, macOS only, is CI's build: the app ad-hoc signed in build/macos-unsigned/, no DMG,
# the smoke on the exported app; --windows, Linux only (with --any-commit, a build from a dirty tree is allowed): the Windows zip built here into build/windows-local/, the DLL
# cross-built by build_native.sh --target windows, the export from the Linux editor, and the smoke is proton_smoke.sh --local)
# Godot runs in self-contained mode (a ._sc_ file beside the editor): its templates are copied under .tools/godot/editor_data/,
# so nothing under the user's profile is touched. Linux also keeps its game data in .tools/xdg, as before.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"
source "${ROOT}/scripts/native_lib_name.sh"
source "${ROOT}/scripts/lib_release.sh"
LIBNAME="$(native_lib_name)"
GODOT="$(godot_default_bin)"
# The templates folder is named for the version as Godot reports it ("4.8-stable" -> "4.8.stable"), pinned in
# setup_export_templates.sh.
VERSION="$(sed -n 's/^GODOT_VERSION="\(.*\)"$/\1/p' "${ROOT}/scripts/setup_export_templates.sh")"
[[ -n "${VERSION}" ]] || { echo "build_release.sh: could not read GODOT_VERSION from scripts/setup_export_templates.sh" >&2; exit 1; }
VERSION="${VERSION/-/.}"
# The oldest macOS the engine's own Apple Silicon build runs on (docs/architecture/platforms.md, the macOS floor).
MACOS_FLOOR="13.0"
SMOKE=1
GEN=1
UNSIGNED=0
CROSS=0
ANY_COMMIT=0
for arg in "$@"; do
    case "${arg}" in
        --no-smoke) SMOKE=0 ;;
        --no-gen) GEN=0 ;;
        --unsigned) UNSIGNED=1 ;;
        --windows) CROSS=1 ;;
        --any-commit) ANY_COMMIT=1 ;;
        *) echo "usage: build_release.sh [--no-smoke] [--no-gen] [--unsigned] [--windows [--any-commit]]" >&2; exit 2 ;;
    esac
done
if (( ANY_COMMIT && ! CROSS )); then
    echo "build_release.sh: --any-commit goes with --windows" >&2
    exit 2
fi
if (( CROSS )) && { is_windows || is_macos; }; then
    echo "build_release.sh: --windows is the Windows zip built on Linux; on Windows run it without --windows" >&2
    exit 2
fi
if (( CROSS )); then
    PRESET="Windows release"
    OUT="${ROOT}/build/windows-local"
    BIN="${OUT}/B5-Space-Combat-Sim.exe"
    SMOKE_BIN=""
    REQUIRED=(B5-Space-Combat-Sim.exe B5-Space-Combat-Sim.console.exe B5-Space-Combat-Sim.pck scs_native.dll)
elif is_windows; then
    PRESET="Windows release"
    OUT="${ROOT}/build/windows"
    BIN="${OUT}/B5-Space-Combat-Sim.exe"
    SMOKE_BIN="${OUT}/B5-Space-Combat-Sim.console.exe"
    REQUIRED=(B5-Space-Combat-Sim.exe B5-Space-Combat-Sim.console.exe B5-Space-Combat-Sim.pck "${LIBNAME}")
elif is_macos; then
    PRESET="macOS release"
    OUT="${ROOT}/build/macos"
    BIN="${OUT}/B5 Space Combat Sim.app"
    SMOKE_BIN=""
    REQUIRED=("B5 Space Combat Sim.app/Contents/MacOS/space-combat-sim" "B5 Space Combat Sim.app/Contents/Frameworks/${LIBNAME}")
else
    PRESET="Linux release"
    OUT="${ROOT}/build/release"
    BIN="${OUT}/B5-Space-Combat-Sim.x86_64"
    SMOKE_BIN="${BIN}"
    REQUIRED=(B5-Space-Combat-Sim.x86_64 "${LIBNAME}")
fi
if (( UNSIGNED )); then
    is_macos || { echo "build_release.sh: --unsigned is for macOS only" >&2; exit 2; }
    # Its own folder, so a test of CI's build never deletes the signed DMG in build/macos/.
    OUT="${ROOT}/build/macos-unsigned"
    BIN="${OUT}/B5 Space Combat Sim.app"
fi
if is_macos; then export SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-M9-T28}"; fi
(( CROSS )) && export SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-M9.6-T13}"
export SCS_LOCK_LABEL="${SCS_LOCK_LABEL:-M8-T15}"
export TMPDIR="${TMPDIR:-${ROOT}/reports/tmp}"
mkdir -p "${TMPDIR}"
[[ -x "${ROOT}/.venv/bin/python3" ]] && export PATH="${ROOT}/.venv/bin:${PATH}"
lock() { local mode="$1"; shift; "${ROOT}/scripts/godot_lock.sh" "${mode}" -- "$@"; }

# The local Windows zip must be HEAD's clean tree: sampled now, before anything is built, and again once the zip is written.
TREE_BEFORE=""
if (( CROSS )); then
    TREE_BEFORE="$(build_tree_state "${ROOT}")"
    if [[ "${TREE_BEFORE}" != *" clean" ]] && (( ! ANY_COMMIT )); then
        echo "build_release.sh: the working tree differs from HEAD (changed or untracked files; git status shows them), and the export packs it. Build from a clean checkout of the commit to push, or pass --any-commit." >&2
        exit 1
    fi
fi

[[ -x "${GODOT}" ]] || "${ROOT}/scripts/setup_godot.sh"
if (( CROSS )); then "${ROOT}/scripts/setup_export_templates.sh" --windows; else "${ROOT}/scripts/setup_export_templates.sh"; fi

# The export looks the templates up as <editor dir>/editor_data/export_templates/<version>/ (self-contained mode).
touch "$(dirname "${GODOT}")/._sc_"
tdir="$(dirname "${GODOT}")/editor_data/export_templates/${VERSION}"
mkdir -p "${tdir}"
for t in "${ROOT}/.tools/godot/templates/"*; do
    [[ "$(basename "${t}")" == version.txt ]] || cp -f "${t}" "${tdir}/"
done
echo "${VERSION}" > "${tdir}/version.txt"
is_windows || export XDG_DATA_HOME="${ROOT}/.tools/xdg"

# The Linux library too when cross-building: the editor that exports loads it.
lock write "${ROOT}/scripts/build_native.sh"
(( CROSS )) && lock write "${ROOT}/scripts/build_native.sh" --target windows
if (( GEN )); then
    lock write "${ROOT}/scripts/gen_assets.sh"
fi
# The Windows preset reads the icon at export time; a build that skipped the asset step needs it from an earlier one.
if { is_windows || (( CROSS )); } && [[ ! -f "${ROOT}/assets/generated/app_icon/icon.ico" ]]; then
    echo "build_release.sh: assets/generated/app_icon/icon.ico is missing; run scripts/gen_assets.sh (or: python -m tools.procgen build app_icon)" >&2
    exit 1
fi
lock write "${GODOT}" --headless --path "${ROOT}" --import

# A Mac builds the shaders' first half here (the preset's shader baker), so a player's first launch does not have to. That needs
# the editor in a window, which CI has not, and Apple's Metal toolchain; without them the app builds them itself, more slowly.
BAKE=0
if is_macos && [[ -z "${CI:-}" ]]; then
    if xcrun metal --version >/dev/null 2>&1; then
        BAKE=1
    else
        echo "build_release.sh: no Metal toolchain (xcodebuild -downloadComponent MetalToolchain): the shaders are not baked, and a player's first launch takes about 15 s longer" >&2
    fi
fi

rm -rf "${OUT}"
mkdir -p "${OUT}"
start="${SECONDS}"
if (( BAKE )); then
    "${ROOT}/scripts/godot_lock.sh" write --gpu -- "${GODOT}" --path "${ROOT}" --export-release "${PRESET}" "${BIN}"
    LC_ALL=C grep -aq 'shader_cache/SkyShaderRD' "${BIN}/Contents/Resources/"*.pck \
        || { echo "build_release.sh: the export holds no baked shaders" >&2; exit 1; }
else
    lock write "${GODOT}" --headless --path "${ROOT}" --export-release "${PRESET}" "${BIN}"
fi
for f in "${REQUIRED[@]}"; do
    [[ -s "${OUT}/${f}" ]] || { echo "build_release.sh: export is missing ${f}" >&2; ls -la "${OUT}"; exit 1; }
done
echo "build_release.sh: exported in $((SECONDS - start)) s: $(du -sh "${OUT}" | cut -f1) in ${OUT#"${ROOT}"/}"

if is_windows || (( CROSS )); then
    app_version="$(project_version "${ROOT}/project.godot")"
    zip="${OUT}/B5-Space-Combat-Sim-${app_version}-windows-x86_64.zip"
    zip_files "${zip}" "${OUT}" "${REQUIRED[@]}"
    echo "build_release.sh: ${zip#"${ROOT}"/}: $(du -h "${zip}" | cut -f1)"
    # The local zip's smoke is the Proton run, which takes its own locks. It checks the zip was built from HEAD's clean tree, by
    # the commit written beside the zip (the export packs the working tree, so build from a clean checkout of the commit to push).
    if (( CROSS )); then
        build_commit_write "${ROOT}" "${zip}.commit" "${TREE_BEFORE}"
        (( SMOKE )) || exit 0
        if (( ANY_COMMIT )); then exec "${ROOT}/scripts/proton_smoke.sh" --local "${zip}" --any-commit; fi
        exec "${ROOT}/scripts/proton_smoke.sh" --local "${zip}"
    fi
fi

if is_macos; then
    app_version="$(project_version "${ROOT}/project.godot")"
    dmg="${OUT}/B5-Space-Combat-Sim-${app_version}-macos-arm64.dmg"
    # Godot names the bundle's name keys and its executable after application/config/name, which stays for user://; the
    # shown name (menu bar, Finder, Dock) is set here, before signing seals the plist.
    for key in CFBundleName CFBundleDisplayName; do
        plutil -replace "${key}" -string "B5 Space Combat Sim" "${BIN}/Contents/Info.plist"
    done
    # The preset's version is what the baked shaders are made for: macOS 14, the first that can run all of them as baked. The app
    # itself runs on what the engine runs on; there macOS 13 builds its shaders at the first launch.
    for key in LSMinimumSystemVersion LSMinimumSystemVersionByArchitecture.arm64; do
        plutil -replace "${key}" -string "${MACOS_FLOOR}" "${BIN}/Contents/Info.plist"
    done
    if (( UNSIGNED )); then
        # CI has no Developer ID: an ad-hoc signature is enough for Apple Silicon to run the app it built.
        codesign --force --sign - "${BIN}/Contents/Frameworks/${LIBNAME}"
        codesign --force --sign - "${BIN}"
        codesign --verify --strict --deep "${BIN}"
        (( SMOKE )) || exit 0
        exec "${ROOT}/scripts/release_smoke.sh" "${BIN}/Contents/MacOS/space-combat-sim"
    fi
    sign_code=0
    "${ROOT}/scripts/sign_macos.sh" "${BIN}" "${dmg}" || sign_code=$?
    (( sign_code == 0 || sign_code == 3 )) || exit "${sign_code}"
    (( SMOKE )) || exit "${sign_code}"
    # The smoke plays what a player downloads: the app copied out of the read-only DMG.
    smoke_dir="$(mktemp -d "${TMPDIR}/macos_smoke.XXXXXX")"
    mnt="${smoke_dir}/mnt"
    mkdir -p "${mnt}"
    hdiutil attach -readonly -nobrowse -quiet -mountpoint "${mnt}" "${dmg}"
    cp -R "${mnt}/B5 Space Combat Sim.app" "${smoke_dir}/"
    unmount_dmg "${mnt}"
    smoke_code=0
    lock read "${ROOT}/scripts/release_smoke.sh" "${smoke_dir}/B5 Space Combat Sim.app/Contents/MacOS/space-combat-sim" || smoke_code=$?
    rm -rf "${smoke_dir}"
    (( smoke_code == 0 )) || exit "${smoke_code}"
    exit "${sign_code}"
fi

(( SMOKE )) || exit 0
exec "${ROOT}/scripts/release_smoke.sh" "${SMOKE_BIN}"
