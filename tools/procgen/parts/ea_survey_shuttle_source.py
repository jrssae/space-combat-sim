"""The survey shuttle's source model: the faces of its hull and of the box under it (``parts/ea_survey_shuttle.py`` builds the craft).

The model is a Thingiverse print model of the show's Skydancer (docs/third-party.md, "Reference-derived data"), committed as downloaded in
``assets/source/ea_skydancer/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``), the asset cannot
be built.

Of its 1 276 shells the hull's and the box's are drawn from here, each where the model has it: the finely meshed ones thinned, the
faces nothing can see left out, as the measured table says (``parts/ea_survey_shuttle_data/shells.json``, written by
``tools/refview/ea_survey_shuttle_measure.py``). The drums, frames, rails, dishes and masts are built from their measured places instead.
The frame is in the model's own units: x to starboard of the craft's middle, y up from its lowest point, z aft from the middle of its length.
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from ..core.decimate import decimate
from . import ea_nova_source

MODEL_FILE = REPO_ROOT / "assets" / "source" / "ea_skydancer" / "EA_Sky_dancer_shuttle.stl"
DATA = Path(__file__).with_name("ea_survey_shuttle_data") / "shells.json"
MIDDLE_X = {"hull": 0.485, "rack": 0.26}  # the model has the hull and the gear under it a little off its box's middle, by different amounts
WHOLE = 100  # a shell of this many faces or fewer is drawn whole
# The finely meshed shells by their face count in the file: the faces they are thinned to.
THINNED = {1860: 1500, 3074: 1700, 1312: 850, 2052: 620, 945: 480, 948: 480, 576: 300, 284: 160, 323: 260, 322: 180, 192: 50, 128: 30, 454: 70,
           960: 330, 941: 320, 942: 320, 944: 320, 939: 320, 1580: 150, 1135: 50, 1136: 50}  # fmt: skip
OTHER_SHARE = 0.3  # and any other shell over WHOLE, to this share
CREASE_DEG = 34.0  # faces that meet at more than this shade apart


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    return ea_nova_source.missing(path)


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in this module's frame, x from its box's middle, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import ea_survey_shuttle_measure as measure  # noqa: PLC0415

    return measure.ship()


def thinned(tris: np.ndarray) -> np.ndarray:
    """One shell cleaned, and brought down to its number of faces."""
    count = len(tris)
    tris = stl_clean.cleaned(tris)
    if count <= WHOLE:
        return tris
    points, faces = stl_clean.welded(tris)
    points, faces = decimate(points, faces, min(len(tris), THINNED.get(count, round(OTHER_SHARE * count))))
    return points[faces]


def runs(mask: np.ndarray) -> list[list[int]]:
    """Where a mask is set, as first and past-the-last places."""
    edge = np.flatnonzero(np.diff(np.concatenate([[False], np.asarray(mask, dtype=bool), [False]]).astype(np.int8)))
    return edge.reshape(-1, 2).tolist()


@functools.lru_cache(maxsize=1)
def drawn() -> tuple[tuple[dict, np.ndarray], ...]:
    """Every shell drawn from the model with its table entry: (n, 3, 6), each corner's place and its normal."""
    tris, labels = reference()
    out = []
    for entry in table()["shells"]:
        own = thinned(tris[labels == entry["id"]]) - [MIDDLE_X["rack" if entry["part"] == "box" else "hull"], 0.0, 0.0]
        if len(own) != entry["faces"]:
            raise ValueError(f"shell {entry['id']} has {len(own)} faces, not the table's {entry['faces']}: run tools/refview/ea_survey_shuttle_measure.py")
        soup = np.concatenate(skinned(own, CREASE_DEG, by_area=True).corners(), axis=2)
        seen = np.ones(len(soup), dtype=bool)
        for a, b in entry["unseen"]:
            seen[a:b] = False
        out.append((entry, soup[seen]))
    return tuple(out)


__all__ = ["DATA", "MIDDLE_X", "MODEL_FILE", "drawn", "missing", "reference", "runs", "table", "thinned"]
