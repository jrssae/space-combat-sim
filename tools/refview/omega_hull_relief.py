"""Measure what stands on the flat sides of the Omega's spines and command block, for the generator to paint
(``parts/ea_omega_hull_relief.py``): as ``omega_relief.py`` does for the drum, from the same model and with its shapes, into
``hull_relief.json``.

    python3 -m tools.refview.omega_hull_relief
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.procgen.parts import ea_omega_hull_relief as relief  # noqa: E402
from tools.refview import omega_relief as drum  # noqa: E402
from tools.refview.hull_measure import connected_parts  # noqa: E402

OUT = drum.OUT.with_name("hull_relief.json")
ACROSS_M = 0.3  # a part this near the middle is on both sides of it
PIPE_SHARE, PIPE_M = 0.35, 4.0  # a long part covering less of its outline than this, and no thicker, is a bent pipe; else the hull itself
SLOPE_M2 = 55.0  # on the slopes, which stay plating, a bigger part is a pad or a box the hull has built
CABLE_M, CABLE_OFF_M = 10.0, 1.5  # a rod this long and this far off the slopes hangs free: flat paint would not pass for it
SEEN = 0.25  # the share of a part that must show past those over it


def surface(at: np.ndarray, side: relief.Side) -> tuple[tuple[slice, slice], np.ndarray]:
    """Where a part lies on the side's own grid, and how high it stands in each cell there (minus infinity where it is not)."""
    corner, end = np.array([side.z[0], side.span[0]]), np.array([side.z[1], side.span[1]])
    size = np.ceil((end - corner) / drum.GRID_M).astype(int)
    flat = (at[..., :2] - corner) / drum.GRID_M - 0.5
    lo = np.clip(np.floor(flat.min((0, 1))).astype(int), 0, size)
    hi = np.clip(np.ceil(flat.max((0, 1))).astype(int) + 1, lo, size)
    out = np.full(tuple(hi - lo), -np.inf)
    for (a, b, c), high in zip(flat, at[..., 2], strict=True):
        whole = float(drum.turn(b - a, c - a))
        if abs(whole) < 1e-6:
            continue
        i, j = (slice(max(int(np.ceil(min(a[k], b[k], c[k]))), lo[k]), min(int(np.floor(max(a[k], b[k], c[k]))) + 1, hi[k])) for k in range(2))
        if i.start >= i.stop or j.start >= j.stop:
            continue
        p = np.stack(np.meshgrid(np.arange(i.start, i.stop), np.arange(j.start, j.stop), indexing="ij"), -1)
        share = [drum.turn(q - p, r - p) / whole for q, r in ((b, c), (c, a), (a, b))]
        part = out[i.start - lo[0]:i.stop - lo[0], j.start - lo[1]:j.stop - lo[1]]
        height = sum(s * h for s, h in zip(share, high, strict=True))
        np.maximum(part, np.where(np.min(share, axis=0) >= -1e-9, height, -np.inf), out=part)
    return (slice(lo[0], hi[0]), slice(lo[1], hi[1])), out


def is_hull(at: np.ndarray, extent: np.ndarray) -> bool:
    """Whether a long part is the hull's own skin or a shell of it, not a rail or a bent pipe."""
    if extent[2] <= drum.LARGEST_M or extent[1] <= drum.RAIL_M:
        return False
    ring = drum.outline(at[..., :2].reshape(-1, 2))
    lo = ring.min(0) - 0.5 * drum.GRID_M
    size = tuple(int(np.ceil(e)) + 1 for e in (ring.max(0) - lo) / drum.GRID_M)
    return bool(extent[0] > PIPE_M or drum.covered(at[..., :2], lo, size).sum() * drum.GRID_M**2 > PIPE_SHARE * drum.area(ring))


def on_side(side: relief.Side, parts: list[np.ndarray], slope: bool) -> list[list[float]]:
    """The outlines of the parts standing on one side, each with its height."""
    found = []
    for part in parts:
        points = part.reshape(-1, 3)
        middle = 0.5 * (points.min(0) + points.max(0))
        if any(side.mirrored[a] and middle[a] < -ACROSS_M and points[:, a].max() < 5.0 * ACROSS_M for a in range(2)):
            continue
        at = side.local(points).reshape(-1, 3, 3)
        lo, hi = at.reshape(-1, 3).min(0), at.reshape(-1, 3).max(0)
        mid = 0.5 * (lo + hi)
        if not (side.z[0] <= mid[0] <= side.z[1] and side.span[0] <= mid[1] <= side.span[1] and side.reach[0] <= hi[2] <= side.reach[1]):
            continue
        extent = np.sort(np.ptp(points, axis=0))
        if is_hull(at, extent):
            continue
        ring = drum.outline(at[..., :2].reshape(-1, 2))
        if slope and len(ring) > 2 and (drum.area(ring) > SLOPE_M2 or (extent[2] > CABLE_M and lo[2] > CABLE_OFF_M)):
            continue
        found.append(at)
    top = np.full([int(np.ceil((hi - lo) / drum.GRID_M)) for lo, hi in (side.z, side.span)], -np.inf)
    lies = [surface(at, side) for at in found]
    for where, height in lies:
        top[where] = np.maximum(top[where], height)
    rows = []
    for at, (where, height) in zip(found, lies, strict=True):
        on = np.isfinite(height)
        if (on & (height > top[where] - 0.05)).sum() >= SEEN * max(int(on.sum()), 1):  # else it lies under other parts
            rows += [[round(h, 1), *(round(float(c), 1) for c in ring.reshape(-1))] for h, ring in drum.shapes(at)]
    return rows


def measured() -> dict[str, list]:
    model = np.load(drum.MODEL).astype(float)
    middle = model.mean(1)
    near = np.zeros(len(model), dtype=bool)
    for side in relief.SIDES.values():
        near |= (middle[:, 2] > side.z[0] - drum.LARGEST_M) & (middle[:, 2] < side.z[1] + drum.LARGEST_M)
    parts = [np.asarray(p, dtype=float) for p in connected_parts(model[near])]
    return {name: on_side(side, parts, name.endswith("slope")) for name, side in relief.SIDES.items()}


def main() -> None:
    drum.write(OUT, measured())


if __name__ == "__main__":
    main()
