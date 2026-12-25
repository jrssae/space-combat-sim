"""The Shadow fighter's hull (``assets/shadow_fighter.py``): the model's own shell, rounded, in its break-up pieces, with its
collision fitted to it. Authored frame: x starboard, y up (0 in the middle of the box), z aft from the snout's rim; 40 m long.

The model (docs/third-party.md) has every part of the show's fighter where the stills have it: the tube of a snout, the jaw's two
lobes, the horns' low knobs on the neck and eleven trailing spines. It is only coarse. The build melts its facets
(``core/smooth_mesh``) and holds the spines' points; jaw, horns and the rim round off.
"""

from __future__ import annotations

import functools

import numpy as np

from ..core import collision as col
from ..core import organic, smooth_mesh
from ..core.geometry import Material, Mesh
from . import Part
from . import shadow_craft_source as source

MODEL_FILE = source.SOURCE / "shadow_fighter" / "Shadow_Fighter.stl"
MAPPING = ("+x", "+z", "-y")  # the file's axes for starboard, up and aft
LENGTH_M = 40.0
TRIANGLES = 36_000
FILL = 0.5  # half way from plain subdivision's skin to the model's corners: the model's volume
STEPS = 2
# Starboard and middle spines: where each leaves the body, the bends of its axis, and its point (authored frame).
SPINES: dict[str, tuple[tuple[float, float, float], ...]] = {
    "front": ((4.0, 0.3, 6.2), (9.09, 0.32, 10.22)),
    "lower": ((5.3, -2.4, 13.0), (9.0, -4.1, 15.6), (11.56, -5.04, 18.95)),
    "mid": ((5.0, 0.6, 14.2), (8.6, 1.0, 18.4), (10.58, 1.69, 23.17)),
    "upper": ((3.2, 3.2, 21.0), (4.55, 5.04, 31.07)),
    "long": ((3.6, -0.9, 20.0), (6.42, -0.81, 40.0)),
    "tail": ((0.0, 0.2, 26.0), (0.0, 0.29, 35.97)),
}
SIDE_SPINES = ("front", "lower", "mid")
CHUNKS = ("core", "snout", "side_r", "side_l", "stern")
SNOUT_Z, SIDE_X, STERN_Z = 9.0, 4.6, 22.0  # where the pieces part
# The body's boxes by their ends along z; each fits the skin between them, inboard of the spines.
BODY_SLICES = ((0.0, 4.2), (4.2, 8.6), (8.6, 14.0), (14.0, 20.0), (20.0, 27.0))
BODY_X = 4.8


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return source.missing(MODEL_FILE)


@functools.lru_cache(maxsize=1)
def reference() -> np.ndarray:
    """The model as downloaded, in the ship's frame."""
    return source.read(MODEL_FILE, MAPPING, LENGTH_M)


@functools.lru_cache(maxsize=1)
def shell() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The rounded hull: points, faces and normals, mirrored in x to the last face."""
    points, faces = source.whole(*source.half(reference()))
    tips = [np.array(axis[-1]) * [sign, 1.0, 1.0] for axis in SPINES.values() for sign in (1.0, -1.0)]
    held = np.unique([int(np.argmin(np.linalg.norm(points - tip, axis=1))) for tip in tips])
    smooth, fine = smooth_mesh.rounded(points, faces, STEPS, FILL, held)
    points, faces = source.whole(*source.skin(smooth, fine, TRIANGLES, held))
    return points, faces, source.smooth_normals(points, faces)


def piece_of(points: np.ndarray) -> np.ndarray:
    """The break-up piece (an index into ``CHUNKS``) each point belongs to."""
    x, z = points[:, 0], points[:, 2]
    side = (np.abs(x) > SIDE_X) & (z < STERN_Z + 2.0)
    return np.select([side & (x > 0.0), side, z < SNOUT_Z, z >= STERN_Z], [2, 3, 1, 4], 0)


def spine_shapes(name: str, points: np.ndarray) -> list[col.Shape]:
    """Capsules along a starboard (or middle) spine, one a stretch, as thick as the skin round its middle."""
    axis = [np.array(p) for p in SPINES[name]]
    if len(axis) == 2:  # a straight spine tapers all the way: two capsules follow it
        axis.insert(1, 0.5 * (axis[0] + axis[1]))
    out = []
    for k, (a, b) in enumerate(zip(axis, axis[1:], strict=False)):
        way = (b - a) / np.linalg.norm(b - a)
        along = (points - a) @ way
        off = np.linalg.norm(points - a - along[:, None] * way, axis=1)
        near = (along > 0.25 * np.linalg.norm(b - a)) & (along < 0.75 * np.linalg.norm(b - a)) & (off < 2.0)
        ring = points[near]
        middle = ring.mean(axis=0) - a
        shift = middle - (middle @ way) * way  # the drawn spine bows off the straight line
        r = float(np.quantile(np.linalg.norm(ring - a - shift - ((ring - a - shift) @ way)[:, None] * way, axis=1), 0.7))
        out.append(col.capsule_between(f"{name}_{k}", a + shift, b + shift * (0.0 if k == len(axis) - 2 else 1.0) - way * r, r))
    return out


def shapes(points: np.ndarray) -> dict[str, list[col.Shape]]:
    """The hull's collision by break-up piece."""
    out: dict[str, list[col.Shape]] = {name: [] for name in CHUNKS}
    for k, (lo, hi) in enumerate(BODY_SLICES):
        mine = points[(points[:, 2] >= lo) & (points[:, 2] <= hi) & (np.abs(points[:, 0]) < BODY_X)]
        low, high = np.quantile(mine, 0.04, axis=0), np.quantile(mine, 0.96, axis=0)  # a box as big as the skin would stand off the round body
        low[2], high[2] = lo, hi
        half = max(-low[0], high[0])
        box = col.box(f"body_{k}", (0.0, 0.5 * (low[1] + high[1]), 0.5 * (lo + hi)), (2.0 * half, high[1] - low[1], hi - lo))
        out[CHUNKS[int(piece_of(np.array([[0.0, 0.0, 0.5 * (lo + hi)]]))[0])]].append(box)
    for name in SPINES:
        for shape in spine_shapes(name, points):
            for side, sign in (("r", 1.0), ("l", -1.0)) if name != "tail" else (("m", 1.0),):
                made = (shape if sign > 0.0 else shape.mirrored("x")).renamed(f"{shape.name}_{side}")
                out[f"side_{side}" if name in SIDE_SPINES else "stern"].append(made)
    return out


def parts(material: Material) -> list[Part]:
    """The hull as its break-up pieces: cuts of one skin, sharing their places and normals along the cuts."""
    points, faces, normals = shell()
    mesh = Mesh(points, faces, np.zeros(len(faces), dtype=np.int64), (material,), vertex_normal=normals)
    cuts = organic.split(mesh, piece_of(mesh.face_centroids()), len(CHUNKS))
    solid = shapes(points)
    return [Part(name, cut, {}, list(solid[name])) for name, cut in zip(CHUNKS, cuts, strict=True)]


__all__ = ["CHUNKS", "LENGTH_M", "MAPPING", "MODEL_FILE", "SPINES", "TRIANGLES", "missing", "parts", "piece_of", "reference", "shapes", "shell"]
