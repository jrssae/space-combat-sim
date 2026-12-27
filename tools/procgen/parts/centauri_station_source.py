"""The civilian station's source model, sorted into named parts (``parts/centauri_station_hull.py`` builds the hull).

The model is "Badhaircut55"'s print model (Thingiverse thing:4305185, CC BY-NC-SA 4.0), committed as downloaded in
``assets/source/centauri_station/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Its shape is the model's own;
the paint and the fittings added to it are this project's.

The file stands on its lower masts (+z up) and lies a little off its middle. Here it is turned to the ship's frame (x to starboard,
y up, z aft from the front face) and scaled by one number, ``ACROSS_M``. Whatever has a size of its own (windows, panels, rails) is
given in meters by the files that draw it, so another size is a rebuild.
"""

from __future__ import annotations

import functools
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT

MODEL_FILE = REPO_ROOT / "assets" / "source" / "centauri_station" / "Centauri_Station.stl"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
ACROSS_M = 530.0  # the station's one size: its width over the fins
MODEL_ACROSS = 265.0  # the same in the file's units
SCALE = ACROSS_M / MODEL_ACROSS
MODEL_MIDDLE = (0.0, 6.35, 0.0)
MIDDLE_Z = ACROSS_M / 2.0
BELT_HALF = 6.6  # file units: every shell wholly nearer the middle plane than this is the belt's
PARTS = ("plate", "core", "platform", "fin", "arm", "arm_box", "pipe", "machinery", "antenna", "mast", "foot", "belt")


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    where = path.relative_to(REPO_ROOT).as_posix() if path.is_relative_to(REPO_ROOT) else str(path)
    if not path.is_file():
        return f"its source model is not on this machine ({where})"
    with path.open("rb") as f:
        if f.read(len(LFS_POINTER)).startswith(LFS_POINTER):
            return f"its source model has not been fetched ({where} is a Git LFS pointer; run `git lfs pull`)"
    return ""


def _read(path: Path) -> np.ndarray:
    raw = path.read_bytes()
    count = int(np.frombuffer(raw[80:84], "<u4")[0])
    row = np.dtype([("n", "<f4", 3), ("v", "<f4", (3, 3)), ("a", "<u2")])
    return np.frombuffer(raw, dtype=row, offset=84, count=count)["v"].astype(float)


def closed(tris: np.ndarray) -> np.ndarray:
    """The triangles with every hole filled by a fan round the hole's own corners' middle (a hole of three or four: by its corners)."""
    v, f = stl_clean.welded(tris)
    ways = {(int(a), int(b)) for tri in f for a, b in zip(tri, np.roll(tri, -1), strict=True)}
    after: dict[int, list[int]] = {}
    for a, b in sorted(ways):
        if (b, a) not in ways:
            after.setdefault(b, []).append(a)  # the filling runs against the faces beside it
    caps = []
    while after:
        start = min(after)
        ring, at = [start], after[start].pop()
        if not after[start]:
            del after[start]
        while at != start and at in after:
            ring.append(at)
            following = after[at].pop()
            if not after[at]:
                del after[at]
            at = following
        p = v[ring]
        if at != start or len(ring) < 3:
            continue
        if len(ring) <= 4:
            caps += [np.stack([p[0], p[k], p[k + 1]]) for k in range(1, len(ring) - 1)]
        else:
            middle = p.mean(axis=0)
            caps += [np.stack([middle, p[k], p[(k + 1) % len(ring)]]) for k in range(len(ring))]
    return np.concatenate([tris, np.stack(caps)]) if caps else tris


def _named(tris: np.ndarray) -> str:
    """Which part a shell is, by its faces and its box (file units, the middle at 0)."""
    p = tris.reshape(-1, 3)
    low, high = p.min(axis=0), p.max(axis=0)
    size, faces, height = np.sort(high - low), len(tris), abs((low[2] + high[2]) / 2.0)
    if max(abs(low[2]), abs(high[2])) < BELT_HALF:
        return "belt"
    if size[0] > 90.0:
        return "plate"
    if size[2] > 140.0:
        return "mast" if size[1] < 5.0 else "core"  # the two pyramids inside the plates are as long, and wide
    if size[2] > 85.0 and size[1] < 5.0:
        return "antenna"
    if faces == 132 and size[2] > 120.0:
        return "platform"
    if faces == 908:
        return "arm"
    if faces == 12 and size[0] > 7.0:
        return "arm_box"
    if faces in (96, 476, 316) and height > 30.0:
        return "pipe"
    if faces == 48 and size[0] > 20.0:
        return "foot"
    return "fin" if height < 45.0 else "machinery"


@functools.lru_cache(maxsize=1)
def shells() -> list[tuple[str, np.ndarray]]:
    """Every shell of the model, closed, in the ship's frame (m), with its part's name."""
    if reason := missing():
        raise FileNotFoundError(reason)
    tris = _read(MODEL_FILE) - np.array(MODEL_MIDDLE)
    vertices, faces = stl_clean.welded(tris)
    labels = stl_clean.shell_labels(faces, len(vertices))
    out = []
    for label in np.unique(labels):
        own = tris[labels == label]
        x, y, z = np.moveaxis(closed(stl_clean.cleaned(own)), 2, 0)
        out.append((_named(own), np.stack([x, z, -y], axis=2) * SCALE + np.array([0.0, 0.0, MIDDLE_Z])))
    return out


__all__ = ["ACROSS_M", "MIDDLE_Z", "MODEL_FILE", "PARTS", "SCALE", "closed", "missing", "shells"]
