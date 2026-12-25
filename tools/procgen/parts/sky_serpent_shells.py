"""The Sky Serpent's shells drawn as the reference has them (``sky_serpent_data.json``, "shells"): the fuselage's fore piece with its open
mouth, the dorsal housing with the U-shaped run of windows, and the longer fittings. A loft through sections bends such shapes and a box
hides them. The table holds the starboard half of a shell on the middle line; the port half is its mirror.

Frame: the ship's authored one (x starboard, y up, z aft from the nose), meters.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence

import numpy as np

from ..core.curved_refine import skinned
from ..core.geometry import Mesh
from ..styles import Style
from . import Part
from . import sky_serpent as table
from .narn_frazi_hull import mesh_of

CREASE_DEG = 32.0  # faces that meet at more than this shade apart
COPIED_M = 0.1  # the table copies the fittings at least this long by their faces (``FITTING_M`` in the measure script)
DISC_SIDES = 14
FLAT_M = 1e-3  # a fitting thinner than this is a mark on the face behind it
MOUTH = ((0.0, 0.62), 0.62, 0.50, 1.25)  # the nose's open mouth: its middle (x, y), half width, half height, and how far aft it reaches


def shells(kind: str) -> list[tuple[np.ndarray, bool]]:
    """The table's shells of one kind: each one's triangles (n, 3, 3), whole across the middle line, and whether it stands on that line."""
    out = []
    for shell in table.measured()["shells"][kind]:
        tris = np.array(shell["points"])[np.array(shell["faces"])]
        out.append((np.concatenate([tris, port(tris)]) if shell["middle"] else tris, shell["middle"]))
    return out


def port(tris: np.ndarray) -> np.ndarray:
    """The faces on the other side of the ship."""
    return tris[:, ::-1] * np.array([-1.0, 1.0, 1.0])


def drawn(pieces: Sequence[tuple[np.ndarray, str]], style: Style) -> Mesh:
    """Shells as one mesh, each with its paint's role; a shell's faces are smooth where they meet softly."""
    soups = [np.concatenate(skinned(tris, CREASE_DEG, by_area=True).corners(), axis=2) for tris, _ in pieces]
    roles = np.concatenate([np.full(len(tris), role, dtype=object) for tris, role in pieces])
    return mesh_of(np.concatenate(soups), roles, style)


def body(style: Style) -> Mesh:
    """The fuselage's fore piece, dark inside its mouth."""
    tris = shells("body")[0][0]
    (x, y), wide, high, aft = MOUTH
    middle, normal = tris.mean(axis=1), np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
    away = middle[:, :2] - (x, y)
    inward = (normal[:, :2] * away).sum(axis=1) < 0.0
    inside = (middle[:, 2] < aft) & ((away[:, 0] / wide) ** 2 + (away[:, 1] / high) ** 2 < 1.0) & (inward | (normal[:, 2] < -0.8))
    return drawn([(tris[~inside], "hull"), (tris[inside], "barrel")], style)


def strake(style: Style) -> Mesh:
    """The starboard strake along the fuselage's flank."""
    return drawn([(shells("strake")[0][0], "hull_panel")], style)


def housing(style: Style) -> Mesh:
    """The dorsal housing, the glass of its windows and the bar in the middle of the front one."""
    # The bar goes under the glass's name, so the cockpit view leaves it out with the glass: it would stand across the pilot's aim.
    return drawn([(shells("dorsal")[0][0], "hull_panel"), (shells("glass")[0][0], "canopy_glass"), (shells("mullion")[0][0], "canopy_bar")], style)


def on_glass(points: np.ndarray, off_m: float = 0.004) -> np.ndarray:
    """Which places on the ship lie on a pane of the housing's windows."""
    out = np.zeros(len(points), dtype=bool)
    for a, b, c in shells("glass")[0][0]:
        normal = np.cross(b - a, c - a)
        size = float(np.linalg.norm(normal))
        if size < 1e-9:
            continue
        normal /= size
        out |= (np.abs((points - a) @ normal) < off_m) & np.all([np.cross(q - p, points - p) @ normal > -off_m * np.linalg.norm(q - p) for p, q in ((a, b), (b, c), (c, a))], axis=0)
    return out


def _disc(box: Sequence[float]) -> bool:
    """Whether a fitting's box is a disc's: its two wide sides alike, the third thin."""
    thin, wide, widest = sorted(box[k + 3] - box[k] for k in range(3))
    return widest - wide < 0.05 * widest and wide > 2.0 * thin


def _buttoned(box: Sequence[float]) -> np.ndarray:
    """A round button lying in a disc's box, a narrower step on it on the side away from the hull's middle."""
    lo, hi = np.array(box[:3], dtype=float), np.array(box[3:6], dtype=float)
    k = int(np.argmin(hi - lo))
    u, v = (k + 1) % 3, (k + 2) % 3
    middle, half = 0.5 * (lo + hi), 0.25 * float((hi - lo)[u] + (hi - lo)[v])
    foot, top = lo[k], hi[k]
    turn = 2.0 * np.pi * np.arange(DISC_SIDES) / DISC_SIDES
    rings = []
    for reach, at in ((1.0, 0.0), (1.0, 0.62), (0.84, 0.62), (0.84, 1.0)):
        ring = np.empty((DISC_SIDES, 3))
        ring[:, k] = foot + at * (top - foot)
        ring[:, u], ring[:, v] = middle[u] + reach * half * np.cos(turn), middle[v] + reach * half * np.sin(turn)
        rings.append(ring)
    j = np.roll(np.arange(DISC_SIDES), -1)
    out = [t for a, b in zip(rings, rings[1:], strict=False) for t in (np.stack([a, a[j], b[j]], 1), np.stack([a, b[j], b], 1))]
    for ring, order in ((rings[0], (0, 2, 1)), (rings[-1], (0, 1, 2))):
        tip = np.broadcast_to(ring.mean(axis=0), ring.shape)
        out.append(np.stack([tip, ring, ring[j]], 1)[:, order])
    return np.concatenate(out)


def fittings(style: Style, boxes: Sequence[Sequence[float]], role: str, name: str, on: Callable[[Sequence[float]], bool]) -> Part:
    """One body's fittings: the short ones of its ``boxes`` as boxes, bars and discs, and the long ones whose box is ``on`` it by their own
    faces, a middle body's drawn on both sides."""
    sizes = [[b[k + 3] - b[k] for k in range(3)] for b in boxes]
    discs = [(_buttoned(b), role) for b in boxes if _disc(b)]
    short = [b for b, size in zip(boxes, sizes, strict=True) if max(size) < COPIED_M and min(size) > FLAT_M and not _disc(b)]
    long = []
    for tris, middle in shells("fitting"):
        corners = tris.reshape(-1, 3)
        if on((*corners.min(axis=0), *corners.max(axis=0))):
            long.append((tris, role))
            if not middle and any(b[0] < 0.0 for b in boxes):
                long.append((port(tris), role))
    small = [table.fittings(style.material(role), short, name).mesh] if short else []
    return Part(name, Mesh.concatenate([*small, drawn([*discs, *long], style)]))


__all__ = ["COPIED_M", "CREASE_DEG", "body", "drawn", "fittings", "housing", "on_glass", "port", "shells", "strake"]
