"""The Minbari Nial's source model, the faces its hull draws (``assets/minbari_nial.py`` builds the fighter).

The model is "Badhaircut55"'s print model of the Nial (Thingiverse thing:4220670, CC BY-NC-SA 4.0; docs/third-party.md,
"Reference-derived data"), kept as downloaded in ``assets/source/minbari_nial/`` under Git LFS. Where the file there is still an LFS
pointer (a clone without ``git lfs``), the asset cannot be built.

The file is a print plate: two whole Nials standing on their tails, 22 degrees off upright, among their supports and a base. One of
them is taken out: every support is a rod, a tapered tip, a ball or the plate, each kind with a triangle count of its own that no part
of the ship has (``SUPPORT_COUNTS``). What is left is 38 shells, exactly three-fold round the long axis, and each is one part of the
ship. They are drawn as they are, but for what nobody sees (a ball inside the nose, the half of the nose capsule deep in the body)
and the gun mouths, shallow cones in the model, which get a round bore (``bored``).

Frame: x to starboard, y up, z aft from the foremost point, meters at ``LENGTH_M``; x and y are zero on the ship's own axis.
"""

from __future__ import annotations

import functools
import importlib.util
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned

MODEL_FILE = REPO_ROOT / "assets" / "source" / "minbari_nial" / "Minbari_Nial_support2.stl"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
LENGTH_M = 16.0

SUPPORT_COUNTS = (60, 120, 180, 480, 540, 4944)  # rods, tapered tips, balls, the plate
TILT_COS, TILT_SIN = 0.9271838545667874, 0.374606593415912  # 22 degrees off upright, both ships
AXIS_AT = np.array([-7.63, -2.22, 51.27])  # a point on the drawn ship's axis, in the file's units
OTHER_AT = np.array([7.70, 26.66, 51.27])  # and on the other ship's, which leans the other way
FRAME = np.array([[-1.0, 0.0, 0.0], [0.0, TILT_COS, TILT_SIN], [0.0, TILT_SIN, -TILT_COS]])  # rows: starboard, up, aft

# What each shell is: its triangle count, and for the counts two kinds share, how far aft it starts (m).
KINDS = {1912: "tube", 350: "web", 1486: "rail", 2240: "body", 346: "petals", 1340: "spindles", 526: "pods", 3840: "nose"}
LEAF_FACES, LEAF, TAIL_LEAF = 1008, "leaf", "tail_leaf"
NOSE_BALL = 960  # the ball inside the nose: never seen
TAIL_LEAF_FROM_Z = 5.0
CENTRE_KINDS = ("body", "nose", "petals")
SECTORS = {"top": 90.0, "r": -30.0, "l": -150.0}  # the three arms' planes round the axis, degrees
NOSE_SEEN_TO_Z = 1.15  # aft of this the nose capsule lies deep in the body
CREASE_DEG = 38.0  # faces that meet at more than this shade apart

# The bores in the three gun mouths: the model's cone from the mouth's inner rim becomes a chamfer, a round tube and its floor.
BORE_R = 0.15
BORE_CHAMFER_M = 0.10
BORE_FLOOR_M = 0.55  # how deep the model's cone runs, at most
BORE_DEPTH_M = 0.45  # the floor's depth behind the mouth


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    where = path.relative_to(REPO_ROOT).as_posix() if path.is_relative_to(REPO_ROOT) else str(path)
    if not path.is_file():
        return f"its source model is not on this machine ({where})"
    with path.open("rb") as f:
        if f.read(len(LFS_POINTER)).startswith(LFS_POINTER):
            return f"its source model has not been fetched ({where} is a Git LFS pointer; run `git lfs pull`)"
    if importlib.util.find_spec("PIL") is None:
        return "Pillow, which the model readers import, is not installed"
    return ""


def _off_axis(points: np.ndarray, at: np.ndarray, along: np.ndarray) -> np.ndarray:
    v = points - at
    return np.linalg.norm(v - np.outer(v @ along, along), axis=1)


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """One Nial of the plate in the ship's frame, untouched: its triangles and each one's shell, 0 to 38."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    raw, _ = refview.read_stl(MODEL_FILE)
    _, label = np.unique(refview.shells(raw), return_inverse=True)
    label = label.reshape(-1)
    count = np.bincount(label)
    lo, hi = np.full((len(count), 3), np.inf), np.full((len(count), 3), -np.inf)
    np.minimum.at(lo, label, raw.min(axis=1))
    np.maximum.at(hi, label, raw.max(axis=1))
    middle = 0.5 * (lo + hi)
    nearer = _off_axis(middle, AXIS_AT, -FRAME[2]) < _off_axis(middle, OTHER_AT, FRAME[2] * [1.0, 1.0, -1.0])
    ship = np.isin(count, [*KINDS, LEAF_FACES, NOSE_BALL]) & nearer
    keep = ship[label]
    tris = (raw[keep] - AXIS_AT) @ FRAME.T
    z0, z1 = tris[..., 2].min(), tris[..., 2].max()
    tris[..., 2] -= z0
    _, own = np.unique(label[keep], return_inverse=True)
    return tris * (LENGTH_M / (z1 - z0)), own.reshape(-1)


def _kind(tris: np.ndarray) -> str:
    if len(tris) == LEAF_FACES:
        return TAIL_LEAF if tris[..., 2].min() > TAIL_LEAF_FROM_Z else LEAF
    return KINDS[len(tris)]


def _sector(tris: np.ndarray) -> str:
    """The arm a shell stands on, by where its box's middle lies round the axis."""
    p = tris.reshape(-1, 3)
    x, y = 0.5 * (p.min(axis=0) + p.max(axis=0))[:2]
    return "top" if y > abs(x) else ("r" if x > 0.0 else "l")


