#!/usr/bin/env bash
# Packs the Linux export into B5-Space-Combat-Sim-<version>-x86_64.AppImage (M9-T18, D9.8): an AppDir holding the executable, its
# native library, an AppRun, a .desktop file and the generated icon, wrapped with appimagetool on the static type-2 runtime, so
# the file runs from a chmod +x download with no libfuse2 installed. It bundles no system library: glibc, Mesa, the Vulkan loader
# and the audio and display client libraries come from the machine it runs on. Linux only.
# Usage: build_appimage.sh [export dir] [out dir] [project.godot]   (build/release, build/linux; run build_release.sh first)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_release.sh"
src="${1:-${ROOT}/build/release}"
out="${2:-${ROOT}/build/linux}"
EXE="B5-Space-Combat-Sim.x86_64"
LIB="libscs_native.so"
ICON="${ROOT}/assets/generated/app_icon/icon.png"
for f in "${src}/${EXE}" "${src}/${LIB}"; do
    [[ -s "${f}" ]] || { echo "build_appimage.sh: ${f} is missing; run scripts/build_release.sh" >&2; exit 1; }
done
[[ -s "${ICON}" ]] || { echo "build_appimage.sh: ${ICON} is missing; run: python3 -m tools.procgen build app_icon" >&2; exit 1; }
version="$(project_version "${3:-${ROOT}/project.godot}")"
final="${out}/B5-Space-Combat-Sim-${version}-x86_64.AppImage"

"${ROOT}/scripts/setup_appimagetool.sh" > /dev/null
tool="$(echo "${ROOT}"/.tools/appimage/appimagetool-*/squashfs-root/AppRun)"
runtime="$(echo "${ROOT}"/.tools/appimage/runtime-x86_64-*)"

mkdir -p "${out}"
# Staged beside the output: the export is over a gigabyte, too much for a tmpfs /tmp.
stage="$(mktemp -d "${out}/.appimage.XXXXXX")"
trap 'rm -rf "${stage}"' EXIT
dir="${stage}/AppDir"
mkdir -p "${dir}/usr/bin" "${dir}/usr/share/icons/hicolor/256x256/apps"
cp --reflink=auto "${src}/${EXE}" "${dir}/usr/bin/${EXE}"
cp --reflink=auto "${src}/${LIB}" "${dir}/usr/bin/${LIB}"
chmod 755 "${dir}/usr/bin/${EXE}"
chmod 644 "${dir}/usr/bin/${LIB}"
cp "${ICON}" "${dir}/space-combat-sim.png"
cp "${ICON}" "${dir}/usr/share/icons/hicolor/256x256/apps/space-combat-sim.png"
ln -s space-combat-sim.png "${dir}/.DirIcon"

# The game finds its native library beside the executable, so AppRun only has to start it where it is mounted.
cat > "${dir}/AppRun" <<'RUN'
#!/bin/sh
here="$(dirname "$(readlink -f "$0")")"
exec "${here}/usr/bin/B5-Space-Combat-Sim.x86_64" "$@"
RUN
chmod 755 "${dir}/AppRun"

# StartupWMClass is the name the game's window gives itself (config/name in project.godot): by it a desktop shows this entry's
# icon for the running game, also where a window may not bring its own.
cat > "${dir}/space-combat-sim.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=B5 Space Combat Sim
Comment=A Newtonian 6DOF space-fighter sim
Exec=B5-Space-Combat-Sim.x86_64
Icon=space-combat-sim
Categories=Game;Simulation;
Terminal=false
StartupWMClass=space-combat-sim
X-AppImage-Version=${version}
DESKTOP
if command -v desktop-file-validate > /dev/null 2>&1; then
    desktop-file-validate "${dir}/space-combat-sim.desktop"
fi

# appimagetool runs from its unpacked copy (no FUSE needed); --no-appstream because the game ships no AppStream metadata.
ARCH=x86_64 "${tool}" --no-appstream --runtime-file "${runtime}" --comp zstd "${dir}" "${stage}/appimage"
chmod 755 "${stage}/appimage"
mv -f "${stage}/appimage" "${final}"
echo "build_appimage.sh: ${final#"${ROOT}"/}: $(du -h "${final}" | cut -f1)"
