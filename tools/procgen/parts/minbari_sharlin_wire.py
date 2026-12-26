"""The Sharlin's wire mesh (``core/wire_mesh.py``): its big shapes alone, for the skin's ribs, rings, teeth and pipes are a solid patch of
lines at the HUD's size. The blades, vanes and tail are flat ribbons between their edges; the six lobes are smooth tubes along their measured middle
lines; a toothed fin, a pod and the rods at the bow are each the closed shape round them."""

from __future__ import annotations

import json

import numpy as np

from ..core.collision import hull
from . import minbari_sharlin_source as source

# The blades drawn, and the axis each is cut across (1 up, 2 aft).
BLADES = {"dorsal_blade": 1, "ventral_blade_r": 1, "ventral_blade_l": 1, "tail": 2, "side_vane_r": 2, "side_vane_l": 2, "aft_vane_r": 2, "aft_vane_l": 2}
CUTS = 9
THICK_M = 6.0
# The parts drawn as the closed shape round them, with this many corners at most.
CLOSED = ("dorsal_fin", "ventral_fin_r", "ventral_fin_l", "pod_r", "pod_l", "dish", "bow", "mouth", "stalk_1", "stalk_2", "stalk_4", "stalk_8_r", "stalk_8_l")
CORNERS = 12
SIDES = 24  # of a lobe's tube: too many for its long edges to be drawn
RINGS = 9


def _tube(rows: np.ndarray, side: float) -> tuple[np.ndarray, np.ndarray]:
    """A lobe as a closed tube, from its table (z, x, y, radius)."""
    z = np.linspace(rows[0, 0], rows[-1, 0], RINGS)
    x, y, radius = (np.interp(z, rows[:, 0], rows[:, k]) for k in (1, 2, 3))
    turn = np.arange(SIDES) * (2.0 * np.pi / SIDES)
    ring = np.stack([side * (x[:, None] + radius[:, None] * np.cos(turn)), y[:, None] + radius[:, None] * np.sin(turn), np.repeat(z[:, None], SIDES, axis=1)], axis=-1)
    ends = np.array([[side * x[k], y[k], z[k]] for k in (0, -1)])
    v = np.concatenate([ring.reshape(-1, 3), ends])
    fore, aft = RINGS * SIDES, RINGS * SIDES + 1
    f = []
    for k in range(SIDES):
        n = (k + 1) % SIDES
        for r in range(RINGS - 1):
            a, b, c, d = r * SIDES + k, r * SIDES + n, (r + 1) * SIDES + k, (r + 1) * SIDES + n
            f += [(a, b, d), (a, d, c)]
        last = (RINGS - 1) * SIDES
        f += [(fore, n, k), (aft, last + k, last + n)]
    faces = np.array(f)
    return v, faces if side > 0.0 else faces[:, ::-1]


def _blade(faces: np.ndarray, along: int) -> tuple[np.ndarray, np.ndarray]:
    """A blade as a flat ribbon ``THICK_M`` thick through the ends of its cuts square to axis ``along`` (1 up, 2 aft)."""
    wide = 3 - along
    starts, ends = faces.reshape(-1, 3), faces[:, (1, 2, 0)].reshape(-1, 3)  # every face's three sides
    lo, hi = starts[:, along].min(), starts[:, along].max()
    corners = []
    for at in np.linspace(lo + 0.01 * (hi - lo), hi - 0.01 * (hi - lo), CUTS):
        cut = (starts[:, along] < at) & (ends[:, along] >= at)
        a, b = starts[cut], ends[cut]
        near = a + (b - a) * ((at - a[:, along]) / (b[:, along] - a[:, along]))[:, None]
        middle, low, high = near[:, 0].mean(), near[:, wide].min(), near[:, wide].max()
        for end, side in ((low, -0.5), (high, -0.5), (high, 0.5), (low, 0.5)):
            corner = np.array([middle + side * THICK_M, 0.0, 0.0])
            corner[along], corner[wide] = at, end
            corners.append(corner)
    f = [(0, 1, 2), (0, 2, 3)]
    for k in range(4 * (CUTS - 1)):
        n = k - 3 if k % 4 == 3 else k + 1
        f += [(k, n + 4, n), (k, k + 4, n + 4)]
    top = 4 * (CUTS - 1)
    f += [(top, top + 2, top + 1), (top, top + 3, top + 2)]
    faces_out = np.array(f)
    return np.array(corners), faces_out if along == 2 else faces_out[:, ::-1]


def _closed(faces: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    shape = hull("wire", faces.reshape(-1, 3), CORNERS, strict=False)
    return np.asarray(shape.points), np.array([(p[0], p[k], p[k + 1]) for p in shape.faces.polygons for k in range(1, len(p) - 1)])


def mesh() -> tuple[np.ndarray, np.ndarray]:
    """``(vertices, faces)`` in the ship's frame."""
    drawn = {name: faces[..., :3] for name, faces in source.drawn().items()}
    lobes = json.loads((source.DATA / "lobes.json").read_text(encoding="utf-8"))["lobes"]
    parts = [_tube(np.array(rows, dtype=float), side) for rows in lobes.values() for side in (1.0, -1.0)]
    parts += [_blade(drawn[name], along) for name, along in BLADES.items()]
    parts += [_closed(drawn[name]) for name in CLOSED]
    starts = np.cumsum([0, *(len(v) for v, _ in parts)])
    return np.concatenate([v for v, _ in parts]), np.concatenate([f + at for (_, f), at in zip(parts, starts, strict=False)])


__all__ = ["BLADES", "CLOSED", "mesh"]