def _ring(tris: np.ndarray, z: float, middle: np.ndarray) -> np.ndarray:
    """The mouth's inner rim: the points of the cone's faces at its foremost station, in order round ``middle``."""
    p = np.unique(np.round(tris.reshape(-1, 3), 5), axis=0)
    p = p[np.abs(p[:, 2] - z) < 0.004]
    return p[np.argsort(np.arctan2(p[:, 1] - middle[1], p[:, 0] - middle[0]), kind="stable")]


def bored(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A rail with its mouth bored: ``(triangles, role per triangle, the mouth's middle)``. The model's cone goes; from the same
    rim a chamfer runs in to a round tube, ``BORE_R`` wide, whose floor the gun lights."""
    mouth_z = float(tris[..., 2].min())
    cone = mouths(tris, BORE_FLOOR_M)
    if not cone.any():
        raise ValueError("this rail's mouth is not the cone the bore replaces")
    fore = tris[tris[..., 2].min(axis=1) < mouth_z + 0.004].reshape(-1, 3)
    middle = np.append(0.5 * (fore.min(axis=0) + fore.max(axis=0))[:2], mouth_z)
    rim = _ring(tris[cone], mouth_z, middle)
    turn = np.arctan2(rim[:, 1] - middle[1], rim[:, 0] - middle[0])
    way = np.stack([np.cos(turn), np.sin(turn)], axis=1)

    def circle(z: float) -> np.ndarray:
        return np.column_stack([middle[:2] + BORE_R * way, np.full(len(way), z)])

    rings = [rim, circle(mouth_z + BORE_CHAMFER_M), circle(mouth_z + BORE_DEPTH_M)]
    faces, roles = [], []
    for k, (a, b) in enumerate(zip(rings, rings[1:], strict=False)):
        a1, b1 = np.roll(a, -1, axis=0), np.roll(b, -1, axis=0)
        faces += [np.stack([a, b, b1], axis=1), np.stack([a, b1, a1], axis=1)]
        roles += [("mouth", "bore")[k]] * (2 * len(a))
    floor = np.broadcast_to(np.append(middle[:2], mouth_z + BORE_DEPTH_M), (len(rim), 3))
    faces.append(np.stack([rings[-1], floor, np.roll(rings[-1], -1, axis=0)], axis=1))
    roles += ["gun_glow"] * len(rim)
    new = np.concatenate(faces)
    flat = np.cross(new[:, 1] - new[:, 0], new[:, 2] - new[:, 0])
    toward = middle - new.mean(axis=1)
    toward[:, 2] = -0.2  # out of the bore: to its middle line and ahead
    back = (flat * toward).sum(axis=1) < 0.0
    new[back] = new[back][:, ::-1]
    role = np.concatenate([np.full(int((~cone).sum()), "skin", dtype=object), np.array(roles, dtype=object)])
    return np.concatenate([tris[~cone], new]), role, middle


def split(tris: np.ndarray) -> list[np.ndarray]:
    """The faces' separate shells."""
    points, faces = stl_clean.welded(tris)
    label = stl_clean.shell_labels(faces, len(points))
    return [tris[label == k] for k in np.unique(label)]


def mouths(tris: np.ndarray, depth_m: float) -> np.ndarray:
    """Which faces of a tube, or of each of a pair, are the inside of its open bow end: they start there and face its middle line."""
    points, faces = stl_clean.welded(tris)
    label = stl_clean.shell_labels(faces, len(points))
    out = np.zeros(len(tris), dtype=bool)
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    for k in np.unique(label):
        own = label == k
        z0 = float(tris[own][..., 2].min())
        p = tris[own][tris[own][..., 2].min(axis=1) < z0 + 0.004].reshape(-1, 3)
        middle = 0.5 * (p.min(axis=0) + p.max(axis=0))
        way = tris.mean(axis=1) - middle
        out |= own & (tris[..., 2].max(axis=1) < z0 + depth_m) & ((normal[:, :2] * way[:, :2]).sum(axis=1) < 0.0) & (normal[:, 2] < 0.0)
    return out


@functools.lru_cache(maxsize=1)
def shells() -> dict[str, np.ndarray]:
    """The ship's parts as the model has them, cleaned, by name: ``body``, ``nose``, ``petals``, and each arm's ``<kind>_<sector>``;
    a part of several shells (the petals, an arm's two pods) is their faces together."""
    tris, own = reference()
    out: dict[str, list[np.ndarray]] = {}
    for k in range(int(own.max()) + 1):
        shell = tris[own == k]
        if len(shell) == NOSE_BALL:
            continue
        kind = _kind(shell)
        name = kind if kind in CENTRE_KINDS else f"{kind}_{_sector(shell)}"
        out.setdefault(name, []).append(stl_clean.cleaned(shell))
    return {name: np.concatenate(parts) for name, parts in sorted(out.items())}


def skin(tris: np.ndarray, crease_deg: float = CREASE_DEG) -> np.ndarray:
    """Faces with their corners' normals, (n, 3, 6)."""
    return np.concatenate(skinned(tris, crease_deg, by_area=True).corners(), axis=2)


__all__ = ["BORE_DEPTH_M", "BORE_R", "CENTRE_KINDS", "LENGTH_M", "MODEL_FILE", "NOSE_SEEN_TO_Z", "SECTORS", "bored", "missing", "mouths", "reference", "shells", "skin", "split"]
