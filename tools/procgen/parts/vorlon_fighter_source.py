"""The Vorlon fighter's source model, the faces its hull draws (``parts/vorlon_fighter.py`` builds the parts).

The model is "Badhaircut55"'s print model of the Vorlon light fighter with its petals open (Thingiverse thing:4238775, CC BY-NC-SA 4.0;
docs/third-party.md, "Reference-derived data"), kept as downloaded in ``assets/source/vorlon_fighter/`` under Git LFS. Where the file there
is still an LFS pointer (a clone without ``git lfs``), the asset cannot be built.

Frame: x to starboard, y up, z aft from the tendrils' tips, meters at ``LENGTH_M``; x and y are zero on the ship's own axis. The file is
39 shells laid into each other, and round the axis everything comes in fours, a quarter turn apart:

* the **body**, a tube open at the bow, with rings and sixteen slots at its stern: 23 shells that meet rim to rim;
* four **lobes** along the body, each running out ahead in a long **tendril**, at the top, the bottom and the sides;
* four **petals** between them on the diagonals, each on its **arm**.

Every shell is drawn as it is but for three things: the body's are joined into one, the holes the modeler left (the tendrils' roots, the
arms' ends, two nicks in each petal) are closed, and the petals, whose faces are far smaller than their curves need, are thinned.
"""

from __future__ import annotations

import functools
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from .minbari_nial_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "vorlon_fighter" / "Vorlon_Light_Fighter_pedals_open.stl"
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft: the tendrils lead
LENGTH_M = 36.0
CREASE_DEG = 40.0  # faces that meet at more than this shade apart

# What each shell is, by its triangle count; the rest are the body: its tube, the floor of its mouth, the stern's rings and slots.
KINDS = {3962: "petal", 512: "arm", 1408: "tendril", 3616: "lobe"}
ARM_REACH_M = 6.0  # a stern ring has as many faces as an arm, and does not reach this far from the axis
JOIN_M = 0.03  # the body's shells meet at rims this near each other
QUARTERS = {"top": 90.0, "r": 0.0, "bottom": -90.0, "l": 180.0}  # the lobes' and tendrils' planes round the axis, degrees
DIAGONALS = {"tr": 45.0, "br": -45.0, "bl": -135.0, "tl": 135.0}  # and the petals'
PETAL_FACES = 2650  # a petal's faces once thinned


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(path)


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, untouched, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    raw, _ = refview.read_stl(MODEL_FILE)
    tris, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    _, label = np.unique(refview.shells(tris), return_inverse=True)
    label = label.reshape(-1)
    body = tris[label == int(np.flatnonzero(np.bincount(label) == 3104)[0])].reshape(-1, 3)
    middle = 0.5 * (body.min(axis=0) + body.max(axis=0))
    return tris - np.array([middle[0], middle[1], tris[..., 2].min()]), label


def _where(tris: np.ndarray, planes: dict[str, float]) -> str:
    """The plane round the axis a shell stands in."""
    p = tris.reshape(-1, 3)
    x, y = 0.5 * (p.min(axis=0) + p.max(axis=0))[:2]
    turn = np.degrees(np.arctan2(y, x))
    return min(planes, key=lambda k: abs((turn - planes[k] + 180.0) % 360.0 - 180.0))


def _sides(faces: np.ndarray) -> np.ndarray:
    return np.stack([faces, np.roll(faces, -1, axis=1)], axis=2).reshape(-1, 2)


def _alone(faces: np.ndarray, count: int) -> np.ndarray:
    """The edges only one face has, each in that face's direction."""
    sides = _sides(faces)
    return sides[~np.isin(sides[:, 1] * count + sides[:, 0], sides[:, 0] * count + sides[:, 1])]


def joined(tris: np.ndarray) -> np.ndarray:
    """Shells that meet rim to rim made one: each corner on a rim goes to the first other rim corner within ``JOIN_M``."""
    points, faces = stl_clean.welded(tris)
    rim = np.unique(_alone(faces, len(points)))
    at = points[rim]
    near = ((at[:, None] - at[None]) ** 2).sum(axis=2) < JOIN_M**2
    points = points.copy()
    points[rim] = at[near.argmax(axis=1)]
    return stl_clean.cleaned(points[faces])


