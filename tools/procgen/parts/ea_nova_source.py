"""The EA Nova's source model, the faces its hull draws (``parts/ea_nova_hull.py`` builds the hull).

The model is a Thingiverse print model of the Nova without guns (docs/third-party.md, "Reference-derived data"), committed as
downloaded in ``assets/source/ea_nova/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``), the
asset cannot be built.

Its 1 154 shells are drawn each where the model has it, but for two nothing can see (:data:`HIDDEN`), and none is mirrored: the two
sides of the bow differ. Faces of two shells in one plane are set a little apart so they do not flicker, the few small parts that hang
free are seated (:data:`SEATED`) and the round parts get more sides (:data:`TURNED`, :data:`CURVED`); every other corner of the model
stays where it is. What each shell is comes from the measured table (``parts/ea_nova_data/shells.json``, written by
``tools/refview/ea_nova_measure.py``).
"""

from __future__ import annotations

import functools
import importlib.util
import json
from pathlib import Path

import numpy as np

from ..core import coplanar, shell_close, stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import refined, skinned, turned

MODEL_FILE = REPO_ROOT / "assets" / "source" / "ea_nova" / "EA_Nova_class_destroyer.stl"
DATA = Path(__file__).with_name("ea_nova_data") / "shells.json"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
FLAT_CREASE_DEG = 30.0  # faces of a flat-sided part that meet at more than this shade apart: a chamfer keeps its edges
ROUND_CREASE_DEG = 52.0
# The round parts: turned ones by the axis they are round (0 x, 1 y, 2 z) and the widest side they keep (degrees); bent or domed ones by
# how far the curve may stand off a side (m) and how much a side may turn.
TURNED = {"canister": (0, 20.0), "dome": (1, 16.0), "ball": (1, 16.0), "boom": (2, 16.0), "chin_tube": (2, 16.0), "aerial": (2, 20.0), "mast": (1, 26.0),
          "engine": (2, 6.0), "corner_pod": (2, 9.0)}  # fmt: skip
# The parts the model leaves a hair off what they stand on, by shell, and the move (m) that seats them; and the two that lie wholly inside
# an engine's drum, where nothing sees them.
_BARS = (2392, 2394, 2396, 2398, 2400, 2402, 2404, 2406, 2569, 2571, 16769, 16771, 16773, 16775, 16777, 16779, 16781, 16783, 17047, 17049)
SEATED = {**dict.fromkeys(_BARS, (0.0, -0.15, 0.0)), 12075: (0.12, -0.28, 0.0), 11886: (0.75, -0.43, 0.04)}
HIDDEN = (3687, 14033)
# The shells the model leaves open where the hole shows (the wedge blocks ahead of the brackets, the finned fittings on the hangar's flanks):
# filled, or the eye would see out through their far walls.
OPEN = (1105, 1421, 13884, 13886, 576, 962, 17103, 17133)
CURVED = {"tank": (0.05, 12.0), "capsule": (0.05, 14.0), "retro": (0.05, 12.0), "pipe": (0.06, 26.0)}


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    where = path.relative_to(REPO_ROOT).as_posix() if path.is_relative_to(REPO_ROOT) else str(path)
    if not path.is_file():
        return f"its source model is not on this machine ({where})"
    with path.open("rb") as f:
        if f.read(len(LFS_POINTER)).startswith(LFS_POINTER):
            return f"its source model has not been fetched ({where} is a Git LFS pointer; run `git lfs pull`)"
    if importlib.util.find_spec("PIL") is None:
        return "Pillow, which the measure script's readers import, is not installed"
    return ""


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


def entries() -> list[dict]:
    """The table's shells."""
    return table()["shells"]


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import ea_nova_measure as measure  # noqa: PLC0415

    return measure.ship()


def clipped(soup: np.ndarray, axis: int, at: float, above: bool) -> np.ndarray:
    """The part of the triangles on one side of the plane ``axis = at``. A corner is a row of numbers, its place first, and what follows
    (a normal) is blended along the cut edge. Both sides of a cut get the same corners on it."""
    side = (soup[..., axis] - at) * (1.0 if above else -1.0)
    across = (side.max(axis=1) > 0.0) & (side.min(axis=1) < 0.0)
    out = [soup[(side >= 0.0).all(axis=1) & (side.max(axis=1) > 0.0)]]
    for tri, d in zip(soup[across], side[across], strict=True):
        ring = []
        for k in range(3):
            a, b, da, db = tri[k], tri[(k + 1) % 3], d[k], d[(k + 1) % 3]
            if da >= 0.0:
                ring.append(a)
            if da * db < 0.0:
                low, high, dl, dh = (a, b, da, db) if tuple(a) < tuple(b) else (b, a, db, da)  # the same sum from either side
                point = low + (high - low) * (dl / (dl - dh))
                point[axis] = at
                ring.append(point)
        out += [np.stack([ring[0], ring[k], ring[k + 1]])[None] for k in range(1, len(ring) - 1)]
    return np.concatenate(out)


def _round(name: str, tris: np.ndarray) -> np.ndarray:
    """A turned part with more sides, whichever axis it is round."""
    axis, turn = TURNED[name]
    order = [(axis + 1) % 3, (axis + 2) % 3, axis]  # a cyclic swap: the faces keep their winding
    own = tris[..., order]
    lo, hi = own.reshape(-1, 3).min(axis=0), own.reshape(-1, 3).max(axis=0)
    back = [order.index(k) for k in range(3)]
    return turned(own, tuple(0.5 * (lo + hi)[:2]), turn)[..., back]


def _drawn(name: str, tris: np.ndarray) -> np.ndarray:
    """A shell's faces as drawn, (n, 3, 6): each corner's place and its normal."""
    if name in CURVED:
        off, turn = CURVED[name]
        skin = refined(tris, off, turn, rounds=1, crease_deg=ROUND_CREASE_DEG, least_m=0.4)
    elif name in TURNED:
        skin = skinned(_round(name, tris), 35.0, by_area=True)
    else:
        skin = skinned(tris, ROUND_CREASE_DEG if name == "rod" else FLAT_CREASE_DEG)
    return np.concatenate(skin.corners(), axis=2)


@functools.lru_cache(maxsize=1)
def drawn() -> list[tuple[dict, np.ndarray]]:
    """Every shell as drawn with its table entry, no two shells' faces left in one plane to flicker."""
    tris, labels = reference()
    order = np.argsort(labels, kind="stable")
    tris, labels = tris[order], labels[order]
    own = {int(i): (shell_close.closed if int(i) in OPEN else stl_clean.cleaned)(tris[a:b]) + np.asarray(SEATED.get(int(i), (0.0, 0.0, 0.0))) for i, a, b in _runs(labels)}
    kept = [e for e in entries() if e["id"] not in HIDDEN]
    pieces = coplanar.separate_pieces([own[e["id"]] for e in kept])
    return [(e, _drawn(e["name"], p)) for e, p in zip(kept, pieces, strict=True)]


def _runs(labels: np.ndarray) -> list[tuple[int, int, int]]:
    ids, first = np.unique(labels, return_index=True)
    return list(zip(ids.tolist(), first.tolist(), [*first[1:].tolist(), len(labels)], strict=True))


__all__ = ["CURVED", "DATA", "LFS_POINTER", "MODEL_FILE", "TURNED", "clipped", "drawn", "entries", "missing", "reference", "table"]
