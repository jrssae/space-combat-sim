"""The Shadow scout's hull (``assets/shadow_scout.py``): the model's own shell, rounded, cut into the damage sections, with its
collision. Authored frame: x starboard, y up (0 in the middle of the box), z aft from the feelers' tips; 200 m long.

The model (docs/third-party.md) is the show's ship in facets metres long, its limbs six- to eight-sided. The build fills the pit
in its back (the show's ship has none there; the one in the belly stays), melts the facets and keeps the limbs' thickness
(``core/smooth_mesh``'s ``fill``); the limbs' points round off.

Modules: the head with its two feelers, the body, and a side's six limbs, three over the back and three under the belly. The
limbs never move.
"""

from __future__ import annotations

import functools

import numpy as np

from ..core import collision as col
from ..core import organic, smooth_mesh, stl_clean
from ..core.geometry import Material, Mesh
from . import capital as cp
from . import shadow_craft_source as source

MODEL_FILE = source.SOURCE / "shadow_scout" / "Shadow_Scout_fighter_356m.stl"
MAPPING = ("+y", "+z", "+x")  # the file's axes for starboard, up and aft
LENGTH_M = 200.0
TRIANGLES = 56_000
FILL = 0.5  # half way from plain subdivision's skin to the model's corners: the model's volume
STEPS = 2
PIT_AT, PIT_HALF = (0.0, 106.0), (8.8, 17.0)  # the pit in the back with its lip: its middle and half sizes (x, z)
PIT_Y = (-5.0, 8.0)  # its floor and its lip lie between these
HEAD_Z = 62.0
UPPER_Y, LOWER_Y = 8.0, -34.0  # the limbs leave the body here
LIMBS = ("upper_1_r", "upper_2_r", "upper_3_r", "lower_1_r", "lower_2_r", "lower_3_r")  # numbered from the middle line out
SECTION_OF = {"head": "head", "body": "body", **{name: f"{name.split('_')[0]}_r" for name in LIMBS}}
# The gun: in the cleft between the head's two lobes, level with their front edges. Beyond this swing the head is in the way.
GUN_AT, GUN_SWING_DEG = (0.0, -13.0, 46.0), 30.0
GUN_WEAPON = "shadow_scout_bolt"
BODY_TOLERANCE_M = 1.5
LIMB_SHAPES, BODY_SHAPES, HEAD_SHAPES = 12, 36, 16
FILLING_M = 2.5
OVERLAP_M = 1.5  # a piece's collision reaches this far into its neighbor's


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return source.missing(MODEL_FILE)


@functools.lru_cache(maxsize=1)
def reference() -> np.ndarray:
    """The model as downloaded, in the ship's frame."""
    return source.read(MODEL_FILE, MAPPING, LENGTH_M)


def in_back_pit(points: np.ndarray, reach: float = 1.0) -> np.ndarray:
    """Which points of the back lie in the pit there or on its lip, or within ``reach`` times its size."""
    x, z = (points[:, 0] - PIT_AT[0]) / PIT_HALF[0], (points[:, 2] - PIT_AT[1]) / PIT_HALF[1]
    return (x * x + z * z < reach * reach) & (points[:, 1] > PIT_Y[0]) & (points[:, 1] < PIT_Y[1])


