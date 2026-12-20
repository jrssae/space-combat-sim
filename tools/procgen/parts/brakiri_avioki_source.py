"""The Brakiri Avioki's source model, the faces its hull draws (``parts/brakiri_avioki_hull.py`` builds the hull).

The model is "Badhaircut55"'s print model of the Avioki (Thingiverse thing:4266853, CC BY-NC-SA 4.0), committed as downloaded in
``assets/source/brakiri_avioki/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still an LFS
pointer (a clone without ``git lfs``), the asset cannot be built.

The hull is one closed shell of 13 804 faces. Its starboard half is taken and mirrored, so the port twins of the cut sections fit (the
two sides differ by at most a meter or two on the spine), and its long facets are rounded (``core/curved_refine``): every corner of the
model stays where it is. What each small shell at the guns is comes from the measured table (``parts/brakiri_avioki_data/shells.json``,
written by ``tools/refview/brakiri_avioki_measure.py``).
"""

from __future__ import annotations

import functools
import importlib.util
import json
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import Skin, refined, skinned, turned

MODEL_FILE = REPO_ROOT / "assets" / "source" / "brakiri_avioki" / "Brakiri_Avioki_cruiser.stl"
DATA = Path(__file__).with_name("brakiri_avioki_data") / "shells.json"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
# The hull is split where its curve stands this far (m) off a facet or turns this much; a side of the guns' tubes turns this much.
HULL_OFF_M, HULL_TURN_DEG, HULL_CREASE_DEG = 0.15, 12.0, 55.0
OPENING_FINE = (0.1, 8.0)  # the same two at the bow's openings
TUBE_TURN_DEG, GUN_CREASE_DEG = 16.0, 35.0
# Three small fittings whose faces lie in, or a hand behind, their neighbor's plane: moved a little aside, so they do not flicker or
# show a dotted shadow.
NUDGED = {8288: (0.0, 0.06, 0.0), 7623: (0.06, 0.0, 0.0), 8385: (0.0, 0.0, -0.3)}
TUBES = ("heavy_barrel", "light_barrel", "muzzle_rod")
MIDDLE_M = 0.02  # a corner this near the centre plane is put on it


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
    """The table's shells: the hull and the starboard pod's."""
    return table()["shells"]


@functools.lru_cache(maxsize=16)
def line(name: str) -> np.ndarray:
    """One of the measured lines."""
    return np.asarray(table()["lines"][name], dtype=float)


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import brakiri_avioki_measure as measure  # noqa: PLC0415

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


def mirrored(soup: np.ndarray) -> np.ndarray:
    """A soup's port twin, with or without normals."""
    flip = np.ones(soup.shape[-1])
    flip[0::3] = -1.0
    return (soup * flip)[:, ::-1]


def _joined(skin: Skin) -> np.ndarray:
    return np.concatenate(skin.corners(), axis=2)


def _at_openings(p: np.ndarray) -> np.ndarray:
    """The bow's back, round the two openings, whose rims show their corners from 100 m."""
    return (p[:, 2] > 150.0) & (p[:, 2] < 300.0) & (np.abs(p[:, 0]) < 90.0)


@functools.lru_cache(maxsize=1)
def hull() -> np.ndarray:
    """The hull's faces as drawn, (n, 3, 6): each corner's place and its smooth normal."""
    tris, labels = reference()
    own = stl_clean.cleaned(tris[labels == next(e["id"] for e in entries() if e["name"] == "hull")])
    own[..., 0] = np.where(np.abs(own[..., 0]) < MIDDLE_M, 0.0, own[..., 0])
    half = stl_clean.cleaned(clipped(own, 0, 0.0, True))
    return _joined(refined(np.concatenate([half, mirrored(half)]), HULL_OFF_M, HULL_TURN_DEG, crease_deg=HULL_CREASE_DEG, finer=(_at_openings, *OPENING_FINE)))


def _axis(entry: dict) -> tuple[float, float]:
    """The (x, y) a tube's axis runs through, from the table's gun that lies in its box."""
    _, low, _, _, high, _ = entry["box"]
    own = [g["muzzle"] for name, g in table()["guns"].items() if name.startswith(entry["name"]) and low < g["muzzle"][1] < high]
    return own[0][0], own[0][1]


@functools.lru_cache(maxsize=1)
def details() -> list[tuple[dict, np.ndarray]]:
    """The starboard pod's small shells as drawn, each with its table entry: the guns' tubes rounded, the boxes as they are."""
    tris, labels = reference()
    out = []
    for e in entries():
        if e["name"] == "hull":
            continue
        own = stl_clean.cleaned(tris[labels == e["id"]]) + np.array(NUDGED.get(e["id"], (0.0, 0.0, 0.0)))
        if e["name"] in TUBES:
            own = turned(own, _axis(e), TUBE_TURN_DEG)
        out.append((e, _joined(skinned(own, GUN_CREASE_DEG, by_area=True))))
    return out


__all__ = ["DATA", "LFS_POINTER", "MODEL_FILE", "TUBES", "clipped", "details", "entries", "hull", "line", "mirrored", "missing", "reference", "table"]
