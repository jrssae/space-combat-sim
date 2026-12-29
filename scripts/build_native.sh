#!/usr/bin/env bash
# Builds the native library (native/, Rust with godot-rust gdext) into bin/ (the file name comes from scripts/native_lib_name.sh). The game needs it and
# refuses to start without it (M4-T37).
# Usage: build_native.sh [--target windows] [--check]
#   --target windows  Linux only: cross-builds bin/scs_native.dll for x86_64-pc-windows-msvc with cargo-xwin and the static C
#                     runtime, as CI's Windows job does (the Windows zip built here, scripts/build_release.sh --windows). Needs
#                     scripts/setup_xwin.sh --accept-license once.
#   --check           builds nothing: exit 0 when the library is up to date, 1 when this script would build it.
# Builds only when the library is missing, is not the one this script built from the files now under native/ (the source stamp
# below: checksums, as git sets file times), or was built for another target or engine (the build stamp below: the engine's own
# --version and its resolved path). The game refuses a library built from other sources. On a build stamp change it
# first cleans godot-bindings, so gdext's build scripts dump the API again: on their own they rerun only when GODOT4_BIN's
# string changes or that file is newer, which an engine swapped under the same path need not be. Cargo then rebuilds what changed.
# With no cargo it says so and exits 1. The Rust version comes from native/rust-toolchain.toml; rustup installs it on
# first use.
# Cargo's build files go to .tools/native-target, a scratch copy's to its own .native-target: the copies share .tools, and a shared
# folder can hand one copy the library of another (CARGO_TARGET_DIR overrides both).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/native_lib_name.sh"
CRATE="${ROOT}/native"
default_target="${ROOT}/.tools/native-target"
if [[ -f "${ROOT}/.scratch_project" ]]; then default_target="${ROOT}/.native-target"; fi
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-${default_target}}"

TARGET=""
CHECK=0
while (( $# )); do
    case "$1" in
        --target)
            [[ "${2:-}" == windows ]] || { echo "build_native.sh: --target takes windows" >&2; exit 2; }
            TARGET=x86_64-pc-windows-msvc
            shift 2
            ;;
        --check) CHECK=1; shift ;;
        *) echo "usage: build_native.sh [--target windows] [--check]" >&2; exit 2 ;;
    esac
done
if [[ -n "${TARGET}" ]]; then
    { is_windows || is_macos; } && { echo "build_native.sh: --target windows is the cross-build from Linux; on Windows run it without --target" >&2; exit 2; }
    LIBFILE=scs_native.dll
    BUILT="${CARGO_TARGET_DIR}/${TARGET}/release/${LIBFILE}"
else
    LIBFILE="$(native_lib_name)"
    BUILT="${CARGO_TARGET_DIR}/release/${LIBFILE}"
fi
LIB="${ROOT}/bin/${LIBFILE}"

# The build stamp: what the library was built for and with. An engine bump that leaves native/ alone must still rebuild, as
# api-custom makes the bindings from the engine binary.
export_godot4_bin
ENGINE_VERSION="$("${GODOT4_BIN}" --version 2> /dev/null | tr -d '\r' | tail -n 1 || true)"
if [[ -z "${ENGINE_VERSION}" ]]; then
    if [[ -e "${GODOT4_BIN}" ]]; then
        echo "build_native.sh: the engine at ${GODOT4_BIN} printed no --version, so the bindings cannot be tied to it. Check GODOT4_BIN names a working Godot editor." >&2
    else
        echo "build_native.sh: no engine at ${GODOT4_BIN}; the api-custom bindings are made from it. Run scripts/setup_godot.sh or set GODOT4_BIN." >&2
    fi
    exit 1
fi
STAMP_FILE="${CARGO_TARGET_DIR}/build_stamp_${LIBFILE}"
STAMP="target=${TARGET:-host} engine=${ENGINE_VERSION} godot4_bin=${GODOT4_BIN}"

# The source stamp: the files under native/ and the library made from them. A library copied here from another checkout, or
# sources swapped under it with older file times, does not match.
sources_sum() { (cd "${CRATE}" && find . -path ./target -prune -o -type f -exec cksum {} + | LC_ALL=C sort | cksum); }
library_sum() { cksum < "${LIB}"; }
SOURCE_STAMP_FILE="${CARGO_TARGET_DIR}/source_stamp_${LIBFILE}"
SOURCES="sources=$(sources_sum)"

