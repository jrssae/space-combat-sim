"""The Vorlon heavy cruiser's source model, the faces its hull draws (``parts/vorlon_heavy_cruiser_hull.py`` builds the modules).

The model is "Badhaircut55"'s print model of the ship (Thingiverse thing:4394203, CC BY-NC-SA 4.0; docs/third-party.md, "Reference-derived
data"), kept as downloaded in ``assets/source/vorlon_heavy_cruiser/`` under Git LFS. Where the file there is still an LFS pointer (a clone
without ``git lfs``), the asset cannot be built.

Frame: x to starboard, y up, z aft from the claws' tips, meters at ``LENGTH_M``; x and y are zero on the axis the four claws stand round,
which is also the middle of the lobes and the stern. The model is some 730 shells laid into each other. The big ones are told apart by
where they lie (``SHELLS``), the small ones are the claws' teeth, told apart by their faces (``TEETH``). What changes on the way:

* both sides are the starboard one: the port shells are left out and mirrored by the hull;
* the big shells are coarse, long flat facets with the right corners: they are rounded (``core/curved_refine.py``), their hard edges kept;
* some blocks behind the teeth, and the struts from the claws' roots to the body, are open at an end: they are closed.
"""

from __future__ import annotations

import functools
from dataclasses import dataclass

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import refined, skinned
from .minbari_nial_source import missing as _missing
from .vorlon_fighter_source import closed

MODEL_FILE = REPO_ROOT / "assets" / "source" / "vorlon_heavy_cruiser" / "Vorlon_Dreadnought_1528m.stl"
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft: the claws lead
LENGTH_M = 1528.0
OFF_M, TURN_DEG, ROUNDS, CREASE_DEG = 1.0, 14.0, 2, 40.0  # how finely the big shells are rounded
TOOTH_CREASE_DEG = 20.0
AXIS_DROP_M = 28.35  # the claws' axis under the middle of the model's own height, which the small body on top draws up
SMALL_M = 40.0  # a shell no longer than this any way is a tooth's


@dataclass(frozen=True)
class Shell:
    """One big shell: how many faces it has in the file and where its middle lies, near enough; ``pair``: drawn a side."""

    faces: int
    middle: tuple[float, float, float]
    pair: bool = False


SHELLS: dict[str, Shell] = {
    "bulb": Shell(1728, (0.0, 0.0, 1318.0)),
    "body": Shell(930, (0.0, 2.0, 890.0)),
    "lobe_top": Shell(1264, (0.0, 98.0, 952.0)),
    "lobe_bottom": Shell(1264, (0.0, -98.0, 952.0)),
    "lobe_side": Shell(1264, (157.0, 0.0, 952.0), True),
    "claw_upper": Shell(750, (127.0, 60.0, 740.0), True),
    "claw_lower": Shell(750, (127.0, -60.0, 740.0), True),
    "arm_upper": Shell(250, (88.0, 64.0, 807.0), True),
    "arm_lower": Shell(250, (88.0, -64.0, 807.0), True),
    "strut_upper": Shell(10, (69.5, 60.0, 904.0), True),
    "strut_lower": Shell(10, (69.5, -60.0, 904.0), True),
    "pylon": Shell(740, (0.0, 108.0, 1274.0)),
    "crest_upper": Shell(340, (0.0, 171.0, 1165.0)),
    "crest_lower": Shell(340, (0.0, 142.0, 1165.0)),
    "crest_collar": Shell(108, (0.0, 157.0, 1196.0)),
    "crest_tendril": Shell(372, (22.0, 158.0, 1048.0), True),
    "pod_upper": Shell(378, (62.0, 76.0, 1257.0), True),
    "pod_lower": Shell(378, (62.0, -76.0, 1257.0), True),
    "side_pod": Shell(220, (137.0, 0.0, 1168.0), True),
    "inner_lobe_out_upper": Shell(336, (63.0, 18.0, 685.0), True),
    "inner_lobe_out_lower": Shell(336, (63.0, -13.0, 685.0), True),
    "inner_lobe_in_upper": Shell(336, (26.0, 37.0, 685.0), True),
    "inner_lobe_in_lower": Shell(336, (26.0, -33.0, 685.0), True),
}
TENDRIL_FACES = 360  # four a side before the inner body, some of them one shell with another
TEETH = {"leaf": 20, "knob": 16, "frame": 10, "root_block": 8}  # a tooth's parts by their faces: two blue leaves, a knob between, gray backing


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(MODEL_FILE)


