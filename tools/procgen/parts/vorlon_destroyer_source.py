"""The Vorlon transport's source model, the faces its hull draws (``parts/vorlon_destroyer_hull.py`` builds the modules).

The model is "Badhaircut55"'s print model of the ship (Thingiverse thing:4394171, CC BY-NC-SA 4.0; docs/third-party.md, "Reference-derived
data"), kept as downloaded in ``assets/source/vorlon_destroyer/`` under Git LFS: the body, and one petal in its open and in its closed
place. Where a file there is still an LFS pointer (a clone without ``git lfs``), the asset cannot be built.

Frame: x to starboard, y up, z aft from the prongs' tips, meters at ``LENGTH_M``; x and y are zero on the ship's own axis. The body is 50
shells laid into each other, and round the axis everything comes in fours, a quarter turn apart, within 4 cm: so one of each kind is
read and turned for the other three. What changes on the way:

* the small holes the modeler left are closed; the long rims of the main lobes and the tube lobes stay open, buried in the head;
* the shells whose faces are far smaller than their curves need are thinned;
* the open petal widens toward its free end, to ``HORNS_M`` between its two horns, as in the show; the model's are 8.3 m apart.

The model's two petal files are one shape: closed, it has swung ``CLOSED_DEG`` about its hinge at the stern and drawn in across to a
little over half its width. The game moves the open petal the same way, so the closed file is only what that is scored against.
"""

from __future__ import annotations

import functools

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.portable_math import hypot
from .minbari_nial_source import missing as _missing
from .vorlon_fighter_source import closed, turned

FOLDER = REPO_ROOT / "assets" / "source" / "vorlon_destroyer"
BODY_FILE = FOLDER / "Vorlon_Destroyer_body.stl"
OPEN_FILE = FOLDER / "Vorlon_Destroyer_petal_open.stl"
CLOSED_FILE = FOLDER / "Vorlon_Destroyer_petal_closed.stl"
FILES = (BODY_FILE, OPEN_FILE, CLOSED_FILE)
MAPPING = ("-x", "+z", "+y")  # the body file's axes for starboard, up and aft: the prongs lead
LENGTH_M = 100.0
CLOSED_RIMS = 48  # a hole with no more edges than this is closed

# Each kind of shell round the axis: its faces in the file, where it starts (m from the tips) and how many faces it keeps. The first one
# found nearest starboard, and just above it, is read.
KINDS: dict[str, tuple[int, float, int]] = {
    "prong": (1216, 0.0, 1240),
    "pointed_lobe": (3616, 14.3, 1500),
    "fin": (384, 26.2, 384),
    "main_lobe": (8654, 30.0, 3000),
    "relief": (3616, 50.9, 420),
    "relief_strip": (1024, 49.4, 140),
    "relief_boss": (360, 53.9, 130),
    "relief_fin": (384, 53.5, 130),
    "tube_lobe": (1324, 52.5, 1360),
    "bracket": (44, 94.7, 44),
}
CORE_FACES, HEAD_FACES = 3964, 6270  # the two shells on the axis, by their faces in the file: the fore core and the head
CORE_KEEPS = 2600
LEAF_FACES, STRUT_FACES = 3962, 716  # a petal's two shells: the leaf and the strut under it
LEAF_KEEPS = 2650
QUARTERS = {"r": 0, "top": 1, "l": 2, "bottom": 3}  # quarter turns from starboard
# The petal's hinge at the stern, on the petal's own quarter: how far off the axis and its station; and how far it swings to lie closed.
HINGE_OUT_M, HINGE_Z, CLOSED_DEG = 6.48, 97.49, 35.5
CLOSED_WIDTH = 0.545  # how wide it is closed, as a share of its open width
HORNS_M = 18.0  # between the open petal's horns
WIDEN_FROM_M, WIDEN_POWER = 20.0, 4  # it widens from this far along it, seen from the hinge, and mostly at its end: its widest place stays 24 m across


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return next((reason for reason in map(_missing, FILES) if reason), "")


@functools.lru_cache(maxsize=1)
def _read() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    raw, _ = refview.read_stl(BODY_FILE)
    tris, scale = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    lo, hi = tris.min(axis=(0, 1)), tris.max(axis=(0, 1))
    ends = float(raw[..., 1].max() - raw[..., 1].min())
    petals = []
    for file in (OPEN_FILE, CLOSED_FILE):
        petal, _ = refview.read_stl(file)
        # The petals' files lie the other way round, their origin on the ship's axis where the body's file has its aft end.
        petals.append(np.stack([petal[..., 0], petal[..., 2], ends - (petal[..., 1] + float(raw[..., 1].max()))], axis=-1) * scale)
    return tris - np.array([0.5 * (lo[0] + hi[0]), 0.5 * (lo[1] + hi[1]), lo[2]]), *petals