def unpinched(tris: np.ndarray) -> np.ndarray:
    """The faces without those on an edge that three or more share."""
    points, faces = stl_clean.welded(tris)
    sides = np.sort(_sides(faces), axis=1)
    _, inverse, uses = np.unique(sides[:, 0] * len(points) + sides[:, 1], return_inverse=True, return_counts=True)
    return tris[(uses[inverse.reshape(-1)] <= 2).reshape(-1, 3).all(axis=1)]


def closed(tris: np.ndarray, most_edges: int | None = None) -> np.ndarray:
    """The faces with every hole in them closed: a fan from the middle of its rim. The rims are the edges one face alone has. Holes with a
    longer rim than ``most_edges`` stay open (one buried in another part, where a fan would stand in the way)."""
    tris = unpinched(tris)
    points, faces = stl_clean.welded(tris)
    alone = _alone(faces, len(points))
    after: dict[int, list[int]] = {}
    for a, b in alone.tolist():
        after.setdefault(a, []).append(b)
    new = []
    while after:
        start = min(after)
        rim, at = [start], after[start].pop()
        while at != start:
            rim.append(at)
            if at not in after or not after[at]:
                break  # a rim that runs out: closed with a straight edge
            at = after[at].pop()
        after = {k: v for k, v in after.items() if v}
        ring = points[rim]
        if len(rim) == 3:
            new.append(ring[::-1][None])
        elif len(rim) > 3 and (most_edges is None or len(rim) <= most_edges):
            new.append(np.stack([np.roll(ring, -1, axis=0), ring, np.broadcast_to(ring.mean(axis=0), ring.shape)], axis=1))
    return stl_clean.cleaned(np.concatenate([tris, *new])) if new else tris


def turned(tris: np.ndarray, turn_deg: float) -> np.ndarray:
    """Points turned about the ship's axis by whole quarters."""
    x, y, z = np.moveaxis(np.asarray(tris, dtype=float), -1, 0)
    quarter = round(turn_deg / 90.0) % 4
    for _ in range(quarter):
        x, y = -y, x
    return np.stack([x, y, z], axis=-1)


@functools.lru_cache(maxsize=1)
def repaired() -> dict[str, np.ndarray]:
    """The ship's parts with the model's own faces, their holes closed, by name: ``body``, ``lobe_`` and ``tendril_`` with their
    quarter's name, ``petal_`` and ``arm_`` with their diagonal's."""
    tris, label = reference()
    parts: dict[str, np.ndarray] = {}
    body = []
    for k in range(int(label.max()) + 1):
        shell = tris[label == k]
        kind = KINDS.get(len(shell), "body")
        if kind == "body" or (kind == "arm" and np.abs(shell[..., :2]).max() < ARM_REACH_M):
            body.append(shell)
            continue
        plane = _where(shell, DIAGONALS if kind in ("petal", "arm") else QUARTERS)
        parts[f"{kind}_{plane}"] = closed(stl_clean.cleaned(shell))
    parts["body"] = closed(joined(np.concatenate(body)))
    return dict(sorted(parts.items()))


@functools.lru_cache(maxsize=1)
def shells() -> dict[str, np.ndarray]:
    """The parts as they are drawn: the repaired ones, but one petal is thinned, and turned round the axis for the others."""
    parts = dict(repaired())
    petal = stl_clean.thinned(parts["petal_tr"], PETAL_FACES)
    for name, at in DIAGONALS.items():
        parts[f"petal_{name}"] = turned(petal, at - DIAGONALS["tr"])
    return parts


def skin(tris: np.ndarray, crease_deg: float = CREASE_DEG) -> np.ndarray:
    """Faces with their corners' normals, (n, 3, 6)."""
    return np.concatenate(skinned(tris, crease_deg, by_area=True).corners(), axis=2)


__all__ = ["CREASE_DEG", "DIAGONALS", "LENGTH_M", "MAPPING", "MODEL_FILE", "PETAL_FACES", "QUARTERS", "closed", "missing", "reference", "repaired", "shells", "skin", "turned"]
