"""The mining transport's source model, the faces its hull draws (``parts/ea_mining_transport_hull.py`` builds the hull).

The model is JH1984's print model of the mining transport (Thingiverse thing:6528463, CC BY-SA 4.0; docs/third-party.md,
"Reference-derived data"), committed as downloaded in ``assets/source/ea_mining_transport/`` under Git LFS. Where the file there is still
an LFS pointer (a clone without ``git lfs``), the asset cannot be built.

It is made for a printer: thick walls round hollow parts, their insides cut in steps. Of each hollow shell only the outer skin is
drawn: what is left of the shell beyond a cut across it falls into an outer and an inner skin that no longer touch, and the outer one
is taken. The sphere's own skin, its hold and the pins are measured from the model and built smooth (``parts/ea_mining_transport.py``).
The second command section that lies loose in the model's hold is not drawn.
"""

from __future__ import annotations

import dataclasses
import functools

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from .ea_nova_source import clipped
from .ea_nova_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "ea_mining_transport" / "EA_Mining_Transport_600m.stl"
MAPPING = {"right": "-x", "up": "+z", "aft": "+y"}  # the ship's axes in the file's
LENGTH_M = 632.4
FACE_CUT_Z, STERN_CUT_Z = 180.4, 449.0  # ahead of the first the forward shell is the ship's bow, aft of the second the engines stand
GEARS_XY = (-1.9, 1.2)  # the model's gears stand this far off the ship's axis; they are drawn on it

# The shells by their number of faces, which no two different parts share.
NAMES = {221298: "fore", 156876: "aft", 93774: "engines", 6056: "gear_ring", 2148: "gear_sun", 4740: "gear_planet", 1964: "gear_hub", 1998: "gear_small", 716: "shaft"}
PIPES_Z = (95.0, 115.0)  # the pipes on the spine's thruster blocks are shells of their own, between these
# How many faces are left of each part: the model's are far finer than what can be seen of them.
BUDGET = {"bow": 25500, "engines": 27000, "gear_ring": 3400, "gear_sun": 1000, "gear_planet": 1500, "gear_hub": 500, "gear_small": 420, "spine_pipe": 200}


@dataclasses.dataclass(frozen=True)
class Shell:
    """One part of the model, in the ship's frame."""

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


def _parts(tris: np.ndarray) -> list[np.ndarray]:
    """The connected parts of a soup, each with its faces together."""
    points, faces = stl_clean.welded(tris)
    labels = stl_clean.shell_labels(faces, len(points))
    order = np.argsort(labels, kind="stable")
    first = np.flatnonzero(np.diff(labels[order], prepend=-1))
    return np.split(tris[order], first[1:])


def outer_skin(tris: np.ndarray, cut_z: float, ahead: bool) -> list[np.ndarray]:
    """What is seen from outside of a hollow shell's part ahead of (or aft of) a cut across it: every connected part but the
    inner skin, which is the largest of those that lie within another's bounds."""
    parts = [stl_clean.cleaned(p) for p in _parts(clipped(tris, 2, cut_z, not ahead))]
    reach = max(range(len(parts)), key=lambda k: float(np.abs(parts[k][..., 2] - cut_z).max()))
    lo, hi = parts[reach].reshape(-1, 3).min(axis=0), parts[reach].reshape(-1, 3).max(axis=0)

    def within(p: np.ndarray) -> bool:
        q = p.reshape(-1, 3)
        return bool((q.min(axis=0)[:2] > lo[:2] + 1.0).all() and (q.max(axis=0)[:2] < hi[:2] - 1.0).all())

    inner = max((k for k in range(len(parts)) if k != reach and within(parts[k])), key=lambda k: len(parts[k]))
    return [p for k, p in enumerate(parts) if k != inner and len(p) > 20]


@functools.lru_cache(maxsize=1)
def shells() -> tuple[Shell, ...]:
    """Every part of the model by its name; what is hidden inside others or left out is ``""``."""
    out = []
    for own in _parts(reference()):
        z = own[..., 2]
        name = NAMES.get(len(own), "")
        if not name and PIPES_Z[0] < float(z.min()) and float(z.max()) < PIPES_Z[1]:
            name = "spine_pipe"
        out.append(Shell(name, own))
    return tuple(out)


@functools.lru_cache(maxsize=1)
def drawn() -> tuple[Shell, ...]:
    """The parts the hull draws, thinned: the bow with its collar, the engines with their frame, the pipes and the gears."""
    out = []
    for shell in shells():
        if shell.name == "fore":
            out += [Shell("bow", p) for p in outer_skin(shell.tris, FACE_CUT_Z, True)]
        elif shell.name == "engines":
            out += [Shell("engines", p) for p in outer_skin(shell.tris, STERN_CUT_Z, False)]
        elif shell.name in ("spine_pipe",) or shell.name.startswith("gear_"):
            at = np.array([*GEARS_XY, 0.0]) if shell.name.startswith("gear_") else np.zeros(3)
            out.append(Shell(shell.name, stl_clean.cleaned(shell.tris - at)))
    return tuple(Shell(s.name, stl_clean.thinned(s.tris, BUDGET[s.name])) for s in out)


__all__ = ["BUDGET", "FACE_CUT_Z", "GEARS_XY", "LENGTH_M", "MAPPING", "MODEL_FILE", "STERN_CUT_Z", "Shell", "drawn", "missing", "outer_skin", "reference", "shells"]
