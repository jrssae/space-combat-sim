#!/usr/bin/env bash
# The one place that fixes the Linux download's layout (M9-T17, D9.8): B5-Space-Combat-Sim-<version>-linux-x86_64.tar.gz holding a
# folder of the same name with the game and its native library, which must stay side by side, and the icon for a player's own
# menu entry (a Linux executable cannot hold one). The release workflow and a local run make the same tarball. Linux only.
# Usage: pack_linux_release.sh [export dir] [out dir] [project.godot]   (build/release, build/linux; run build_release.sh first)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_release.sh"
src="${1:-${ROOT}/build/release}"
out="${2:-${ROOT}/build/linux}"
files=(B5-Space-Combat-Sim.x86_64 libscs_native.so)
ICON="${ROOT}/assets/generated/app_icon/icon.png"
[[ -s "${ICON}" ]] || { echo "pack_linux_release.sh: ${ICON} is missing; run: python3 -m tools.procgen build app_icon" >&2; exit 1; }
for f in "${files[@]}"; do
    [[ -s "${src}/${f}" ]] || { echo "pack_linux_release.sh: ${src} has no ${f}; run scripts/build_release.sh" >&2; exit 1; }
done
version="$(project_version "${3:-${ROOT}/project.godot}")"
name="B5-Space-Combat-Sim-${version}-linux-x86_64"

mkdir -p "${out}"
# Staged beside the output: the export is over a gigabyte, too much for a tmpfs /tmp.
stage="$(mktemp -d "${out}/.pack.XXXXXX")"
trap 'rm -rf "${stage}"' EXIT
mkdir "${stage}/${name}"
for f in "${files[@]}"; do
    cp --reflink=auto "${src}/${f}" "${stage}/${name}/${f}"
done
cp "${ICON}" "${stage}/${name}/space-combat-sim.png"
chmod 755 "${stage}/${name}" "${stage}/${name}/B5-Space-Combat-Sim.x86_64"
chmod 644 "${stage}/${name}/libscs_native.so" "${stage}/${name}/space-combat-sim.png"
# The builder's user name stays out of the download. The archive appears under its real name only once it is whole.
tar -C "${stage}" --sort=name --owner=0 --group=0 --numeric-owner -czf "${stage}/archive" "${name}"
mv -f "${stage}/archive" "${out}/${name}.tar.gz"
echo "pack_linux_release.sh: ${out#"${ROOT}"/}/${name}.tar.gz: $(du -h "${out}/${name}.tar.gz" | cut -f1)"
