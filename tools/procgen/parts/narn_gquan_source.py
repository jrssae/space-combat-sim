"""The Narn G'Quan's source model, the faces its hull draws (``parts/narn_gquan_hull.py`` builds the hull).

The model is a Thingiverse print model (docs/third-party.md, "Reference-derived data"), committed as downloaded in
``assets/source/narn_gquan/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``), the asset cannot be
built.

It is 542 shells, a third of them open, that pass through each other: pipes end inside tanks, wings inside pods. Nothing is joined or
closed. Each shell is drawn where the model has it, and an open end is hidden in the shell it runs into. Left out are the doubled linings of
the two halls and two loose triangles. Faces of two shells in one plane are set a little apart so they do not flicker, and the round parts
get more sides (:data:`CURVED`). What each shell is comes from the measured table (``parts/narn_gquan_data/shells.json``, written by
``tools/refview/narn_gquan_measure.py``).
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

MODEL_FILE = REPO_ROOT / "assets" / "source" / "narn_gquan" / "Narn_Gquan_battlecruiser.stl"
DATA = Path(__file__).with_name("narn_gquan_data") / "shells.json"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
FLAT_CREASE_DEG = 25.0  # faces of a flat-sided part that meet at more than this shade apart
ROUND_CREASE_DEG = 48.0
# The curved parts: how far the curve may stand off a side (m) and how much a side may turn (degrees) before it is halved.
CURVED = {"dome": (0.10, 14.0), "wing_pod": (0.10, 14.0), "tube": (0.10, 14.0), "strut": (0.20, 14.0)}
SMOOTH = ("clamp", "pipe", "stern_pipe", "rack_frame", "post", "barrel", "band", "tail")
# The engines are turned bodies: each one's axis (x, y).
ENGINES = {"engine_top": (0.0, 25.8), "engine_r": (33.3, -31.4), "engine_l": (-33.3, -31.4)}
ENGINE_TURN_DEG = 12.0
LEFT_OUT = ("double", "stray")
# Six pipes stop just short of the ones they run into: moved ahead to meet them (m). The green panels are bare sheets a hand's breadth
# off the hull: they get a rim down into it.
SHORT_PIPES, PIPE_MOVE_M = (81, 89, 135, 438, 456, 478), -0.32
PANEL_RIM_M = 0.35
# Open parts whose open end can be seen, where the sky would show through them: the end is closed. The reactor's house and the two floor
# boxes beside the engines are open below, the tails' fore ends stick out of the hull by a hand's breadth.
OPEN_ENDS = {156: (0.0, -1.0, 0.0), 24: (0.0, -1.0, 0.0), 460: (0.0, -1.0, 0.0), 525: (0.0, 0.0, -1.0), 53: (0.0, 0.0, -1.0)}
# The hull is one shell. It is cut across at the corners of its rim: ahead of the first are the bow's two prongs, astern of the second
# the stern's two quarters.
PROW_Z, QUARTER_Z = 451.9, 664.9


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
    """The shells the ship draws."""
    return [e for e in table()["shells"] if e["name"] not in LEFT_OUT]


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import narn_gquan_measure as measure  # noqa: PLC0415

    return measure.ship()


def skin_of(entry: dict, tris: np.ndarray) -> np.ndarray:
    """A part's faces as drawn, (n, 3, 6): each corner's place and its normal. Big faces count for more in a round part's normals: its long
    sides must stay straight."""
    name = entry["name"]
    if name == "engine":
        skin = skinned(turned(tris, ENGINES[entry["section"]], ENGINE_TURN_DEG), ROUND_CREASE_DEG, by_area=True)
    elif name in CURVED:
        off, turn = CURVED[name]
        skin = refined(tris, off, turn, rounds=1, crease_deg=ROUND_CREASE_DEG, least_m=1.0, by_area=True)
    else:
        skin = skinned(tris, ROUND_CREASE_DEG if name in SMOOTH else FLAT_CREASE_DEG)
    return np.concatenate(skin.corners(), axis=2)


def cut(soup: np.ndarray, axis: int, at: float, above: bool) -> np.ndarray:
    """The part of a soup, corners and normals alike, on one side of a plane across an axis."""
    sign = 1.0 if above else -1.0
    out = []
    side = sign * (soup[..., axis] - at)
    whole = (side >= -1e-6).all(axis=1)
    out.append(soup[whole])
    for tri, d in zip(soup[~whole & (side > 1e-6).any(axis=1)], side[~whole & (side > 1e-6).any(axis=1)], strict=True):
        ring = []
        for i in range(3):
            j = (i + 1) % 3
            if d[i] >= 0.0:
                ring.append(tri[i])
            if (d[i] >= 0.0) != (d[j] >= 0.0):
                ring.append(tri[i] + (tri[j] - tri[i]) * d[i] / (d[i] - d[j]))
        out.append(np.array([[ring[0], ring[k], ring[k + 1]] for k in range(1, len(ring) - 1)]))
    return np.concatenate(out)


def _rimmed(tris: np.ndarray) -> np.ndarray:
    """A bare sheet with a rim from its open edges down to the hull (toward the ship's middle height)."""
    v, f = stl_clean.welded(tris, 1e-3)
    edges = np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    _, first, count = np.unique(np.sort(edges, axis=1), axis=0, return_index=True, return_counts=True)
    a, b = v[edges[first[count == 1]]].transpose(1, 0, 2)
    down = np.array([0.0, -PANEL_RIM_M * np.sign(tris[..., 1].mean()), 0.0])
    return np.concatenate([tris, np.stack([b, a, a + down], axis=1), np.stack([b, a + down, b + down], axis=1)])


def _ended(tris: np.ndarray, facing: tuple[float, float, float]) -> np.ndarray:
    """A part with its open edge, one flat ring, filled by faces that look along ``facing``."""
    v, f = stl_clean.welded(tris, 1e-2)
    edges = np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    _, first, count = np.unique(np.sort(edges, axis=1), axis=0, return_index=True, return_counts=True)
    after = {int(b): int(a) for a, b in edges[first[count == 1]]}  # walked against the faces beside it, so the fill faces out
    ring = [min(after)]
    while after[ring[-1]] != ring[0]:
        ring.append(after[ring[-1]])
    out, way = [], np.array(facing)
    turn = lambda a, b, c: float(np.cross(v[b] - v[a], v[c] - v[a]) @ way)  # noqa: E731
    while len(ring) > 2:  # cut off one ear after another
        for k in range(len(ring)):
            a, b, c = ring[k - 1], ring[k], ring[(k + 1) % len(ring)]
            within = (min(turn(a, b, q), turn(b, c, q), turn(c, a, q)) > -1e-9 for q in ring if q not in (a, b, c))
            if turn(a, b, c) > 1e-9 and not any(within):
                break
        else:
            raise ValueError("a part's open edge is no flat ring")
        out.append(v[[a, b, c]])
        ring.pop(k)
    return np.concatenate([tris, np.array(out)])


def _parted(entry: dict, soup: np.ndarray) -> list[tuple[dict, np.ndarray]]:
    """The hull as its core, prongs and quarters."""

    def named(section: str, p: np.ndarray) -> tuple[dict, np.ndarray]:
        lo, hi = p[..., :3].min(axis=(0, 1)), p[..., :3].max(axis=(0, 1))
        return {**entry, "section": section, "box": [round(float(v), 2) for v in (*lo, *hi)]}, p

    fore, rest = cut(soup, 2, PROW_Z, False), cut(soup, 2, PROW_Z, True)
    core, aft = cut(rest, 2, QUARTER_Z, False), cut(rest, 2, QUARTER_Z, True)
    out = [named("core", core)]
    for name, p in (("prow", fore), ("quarter", aft)):
        starboard = p[..., 0].mean(axis=1) > 0.0
        out += [named(f"{name}_r", p[starboard]), named(f"{name}_l", p[~starboard])]
    return out


@functools.lru_cache(maxsize=1)
def drawn() -> list[tuple[dict, np.ndarray]]:
    """Every shell as drawn with its table entry, no two shells' faces left in one plane to flicker."""
    tris, labels = reference()
    kept = entries()
    move = {k: np.array([0.0, 0.0, PIPE_MOVE_M]) for k in SHORT_PIPES}
    found = [stl_clean.cleaned(tris[labels == e["id"]]) + move.get(e["id"], np.zeros(3)) for e in kept]
    finished = [_rimmed(p) if e["name"] == "panel" else _ended(p, OPEN_ENDS[e["id"]]) if e["id"] in OPEN_ENDS else p for e, p in zip(kept, found, strict=True)]
    pieces = coplanar.separate_pieces(finished)
    out: list[tuple[dict, np.ndarray]] = []
    for e, p in zip(kept, pieces, strict=True):
        soup = skin_of(e, p)
        out += _parted(e, soup) if e["name"] == "hull" else [(e, soup)]
    return out


__all__ = ["CURVED", "DATA", "ENGINES", "LFS_POINTER", "MODEL_FILE", "PROW_Z", "QUARTER_Z", "cut", "drawn", "entries", "missing", "reference", "skin_of", "table"]
