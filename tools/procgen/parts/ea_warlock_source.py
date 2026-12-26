"""The Warlock's source model, the faces its hull and its turrets draw (``parts/ea_warlock_hull.py`` and ``parts/ea_warlock_guns.py``).

The model is Mike1701's print model of the Warlock (Thingiverse thing:417538, CC BY-SA), committed as downloaded in
``assets/source/ea_warlock/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still an LFS
pointer (a clone without ``git lfs``), the asset cannot be built.

It is one welded shell of 483 012 faces, a third of them its 36 turrets. :func:`bare` is the shell without the turrets, the hole under
each closed in the plane it was cut in; :func:`solid` takes the print's thick fittings off it (``parts/ea_warlock_strip.py``) and thins
it to the game's budget (``core/decimate``: flat plates lose their spare faces first, so every corner stays); :func:`hull` is what is
drawn of it, cut open where parts of ours stand. Where each turret stands is the measured table's
(``parts/ea_warlock_data/seats.json``, written by ``tools/refview/ea_warlock_measure.py``).
"""

from __future__ import annotations

import functools
import importlib.util
import json
from pathlib import Path

import numpy as np

from ..core.context import REPO_ROOT
from ..core.decimate import decimate
from ..core.fbx import ear_clip
from . import ea_warlock_strip as strip

MODEL_FILE = REPO_ROOT / "assets" / "source" / "ea_warlock" / "EA-Warlock_destroyer_1992m.stl"
DATA = Path(__file__).with_name("ea_warlock_data") / "seats.json"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
HULL_FACES = 42_000  # what the hull without its turrets and the print's fittings is thinned to
BIG, SMALL = "big", "small"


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


def seats(kind: str | None = None) -> list[dict]:
    """The turrets' seats, all or those of one kind."""
    return [s for s in table()["seats"] if kind is None or s["kind"] == kind]


def seat(name: str) -> dict:
    return next(s for s in table()["seats"] if s["name"] == name)


def _measure():  # noqa: ANN202
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import ea_warlock_measure as measure  # noqa: PLC0415

    return measure


@functools.lru_cache(maxsize=1)
def reference() -> np.ndarray:
    """The whole model at 1 992 m in the ship's frame, turrets and all: what the hull is scored against."""
    v, f = _measure().ship()
    return v[f]


def _caps(vertices: np.ndarray, faces: np.ndarray, turned: bool) -> np.ndarray:
    """Faces that close the open rims of ``faces``, each rim filled in its own plane; ``turned``: facing the other way."""
    out = [np.zeros((0, 3), dtype=np.int64)]
    for loop in _measure().rim_loops(faces):
        if len(loop) >= 3:
            ears = np.asarray(ear_clip(vertices[loop]), dtype=np.int64).reshape(-1, 3)
            out.append(np.asarray(loop, dtype=np.int64)[ears if turned else ears[:, ::-1]])
    return np.concatenate(out)


@functools.lru_cache(maxsize=1)
def bare() -> tuple[np.ndarray, np.ndarray]:
    """The model without its turrets as ``(vertices, faces)``, the hole each leaves closed where it was cut: a pedestal keeps a flat
    top, a deck a turret was sunk into is whole again."""
    measure = _measure()
    v, f = measure.ship()
    gone = np.zeros(len(f), dtype=bool)
    caps = []
    for s in seats():
        own = measure.turret_faces(s["name"], s["cut_y"])
        gone[own] = True
        caps.append(_caps(v, f[own], turned=True))
    kept = np.concatenate([f[~gone], *caps])
    used, index = np.unique(kept, return_inverse=True)
    return v[used], index.reshape(-1, 3)


@functools.lru_cache(maxsize=1)
def solid() -> np.ndarray:
    """The hull without the print's fittings, thinned: triangles that close all round."""
    vertices, faces = decimate(*strip.lifted(*bare(), _measure().rim_loops), HULL_FACES)
    return vertices[faces]


@functools.lru_cache(maxsize=1)
def hull() -> np.ndarray:
    """The hull's triangles as drawn: :func:`solid` opened where the ship's own fittings and bays stand."""
    return strip.carved(solid())


@functools.lru_cache(maxsize=1)
def walls() -> np.ndarray:
    """The triangles that close :func:`hull` where it was cut open."""
    return strip.walls(solid())


__all__ = ["BIG", "DATA", "HULL_FACES", "LFS_POINTER", "MODEL_FILE", "SMALL", "bare", "hull", "missing", "reference", "seat", "seats", "solid", "table", "walls"]
