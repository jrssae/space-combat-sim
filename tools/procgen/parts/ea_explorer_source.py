"""The Explorer's source model, the faces its hull draws (``parts/ea_explorer_hull.py`` builds the hull).

The model is a Thingiverse print model (docs/third-party.md, "Reference-derived data"), committed as downloaded in
``assets/source/ea_explorer/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``), the asset cannot be
built.

It is 638 shells pushed into each other, a third of them open at an end. Each shell is drawn where the model has it, its open ends closed
(:func:`closed`), the round parts with more sides (:data:`CURVED`), and faces of two shells in one plane set a little apart so they do not
flicker. Left out is the model's own middle, a closed drum and a module with four broad vanes: the show has a toothed wheel and two pairs of
thin vanes there (``parts/ea_explorer_middle.py``), and the truss, which the model stops at the drum, runs on through it with bays of its own
(:func:`bays_through`). What each shell is comes from the measured table (``parts/ea_explorer_data/shells.json``, written by
``tools/refview/ea_explorer_measure.py``).
"""

from __future__ import annotations

import functools
import importlib.util
import json
from pathlib import Path

import numpy as np

from ..core import coplanar, stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import refined, skinned, turned

MODEL_FILE = REPO_ROOT / "assets" / "source" / "ea_explorer" / "EA_Explorer_class.stl"
DATA = Path(__file__).with_name("ea_explorer_data") / "shells.json"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
LENGTH_M = 6103.0
FLAT_CREASE_DEG = 25.0  # faces of a flat-sided part that meet at more than this shade apart
ROUND_CREASE_DEG = 48.0
LEFT_OUT = ("drum", "mid", "plate", "stray")
# The curved parts: how far the curve may stand off a side (m) and how much a side may turn (degrees) before it is halved.
CURVED = {"tank": (0.12, 12.0), "belly_tank": (0.12, 14.0), "panel": (0.15, 8.0)}
TURNED_DEG = {"tube": 9.0, "nozzle": 9.0, "main_tube": 20.0}  # parts turned round an axis along the ship: the widest side they keep
SMOOTH = ("dome", "fin", "pod")
RINGS = ("hall_rib", "bay_rib")  # frames open to the wall they stand on: their two open edges are joined
WELD_M = 1e-2
# The truss: the last post ahead of the model's drum, the first behind its mid module, and how many bays go between; each is the bay between
# these two posts, a little shorter.
GAP_Z, GAP_BAYS, BAY_Z = (2469.5, 4122.0), 8, (2043.0, 2256.0)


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
    """The shells of the model the ship draws."""
    return [e for e in table()["shells"] if e["name"] not in LEFT_OUT]


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import ea_explorer_measure as measure  # noqa: PLC0415

    return measure.ship()


# --- mending -----------------------------------------------------------------------------------------------------------------------
def open_loops(tris: np.ndarray) -> list[np.ndarray]:
    """The open edges of a shell as closed loops of corners, walked so that a face filling one looks out as the faces round it do."""
    v, f = stl_clean.welded(tris, WELD_M)
    edges = np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    _, first, count = np.unique(np.sort(edges, axis=1), axis=0, return_index=True, return_counts=True)
    after: dict[int, list[int]] = {}
    for a, b in edges[np.sort(first[count == 1])].tolist():
        after.setdefault(b, []).append(a)
    out = []
    while after:
        path = [min(after)]
        while path[-1] in after:
            here = path[-1]
            to = after[here].pop()
            if not after[here]:
                del after[here]
            if to in path:  # a loop closes: two may touch in one corner
                k = path.index(to)
                out.append(v[path[k:]])
                path = path[: k + 1]
            else:
                path.append(to)
    return out


def closed(tris: np.ndarray, ring: bool = False) -> np.ndarray:
    """A shell with its open ends filled. A ``ring``'s two open edges, one at its front and one at its back, are joined to each other."""
    loops = open_loops(tris)
    if ring and len(loops) == 2 and len(loops[0]) == len(loops[1]):
        a, b = loops
        b = b[::-1]
        k = int(np.argmin(((b - a[0]) ** 2).sum(axis=1)))
        b = np.roll(b, -k, axis=0)
        a1, b1 = np.roll(a, -1, axis=0), np.roll(b, -1, axis=0)
        return np.concatenate([tris, np.stack([a, a1, b1], axis=1), np.stack([a, b1, b], axis=1)])
    caps = []
    for loop in loops:
        middle = np.broadcast_to(loop.mean(axis=0), loop.shape)
        caps.append(np.stack([middle, loop, np.roll(loop, -1, axis=0)], axis=1))
    whole = np.concatenate([tris, *caps])
    n = np.cross(whole[:, 1] - whole[:, 0], whole[:, 2] - whole[:, 0])
    return whole[np.sqrt((n * n).sum(axis=1)) > 1e-3]


