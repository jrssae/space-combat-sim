"""The raider strike carrier's measured shells as meshes (M10-T122; ``parts/raider_carrier_data/shells.json``, written by
``tools/refview/raider_carrier_measure.py``).

A shell in the table is one of two kinds:

* a **stack of slabs** (``parts/slabs.py``), where a round outline is kept as its circle (centre and the radius at the slab's
  start and end) rather than as corners, so the build chooses how many sides it draws: many where the curve shows (the rings,
  the drum), few on a pipe;
* a **tube**: rings along a bent centre line (a pipe elbow, a tank with domed ends), swept with as many sides as asked and
  thinned to the rings its shape needs.

Everything here is in the ship's frame (x to starboard, y up, z aft from the bow spikes' tips; metres).
"""

from __future__ import annotations

import json
from functools import cache
from pathlib import Path

import numpy as np

from . import slabs

DATA = Path(__file__).with_name("raider_carrier_data") / "shells.json"
FULL_SIDES = 48  # a round outline's sides when none are asked: the reference's own on its rings
TUBE_FULL_SIDES = 24
MIN_AREA_M2 = 1e-8
CENTRE_PLANE_M = 1e-3  # a face whose corners all lie this near the centre plane is a half's cut


@cache
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


def entries() -> tuple[dict, ...]:
    return tuple(table()["shells"])


def box_of(entry: dict) -> tuple[np.ndarray, np.ndarray]:
    return np.asarray(entry["box"][:3], dtype=float), np.asarray(entry["box"][3:], dtype=float)


def is_tube(entry: dict) -> bool:
    return "rings" in entry


def is_round(entry: dict) -> bool:
    """Whether any of a slab shell's outlines is a circle (or the shell is a tube)."""
    return is_tube(entry) or any(isinstance(o, dict) for _, _, outlines in entry["slabs"] for o in outlines)


# --- slabs with round outlines -------------------------------------------------------------------------------------------------
def circle(axis: int, round_: dict, sides: int) -> np.ndarray:
    """A round outline as corners (n, 4): a regular polygon on the measured circle at the slab's start and end, a corner on the
    plane through its centre that the ship's centre plane is (so a shell on the centre line mirrors itself), running with the
    solid on its left (a hole the other way)."""
    cu, cv, r0, r1 = round_["round"]
    angle = 0.5 * np.pi + 2.0 * np.pi * np.arange(sides) / sides
    ring = np.stack([cu + r0 * np.cos(angle), cv + r0 * np.sin(angle), cu + r1 * np.cos(angle), cv + r1 * np.sin(angle)], axis=1)
    solid_ccw = axis == 2  # the (u, v) frames across x and y turn the other way
    return ring if solid_ccw != bool(round_.get("hole", False)) else ring[::-1]


def shell_of(entry: dict, sides: int = FULL_SIDES) -> slabs.Shell:
    """A slab entry as a shell, its round outlines drawn with ``sides`` sides."""
    axis = int(entry["axis"])
    stack = tuple(slabs.Slab(float(t0), float(t1), tuple(circle(axis, o, sides) if isinstance(o, dict) else np.asarray(o, dtype=float) for o in outlines))
                  for t0, t1, outlines in entry["slabs"])  # fmt: skip
    return slabs.Shell(axis, stack, np.asarray(entry.get("frame", np.eye(3)), dtype=float))


# --- tubes ---------------------------------------------------------------------------------------------------------------------
def thinned_rings(rings: np.ndarray, tol: float) -> np.ndarray:
    """The rings a tube's shape needs: one is left out when its centre and radius lie within ``tol`` of the straight run between
    its kept neighbours (the first and last always stay)."""
    if tol <= 0.0 or len(rings) <= 2:
        return rings
    keep = [0, len(rings) - 1]

    def split(i: int, j: int) -> None:
        if j - i < 2:
            return
        a, b = rings[i], rings[j]
        span = b[:3] - a[:3]
        length = float(np.linalg.norm(span))
        mid = rings[i + 1:j]
        s = np.clip(((mid[:, :3] - a[:3]) @ span) / length**2, 0.0, 1.0) if length > 1e-9 else np.zeros(len(mid))
        off = np.maximum(np.linalg.norm(mid[:, :3] - (a[:3] + s[:, None] * span), axis=1), np.abs(mid[:, 3] - (a[3] + s * (b[3] - a[3]))))
        k = int(np.argmax(off))
        if off[k] > tol:
            keep.append(i + 1 + k)
            split(i, i + 1 + k)
            split(i + 1 + k, j)

    split(0, len(rings) - 1)
    return rings[sorted(keep)]


