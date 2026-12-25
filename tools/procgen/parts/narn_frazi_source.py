"""The Narn Frazi's source model, the faces its hull draws (``parts/narn_frazi_hull.py`` builds the hull).

The model is a Thingiverse print model (docs/third-party.md, "Reference-derived data"), committed as downloaded in
``assets/source/narn_frazi/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``), the asset cannot be
built.

Its middle shells are drawn as they are and its starboard ones twice, mirrored to port. What each shell is, which faces are window panes,
which are wound the wrong way and which show from behind comes from the measured table (``parts/narn_frazi_data/shells.json``, written by
``tools/refview/narn_frazi_measure.py``). Three things differ from the model: the round parts get more sides (:data:`TURNED`), each gun's
bore ends in a floor (:data:`BORE_DEPTH_M`), and faces of two shells in one plane are set a little apart so they do not flicker.
"""

from __future__ import annotations

import functools
import importlib.util
import json
from pathlib import Path

import numpy as np

from ..core import coplanar
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned, turned
from ..core.portable_math import hypot
from .ea_nova_source import LFS_POINTER, clipped

MODEL_FILE = REPO_ROOT / "assets" / "source" / "narn_frazi" / "Narn_Fighter.stl"
DATA = Path(__file__).with_name("narn_frazi_data") / "shells.json"
WING_ROOT_X = 1.8  # where a wing leaves the body: the wing's shell is cut here
FLAT_CREASE_DEG, ROUND_CREASE_DEG = 14.0, 40.0  # faces that meet at more than this shade apart
# The turned parts: their axis (x, y) and the widest side they keep, degrees.
TURNED = {"gun": (1.870, 0.454, 12.0)}
ROUND = ("gun", "tank", "nozzle", "jet_up", "jet_down", "belly_pipe", "housing_tube", "housing_frame")
MUZZLE = (1.870, 0.454, 0.510)
BORE_RADIUS_M, BORE_DEPTH_M = 0.15, 0.6  # the bore's faces lie within this radius; its floor is set this deep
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
    from tools.refview import narn_frazi_measure as measure  # noqa: PLC0415

    return measure.ship()


def _soup(name: str, tris: np.ndarray) -> np.ndarray:
    """A shell's faces as drawn, (n, 3, 6): each corner's place and its normal."""
    if name in TURNED:
        x, y, turn = TURNED[name]
        tris = turned(tris, (x, y), turn)
    skin = skinned(tris, ROUND_CREASE_DEG if name in ROUND else FLAT_CREASE_DEG, by_area=True)
    return np.concatenate(skin.corners(), axis=2)


def mirrored(soup: np.ndarray) -> np.ndarray:
    """The faces on the other side of the ship."""
    return soup[:, ::-1] * np.array([-1.0, 1.0, 1.0, -1.0, 1.0, 1.0])


def _bored(soup: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A gun with its bore closed at :data:`BORE_DEPTH_M`: the outside with the bore's wall, and the floor."""
    x, y, z = MUZZLE
    reach = hypot(soup[..., 0] - x, soup[..., 1] - y).max(axis=1)
    bore = (reach < BORE_RADIUS_M) & (soup[..., 2].max(axis=1) > z + 0.05)
    wall = clipped(soup[bore], 2, z + BORE_DEPTH_M, above=False)
    rim = np.unique(np.round(wall.reshape(-1, 6)[np.abs(wall.reshape(-1, 6)[:, 2] - z - BORE_DEPTH_M) < 1e-6][:, :3], 5), axis=0)
    rim = rim[np.argsort(np.arctan2(rim[:, 1] - y, rim[:, 0] - x), kind="stable")]
    ahead, middle = np.array([0.0, 0.0, -1.0]), np.array([x, y, z + BORE_DEPTH_M])
    floor = np.array([[middle, b, a] for a, b in zip(rim, np.roll(rim, -1, axis=0), strict=True)])
    return np.concatenate([soup[~bore], wall]), np.concatenate([floor, np.broadcast_to(ahead, floor.shape)], axis=2)


def _flat(soup: np.ndarray) -> np.ndarray:
    """Each window pane under one normal, its faces' mean: the model's panes are slightly bent, and the sun would glint on them in wedges."""
    _, corner = np.unique(np.round(soup[..., :3].reshape(-1, 3), 3), axis=0, return_inverse=True)
    corner = corner.reshape(-1, 3)
    pane = np.arange(len(soup))
    for _ in range(len(soup)):  # faces that share two corners are one pane
        joined = np.array([pane[np.isin(corner, c).sum(axis=1) >= 2].min() for c in corner])
        if (joined == pane).all():
            break
        pane = joined
    normal = np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3])
    normal = np.array([normal[pane == p].sum(axis=0) for p in pane])
    normal /= np.sqrt((normal * normal).sum(axis=1, keepdims=True))
    return np.concatenate([soup[..., :3], np.broadcast_to(normal[:, None], soup[..., :3].shape)], axis=2)


def _halved(soup: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The wing's shell as the body between the wing roots, its port half the starboard one's mirror, and the starboard wing."""
    half = clipped(clipped(soup, 0, 0.0, above=True), 0, WING_ROOT_X, above=False)
    return np.concatenate([half, mirrored(half)]), clipped(soup, 0, WING_ROOT_X, above=True)


@functools.lru_cache(maxsize=1)
def drawn() -> list[tuple[str, np.ndarray]]:
    """Every middle and starboard shell as drawn, (name, corners with normals): the wing's shell in its two halves (``body``, ``wing``),
    each gun's bore floor (``gun_floor``) and the window panes (``glass``) apart, the backs that show as faces of their own."""
    tris, labels = reference()
    entries = table()["shells"]
    glass, backs = (np.isin(np.arange(len(tris)), table()[k]) for k in ("glass", "backs"))
    tris = np.where(np.isin(np.arange(len(tris)), table()["turned"])[:, None, None], tris[:, ::-1], tris)
    pieces = coplanar.separate_pieces([tris[labels == e["id"]] for e in entries], FLICKER_GAP_M, FLICKER_AREA_M2)
    out: list[tuple[str, np.ndarray]] = []
    for entry, piece in zip(entries, pieces, strict=True):
        name, own = entry["name"], labels == entry["id"]
        soup = _soup(name, piece)
        if name not in TURNED and backs[own].any():  # the same faces turned over
            soup_backs = soup[backs[own]][:, [0, 2, 1]] * np.array([1.0, 1.0, 1.0, -1.0, -1.0, -1.0])
            soup_backs[..., :3] += BACK_OFF_M * soup_backs[..., 3:]  # off the front's corners, or the wear reads every edge as an open rim
        else:
            soup_backs = soup[:0]
        if name == "wing":
            out += list(zip(("body", "wing"), _halved(np.concatenate([soup, soup_backs])), strict=True))
        elif name == "gun":
            out += list(zip(("gun", "gun_floor"), _bored(soup), strict=True))
        elif name == "cockpit":
            pane = glass[own]
            out += [("cockpit", np.concatenate([soup[~pane], soup_backs])), ("glass", _flat(soup[pane]))]
        else:
            out.append((name, np.concatenate([soup, soup_backs])))
    return out


__all__ = ["BORE_DEPTH_M", "BORE_RADIUS_M", "DATA", "MODEL_FILE", "MUZZLE", "TURNED", "WING_ROOT_X", "clipped", "drawn", "mirrored", "missing", "reference", "table"]