def turned_out(tris: np.ndarray) -> np.ndarray:
    """A closed shell with its faces looking out: some of the model's are inside out."""
    p = tris - tris.mean(axis=(0, 1))
    return tris if float((p[:, 0] * np.cross(p[:, 1], p[:, 2])).sum()) > 0.0 else tris[:, ::-1]


def bays_through() -> list[tuple[dict, np.ndarray]]:
    """The truss's bays the model leaves out inside its drum: its own bay ahead of the drum, set again and again."""
    tris, labels = reference()
    bay = [e for e in entries() if e["name"] in ("post", "brace", "node") and e["box"][2] > BAY_Z[0] - 20.0 and e["box"][5] < BAY_Z[1] + 20.0]
    bay = [e for e in bay if 0.5 * (e["box"][2] + e["box"][5]) > BAY_Z[0] + 10.0]
    step = (GAP_Z[1] - GAP_Z[0]) / GAP_BAYS
    share = step / (BAY_Z[1] - BAY_Z[0])
    out = []
    for k in range(GAP_BAYS):
        for e in bay:
            last = e["name"] in ("post", "node") and 0.5 * (e["box"][2] + e["box"][5]) > BAY_Z[1] - 20.0
            if last and k == GAP_BAYS - 1:
                continue  # the model's own post stands there
            p = tris[labels == e["id"]].copy()
            p[..., 2] = GAP_Z[0] + k * step + (p[..., 2] - BAY_Z[0]) * share
            lo, hi = p.min(axis=(0, 1)), p.max(axis=(0, 1))
            out.append(({**e, "id": f"{e['id']}_{k}", "box": [round(float(v), 2) for v in (*lo, *hi)]}, p))
    return out


# --- what is drawn -----------------------------------------------------------------------------------------------------------------
def skin_of(entry: dict, tris: np.ndarray) -> np.ndarray:
    """A part's faces as drawn, (n, 3, 6): each corner's place and its normal."""
    name, box = entry["name"], entry["box"]
    if name in TURNED_DEG:
        axis = (0.5 * (box[0] + box[3]), 0.5 * (box[1] + box[4]))
        skin = skinned(turned(tris, axis, TURNED_DEG[name]), ROUND_CREASE_DEG, by_area=True)
    elif name in CURVED:
        off, turn = CURVED[name]
        skin = refined(tris, off, turn, rounds=1, crease_deg=ROUND_CREASE_DEG, least_m=1.0, by_area=True)
    else:
        skin = skinned(tris, ROUND_CREASE_DEG if name in SMOOTH else FLAT_CREASE_DEG)
    return np.concatenate(skin.corners(), axis=2)


def cut(soup: np.ndarray, axis: int, at: float, above: bool) -> np.ndarray:
    """The part of a soup, corners and all they carry alike, on one side of a plane across an axis."""
    sign = 1.0 if above else -1.0
    out = []
    side = sign * (soup[..., axis] - at)
    whole = (side >= -1e-6).all(axis=1)
    out.append(soup[whole])
    crossed = ~whole & (side > 1e-6).any(axis=1)
    for tri, d in zip(soup[crossed], side[crossed], strict=True):
        ring = []
        for i in range(3):
            j = (i + 1) % 3
            if d[i] >= 0.0:
                ring.append(tri[i])
            if (d[i] >= 0.0) != (d[j] >= 0.0):
                ring.append(tri[i] + (tri[j] - tri[i]) * d[i] / (d[i] - d[j]))
        out.append(np.array([[ring[0], ring[k], ring[k + 1]] for k in range(1, len(ring) - 1)]))
    return np.concatenate(out)


@functools.lru_cache(maxsize=1)
def drawn() -> list[tuple[dict, np.ndarray]]:
    """Every shell as drawn with its table entry, no two shells' faces left in one plane to flicker."""
    tris, labels = reference()
    found = [(e, tris[labels == e["id"]]) for e in entries()] + bays_through()
    whole = [turned_out(closed(stl_clean.cleaned(p), e["name"] in RINGS)) for e, p in found]
    pieces = coplanar.separate_pieces(whole)
    return [(e, skin_of(e, p)) for (e, _), p in zip(found, pieces, strict=True)]


__all__ = ["CURVED", "DATA", "LEFT_OUT", "LENGTH_M", "LFS_POINTER", "MODEL_FILE", "bays_through", "closed", "cut", "drawn", "entries", "missing", "open_loops", "reference",
           "skin_of", "table"]
