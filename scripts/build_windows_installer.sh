#!/usr/bin/env bash
# Packs the finished Windows export into B5-Space-Combat-Sim-<version>-windows-x86_64-setup.exe with Inno Setup
# (packaging/windows/installer.iss), and refuses a file too large for a release. Run build_release.sh first.
# Usage: build_windows_installer.sh [export dir] [out dir] [project.godot]   (build/windows, build/windows)
# ISCC names the compiler to run; by default the pinned one setup_innosetup.sh installs (Windows only). On Linux, point it at
# a script that runs ISCC.exe under Wine.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
source "${ROOT}/scripts/lib_release.sh"
src="${1:-${ROOT}/build/windows}"
out="${2:-${ROOT}/build/windows}"
for f in B5-Space-Combat-Sim.exe B5-Space-Combat-Sim.console.exe B5-Space-Combat-Sim.pck scs_native.dll; do
    [[ -s "${src}/${f}" ]] || { echo "build_windows_installer.sh: ${src}/${f} is missing; run scripts/build_release.sh" >&2; exit 1; }
done
for f in icon.ico icon.png; do
    [[ -s "${ROOT}/assets/generated/app_icon/${f}" ]] \
        || { echo "build_windows_installer.sh: assets/generated/app_icon/${f} is missing; run: python -m tools.procgen build app_icon" >&2; exit 1; }
done
version="$(project_version "${3:-${ROOT}/project.godot}")"
name="B5-Space-Combat-Sim-${version}-windows-x86_64-setup"
iscc="${ISCC:-}"
[[ -n "${iscc}" ]] || iscc="$("${ROOT}/scripts/setup_innosetup.sh")"

# The compiler reads Windows paths; under Wine the Linux file system is drive Z:.
win_path() {
    if is_windows; then cygpath -w "$1"; else local p; p="Z:$(realpath "$1")"; echo "${p//\//\\}"; fi
}

mkdir -p "${out}"
final="${out}/${name}.exe"
rm -f "${final}"
start="${SECONDS}"
# MSYS would take the /switches for paths and rewrite them.
MSYS2_ARG_CONV_EXCL='*' "${iscc}" /Q "/DAppVersion=${version}" "/DExportDir=$(win_path "${src}")" "/O$(win_path "${out}")" \
    "/F${name}" "$(win_path "${ROOT}/packaging/windows/installer.iss")"
[[ -s "${final}" ]] || { echo "build_windows_installer.sh: the compiler wrote no ${final}" >&2; exit 1; }
size="$(stat -c %s "${final}")"
echo "build_windows_installer.sh: ${final#"${ROOT}"/}: ${size} bytes in $((SECONDS - start)) s"
if (( size >= RELEASE_SIZE_LIMIT )); then
    echo "build_windows_installer.sh: a release file must be under ${RELEASE_SIZE_LIMIT} bytes" >&2
    exit 1
fi
