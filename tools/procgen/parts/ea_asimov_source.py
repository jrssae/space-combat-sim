"""The Asimov liner's source model, the faces its hull draws (``parts/ea_asimov_hull.py`` builds the hull).

The model is Badhaircut55's print model of the liner (Thingiverse thing:4295670, CC BY-NC-SA 4.0; docs/third-party.md,
"Reference-derived data"), committed as downloaded in ``assets/source/ea_asimov/`` under Git LFS. Where the file there is still an LFS
pointer (a clone without ``git lfs``), the asset cannot be built.

Each of its shells is named by where it stands and how big it is (:func:`name_of`) and drawn where the model has it, but for the five
that are the sphere's skin (:data:`SKIN`): the turning band, the liveries and the show's bowl need a skin of their own, which
``parts/ea_asimov.py`` lays on the same sphere and the same two sunken bands. Open ends that show are closed (:func:`capped`), and faces of two shells in one plane are set a little apart so they do not flicker.
"""

from __future__ import annotations

import dataclasses
import functools
from pathlib import Path

import numpy as np

from ..core import coplanar, stl_clean
from ..core.context import REPO_ROOT
from ..core.portable_math import hypot
from .ea_nova_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "ea_asimov" / "EA_Asimov_liner_600m.stl"
MAPPING = {"right": "-x", "up": "+z", "aft": "+y"}  # the ship's axes in the file's
LENGTH_M = 600.0
SKIN = "skin"  # the sphere's own shells, not drawn
SCRAP = "scrap"  # loose faces that are no part of anything
SKIN_HALF_M = 130.0  # only the sphere's shells reach this far out on every side
SCRAP_FACES = 3
FLAT_M = 0.05  # by default an open end's corners lie this close to one plane
# The parts whose open ends are closed, and how far from flat such an end may be.
CAPPED = {"column": FLAT_M, "fin": FLAT_M, "keel": FLAT_M, "neck": FLAT_M, "bulkhead": FLAT_M, "seat": FLAT_M, "thruster": FLAT_M, "reactor": FLAT_M, "arm": FLAT_M,
          "tooth": 9.0, "tooth_aft": 9.0, "clamp_fore": 9.0, "clamp_aft": 9.0, "tank": 1.0, "saucer": 0.02}

# The belly plate ahead of the skirt sticks out of the ship's flank at its aft corners, its upper side missing: they are drawn in to the
# flank's own corner. Where they are (x, z, to port the same), and where they go.
FLAP_AT, FLAP_TO = (42.26, 105.652), (40.11, 20.314, 106.301)


@dataclasses.dataclass(frozen=True)
class Shell:
    """One connected part of the model, in the ship's frame."""

    name: str
    tris: np.ndarray

    def box(self) -> tuple[np.ndarray, np.ndarray]:
        p = self.tris.reshape(-1, 3)
        return p.min(axis=0), p.max(axis=0)


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(MODEL_FILE)


def reference() -> np.ndarray:
    """The whole model as downloaded, turned into the ship's frame at the built length."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    raw, _ = refview.read_stl(MODEL_FILE)
    turned, _ = refview.to_ship_frame(raw, refview.frame_matrix(MAPPING["right"], MAPPING["up"], MAPPING["aft"]), LENGTH_M)
    return np.asarray(turned, dtype=float).reshape(-1, 3, 3)


def name_of(faces: int, lo: np.ndarray, hi: np.ndarray) -> str:
    """What a shell is, by its box and its number of faces."""
    size, mid = hi - lo, 0.5 * (lo + hi)
    x, y = abs(mid[0]), abs(mid[1])
    if min(hi[0], -lo[0], hi[1], -lo[1]) > SKIN_HALF_M:
        return SKIN
    if faces <= SCRAP_FACES:
        return SCRAP
    if float(hypot(mid[0], mid[1])) > 100.0:
        return "clamp_fore" if mid[2] < 331.0 else "clamp_aft"
    if faces == 58:
        return "tooth" if mid[2] < 331.0 else "tooth_aft"
    if mid[2] < 331.0:
        return _name_ahead(faces, size, mid, x)
    if faces > 1000:
        return "engine"
    if size[2] > 100.0:
        return "reactor"
    if faces == 134:
        return "arm"
    if min(size[0], size[1]) > 60.0:
        return "hub"
    if 50.0 < x < 70.0 and y < 50.0 and mid[2] > 500.0:
        return "engine_pipe"
    return "hatch" if faces == 16 else "frame_pipe"


def _name_ahead(faces: int, size: np.ndarray, mid: np.ndarray, x: float) -> str:
    """The parts of the command section and the spine."""
    if size[0] > 40.0:
        if faces > 1000:
            return "saucer"
        if faces == 36:
            return "neck"
        return "column" if faces == 8 else "keel" if mid[1] < 27.0 else "bulkhead" if size[2] < 12.0 else "skirt"
    if faces == 4:
        return "fin"
    if faces == 24 and size[0] > 25.0:
        return "pod"
    if faces == 28 and size[2] > 15.0:
        return "thruster"
    if faces == 18:
        return "seat" if size[0] > 20.0 else "pad"
    if size[0] > 30.0:
        return "tank"
    if faces in (8, 76) and x < 1.0:
        return "mast"
    return "pipe" if faces > 100 else "fitting"


def _open_loops(faces: np.ndarray) -> list[list[int]]:
    """The rings of corners round a shell's open ends, each running as the faces that would close it; no corner twice in one."""
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]).tolist()
    own = {(a, b) for a, b in edges}
    onward: dict[int, list[int]] = {}
    for a, b in sorted(own):
        if (b, a) not in own:
            onward.setdefault(b, []).append(a)
    loops = []
    while onward:
        path = [min(onward)]
        while path and path[-1] in onward:
            ways = onward[path[-1]]
            step = ways.pop()
            if not ways:
                del onward[path[-1]]
            if step in path:  # a ring closed: what led to it goes on without it
                at = path.index(step)
                loops.append(path[at:])
                path = path[: at + 1]
            else:
                path.append(step)
    return [q for q in loops if len(q) > 2]