@functools.lru_cache(maxsize=1)
def shell() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The rounded hull: points, faces and normals, mirrored in x to the last face."""
    points, faces = source.whole(*source.half(reference()))
    pit = in_back_pit(points)
    points = smooth_mesh.eased(points, pit, in_back_pit(points, 1.7) & ~pit)
    points, faces = source.whole(*source.skin(*smooth_mesh.rounded(points, faces, STEPS, FILL), TRIANGLES))
    return points, faces, source.smooth_normals(points, faces)


def limbs_of(points: np.ndarray, faces: np.ndarray, reach_m: float = 0.0) -> np.ndarray:
    """The starboard limb (an index into ``LIMBS``) each face belongs to, -1 for all the others. Past the heights where they leave
    the body the limbs are apart, whichever way they bend: each is one connected run of faces. ``reach_m`` lets them reach that
    far into the body."""
    middles = points[faces].mean(axis=1)
    out = np.full(len(faces), -1)
    for first, beyond in ((0, middles[:, 1] > UPPER_Y - reach_m), (3, middles[:, 1] < LOWER_Y + reach_m)):
        rows = np.flatnonzero(beyond & (middles[:, 0] > 0.0))
        label = stl_clean.shell_labels(faces[rows], len(points))
        names, count = np.unique(label, return_counts=True)
        largest = names[np.argsort(-count)[:3]]  # the rest are lone faces at the cut
        roots = [np.sort(np.abs(middles[rows[label == name], 1]))[:20].max() for name in largest]
        foot = [middles[rows[label == name]][np.abs(middles[rows[label == name], 1]) <= root, 0].mean() for name, root in zip(largest, roots, strict=True)]
        for index, name in enumerate(largest[np.argsort(foot)]):
            out[rows[label == name]] = first + index
    return out


def filling() -> np.ndarray:
    """Points inside the starboard half of the head and the body, ``FILLING_M`` apart. They tell the collision's fit the ship's
    inside from a hollow. A line up through the closed shell is inside it between every odd crossing and the next."""
    tris = reference()
    a, b, c = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    area = b[:, 0] * c[:, 2] - b[:, 2] * c[:, 0]
    ok = np.abs(area) > 1e-12
    a, b, c, area = a[ok], b[ok], c[ok], area[ok]
    levels = np.arange(LOWER_Y, UPPER_Y, FILLING_M)
    out = []
    for x in np.arange(0.6, 52.0, FILLING_M):
        for z in np.arange(0.3, 184.0, FILLING_M):
            dx, dz = x - a[:, 0], z - a[:, 2]
            u, w = (dx * c[:, 2] - dz * c[:, 0]) / area, (b[:, 0] * dz - b[:, 2] * dx) / area
            hit = (u >= 0.0) & (w >= 0.0) & (u + w <= 1.0)
            crossings = a[hit, 1] + u[hit] * b[hit, 1] + w[hit] * c[hit, 1]
            y = levels[(crossings[None, :] > levels[:, None]).sum(axis=1) % 2 == 1]
            out.append(np.stack([np.full(len(y), x), y, np.full(len(y), z)], axis=1))
    return np.concatenate(out)


def gun() -> list[cp.Hardpoint]:
    """The one gun: small rapid bolts from the cleft in the head, no turret to see."""
    # It stands on the bow like a turret on a deck, so it turns onto its target by itself instead of waiting for the ship to line up.
    params = {"weapon": GUN_WEAPON, "traverse_deg": 180.0, "elevation_deg": [90.0 - GUN_SWING_DEG, 90.0], "barrel_m": 0.0, "barrels": 1}
    return [cp.Hardpoint("bolt_head", cp.TURRET, GUN_AT, (0.0, 1.0, 0.0), (0.0, 0.0, -1.0), params),
            cp.Hardpoint("seat_bolt_head", cp.SEAT, GUN_AT, (0.0, 0.0, -1.0), (0.0, 1.0, 0.0))]


def _mirrored_shapes(name: str, points: np.ndarray, tolerance_m: float, most: int, filling: np.ndarray) -> list[col.Shape]:
    """A middle piece's convex hulls: the starboard half's, each with its mirror."""
    out = []
    for shape in organic.convex_pieces(name, points[points[:, 0] >= -0.01], tolerance_m, most // 2, filling[filling[:, 0] >= 0.0]):
        out += [shape.renamed(f"{shape.name}_r"), shape.mirrored("x").renamed(f"{shape.name}_l")]
    return out


def limb_shapes(name: str, points: np.ndarray, faces: np.ndarray, most: int = LIMB_SHAPES) -> list[col.Shape]:
    """A limb's convex hulls: bands of its skin, as long as each other along it from its open root to its tip, so that they
    follow its arch."""
    used, faces = np.unique(faces, return_inverse=True)
    points, faces = points[used], faces.reshape(-1, 3)
    edges, sides = np.unique(np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1), axis=0, return_counts=True)
    along = np.full(len(points), np.inf)
    along[edges[sides == 1]] = 0.0  # the root's rim
    length = np.linalg.norm(points[edges[:, 0]] - points[edges[:, 1]], axis=1)
    while True:
        before = along.copy()
        np.minimum.at(along, edges[:, 0], before[edges[:, 1]] + length)
        np.minimum.at(along, edges[:, 1], before[edges[:, 0]] + length)
        if np.array_equal(before, along):
            break
    band = np.minimum((along[faces].mean(axis=1) / along.max() * most).astype(int), most - 1)
    return [col.hull(f"{name}_{k:02d}", points[np.unique(faces[band == k])]) for k in range(most) if (band == k).any()]


def modules(material: Material) -> list[cp.Module]:
    """The head, the body and the starboard limbs, each in its section; the framework mirrors the limbs."""
    points, faces, normals = shell()
    mesh = Mesh(points, faces, np.zeros(len(faces), dtype=np.int64), (material,), vertex_normal=normals)
    middles = mesh.face_centroids()
    limb = limbs_of(points, faces)
    port = limbs_of(points * [-1.0, 1.0, 1.0], faces) >= 0
    label = np.where(limb >= 0, 2 + limb, np.where(middles[:, 2] < HEAD_Z, 0, 1))
    label = np.where((limb < 0) & port, 2 + len(LIMBS), label)  # the framework makes these
    cuts = organic.split(mesh, label, 3 + len(LIMBS))[:-1]
    core = (points[:, 1] < UPPER_Y + OVERLAP_M) & (points[:, 1] > LOWER_Y - OVERLAP_M)
    grid, reaching = filling(), limbs_of(points, faces, OVERLAP_M)
    out = []
    for name, cut in zip(("head", "body", *LIMBS), cuts, strict=True):
        if name == "head":
            made = _mirrored_shapes(name, points[core & (points[:, 2] < HEAD_Z + OVERLAP_M)], BODY_TOLERANCE_M, HEAD_SHAPES, grid[grid[:, 2] < HEAD_Z + OVERLAP_M])
        elif name == "body":
            made = _mirrored_shapes(name, points[core & (points[:, 2] > HEAD_Z - OVERLAP_M)], BODY_TOLERANCE_M, BODY_SHAPES, grid[grid[:, 2] > HEAD_Z - OVERLAP_M])
        else:
            made = limb_shapes(name, points, faces[reaching == LIMBS.index(name)])
        piece = cp.module(name, cut, made, gun() if name == "head" else (), None, cp.SKIN_HULL).in_section(SECTION_OF[name])
        out.append(piece.on_side(cp.RIGHT) if name in LIMBS else piece)
    return out


__all__ = ["GUN_AT", "GUN_SWING_DEG", "GUN_WEAPON", "LENGTH_M", "LIMBS", "MAPPING", "MODEL_FILE", "SECTION_OF", "TRIANGLES", "gun", "filling", "in_back_pit",
           "limb_shapes", "limbs_of", "missing", "modules", "reference", "shell"]
