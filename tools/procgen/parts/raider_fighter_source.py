"""The Delta-V raider's source model, the faces its hull draws (``parts/raider_fighter_hull.py`` builds the hull).

The model is a Thingiverse print model (docs/third-party.md, "Reference-derived data"), committed as downloaded in
``assets/source/raider_fighter/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``), the asset cannot
be built.

What each shell is and which faces show from behind comes from the measured table
(``parts/raider_fighter_data/shells.json``, written by ``tools/refview/raider_fighter_measure.py``). The wing's and the body's one shell are
cut on the middle line and their starboard half drawn twice, mirrored to port, as the starboard shells are; the ridge and the tail's fittings
are drawn whole. Two things differ from the model: the edges round off where faces meet gently, and faces of two shells in one plane are set
a little apart so they do not flicker.
"""

from __future__ import annotations

import functools
import importlib.util
import json
from pathlib import Path

import numpy as np

from ..core import coplanar, shell_close, stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from .ea_nova_source import LFS_POINTER, clipped

MODEL_FILE = REPO_ROOT / "assets" / "source" / "raider_fighter" / "Raider_Fighter_16m.stl"
DATA = Path(__file__).with_name("raider_fighter_data") / "shells.json"
HALVED = ("wing", "body")  # one shell across the middle line, cut there
FLAT_CREASE_DEG, ROUND_CREASE_DEG = 14.0, 40.0  # faces that meet at more than this shade apart
ROUND = ("outer_gun", "inner_gun", "gun_plug", "gun_bay", "pod", "pod_core", "tail_pipe", "body")
BACK_OFF_M = 0.002  # a face drawn from both sides has its back this far behind its front
FLICKER_GAP_M, FLICKER_AREA_M2 = 0.006, 0.01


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


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole cleaned model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import raider_fighter_measure as measure  # noqa: PLC0415

    return measure.ship()


def mirrored(soup: np.ndarray) -> np.ndarray:
    """The faces on the other side of the ship."""
    return soup[:, ::-1] * np.array([-1.0, 1.0, 1.0, -1.0, 1.0, 1.0])


def _soup(name: str, tris: np.ndarray) -> np.ndarray:
    """A shell's faces as drawn, (n, 3, 6): each corner's place and its normal."""
    skin = skinned(tris, ROUND_CREASE_DEG if name in ROUND else FLAT_CREASE_DEG, by_area=True)
    return np.concatenate(skin.corners(), axis=2)


def _wall(half: np.ndarray) -> np.ndarray:
    """The wall that closes a half where the middle line cut it: what shows of it once the ship breaks up."""
    points, faces = stl_clean.welded(half[..., :3], 1e-4)
    rims = [r for r in shell_close.rings(faces) if np.abs(points[r][:, 0]).max() < 1e-3]
    fill = points[np.array([f for r in rims for f in shell_close.filled(points, r)], dtype=np.int64).reshape(-1, 3)]
    return np.concatenate([fill, np.broadcast_to(np.array([-1.0, 0.0, 0.0]), fill.shape)], axis=2)


@functools.lru_cache(maxsize=1)
def drawn() -> list[tuple[str, np.ndarray]]:
    """Every middle and starboard shell as drawn, (name, corners with normals), the backs that show as faces of their own; of the wing and
    the body the starboard half, and the wall that closes the wing's (``cut``)."""
    tris, labels = reference()
    entries = table()["shells"]
    backs = np.isin(np.arange(len(tris)), table()["backs"])
    pieces = coplanar.separate_pieces([tris[labels == e["id"]] for e in entries], FLICKER_GAP_M, FLICKER_AREA_M2)
    out: list[tuple[str, np.ndarray]] = []
    for entry, piece in zip(entries, pieces, strict=True):
        name, own = entry["name"], labels == entry["id"]
        soup = _soup(name, piece)
        if backs[own].any():  # the same faces turned over
            behind = soup[backs[own]][:, [0, 2, 1]] * np.array([1.0, 1.0, 1.0, -1.0, -1.0, -1.0])
            behind[..., :3] += BACK_OFF_M * behind[..., 3:]  # off the front's corners, or the wear reads every edge as an open rim
            soup = np.concatenate([soup, behind])
        if name in HALVED:
            soup = clipped(soup, 0, 0.0, above=True)
        if name == "wing":
            out.append(("cut", _wall(soup)))
        out.append((name, soup))
    return out


__all__ = ["DATA", "HALVED", "MODEL_FILE", "clipped", "drawn", "mirrored", "missing", "reference", "table"]