def _labels(tris: np.ndarray) -> np.ndarray:
    from tools.refview import refview  # noqa: PLC0415

    return np.unique(refview.shells(tris), return_inverse=True)[1].reshape(-1)


def body() -> np.ndarray:
    """The model's body, untouched, in the ship's frame."""
    return _read()[0]


def file_petal(is_open: bool) -> np.ndarray:
    """The model's starboard petal, untouched, in its open or its closed place."""
    return turned(_read()[1 if is_open else 2], 90.0)


@functools.lru_cache(maxsize=1)
def _kinds() -> dict[str, np.ndarray]:
    """One shell of each kind with the model's own faces, the starboard one (of a kind on the diagonals, the upper starboard one)."""
    tris = body()
    label = _labels(tris)
    shells = [tris[label == k] for k in range(int(label.max()) + 1)]
    out: dict[str, np.ndarray] = {}
    for name, (faces, start, _) in KINDS.items():
        fits = [s for s in shells if len(s) == faces and abs(float(s[..., 2].min()) - start) < 0.2]
        middle = lambda s: 0.5 * (s.min(axis=(0, 1)) + s.max(axis=(0, 1)))  # noqa: E731
        starboard = [s for s in fits if middle(s)[0] > 0.0 and middle(s)[1] > -0.01 and middle(s)[1] <= middle(s)[0] + 0.01]
        if not starboard:
            raise ValueError(f"the model has no {name} to starboard")
        out[name] = min(starboard, key=lambda s: abs(float(middle(s)[1]))) if name != "relief_strip" else starboard[0]
    for name, faces in (("core", CORE_FACES), ("head", HEAD_FACES)):
        out[name] = next(s for s in shells if len(s) == faces)
    return out


def widened(points: np.ndarray) -> np.ndarray:
    """The open starboard petal's points spread across toward its free end, to ``HORNS_M`` between its horns."""
    out = np.array(points, dtype=float)
    along = hypot(out[..., 0] - HINGE_OUT_M, out[..., 2] - HINGE_Z)
    horn, half = _horn()
    share = np.clip((along - WIDEN_FROM_M) / (horn - WIDEN_FROM_M), 0.0, 1.0)
    out[..., 1] *= 1.0 + (0.5 * HORNS_M / half - 1.0) * share**WIDEN_POWER
    return out


@functools.lru_cache(maxsize=1)
def _horn() -> tuple[float, float]:
    """How far from the hinge the model's open petal's horns lie, and how far off its middle."""
    p = file_petal(True).reshape(-1, 3)
    along = hypot(p[:, 0] - HINGE_OUT_M, p[:, 2] - HINGE_Z)
    at = int(along.argmax())
    return float(along[at]), abs(float(p[at, 1]))


def shut(points: np.ndarray, share: float = 1.0) -> np.ndarray:
    """The starboard petal's points with it ``share`` of the way closed, as the game moves it."""
    turn = np.radians(CLOSED_DEG * share)
    x, y, z = np.moveaxis(np.asarray(points, dtype=float), -1, 0)
    out, aft = x - HINGE_OUT_M, z - HINGE_Z
    c, s = float(np.cos(turn)), float(np.sin(turn))
    return np.stack([HINGE_OUT_M + c * out + s * aft, y * (1.0 + (CLOSED_WIDTH - 1.0) * share), HINGE_Z - s * out + c * aft], axis=-1)


@functools.lru_cache(maxsize=1)
def petal() -> tuple[np.ndarray, np.ndarray]:
    """The open starboard petal as drawn: its leaf and its strut."""
    tris = file_petal(True)
    label = _labels(tris)
    parts = {len(tris[label == k]): tris[label == k] for k in range(2)}
    leaf = stl_clean.thinned(closed(stl_clean.cleaned(parts[LEAF_FACES])), LEAF_KEEPS)
    return widened(leaf), closed(stl_clean.cleaned(parts[STRUT_FACES]))


@functools.lru_cache(maxsize=1)
def shells() -> dict[str, np.ndarray]:
    """One shell of each kind as drawn, their holes closed and thinned: the starboard ones, and ``core`` and ``head`` on the axis."""
    keeps = {**{name: keep for name, (_, _, keep) in KINDS.items()}, "core": CORE_KEEPS, "head": HEAD_FACES}
    return {name: stl_clean.thinned(closed(stl_clean.cleaned(tris), CLOSED_RIMS), keeps[name]) for name, tris in _kinds().items()}


__all__ = ["CLOSED_DEG", "CLOSED_WIDTH", "FILES", "HINGE_OUT_M", "HINGE_Z", "HORNS_M", "KINDS", "LENGTH_M", "QUARTERS", "body", "file_petal", "missing", "petal", "shells",
           "shut", "turned", "widened"]