# Godot's import scan must never walk cargo's build files.
mkdir -p "${ROOT}/.tools"
touch "${ROOT}/.tools/.gdignore"

if [[ -f "${LIB}" ]] && [[ "$(cat "${SOURCE_STAMP_FILE}" 2> /dev/null)" == "${SOURCES}"$'\n'"library=$(library_sum)" ]] \
    && [[ "$(cat "${STAMP_FILE}" 2> /dev/null)" == "${STAMP}" ]]; then
    (( CHECK )) || echo "build_native.sh: ${LIB#"${ROOT}"/} is up to date."
    exit 0
fi
(( CHECK )) && exit 1

# rustup's default install puts cargo here, and a non-login shell may not have it on PATH.
if ! command -v cargo > /dev/null && [[ -x "${HOME}/.cargo/bin/cargo" ]]; then
    export PATH="${HOME}/.cargo/bin:${PATH}"
fi
if ! command -v cargo > /dev/null; then
    echo "build_native.sh: cargo not found, so ${LIB#"${ROOT}"/} cannot be built, and the game needs it to start. Install rustup (https://rustup.rs) and run this script again." >&2
    exit 1
fi

# Windows locks a DLL that a process has loaded, so the swap below would fail after the copy: name the holder up front instead.
if is_windows && [[ -f "${LIB}" ]]; then
    holders="$(tasklist //M "$(native_lib_name)" //FO CSV //NH 2> /dev/null | tr -d '\r' | grep '^"' | awk -F'","' '{gsub(/"/, ""); print $1 " (pid " $2 ")"}' || true)"
    if [[ -n "${holders}" ]]; then
        echo "build_native.sh: ${LIB#"${ROOT}"/} is loaded by a running Godot, so it cannot be replaced. Close it and run this script again:" >&2
        echo "${holders}" | sed 's/^/  /' >&2
        exit 1
    fi
fi

# rustup reads rust-toolchain.toml and native/.cargo/config.toml (Windows: the static C runtime) from the working directory, so build from inside the crate.
cd "${CRATE}"
start="${SECONDS}"
# Some rustup versions do not fetch the pinned toolchain on first use, so make sure it is there.
if command -v rustup > /dev/null && ! rustup show active-toolchain > /dev/null 2>&1; then
    rustup toolchain install
fi
if [[ -n "${TARGET}" ]]; then
    source "${ROOT}/scripts/xwin_env.sh"
    xwin_env || exit 1
    grep -qx "${TARGET}" <<< "$(rustup target list --installed)" || rustup target add "${TARGET}"
fi
# Another engine (or the first build with a stamp): the bindings are made again from it.
if [[ "$(cat "${STAMP_FILE}" 2> /dev/null)" != "${STAMP}" ]]; then
    cargo clean --release --locked -p godot-bindings ${TARGET:+--target "${TARGET}"}
fi
# Other sources than the last build's: cargo goes by file times, which may say nothing changed, so it builds the crate afresh.
if [[ "$(head -n 1 "${SOURCE_STAMP_FILE}" 2> /dev/null)" != "${SOURCES}" ]]; then
    cargo clean --release --locked -p scs_native ${TARGET:+--target "${TARGET}"}
fi
if [[ -n "${TARGET}" ]]; then
    cargo xwin build --release --locked --target "${TARGET}"
else
    cargo build --release --locked
fi
[[ -f "${BUILT}" ]] || { echo "build_native.sh: cargo did not produce ${BUILT}" >&2; exit 1; }
# Copy then rename, so a running Godot that has the old library mapped keeps its own copy.
mkdir -p "$(dirname "${LIB}")"
cp "${BUILT}" "${LIB}.tmp"
mv -f "${LIB}.tmp" "${LIB}"
echo "${STAMP}" > "${STAMP_FILE}"
printf '%s\nlibrary=%s\n' "${SOURCES}" "$(library_sum)" > "${SOURCE_STAMP_FILE}"
echo "build_native.sh: built ${LIB#"${ROOT}"/} in $((SECONDS - start)) s."
