"""The Narn Jastat station's source model and what is taken from it (``parts/narn_jastat_blade.py`` and ``narn_jastat_hub.py`` build on it).

The model is a Thingiverse print model (docs/third-party.md, "Reference-derived data"), committed as downloaded in
``assets/source/narn_jastat/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``), the asset cannot be
built.

It is 169 shells: five blades that are the same shape to within half a meter, the hub, five links between the blades, and loose filler
sheets inside the blades. The blade ahead is taken as the pattern and placed five times, so all five are exactly alike; the fillers, the
coarse eight-sided tubes and the needle-thin masts and barrels are left out and built anew.

The station's frame: x to starboard, y up from the blades' middle plane, z aft; the first blade points ahead, the next ones follow round to
port. Meters.
"""

from __future__ import annotations

import functools
import importlib.util
import json
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT

MODEL_FILE = REPO_ROOT / "assets" / "source" / "narn_jastat" / "Narn_Jastat_station.stl"
PROFILES = Path(__file__).with_name("narn_jastat_data") / "profiles.json"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
SPAN_M = 2000.0  # the circle round the blades' tips
SCALE = SPAN_M / 911.0  # meters in one unit of the file
MIDDLE = np.array([0.0, 6.0, 69.3])  # the hub's axis and the blades' middle plane in the file
WELD_M = 1e-3
BLADES = 5
TURN_DEG = 360.0 / BLADES
BLADE_FACES, LINK_FACES = 718, 796  # a blade's and a link's shell, told by their faces
# The tubes at a blade's end as the model has them: the axis off the blade's middle, and from where aft of the shoulder their faces go.
# The flaps beside the neck's mouth, open toward the hub: (off the middle, height) of the starboard one's corners. And the sheet in the ridge.
FLAP, FLAP_Z, SHEET_Y, SHEET_Z = ((27.17, -29.13), (48.07, -25.66), (48.07, 25.83), (27.17, 35.26)), -285.106, 81.5, -635.0
TUBE_X, TUBE_FROM_Z, TUBE_REACH_M = 28.6 * SCALE, -329.0 * SCALE, 25.4 * SCALE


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
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the station's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    raw, _ = refview.read_stl(MODEL_FILE)
    p = (np.asarray(raw, dtype=float) - MIDDLE) * SCALE
    tris = np.stack([-p[..., 1], p[..., 2], -p[..., 0]], axis=-1)
    vertices, faces = stl_clean.welded(tris, WELD_M)
    return tris, np.unique(stl_clean.shell_labels(faces, len(vertices)), return_inverse=True)[1]


@functools.lru_cache(maxsize=1)
def profiles() -> dict:
    """The outlines of the round parts (``tools/refview/narn_jastat_measure.py``)."""
    return json.loads(PROFILES.read_text(encoding="utf-8"))


def turn(blade: float) -> np.ndarray:
    """The rotation from the blade ahead to another one, counted round to port; halves are the places between the blades."""
    a = np.radians(TURN_DEG * blade)
    c, s = float(np.cos(a)), float(np.sin(a))
    return np.array([[c, 0.0, s], [0.0, 1.0, 0.0], [-s, 0.0, c]])


def _closed(tris: np.ndarray) -> np.ndarray:
    """A blade's shell without its sheet of doubled faces inside, and with walls in the two flaps beside the neck's mouth, which the model
    leaves open toward the hub."""
    middle = tris.mean(axis=1)
    sheet = (np.abs(middle[:, 1] - SHEET_Y) < 0.1) & (np.ptp(tris[..., 1], axis=1) < 0.15) & (np.abs(middle[:, 0]) < 5.0) & (middle[:, 2] > SHEET_Z)
    walls = []
    for side in (1.0, -1.0):
        ring = np.array([(side * x, y, FLAP_Z) for x, y in FLAP])[:: int(side)]
        walls += [ring[[0, 1, 2]], ring[[0, 2, 3]]]
    vertices, faces = stl_clean.welded(np.concatenate([tris[~sheet], np.array(walls)]), 0.2)
    return vertices[faces]


@functools.lru_cache(maxsize=1)
def blade_shell() -> np.ndarray:
    """The blade ahead as the model has it, tubes and all: one closed shell."""
    tris, labels = reference()
    for shell in np.unique(labels):
        part = tris[labels == shell]
        if len(part) == BLADE_FACES and part[..., 2].max() < -100.0 and abs(part[..., 0].mean()) < 40.0:
            return _closed(stl_clean.cleaned(part))
    raise ValueError("the model has no blade ahead")


@functools.lru_cache(maxsize=1)
def blade() -> np.ndarray:
    """The blade ahead without the coarse tubes and their mouths, which are turned anew."""
    tris = blade_shell()
    middle = tris.mean(axis=1)
    off = np.sqrt((np.abs(tris[..., 0]) - TUBE_X) ** 2 + tris[..., 1] ** 2).max(axis=1)
    tube = (tris[..., 2].max(axis=1) < TUBE_FROM_Z) & (off < TUBE_REACH_M) & (np.abs(middle[:, 0]) > 9.0 * SCALE)
    return tris[~tube]


__all__ = ["BLADES", "LFS_POINTER", "LINK_FACES", "MODEL_FILE", "SCALE", "SPAN_M", "TUBE_X", "TURN_DEG", "blade", "blade_shell", "missing", "profiles", "reference", "turn"]
