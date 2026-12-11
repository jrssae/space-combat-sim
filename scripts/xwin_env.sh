#!/usr/bin/env bash
# The cargo-xwin setup for the Windows DLL built on Linux (sourced, never run): the pinned cargo-xwin and the pinned Microsoft
# CRT and Windows SDK it downloads, all under .tools/ (gitignored, never committed). scripts/setup_xwin.sh installs them;
# scripts/build_native.sh --target windows calls xwin_env before `cargo xwin build`.

XWIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC2034  # read by setup_xwin.sh, which sources this file
CARGO_XWIN_VERSION="0.24.2"
CARGO_XWIN_DIR="${XWIN_ROOT}/.tools/cargo-xwin"
XWIN_CACHE="${XWIN_ROOT}/.tools/xwin"
# The license xwin asks about before it downloads the Microsoft CRT and Windows SDK (Visual Studio Build Tools terms).
XWIN_LICENSE_URL="https://go.microsoft.com/fwlink/?LinkId=2086102"
XWIN_LICENSE_MARK="${XWIN_CACHE}/LICENSE-ACCEPTED"

# xwin_env: puts the pinned cargo-xwin on PATH and fixes what it downloads (x86_64 only; Visual Studio 17's CRT and the SDK
# below, so the DLL does not change when Microsoft's manifest moves). Returns 1, saying what to run, when setup_xwin.sh has
# not run or its license was not accepted.
xwin_env() {
    if [[ ! -f "${XWIN_LICENSE_MARK}" || ! -x "${CARGO_XWIN_DIR}/bin/cargo-xwin" ]]; then
        echo "xwin: the Windows cross-build needs cargo-xwin and the Microsoft CRT/SDK under .tools/. Read ${XWIN_LICENSE_URL}, then run: scripts/setup_xwin.sh --accept-license" >&2
        return 1
    fi
    export PATH="${CARGO_XWIN_DIR}/bin:${PATH}"
    export XWIN_CACHE_DIR="${XWIN_CACHE}"
    export XWIN_ARCH=x86_64
    export XWIN_VERSION=17
    export XWIN_CRT_VERSION="14.44.17.14"
    export XWIN_SDK_VERSION="10.0.26100"
}