@functools.lru_cache(maxsize=1)
def reference() -> np.ndarray:
    """The model's faces, untouched, in the ship's frame."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    raw, _ = refview.read_stl(MODEL_FILE)
    tris, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    lo, hi = tris.min(axis=(0, 1)), tris.max(axis=(0, 1))
    return tris - np.array([0.5 * (lo[0] + hi[0]), 0.5 * (lo[1] + hi[1]) - AXIS_DROP_M, lo[2]])


@functools.lru_cache(maxsize=1)
def parts() -> tuple[dict[str, np.ndarray], dict[str, np.ndarray]]:
    """The model's own faces sorted: the big shells by name (the starboard one of a pair), and the starboard teeth by kind."""
    from tools.refview import refview  # noqa: PLC0415

    tris = reference()
    label = np.unique(refview.shells(tris), return_inverse=True)[1].reshape(-1)
    big: dict[str, np.ndarray] = {}
    teeth: dict[str, list[np.ndarray]] = {kind: [] for kind in TEETH}
    tendrils, unknown = [], []
    for k in range(int(label.max()) + 1):
        shell = tris[label == k]
        lo, hi = shell.min(axis=(0, 1)), shell.max(axis=(0, 1))
        middle = 0.5 * (lo + hi)
        if float((hi - lo).max()) < SMALL_M:
            kind = next((name for name, faces in TEETH.items() if faces == len(shell)), None)
            if kind and middle[0] > 0.0:
                teeth[kind].append(closed(shell))
            elif middle[0] > 0.0:
                unknown.append(f"{len(shell)} faces at {np.round(middle)}")
        elif len(shell) == TENDRIL_FACES and middle[0] > 0.0:
            tendrils.append(shell)
        else:
            fits = [name for name, s in SHELLS.items() if abs(len(shell) - s.faces) <= 4 and float(np.abs(middle - s.middle).max()) < 12.0]
            if fits:
                big[fits[0]] = closed(shell) if fits[0].startswith("strut") else shell
            elif middle[0] > 0.0:
                unknown.append(f"{len(shell)} faces at {np.round(middle)}")
    if unknown:
        raise ValueError(f"shells of the model that no part takes: {', '.join(unknown)}")
    if lost := sorted(set(SHELLS) - set(big)):
        raise ValueError(f"the model has no {', '.join(lost)}")
    big["tendrils"] = np.concatenate(tendrils)
    return big, {kind: np.concatenate(shells) for kind, shells in teeth.items()}


def rounded(tris: np.ndarray) -> np.ndarray:
    """A big shell as drawn, faces with their corners' normals, (n, 3, 6)."""
    return np.concatenate(refined(stl_clean.cleaned(tris), OFF_M, TURN_DEG, ROUNDS, CREASE_DEG).corners(), axis=2)


def flat(tris: np.ndarray) -> np.ndarray:
    """A tooth's faces with their corners' normals, its edges hard."""
    return np.concatenate(skinned(tris, TOOTH_CREASE_DEG).corners(), axis=2)


@functools.lru_cache(maxsize=1)
def shells() -> dict[str, np.ndarray]:
    """Every big shell as drawn, the struts with hard edges."""
    return {name: flat(tris) if name.startswith("strut") else rounded(tris) for name, tris in parts()[0].items()}


@functools.lru_cache(maxsize=1)
def teeth() -> dict[str, np.ndarray]:
    """The starboard claws' teeth as drawn, by kind."""
    return {kind: flat(tris) for kind, tris in parts()[1].items()}


__all__ = ["AXIS_DROP_M", "LENGTH_M", "MAPPING", "MODEL_FILE", "SHELLS", "TEETH", "flat", "missing", "parts", "reference", "rounded", "shells", "teeth"]
