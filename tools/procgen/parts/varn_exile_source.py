"""The exile ship's source model, the faces its hull draws (``parts/varn_exile_hull.py`` builds the hull).

The model is "Badhaircut55"'s print model of the ship (Thingiverse thing:4359903, CC BY-NC-SA 4.0), committed as downloaded in
``assets/source/varn_exile/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still an LFS pointer
(a clone without ``git lfs``), the asset cannot be built.

The model is several hundred shells, most of them open where they stand in another. Each is closed (``core/shell_close``), so each of the
three pieces the ship comes apart into has a face wherever it parts from the others. The port half is the starboard one's mirror image. One
change to the shape: the show's corner guns reach farther ahead than the model's, so their mounts stand ``MOUNT_AHEAD_M`` farther forward
and their barrels are ``BARREL_MORE_M`` longer. What each shell is comes from the measured table (``parts/varn_exile_data/shells.json``,
written by ``tools/refview/varn_exile_measure.py``).
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..core import coplanar, shell_close
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from .brakiri_avioki_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "varn_exile" / "Varn_exile_RuHarus_Full.stl"
DATA = Path(__file__).with_name("varn_exile_data") / "shells.json"
CREASE_DEG = 35.0  # faces that meet at more than this are shaded apart
MOUNT_AHEAD_M, BARREL_MORE_M = 40.0, 42.0


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(path)


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


def entries() -> list[dict]:
    """The table's shells: the starboard half's."""
    return table()["shells"]


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import varn_exile_measure as measure  # noqa: PLC0415

    return measure.ship()


def mirrored(soup: np.ndarray) -> np.ndarray:
    """A soup's port twin, with or without normals."""
    flip = np.ones(soup.shape[-1])
    flip[0::3] = -1.0
    return (soup * flip)[:, ::-1]


def moved(entry: dict, tris: np.ndarray) -> np.ndarray:
    """A shell where the ship has it: the corner guns' mounts slid forward, their barrels drawn out ahead, and what reaches over the middle
    line ended there, where it meets its port twin."""
    if entry["box"][0] < 0.0:
        return np.maximum(tris, (0.0, -np.inf, -np.inf))
    if not entry.get("mount"):
        return tris
    out = tris - np.array([0.0, 0.0, MOUNT_AHEAD_M])
    if entry["kind"] == "barrel":
        middle = 0.5 * (entry["box"][2] + entry["box"][5]) - MOUNT_AHEAD_M
        out[..., 2] -= BARREL_MORE_M * (out[..., 2] < middle)
    return out


@functools.lru_cache(maxsize=1)
def shells() -> tuple[tuple[dict, np.ndarray], ...]:
    """The starboard half's shells as drawn, each with its table entry: (n, 3, 6), each corner's place and its smooth normal. Faces of
    two shells in one plane are set apart."""
    tris, labels = reference()
    closed = [moved(e, shell_close.closed(tris[labels == e["id"]])) for e in entries()]
    apart = coplanar.separate_pieces(closed)
    return tuple((e, np.concatenate(skinned(soup, CREASE_DEG, by_area=True).corners(), axis=2)) for e, soup in zip(entries(), apart, strict=True))


__all__ = ["BARREL_MORE_M", "CREASE_DEG", "DATA", "MODEL_FILE", "MOUNT_AHEAD_M", "entries", "mirrored", "missing", "moved", "reference", "shells", "table"]
