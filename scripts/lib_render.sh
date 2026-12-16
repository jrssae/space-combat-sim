#!/usr/bin/env bash
# What a GPU render script needs to fail fast (sourced, never run).
#   RENDER_WATCH   scripts/render_watch.sh: start the command with `"${RENDER_WATCH}" -- timeout N godot ...` inside the locks, and a
#                  render that draws no first frame within 120 s is stopped with a clear message instead of sleeping for hours
#   RENDER_FLAGS   the Godot flags: on Linux `--display-driver x11 --disable-vsync` (SHEET_DISPLAY=wayland picks another driver). The
#                  default Wayland window can be hidden by the compositor and then never draws; a vsynced XWayland window is held to
#                  about 1 fps (docs/research-notes.md, "X11 under XWayland"). The rendering stays Forward+ on Vulkan and the real
#                  GPU: the first-frame line names the display, renderer and adapter. Sourced inside a lock on one of several cards
#                  (SCS_GPU_INDEX, scripts/godot_lock.sh), the flags pick that card; render_watch.sh adds it to commands whose flags
#                  were expanded before the lock was taken.
RENDER_WATCH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/render_watch.sh"
if [[ "$(uname -s)" == "Linux" ]]; then
    RENDER_FLAGS=(--display-driver "${SHEET_DISPLAY:-x11}" --disable-vsync)
else
    RENDER_FLAGS=(--disable-vsync)
fi
if [[ -n "${SCS_GPU_INDEX:-}" ]]; then
    RENDER_FLAGS+=(--gpu-index "${SCS_GPU_INDEX}")
fi
