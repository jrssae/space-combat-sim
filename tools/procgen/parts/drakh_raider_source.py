"""The Drakh raider's source model, the faces its hull draws (``parts/drakh_raider_hull.py`` builds the hull).

The model is "Badhaircut55"'s print model of the Drakh fighter (Thingiverse thing:4322578, CC BY-NC-SA), committed as downloaded in
``assets/source/drakh_raider/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still an LFS
pointer (a clone without ``git lfs``), the asset cannot be built.

Frame: x to starboard, y up (the ship's own axis is at ``AXIS_Y_M``), z aft from the nose, meters. The parts that stand five times round
the axis are the same shape to within 2 cm, so the top one of each is drawn five times, turned 72 degrees at a time; the parts on the
middle line are drawn from their starboard half, mirrored. Every shell is rounded (``core/curved_refine``): each corner of the model stays
where it is, and long facets get corners on the curve between them. What each shell is comes from the measured table
(``parts/drakh_raider_data/shells.json``, written by ``tools/refview/drakh_raider_measure.py``).
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import refined
from .brakiri_avioki_source import clipped, mirrored
from .brakiri_avioki_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "drakh_raider" / "Drakh_Fighter.stl"
DATA = Path(__file__).with_name("drakh_raider_data") / "shells.json"
AXIS_Y_M = -5.0
MIDDLE_M = 0.01  # a corner this near the center plane is put on it
FIVE = ("blade", "scoop", "slat", "ridge")  # the parts drawn from their top one
MIDDLE = ("dome", "hood", "body", "stern")
# Cosine and sine of 0, 72, 144, 216 and 288 degrees, written out so that every machine turns the parts alike.
TURNS = ((1.0, 0.0), (0.30901699437494745, 0.9510565162951535), (-0.8090169943749475, 0.5877852522924731),
         (-0.8090169943749475, -0.5877852522924731), (0.30901699437494745, -0.9510565162951535))  # fmt: skip
# How each shell is rounded: an edge is split where the curve stands this far (m) off it or it turns this much (degrees), in so many
# rounds, edges sharper than the crease staying straight.
ROUNDED: dict[str, tuple[float, float, int, float]] = {
    "blade": (0.05, 14.0, 1, 40.0), "scoop": (0.05, 12.0, 1, 38.0), "slat": (1.0, 180.0, 0, 30.0), "ridge": (0.05, 12.0, 1, 40.0),
    "knob": (0.02, 14.0, 1, 60.0), "dome": (0.01, 6.0, 2, 60.0), "hood": (0.3, 180.0, 0, 40.0), "body": (0.04, 8.0, 2, 40.0),
    "stern": (0.03, 14.0, 1, 35.0),
}  # fmt: skip
LEAST_EDGE_M = 0.45
HOOD_FACES = 6400  # the hood is drawn with this many of its 9 856 faces: the model's are far finer than its curves need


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
    from tools.refview import drakh_raider_measure as measure  # noqa: PLC0415

    return measure.ship()


def turned(soup: np.ndarray, turn: int) -> np.ndarray:
    """A soup (each corner's place, then its normal if it has one) moved ``turn`` places round the ship's axis."""
    cos, sin = TURNS[turn % 5]
    out = soup.copy()
    for at, middle in ((0, AXIS_Y_M), (3, 0.0)):
        if soup.shape[-1] > at:
            x, y = soup[..., at], soup[..., at + 1] - middle
            out[..., at], out[..., at + 1] = cos * x - sin * y, sin * x + cos * y + middle
    return out


def _own(name: str, turn: int = 0) -> np.ndarray:
    """The faces of every shell of one name and place, cleaned."""
    tris, labels = reference()
    ids = [s["id"] for s in table()["shells"] if s["name"] == name and s["turn"] == turn]
    return stl_clean.cleaned(tris[np.isin(labels, ids)])


def _symmetric(tris: np.ndarray, faces: int = 0) -> np.ndarray:
    """A shell on the middle line, its starboard half and that half's mirror, thinned to about ``faces`` when they are given."""
    tris = tris.copy()
    tris[..., 0] = np.where(np.abs(tris[..., 0]) < MIDDLE_M, 0.0, tris[..., 0])
    half = stl_clean.cleaned(clipped(tris, 0, 0.0, True))
    if faces:
        half = stl_clean.thinned(half, faces // 2)
        half[..., 0] = np.where(np.abs(half[..., 0]) < MIDDLE_M, 0.0, half[..., 0])
    return np.concatenate([half, mirrored(half)])


@functools.lru_cache(maxsize=32)
def drawn(name: str, turn: int = 0) -> np.ndarray:
    """A part as drawn, (n, 3, 6): each corner's place and its smooth normal. The knobs stand at the hood's own corners, so each is its own."""
    off, deg, rounds, crease = ROUNDED[name]
    if name in FIVE and turn != 0:
        return turned(drawn(name), turn)
    tris = _own(name, turn)
    if name in MIDDLE or (name != "slat" and turn == 0):
        tris = _symmetric(tris, HOOD_FACES if name == "hood" else 0)
    return np.concatenate(refined(tris, off, deg, rounds, crease_deg=crease, least_m=LEAST_EDGE_M).corners(), axis=2)


__all__ = ["AXIS_Y_M", "DATA", "FIVE", "MIDDLE", "MODEL_FILE", "TURNS", "clipped", "drawn", "missing", "reference", "table", "turned"]
