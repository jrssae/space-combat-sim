"""The Centauri Vorchan's source model, the faces its hull draws (``parts/centauri_vorchan_hull.py`` builds the hull).

The model is "Badhaircut55"'s print model of the Vorchan (Thingiverse thing:4285571, CC BY-NC-SA 4.0), committed as downloaded in
``assets/source/centauri_vorchan/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still an
LFS pointer (a clone without ``git lfs``), the asset cannot be built.

Which shells are drawn and what each is comes from the measured table (``parts/centauri_vorchan_data/shells.json``, written by
``tools/refview/centauri_vorchan_measure.py``): the hair-thin slats, the bolts and the faces nobody can see are left out there. Each
shell is cleaned (``core/stl_clean``). The big curved ones, whose edges are the ship's silhouette, are thinned to a count of their own
(``FACES``); every other shell is drawn again from its measures (``parts/centauri_vorchan_fittings.py``).
"""

from __future__ import annotations

import functools
import importlib.util
import json
from pathlib import Path

import numpy as np

from ..core import open_skin, stl_clean
from ..core.context import REPO_ROOT
from ..core.decimate import decimate
from . import centauri_vorchan_fittings as fittings

MODEL_FILE = REPO_ROOT / "assets" / "source" / "centauri_vorchan" / "Centauri_Vorchan_Cruiser.stl"
DATA = Path(__file__).with_name("centauri_vorchan_data") / "shells.json"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
# The big shells' faces by part name: the curved edges that are the silhouette. Every other shell is drawn again from its measures
# (``centauri_vorchan_fittings``). The wing's floor between its skins is light enough to keep all of its own.
FACES = {"wing": 3900, "wing_frame": 1500, "fin": 1500, "fin_rim": 480, "beak": 3400, "hump": 480, "wing_floor": 800}
FLOOR_PX_M = 0.2  # how finely the wing's floor is searched for what shows through the slots: only that is drawn
TURNED = ("gun_barrel", "turret_barrel")  # the guns' barrels, turned in ``centauri_vorchan_hull`` instead
WIDER = (0.06, 0.12, 0.2, 0.3)  # the gaps (m) tried on a shell that will not thin
OVER = 1.15  # how far over its count a shell may stay
SAME_M = 0.05  # two shells are one shape when each corner of one lies this near one of the other's
LUGS, GRID_BLOCK = ("slot_rib", 28), ("pod_pipe", 297)  # the engines' lugs, whole louvers as drawn; the pods' blocks with a wire grid, bars as drawn
MIRROR = np.array([-1.0, 1.0, 1.0])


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
    """The table's shells: the center line's (``side`` "a") and the starboard ones ("r"), whose port twins mirror them."""
    return table()["shells"]


def table_box(name: str) -> tuple[np.ndarray, np.ndarray]:
    """The box round every measured shell of a name: its lowest and highest corner."""
    boxes = np.array([e["box"] for e in entries() if e["name"] == name], dtype=float)
    return boxes[:, :3].min(axis=0), boxes[:, 3:].max(axis=0)


def mirrored(tris: np.ndarray) -> np.ndarray:
    """A shell's port twin."""
    return (tris * MIRROR)[:, ::-1]


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model at 304 m in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import centauri_vorchan_measure as measure  # noqa: PLC0415

    return measure.ship()


def thinned(tris: np.ndarray, faces: int) -> np.ndarray:
    """One big shell brought down to about ``faces``. Where its corners hold each other in place (a pinched or torn skin), corners near each
    other are made one, over a wider and wider gap, until it gives."""
    if len(tris) <= faces:
        return tris
    size = float(np.ptp(tris.reshape(-1, 3), axis=0).max())
    best = tris
    for gap in (0.0, *WIDER):
        soup = tris
        if gap:
            corners, index = stl_clean.welded(soup, min(gap, size / 12.0))
            soup = stl_clean.cleaned(corners[index])
        if len(soup) < 4:
            break
        corners, index = decimate(*stl_clean.welded(soup), faces)
        if len(index) < len(best) and len(index) >= 4:
            best = corners[index]
        if len(best) <= faces * OVER:
            break
    return best


