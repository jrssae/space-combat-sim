"""The raider strike carrier's source model, the faces the hull draws (M10-T148; ``parts/raider_carrier_hull.py`` builds the hull).

The model is "Badhaircut55"'s print model of the carrier (Thingiverse thing:4262544, CC BY-NC-SA 4.0), committed as downloaded in
``assets/source/raider_strike_carrier/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still
an LFS pointer (a clone without ``git lfs``), the asset cannot be built.

Its shells are found and sorted by the measure script's rules (``tools/refview/raider_carrier_measure.py``: the same labels as the
measured table's entries, so each table entry is drawn with its own shell's faces). The game's edits are made to the triangles:
the docking bay widened and deepened (``with_bay``), the mouth frame's missing faces added (``frame_bridges``), the rail across the
hall's back wall left out (``WAIVED``). Each shell is cleaned (``core/stl_clean``): faces without area, repeated faces and
back-to-back pairs are dropped. The shells too small for the table (the bolt heads on the cradles' joint blocks) are drawn too.
"""

from __future__ import annotations

import functools
import importlib.util
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from . import raider_carrier_shells as rcs

MODEL_FILE = REPO_ROOT / "assets" / "source" / "raider_strike_carrier" / "Rader_strike_carrier.stl"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins


def _measure():  # noqa: ANN202
    from tools.refview import raider_carrier_measure as measure  # noqa: PLC0415

    return measure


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


def available(path: Path = MODEL_FILE) -> bool:
    """Whether the model can be read here."""
    return not missing(path)


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray, dict[int, str]]:
    """The model at the built length with the game's edits made, as ``(triangles, shell label per triangle, region of each
    label)``; the waived shells left out."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    m = _measure()
    ref = m.ship_frame()
    labels = refview.shells(ref)
    ids = [int(i) for i in np.unique(labels)]
    boxes = {i: (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in ids}
    counts = {i: int((labels == i).sum()) for i in ids}
    regions = {i: m.region_of(*boxes[i]) for i in ids}
    names = {i: m.name_of(counts[i], *boxes[i], regions[i]) for i in ids}
    ref = m.with_bay(ref, labels, names, boxes)
    frame = next(i for i in ids if names[i] == "mouth_frame")
    bridges = m.frame_bridges(ref[labels == frame])
    ref, labels = np.concatenate([ref, bridges]), np.concatenate([labels, np.full(len(bridges), frame, dtype=labels.dtype)])
    kept = ~np.isin(labels, [i for i in ids if m.waived_as(*boxes[i])])
    return ref[kept] * m.SCALE, labels[kept], regions


def shell(entry: dict) -> np.ndarray:
    """A table entry's shell as the model draws it, cleaned: the starboard one of a pair, else the whole shell."""
    ref, labels, _ = reference()
    return stl_clean.cleaned(ref[labels == entry["id"]])


@functools.lru_cache(maxsize=1)
def bolts() -> dict[str, np.ndarray]:
    """The shells too small for the table, by the region they stand in."""
    m = _measure()
    ref, labels, regions = reference()
    table = {e["id"] for e in rcs.entries()}
    out: dict[str, list[np.ndarray]] = {}
    for i in np.unique(labels):
        tris = ref[labels == i]
        if int(i) in table or float(np.ptp(tris.reshape(-1, 3), axis=0).max()) >= m.MIN_PIECE_M * m.SCALE:
            continue
        out.setdefault(regions[int(i)], []).append(stl_clean.cleaned(tris))
    return {k: np.concatenate(v) for k, v in out.items()}


__all__ = ["LFS_POINTER", "MODEL_FILE", "available", "bolts", "missing", "reference", "shell"]