def capped(tris: np.ndarray, flat_m: float = FLAT_M) -> np.ndarray:
    """A shell with its open ends that lie within ``flat_m`` of a plane closed, each by a fan of faces that look out of it."""
    points, faces = stl_clean.welded(tris)
    out = [tris]
    for loop in _open_loops(faces):
        ring = points[loop]
        mid = ring.mean(axis=0)
        across = np.linalg.svd(ring - mid)[2][2]
        fan = np.stack([np.broadcast_to(mid, ring.shape), ring, np.roll(ring, -1, axis=0)], axis=1)
        areas = np.cross(fan[:, 1] - fan[:, 0], fan[:, 2] - fan[:, 0])
        whole = float(np.linalg.norm(areas.sum(axis=0))) > 0.5 * float(np.linalg.norm(areas, axis=1).sum())  # not a slit between unmatched edges
        if whole and float(np.abs((ring - mid) @ across).max()) <= flat_m:
            out.append(fan)
    return np.concatenate(out)


def _drawn_in(tris: np.ndarray) -> np.ndarray:
    """The skirt with its belly plate's loose corners on the flank."""
    out = tris.copy()
    loose = (np.abs(np.abs(out[..., 0]) - FLAP_AT[0]) < 0.1) & (np.abs(out[..., 2] - FLAP_AT[1]) < 0.1)
    out[loose] = np.stack([np.sign(out[loose][:, 0]) * FLAP_TO[0], np.full(int(loose.sum()), FLAP_TO[1]), np.full(int(loose.sum()), FLAP_TO[2])], axis=1)
    return out


@functools.lru_cache(maxsize=1)
def shells() -> tuple[Shell, ...]:
    """Every shell of the model by its name, cleaned; the sphere's skin and the scraps are in it too."""
    tris = reference()
    points, faces = stl_clean.welded(tris)
    labels = stl_clean.shell_labels(faces, len(points))
    order = np.argsort(labels, kind="stable")
    tris, labels = tris[order], labels[order]
    first = np.flatnonzero(np.diff(labels, prepend=-1))
    out = []
    for own in np.split(tris, first[1:]):
        p = own.reshape(-1, 3)
        name = name_of(len(own), p.min(axis=0), p.max(axis=0))
        own = stl_clean.cleaned(_drawn_in(own) if name == "skirt" else own)
        out.append(Shell(name, capped(own, CAPPED[name]) if name in CAPPED else own))
    return tuple(out)


@functools.lru_cache(maxsize=1)
def drawn() -> tuple[Shell, ...]:
    """The shells the hull draws, no two shells' faces left in one plane to flicker."""
    kept = [s for s in shells() if s.name not in (SKIN, SCRAP)]
    pieces = coplanar.separate_pieces([s.tris for s in kept])
    return tuple(Shell(s.name, p) for s, p in zip(kept, pieces, strict=True))


__all__ = ["CAPPED", "LENGTH_M", "MAPPING", "MODEL_FILE", "SCRAP", "SKIN", "Shell", "capped", "drawn", "missing", "name_of", "reference", "shells"]
