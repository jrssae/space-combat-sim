#!/usr/bin/env bash
# Installs the pinned Inno Setup into .tools/innosetup/<version>/ for the Windows installer and prints the path of its
# compiler, ISCC.exe. The runner images may not carry it, so it is downloaded from the project's GitHub releases and its
# SHA-256 is checked before it runs. Idempotent. Windows (Git Bash) only.
# Bumping the pin: download the new file, `sha256sum` it, and update the version and hash here and in docs/third-party.md.
set -euo pipefail

INNO_VERSION="6.7.4"
INNO_SHA256="a549929319f9120716677c685535ca4671e4b937b5fdc87e2585f32d8eb30e8c"
INNO_URL="https://github.com/jrsoftware/issrc/releases/download/is-${INNO_VERSION//./_}/innosetup-${INNO_VERSION}.exe"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
source "${ROOT}/scripts/lib_release.sh"
is_windows || { echo "setup_innosetup.sh: Windows only; elsewhere set ISCC (scripts/build_windows_installer.sh)" >&2; exit 2; }
DEST="${ROOT}/.tools/innosetup/${INNO_VERSION}"

if [[ ! -f "${DEST}/ISCC.exe" ]]; then
    mkdir -p "${DEST}"
    installer="${ROOT}/.tools/innosetup/innosetup-${INNO_VERSION}.exe"
    fetch_pinned "${INNO_URL}" "${INNO_SHA256}" "${installer}"
    # For this user only, with no window and no Start menu entry. MSYS must leave the /switches alone.
    MSYS2_ARG_CONV_EXCL='*' "${installer}" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /CURRENTUSER /NOICONS \
        "/DIR=$(cygpath -w "${DEST}")" >&2
fi
[[ -f "${DEST}/ISCC.exe" ]] || { echo "setup_innosetup.sh: no ISCC.exe in ${DEST} after the install" >&2; exit 1; }
echo "${DEST}/ISCC.exe"
