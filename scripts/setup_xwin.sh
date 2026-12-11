#!/usr/bin/env bash
# Opt-in, Linux only: sets up the cross-build of scs_native.dll (x86_64-pc-windows-msvc) for the Windows zip built on this
# machine and run under Proton before a push. Installs the pinned cargo-xwin into .tools/cargo-xwin and has it download the
# pinned Microsoft CRT and Windows SDK into .tools/xwin (about 650 MB; gitignored, never committed or shipped: the DLL links
# the C runtime statically). The download is Microsoft's, under the Visual Studio license terms; this script only runs with
# --accept-license, which records that you accepted them. Idempotent. Pins: scripts/xwin_env.sh.
# Usage: setup_xwin.sh --accept-license
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
source "${ROOT}/scripts/xwin_env.sh"

[[ "${1:-}" == --accept-license && $# -eq 1 ]] || {
    echo "usage: setup_xwin.sh --accept-license" >&2
    echo "  The Microsoft CRT and Windows SDK come under the license at ${XWIN_LICENSE_URL}; read it first." >&2
    exit 2
}
{ is_windows || is_macos; } && { echo "setup_xwin.sh: Linux only (Windows builds the DLL with its own MSVC)" >&2; exit 2; }
if ! command -v cargo > /dev/null && [[ -x "${HOME}/.cargo/bin/cargo" ]]; then
    export PATH="${HOME}/.cargo/bin:${PATH}"
fi
command -v cargo > /dev/null || { echo "setup_xwin.sh: cargo not found; install rustup (https://rustup.rs)" >&2; exit 1; }
# cargo-xwin lists Clang as a prerequisite, but it only compiles C: the crate and its dependencies are Rust, linked by Rust's own
# rust-lld, so a missing Clang is a warning until a dependency brings C code.
if ! command -v clang-cl > /dev/null && ! command -v clang > /dev/null; then
    echo "setup_xwin.sh: warning: no clang or clang-cl on PATH. Not needed today (nothing in native/ compiles C); install Clang if a dependency ever does." >&2
fi

installed="$("${CARGO_XWIN_DIR}/bin/cargo-xwin" --version 2> /dev/null || true)"
if [[ "${installed}" != "cargo-xwin ${CARGO_XWIN_VERSION}" ]]; then
    # Outside native/, so the project's pinned toolchain need not build a tool.
    (cd "${ROOT}/.tools" 2> /dev/null || cd /; cargo install cargo-xwin --version "${CARGO_XWIN_VERSION}" --locked --root "${CARGO_XWIN_DIR}")
fi
mkdir -p "${XWIN_CACHE}"
echo "Accepted ${XWIN_LICENSE_URL} with scripts/setup_xwin.sh --accept-license on $(date -u +%Y-%m-%d)" > "${XWIN_LICENSE_MARK}"
xwin_env
cargo xwin cache xwin
# The Rust standard library for the target, in the toolchain native/rust-toolchain.toml pins.
(cd "${ROOT}/native" && rustup target add x86_64-pc-windows-msvc)
echo "setup_xwin.sh: cargo-xwin ${CARGO_XWIN_VERSION}, CRT ${XWIN_CRT_VERSION}, SDK ${XWIN_SDK_VERSION} in ${XWIN_CACHE#"${ROOT}"/}"
