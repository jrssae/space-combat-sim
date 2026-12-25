"""The Drazi Sunhawk's source model, the faces its hull draws (``parts/drazi_sunhawk_hull.py`` builds the hull).

The model is "badhaircut55"'s print model (Thingiverse thing:4287565, CC BY-NC-SA), committed as downloaded in
``assets/source/drazi_sunhawk/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still an LFS
pointer (a clone without ``git lfs``), the asset cannot be built.

Nothing is modeled here. Each of its 160 shells is closed (``core/shell_close``: the holes where a part ends inside another are filled
between the corners they have), the dense ones are thinned to the class's triangles, and the corners get smooth normals. A port shell is
its starboard twin's mirror image. Which part a shell belongs to comes from the measured table (``parts/drazi_sunhawk_data/shells.json``,
written by ``tools/refview/drazi_sunhawk_measure.py``).
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..core import coplanar, shell_close, stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from ..core.decimate import decimate
from .brakiri_avioki_source import clipped
from .brakiri_avioki_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "drazi_sunhawk" / "Drazi_Sunhawk_cruiser.stl"
DATA = Path(__file__).with_name("drazi_sunhawk_data") / "shells.json"
CREASE_DEG = 35.0  # faces that meet at more than this are shaded apart
# How many faces a shell is drawn with, by how many the model gives it (the first row it reaches); lighter shells stay whole.
THINNED = ((11000, 1900), (10000, 5200), (4000, 2800), (2800, 1900), (2700, 900), (900, 800), (840, 320), (760, 110), (450, 220), (287, 170))


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(path)


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import drazi_sunhawk_measure as measure  # noqa: PLC0415

    return measure.ship()


def faces_for(count: int) -> int:
    """How many faces a shell of ``count`` is drawn with."""
    return next((few for least, few in THINNED if count >= least), count)


def _shell(entry: dict) -> np.ndarray:
    tris, labels = reference()
    whole = shell_close.closed(tris[labels == entry["id"]])
    few = faces_for(entry["faces"])
    if few >= len(whole):
        return whole
    points, faces = stl_clean.welded(whole)
    points, faces = decimate(points, faces, few)
    return shell_close.closed(points[faces], stl_clean.WELD_M)


@functools.lru_cache(maxsize=1)
def shells() -> dict[str, tuple[np.ndarray, ...]]:
    """Each part's shells as drawn, (n, 3, 6): each corner's place and its smooth normal. Faces of two shells in one plane are set apart."""
    entries = [e for e in table()["shells"] if e["faces"] > 2]  # one shell is two loose triangles inside a claw
    apart = coplanar.separate_pieces([_shell(e) for e in entries])
    out: dict[str, list[np.ndarray]] = {}
    for entry, soup in zip(entries, apart, strict=True):
        out.setdefault(entry["part"], []).append(np.concatenate(skinned(soup, CREASE_DEG, by_area=True).corners(), axis=2))
    return {part: tuple(own) for part, own in out.items()}


__all__ = ["DATA", "MODEL_FILE", "clipped", "faces_for", "missing", "reference", "shells", "table"]
