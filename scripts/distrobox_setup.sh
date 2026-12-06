#!/usr/bin/env bash
# Makes, reports on and removes the distrobox containers that stand in for other Linux distributions (M9-T14, D9.6): Arch,
# CachyOS and Linux Mint, so the release can be checked against their glibc, Mesa and audio client libraries (T15).
# Linux only; run on the maintainer's machine. A box shares the host's kernel, GPU and sockets, so it tests the distribution's
# user space only.
# Usage: distrobox_setup.sh create|status|remove [arch|cachyos|mint|all] [--yes]   (box defaults to all)
#   create  makes each missing box from its digest-pinned image and enters it once so its packages install; a box that
#           already exists is left alone
#   status  one line per box: missing, stopped or running, and its image
#   remove  deletes the container and its home directory; asks first unless --yes
# Each box gets its own HOME under ~/.local/share/scs-distrobox/ so its game data (user://) and dotfiles stay apart from the
# host's. Images are pinned by digest so a box is the same on every machine and every day; to move one to a newer image, pull
# it, take its digest (`podman images --digests`), and write it below along with the versions in docs/research-notes.md.
# The per-box variables are read by name (indirect expansion), which shellcheck cannot follow.
# shellcheck disable=SC2034
set -euo pipefail

HOME_ROOT="${HOME}/.local/share/scs-distrobox"

# Image per box, tag dropped: the digest is what is pulled.
IMAGE_arch="docker.io/library/archlinux@sha256:2c5ac1ad1892a11f26b77c0de62d15556ab4b11e97c166db9706f13e35ab77a7"
# x86-64-v3 build: this CPU has avx2, bmi2, fma and movbe, and most CachyOS installs run v3.
IMAGE_cachyos="docker.io/cachyos/cachyos-v3@sha256:b5fce51e717e49c17cf45bbe615bd740239921e891ab6fa9661cbfcac0d8165f"
# Mint 22.3 (Ubuntu 24.04); the Hub's mint23 and mint27 tags are pre-release, not a current Mint.
IMAGE_mint="docker.io/linuxmintd/mint22.3-amd64@sha256:304bbf7ec2a61252962c5210467d231a141661490e8962f52fd4df7688370369"

# Packages per box: only what a default desktop install carries for a game, so a missing dependency shows in T15. Distrobox
# itself adds what it needs to run (shell, sudo, ...), so those are not listed.
PACKAGES_arch=(
    vulkan-radeon      # Mesa's RADV, the AMD Vulkan driver
    vulkan-icd-loader  # the Vulkan loader (libvulkan.so.1)
    mesa               # GL/EGL/GBM, which Godot probes even when it renders with Vulkan
    libx11 libxcursor libxi libxrandr libxinerama libxext  # the X11 client libraries SDL and Godot link
    libxkbcommon       # keyboard layouts on X11 and Wayland
    wayland libdecor   # the Wayland client library and window decorations
    alsa-lib           # the ALSA client library, a fallback audio driver
    libpulse           # the PulseAudio client (pactl, and PipeWire's pulse socket)
    pipewire           # the PipeWire client library
    vulkan-tools       # vulkaninfo, to prove the GPU is reachable
    binutils           # objdump, to read what the release binary needs
    fuse3              # fusermount3, which mounts an AppImage (M9-T18); Mint's desktop carries it, a bare Arch does not
)
# CachyOS is Arch-based and ships the same names.
PACKAGES_cachyos=("${PACKAGES_arch[@]}")
PACKAGES_mint=(
    mesa-vulkan-drivers  # Mesa's RADV
    libvulkan1           # the Vulkan loader
    libgl1 libegl1 libgbm1  # GL/EGL/GBM, probed even when Godot renders with Vulkan
    libx11-6 libxcursor1 libxi6 libxrandr2 libxinerama1 libxext6  # the X11 client libraries
    libxkbcommon0        # keyboard layouts
    libwayland-client0 libdecor-0-0  # the Wayland client library and window decorations
    libasound2t64        # the ALSA client library, a fallback audio driver
    libpulse0 pulseaudio-utils  # the PulseAudio client and pactl
    libpipewire-0.3-0t64  # the PipeWire client library
    vulkan-tools         # vulkaninfo
    binutils             # objdump
)

ALL_BOXES=(arch cachyos mint)

die() { echo "distrobox_setup.sh: $*" >&2; exit 1; }

usage() {
    echo "usage: distrobox_setup.sh create|status|remove [arch|cachyos|mint|all] [--yes]" >&2
    exit 2
}

require_tools() {
    [[ "$(uname -s)" == "Linux" ]] || die "Linux only"
    local tool
    for tool in distrobox podman; do
        command -v "${tool}" > /dev/null 2>&1 \
            || die "${tool} is not installed; the Linux distribution boxes need distrobox and podman"
    done
}

box_exists() { podman container exists "scs-$1"; }

box_state() {
    if ! box_exists "$1"; then
        echo missing
    else
        podman inspect --format '{{.State.Status}}' "scs-$1"
    fi
}

# Reads a box's variables (IMAGE_<box>, PACKAGES_<box>) by name.
box_image() { local var="IMAGE_$1"; echo "${!var}"; }

create_box() {
    local box="$1" var="PACKAGES_$1[*]"
    if box_exists "${box}"; then
        echo "scs-${box}: exists, left alone"
        return
    fi
    mkdir -p "${HOME_ROOT}/scs-${box}"
    echo "scs-${box}: creating from $(box_image "${box}")"
    distrobox create --yes --name "scs-${box}" --image "$(box_image "${box}")" \
        --home "${HOME_ROOT}/scs-${box}" --additional-packages "${!var}"
    # The packages install on first entry; do it now so a failure shows here and not in the first test run.
    distrobox enter "scs-${box}" -- true
    echo "scs-${box}: ready"
}

status_box() {
    local box="$1" image="-"
    box_exists "${box}" && image="$(podman inspect --format '{{.ImageName}}' "scs-${box}")"
    printf 'scs-%-8s %-8s %s\n' "${box}" "$(box_state "${box}")" "${image}"
}

remove_box() {
    local box="$1" assume_yes="$2" answer
    if ! box_exists "${box}"; then
        echo "scs-${box}: missing, nothing to remove"
        return
    fi
    if [[ "${assume_yes}" != 1 ]]; then
        read -r -p "Remove scs-${box} and its home ${HOME_ROOT}/scs-${box}? [y/N] " answer
        [[ "${answer}" == [yY]* ]] || { echo "scs-${box}: kept"; return; }
    fi
    distrobox rm --force "scs-${box}"
    # distrobox --rm-home leaves the directory behind, and a stale home would carry into the next box.
    rm -rf "${HOME_ROOT:?}/scs-${box}"
    echo "scs-${box}: removed"
}

main() {
    local action="${1:-}" target="all" assume_yes=0 arg boxes=()
    [[ -n "${action}" ]] || usage
    shift
    for arg in "$@"; do
        case "${arg}" in
            --yes | -y) assume_yes=1 ;;
            arch | cachyos | mint | all) target="${arg}" ;;
            *) usage ;;
        esac
    done
    case "${action}" in create | status | remove) ;; *) usage ;; esac
    require_tools
    if [[ "${target}" == all ]]; then boxes=("${ALL_BOXES[@]}"); else boxes=("${target}"); fi
    local box
    for box in "${boxes[@]}"; do
        case "${action}" in
            create) create_box "${box}" ;;
            status) status_box "${box}" ;;
            remove) remove_box "${box}" "${assume_yes}" ;;
        esac
    done
}

main "$@"