def _shells() -> list[np.ndarray]:
    """Every table entry's own faces, cleaned."""
    ref, labels = reference()
    order = np.argsort(labels, kind="stable")
    ids, first = np.unique(labels[order], return_index=True)
    spans = dict(zip((int(i) for i in ids), zip(first, [*first[1:], len(order)], strict=True), strict=True))
    return [stl_clean.cleaned(ref[np.sort(order[slice(*spans[e["id"]])])]) for e in entries()]


class _Shapes:
    """The shells already drawn, so the model's many copies of one part (moved, or upside down on the keel) are drawn once and all look
    the same."""

    def __init__(self) -> None:
        self._known: dict[int, list[tuple[np.ndarray, np.ndarray]]] = {}

    def drawn(self, entry: dict, tris: np.ndarray, deck: tuple[float, float]) -> np.ndarray:
        points = tris.reshape(-1, 3)
        middle = 0.5 * (points.min(axis=0) + points.max(axis=0))
        around = np.unique(np.round(points - middle, 3), axis=0)
        like = self._known.setdefault(len(tris), [])
        for flip in (np.ones(3), np.array([1.0, -1.0, 1.0])):
            for corners, result in like:
                if np.abs(np.ptp(corners, axis=0) - np.ptp(around, axis=0)).max() < 2.0 * SAME_M and _apart(corners, around * flip) < SAME_M:
                    again = result * flip + middle
                    return again if flip[1] > 0.0 else again[:, ::-1]
        result = fittings.redrawn(entry, tris, deck)
        like.append((around, result - middle))
        return result


def _apart(a: np.ndarray, b: np.ndarray) -> float:
    """How far the corner of ``b`` worst off is from the nearest one of ``a`` (m)."""
    return float(np.sqrt(max(((a - p) ** 2).sum(axis=1).min() for p in b)))


@functools.lru_cache(maxsize=1)
def drawn() -> list[np.ndarray]:
    """Every table entry's faces as drawn: the starboard one of a pair, else the whole shell. A shell drawn with another is empty."""
    out, shapes = [], _Shapes()
    low, high = table_box("pontoon")
    louver = [e["id"] for e in entries() if (e["name"], e["faces"]) == LUGS]
    grid = [e for e in entries() if (e["name"], e["faces"]) == GRID_BLOCK]
    shells = _shells()
    slot = next(t for e, t in zip(entries(), shells, strict=True) if e["name"] == "slot")
    for entry, tris in zip(entries(), shells, strict=True):
        name = entry["name"]
        if name in TURNED:
            out.append(np.zeros((0, 3, 3)))
        elif name in FACES:
            out.append(thinned(tris, FACES[name]))
        elif entry["id"] in louver:  # the lugs along the engine's slot: the first carries every louver between them
            places = sorted({round(0.5 * (e["box"][0] + e["box"][3]), 1) for e in entries() if e["id"] in louver and e["box"][1] < 0.0})
            out.append(fittings.louvers(slot, np.array(places)) if entry["id"] == louver[0] else np.zeros((0, 3, 3)))
        elif entry in grid:
            out.append(np.concatenate([shapes.drawn(entry, tris, (low[1], high[1])), fittings.grid_bars(tris)]))
        else:
            out.append(shapes.drawn(entry, tris, (low[1], high[1])))
    whole = [t for e, tris in zip(entries(), out, strict=True) for t in ([tris, mirrored(tris)] if e["side"] == "r" else [tris])]
    floor = next(k for k, e in enumerate(entries()) if e["name"] == "wing_floor")
    skin = np.concatenate([out[floor], *whole])
    out[floor] = out[floor][open_skin.in_sight(skin, np.arange(len(skin)) < len(out[floor]), FLOOR_PX_M)[: len(out[floor])]]
    return out


__all__ = ["DATA", "FACES", "LFS_POINTER", "MODEL_FILE", "TURNED", "drawn", "entries", "mirrored", "missing", "reference", "table", "table_box", "thinned"]