def tube_triangles(rings: np.ndarray, sides: int = TUBE_FULL_SIDES, tol: float = 0.0) -> np.ndarray:
    """A tube's skin, faces outward: ``rings`` (n, 4: centre x, y, z and radius) swept with ``sides`` sides, a flat cap on an end
    whose radius is not zero."""
    rings = thinned_rings(np.asarray(rings, dtype=float), tol)
    centres, radii = rings[:, :3], rings[:, 3]
    n = len(rings)
    tangents = np.zeros((n, 3))
    for i in range(n):
        d = centres[min(i + 1, n - 1)] - centres[max(i - 1, 0)]
        norm = float(np.linalg.norm(d))
        tangents[i] = d / norm if norm > 1e-9 else (tangents[i - 1] if i else np.array([0.0, 0.0, 1.0]))
    for i in range(n):  # a ring that stands where its neighbour does (a flat step) keeps the run's direction
        if not tangents[i].any():
            tangents[i] = next(t for t in tangents if t.any())
    seed = np.eye(3)[int(np.argmin(np.abs(tangents[0])))]
    side = np.cross(tangents[0], seed)
    side /= np.linalg.norm(side)
    angle = 2.0 * np.pi * np.arange(sides) / sides
    loops = []
    for i in range(n):
        if i:  # carried along the bend without twisting
            side = side - (side @ tangents[i]) * tangents[i]
            side /= np.linalg.norm(side)
        up = np.cross(tangents[i], side)
        loops.append(centres[i] + radii[i] * (np.cos(angle)[:, None] * side + np.sin(angle)[:, None] * up))
    j = np.roll(np.arange(sides), -1)
    out = []
    for a, b in zip(loops[:-1], loops[1:], strict=True):
        out += [np.stack([a, a[j], b[j]], axis=1), np.stack([a, b[j], b], axis=1)]
    for loop, way in ((loops[0], -1), (loops[-1], 1)):
        fan = np.stack([np.repeat(loop[:1], sides - 2, axis=0), loop[1:-1], loop[2:]], axis=1)
        out.append(fan if way > 0 else fan[:, ::-1])
    tris = np.concatenate(out)
    area = np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    tris = tris[area > 2.0 * MIN_AREA_M2]
    # Outward whichever way the rings run: the skin's volume is positive.
    volume = float(np.einsum("ij,ij->i", tris[:, 0], np.cross(tris[:, 1], tris[:, 2])).sum())
    return tris if volume > 0.0 else tris[:, ::-1]


# --- any shell -----------------------------------------------------------------------------------------------------------------
def triangles(entry: dict, sides: int | None = None, tol: float = 0.0) -> np.ndarray:
    """A shell's skin where it stands, faces outward: (n, 3, 3). ``sides``: a round outline's or a tube's sides (the
    reference's own when none); ``tol``: how far the thinned skin may leave the measured one (m)."""
    if is_tube(entry):
        return tube_triangles(np.asarray(entry["rings"], dtype=float), sides or TUBE_FULL_SIDES, tol)
    shell = shell_of(entry, sides or FULL_SIDES)
    return slabs.triangles(slabs.lean(shell, tol) if tol > 0.0 else shell)


def mirrored(tris: np.ndarray) -> np.ndarray:
    """Triangles mirrored to port, still facing outward."""
    return (tris * np.array([-1.0, 1.0, 1.0]))[:, ::-1]


def both_sides(entry: dict, tris: np.ndarray) -> np.ndarray:
    """A shell's triangles with what its side adds: the port twin of a starboard shell, the port half of one measured on its
    starboard half."""
    if entry["side"] == "a":
        return tris
    if entry["side"] == "c":  # the cut that closes a half lies inside the whole
        tris = tris[~np.all(np.abs(tris[..., 0]) < CENTRE_PLANE_M, axis=1)]
    return np.concatenate([tris, mirrored(tris)])


__all__ = ["DATA", "FULL_SIDES", "TUBE_FULL_SIDES", "both_sides", "box_of", "circle", "entries", "is_round", "is_tube", "mirrored", "shell_of", "table",
           "thinned_rings", "triangles", "tube_triangles"]
