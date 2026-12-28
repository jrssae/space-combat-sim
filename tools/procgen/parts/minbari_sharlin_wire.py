"""The Sharlin's wire mesh (``core/wire_mesh.py``): its big shapes alone, for the skin's ribs, rings, teeth and pipes are a solid patch of
lines at the HUD's size. The blades, vanes and tail are flat ribbons between their edges; the six lobes are smooth tubes along their measured middle
lines, with the hull's walls and deck between them as one ribbed body; a toothed fin, a pod and the rods at the bow are each the closed shape round them."""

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
BODY_Z = (360.0, 940.0)  # where all six lobes run beside each other
RIBS = 7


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


def _body(lobes: dict[str, np.ndarray]) -> tuple[np.ndarray, np.ndarray]:
    """What the lobes stand on: the deck between the upper two, and each side's walls, which draw in between one lobe and the next. A wall
    across it at every rib gives that rib's edges three faces, so they are drawn (``FeatureEdges``)."""
    z = np.linspace(*BODY_Z, RIBS)
    upper, middle, lower = (np.stack([np.interp(z, lobes[name][:, 0], lobes[name][:, k]) for k in (1, 2, 3)], axis=-1) for name in ("upper", "middle", "lower"))
    between = lambda a, b, x, y: np.stack([a[:, 0] + x * (b[:, 0] - a[:, 0]), a[:, 1] + y * (b[:, 1] - a[:, 1])], axis=-1)  # noqa: E731
    side = np.stack([upper[:, :2] + upper[:, 2:] * (0.0, 0.35), between(upper, middle, 0.12, 0.55), middle[:, :2],
                     between(middle, lower, 0.72, 0.4), between(middle, lower, 0.98, 0.75), lower[:, :2]], axis=1)  # fmt: skip
    outline = np.concatenate([side, side[:, ::-1] * (-1.0, 1.0)], axis=1)  # clockwise from ahead's right: down to starboard, up to port
    n = outline.shape[1]
    v = np.concatenate([outline, np.repeat(z[:, None, None], n, axis=1)], axis=-1).reshape(-1, 3)
    f = []
    for r in range(RIBS):
        a = r * n
        for k in range(n // 2 - 1):  # the wall across: a strip from side to side
            i, j, p, q = a + k, a + k + 1, a + n - 1 - k, a + n - 2 - k
            across = [(i, j, q), (i, q, p)]
            f += [t[::-1] for t in across] if r == 0 else across
        if r < RIBS - 1:
            for k in range(n):
                i, j = a + k, a + (k + 1) % n
                f += [(i, i + n, j + n), (i, j + n, j)]
    return v, np.array(f)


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
    lobes = {name: np.array(rows, dtype=float) for name, rows in lobes.items()}
    parts = [_tube(rows, side) for rows in lobes.values() for side in (1.0, -1.0)]
    parts.append(_body(lobes))
    parts += [_blade(drawn[name], along) for name, along in BLADES.items()]
    parts += [_closed(drawn[name]) for name in CLOSED]
    starts = np.cumsum([0, *(len(v) for v, _ in parts)])
    return np.concatenate([v for v, _ in parts]), np.concatenate([f + at for (_, f), at in zip(parts, starts, strict=False)])


__all__ = ["BLADES", "CLOSED", "mesh"]
