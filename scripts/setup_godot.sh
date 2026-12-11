#!/usr/bin/env bash
# Installs the pinned Godot editor binary into .tools/godot/ and verifies its SHA-256.
# Idempotent. If GODOT_BIN is set and executable, nothing is downloaded.
set -euo pipefail

# godot-builds is Godot's official build repository (stable releases, betas and release candidates alike). Each pin is the
# zip's SHA-256, checked against the SHA-512 in that release's SHA512-SUMS.txt.
GODOT_VERSION="4.8-stable"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
DEST="${ROOT}/.tools/godot"
if is_windows; then
    # Copies, not symlinks. godot.exe is the editor itself (it prints to a pipe, exits with the script's code, and a killed run
    # leaves no child). godot_console.exe is the console wrapper, which only works as <name>_console.exe beside <name>.exe.
    GODOT_ZIP="Godot_v${GODOT_VERSION}_win64.exe.zip"
    GODOT_SHA256="a7e86c1dcbf8a1846f5f26c3d35a2bdd222459b5fc74c52f13f4422941e38001"
    GODOT_EXE="Godot_v${GODOT_VERSION}_win64.exe"
    GODOT_CONSOLE_EXE="Godot_v${GODOT_VERSION}_win64_console.exe"
    LINK="${DEST}/godot.exe"
    BIN="${LINK}"
elif is_macos; then
    # Apple Silicon only (4.8 ships no universal editor). The editor is a .app bundle; godot is a link to the binary inside it.
    GODOT_ZIP="Godot_v${GODOT_VERSION}_macos.arm64.zip"
    GODOT_SHA256="dfeed8673bc0795672fd895cec7ec0b0a7fe11185b1bff75cfe9883af6f1868a"
    LINK="${DEST}/godot"
    BIN="${DEST}/Godot.app/Contents/MacOS/Godot"
    LINK_TARGET="Godot.app/Contents/MacOS/Godot"
else
    GODOT_ZIP="Godot_v${GODOT_VERSION}_linux.x86_64.zip"
    GODOT_SHA256="df6cc1aa1dab73ae61bfe9607a4cbcd8e9d8312f1c2792bc7234c2c3bb3b8893"
    LINK="${DEST}/godot"
    BIN="${DEST}/Godot_v${GODOT_VERSION}_linux.x86_64"
fi
LINK_TARGET="${LINK_TARGET:-$(basename "${BIN}")}"
GODOT_URL="https://github.com/godotengine/godot-builds/releases/download/${GODOT_VERSION}/${GODOT_ZIP}"

if [[ -n "${GODOT_BIN:-}" ]]; then
    if [[ -x "${GODOT_BIN}" ]]; then
        echo "Using GODOT_BIN=${GODOT_BIN}"
        exit 0
    fi
    echo "GODOT_BIN is set but not executable: ${GODOT_BIN}" >&2
    exit 1
fi

# The binary reports "4.8.stable.official.<hash>" for the tag "4.8-stable".
if [[ -x "${BIN}" ]] && "${BIN}" --headless --version 2>/dev/null | grep -qF "${GODOT_VERSION/-/.}."; then
    [[ "${BIN}" == "${LINK}" ]] || ln -sfn "${LINK_TARGET}" "${LINK}"
    echo "Godot ${GODOT_VERSION} already installed at ${LINK}"
    exit 0
fi

mkdir -p "${DEST}"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

echo "Downloading ${GODOT_URL}"
curl -fsSL --retry 4 --retry-delay 2 -o "${TMP}/${GODOT_ZIP}" "${GODOT_URL}"
if command -v sha256sum > /dev/null 2>&1; then
    echo "${GODOT_SHA256}  ${TMP}/${GODOT_ZIP}" | sha256sum -c -
else
    echo "${GODOT_SHA256}  ${TMP}/${GODOT_ZIP}" | shasum -a 256 -c -
fi
if is_windows; then
    unzip_member "${TMP}/${GODOT_ZIP}" "${TMP}" "${GODOT_EXE}"
    unzip_member "${TMP}/${GODOT_ZIP}" "${TMP}" "${GODOT_CONSOLE_EXE}"
    cp -f "${TMP}/${GODOT_EXE}" "${LINK}"
    cp -f "${TMP}/${GODOT_CONSOLE_EXE}" "${DEST}/godot_console.exe"
elif is_macos; then
    rm -rf "${DEST}/Godot.app"
    unzip -q -o "${TMP}/${GODOT_ZIP}" -d "${DEST}"
    xattr -dr com.apple.quarantine "${DEST}/Godot.app" 2> /dev/null || true
    ln -sfn "${LINK_TARGET}" "${LINK}"
else
    unzip -q -o "${TMP}/${GODOT_ZIP}" -d "${DEST}"
    chmod +x "${BIN}"
    ln -sfn "${LINK_TARGET}" "${LINK}"
fi
"${LINK}" --headless --version
echo "Installed Godot ${GODOT_VERSION} at ${LINK}"
