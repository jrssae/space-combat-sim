"""Per-piece fill check (M10-T97): each shell of a reference STL is cut through its middle, across its longest side, and the
filled section there is compared with the build's inside the shell's own box.

The camera views (``fidelity.py`` depth) show what a build lacks or adds on the outside; this asks of every piece, one by one,
whether the build has the same solid where the reference has it, so a piece built as the wrong kind of thing (a fin as a strake,
two pods as one) fails by name. A small piece is scored at a finer pixel, so its section is never a handful of pixels.

    .venv/bin/python3 -I tools/refview/piece_fill.py references/<file>.stl <asset id> --length 40 --right=+y --up=+z --aft=+x
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import compare, refview  # noqa: E402
from tools.refview.sections import PASS_IOU, PLANE_AXES, SectionPlane, SectionScore, section_score  # noqa: E402

MIN_SIZE_M = 0.3  # the smallest piece a small craft is held to (a hull over 100 m: 2 m)
PAD_M = 0.1  # the window round a piece's box
PIXELS_ACROSS = 48  # at least this many pixels across a window's short side
PIXEL_RANGE_M = (0.005, 0.04)


def shell_planes(reference: np.ndarray, min_size_m: float = MIN_SIZE_M) -> list[tuple[SectionPlane, float]]:
    """One cut per shell at least ``min_size_m`` long, with its pixel: through the middle of its longest side, the window its box."""
    labels = refview.shells(reference)
    out = []
    for i in np.unique(labels):
        points = reference[labels == i].reshape(-1, 3)
        lo, hi = points.min(axis=0), points.max(axis=0)
        if float((hi - lo).max()) < min_size_m:
            continue
        axis = int(np.argmax(hi - lo))
        u, v = PLANE_AXES[axis]
        window = (float(lo[u]) - PAD_M, float(hi[u]) + PAD_M, float(lo[v]) - PAD_M, float(hi[v]) + PAD_M)
        pixel = float(np.clip(min(window[1] - window[0], window[3] - window[2]) / PIXELS_ACROSS, *PIXEL_RANGE_M))
        centre = 0.5 * (lo + hi)
        name = f"shell at ({centre[0]:+.1f}, {centre[1]:+.1f}, {centre[2]:.1f}), {hi[0] - lo[0]:.1f} x {hi[1] - lo[1]:.1f} x {hi[2] - lo[2]:.1f} m"
        out.append((SectionPlane(name, axis, float(centre[axis]), window), pixel))
    return out


def piece_fill(reference: np.ndarray, build: np.ndarray, min_size_m: float = MIN_SIZE_M) -> list[SectionScore]:
    """Every piece's score, in the reference's shell order."""
    return [section_score(reference, build, plane, pixel) for plane, pixel in shell_planes(reference, min_size_m)]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("stl", type=Path)
    parser.add_argument("asset")
    parser.add_argument("--length", type=float, required=True)
    parser.add_argument("--right", default="+x")
    parser.add_argument("--up", default="+z")
    parser.add_argument("--aft", default="+y")
    parser.add_argument("--min-size", type=float, default=MIN_SIZE_M)
    args = parser.parse_args(argv)
    raw, _ = refview.read_stl(args.stl)
    reference, _ = refview.to_ship_frame(raw, refview.file_rotation(args.right, args.up, args.aft), args.length)
    folder = compare.resolve_asset(args.asset)
    build = compare.load_asset_mesh(folder)
    # Both in the reference's frame: the build's box centred on x and y, its bow at z = 0.
    lo, hi = build.reshape(-1, 3).min(axis=0), build.reshape(-1, 3).max(axis=0)
    build = build - np.array([0.5 * (lo[0] + hi[0]), 0.5 * (lo[1] + hi[1]), lo[2]])
    scores = piece_fill(reference, build, args.min_size)
    for s in scores:
        print(f"{'ok  ' if s.iou >= PASS_IOU else 'FAIL'} {s.iou:.3f}  {s.plane.name}  (cut {'xyz'[s.plane.axis]} = {s.plane.value:.2f})")
    passed = sum(s.iou >= PASS_IOU for s in scores)
    print(f"{passed} of {len(scores)} pieces filled to {PASS_IOU:.2f}")
    return 0 if passed == len(scores) else 1


if __name__ == "__main__":
    raise SystemExit(main())
