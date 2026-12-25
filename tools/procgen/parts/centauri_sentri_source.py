"""The Centauri Sentri's source model, the faces its hull draws (``parts/centauri_sentri_hull.py`` builds the hull).

The model is a Thingiverse print model (docs/third-party.md, "Reference-derived data"), committed as downloaded in
``assets/source/centauri_sentri/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``), the asset
cannot be built.

The crescent and the pod are drawn from their starboard halves, mirrored; the other middle shells as they are, the starboard ones twice,
mirrored to port. What each shell is and which faces are plating, lattice, bay or window comes from the measured table
(``parts/centauri_sentri_data/shells.json``, written by ``tools/refview/centauri_sentri_measure.py``). Two things differ from the model:
the guns and the engine bells get more sides (:data:`TURNED`), and faces of two shells in one plane are set a little apart so they do not
flicker.
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..core import coplanar
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned, turned
from .ea_nova_source import clipped
from .narn_frazi_source import missing as _missing
from .narn_frazi_source import mirrored

MODEL_FILE = REPO_ROOT / "assets" / "source" / "centauri_sentri" / "Centari_Sentri_Fighter.stl"
DATA = Path(__file__).with_name("centauri_sentri_data") / "shells.json"
WING_ROOT_X = 2.85  # where the crescent's inner wing leaves the deck under the pod, clear of the engine bay
HORN_ROOT_X = 7.3  # and where the horn leaves the inner wing
POD_MIDDLE_X = 0.005  # the pod stands this far off the model's middle
GUN_AXIS, ENGINE_AXES, ENGINE_Y = (4.925, 0.839), (0.726, 2.052), 1.469
FLAT_CREASE_DEG, ROUND_CREASE_DEG, SKIN_CREASE_DEG = 14.0, 40.0, 25.0  # faces that meet at more than this shade apart
ROUND = ("gun", "engine", "band", "fairing", "hose", "fitting_pipe", "bay_pipe", "pod")
TURN_DEG = {"gun": 16.0, "engine": 16.0}  # the widest side of the turned parts
BACK_OFF_M = 0.002  # a face drawn from both sides has its back this far behind its front
FLICKER_GAP_M, FLICKER_AREA_M2 = 0.006, 0.01


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(path)


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole cleaned model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import centauri_sentri_measure as measure  # noqa: PLC0415

    return measure.ship()


def _rounded(name: str, tris: np.ndarray) -> np.ndarray:
    if name == "gun":
        return turned(tris, GUN_AXIS, TURN_DEG[name])
    if name == "engine":
        axis = min(ENGINE_AXES, key=lambda x: abs(x - tris[..., 0].mean()))
        return turned(tris, (axis, ENGINE_Y), TURN_DEG[name])
    return tris


def _soup(name: str, tris: np.ndarray) -> np.ndarray:
    """A shell's faces as drawn, (n, 3, 6): each corner's place and its normal."""
    crease = SKIN_CREASE_DEG if name == "crescent" else ROUND_CREASE_DEG if name in ROUND else FLAT_CREASE_DEG
    return np.concatenate(skinned(_rounded(name, tris), crease, by_area=True).corners(), axis=2)


def _whole(soup: np.ndarray) -> np.ndarray:
    """A middle shell's starboard half and its mirror."""
    half = clipped(soup, 0, 0.0, above=True)
    return np.concatenate([half, mirrored(half)])


@functools.lru_cache(maxsize=1)
def drawn() -> list[tuple[str, np.ndarray]]:
    """Every middle and starboard shell as drawn, (name, corners with normals). The crescent comes apart by its paint (``skin``, ``frame``,
    ``bay``, ``wall``) and by where it breaks (``deck_...`` both sides of the middle, ``wing_...`` and ``horn_...`` starboard), the pod's window panes
    (``glass``) apart from its shell."""
    tris, labels = reference()
    index = np.arange(len(tris))
    region = {k: np.isin(index, table()[k]) for k in ("skin", "bay", "wall", "glass", "backs")}
    entries = table()["shells"]
    pieces = coplanar.separate_pieces([tris[labels == e["id"]] for e in entries], FLICKER_GAP_M, FLICKER_AREA_M2)
    out: list[tuple[str, np.ndarray]] = []
    for entry, piece in zip(entries, pieces, strict=True):
        name, own = entry["name"], labels == entry["id"]
        soup = _soup(name, piece)
        if name == "crescent":
            for kind in ("skin", "bay", "wall", "frame"):
                chosen = region[kind][own] if kind != "frame" else ~(region["skin"] | region["bay"] | region["wall"])[own]
                part = soup[chosen]
                out.append((f"deck_{kind}", _whole(clipped(part, 0, WING_ROOT_X, above=False))))
                outer = clipped(part, 0, WING_ROOT_X, above=True)
                out.append((f"wing_{kind}", clipped(outer, 0, HORN_ROOT_X, above=False)))
                out.append((f"horn_{kind}", clipped(outer, 0, HORN_ROOT_X, above=True)))
        elif name == "pod":
            soup = soup - np.array([POD_MIDDLE_X, 0.0, 0.0, 0.0, 0.0, 0.0])
            pane = region["glass"][own]
            out += [("pod", _whole(soup[~pane])), ("glass", _whole(soup[pane]))]
        else:
            if name not in TURN_DEG and region["backs"][own].any():  # the same faces turned over
                back = soup[region["backs"][own]][:, [0, 2, 1]] * np.array([1.0, 1.0, 1.0, -1.0, -1.0, -1.0])
                back[..., :3] += BACK_OFF_M * back[..., 3:]
                soup = np.concatenate([soup, back])
            out.append((name, soup))
    return out


__all__ = ["DATA", "ENGINE_AXES", "ENGINE_Y", "GUN_AXIS", "HORN_ROOT_X", "MODEL_FILE", "WING_ROOT_X", "clipped", "drawn", "mirrored", "missing", "reference", "table"]
