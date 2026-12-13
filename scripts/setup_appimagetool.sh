#!/usr/bin/env bash
# Installs the pinned AppImage tooling into .tools/appimage/ (M9-T18, D9.8): appimagetool, unpacked so it needs no FUSE, and the
# static type-2 runtime the AppImage is built on. Both are checked against a SHA-256 before use, so a changed upstream file
# never reaches a release unseen. Idempotent; prints nothing but the paths' status. Linux x86_64 only.
# Bumping a pin: download the new file, `sha256sum` it, and update the version and hash here and in docs/third-party.md.
set -euo pipefail

TOOL_VERSION="1.9.1"
TOOL_SHA256="ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0"
TOOL_URL="https://github.com/AppImage/appimagetool/releases/download/${TOOL_VERSION}/appimagetool-x86_64.AppImage"
RUNTIME_VERSION="20251108"
RUNTIME_SHA256="2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d"
RUNTIME_URL="https://github.com/AppImage/type2-runtime/releases/download/${RUNTIME_VERSION}/runtime-x86_64"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${ROOT}/.tools/appimage"
TOOL_DIR="${DEST}/appimagetool-${TOOL_VERSION}"
RUNTIME="${DEST}/runtime-x86_64-${RUNTIME_VERSION}"

# fetch <url> <sha256> <file>: downloads next to the file and moves it into place only once the hash matches.
fetch() {
    local url="$1" want="$2" file="$3" part got
    if [[ -f "${file}" ]] && [[ "$(sha256sum "${file}" | cut -d' ' -f1)" == "${want}" ]]; then return; fi
    part="${file}.part"
    curl -fsSL --retry 3 -o "${part}" "${url}"
    got="$(sha256sum "${part}" | cut -d' ' -f1)"
    if [[ "${got}" != "${want}" ]]; then
        rm -f "${part}"
        echo "setup_appimagetool.sh: ${url} has SHA-256 ${got}, expected ${want}" >&2
        exit 1
    fi
    mv -f "${part}" "${file}"
}

mkdir -p "${DEST}"
fetch "${RUNTIME_URL}" "${RUNTIME_SHA256}" "${RUNTIME}"
if [[ ! -x "${TOOL_DIR}/squashfs-root/AppRun" ]]; then
    fetch "${TOOL_URL}" "${TOOL_SHA256}" "${DEST}/appimagetool-${TOOL_VERSION}.AppImage"
    chmod +x "${DEST}/appimagetool-${TOOL_VERSION}.AppImage"
    rm -rf "${TOOL_DIR}"
    mkdir -p "${TOOL_DIR}"
    # Extracting needs no FUSE, which a CI runner or a minimal box may lack.
    (cd "${TOOL_DIR}" && "${DEST}/appimagetool-${TOOL_VERSION}.AppImage" --appimage-extract > /dev/null)
fi
chmod +x "${RUNTIME}"
echo "appimagetool ${TOOL_VERSION}: ${TOOL_DIR}/squashfs-root/AppRun"
echo "type-2 runtime ${RUNTIME_VERSION}: ${RUNTIME}"
