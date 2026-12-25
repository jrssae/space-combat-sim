"""The mining transport against its source model, closed and open (docs/agent-workflow.md, "STL fidelity"): the planes each part seen up
close is cut at, for ``tools/refview/sections.py``, and the model as it stands with the ship open.

Frame: the generator's (x to starboard, y up from the sphere's axis, z aft from the bow), which is the model's own at 632.4 m. The
model is a printer's: its bow and engines are hollow, and the ship's are drawn as skins alone, so those planes compare outlines. The
hold's fittings are one-sided too, and its wall is held by its radius (:data:`HOLD_Z`); the gears are compared alone, moved onto the axis as
the ship's are. The model's pins stick through its own skin: the ship's stand inside it, and only their number and length are the model's.
The second command section that lies loose in the model's hold is left out.
"""

from __future__ import annotations

import numpy as np

from tools.refview.sections import SectionPlane, cut_segments

from ..core.portable_math import hypot
from . import ea_mining_transport as ship
from . import ea_mining_transport_source as source

ALL = (-185.0, 185.0, -185.0, 185.0)


def _z(name: str, z: float, window: tuple[float, float, float, float], **kw: object) -> SectionPlane:
    return SectionPlane(f"{name}_z{z:.0f}", 2, z, window, **kw)


PLANES: dict[str, list[SectionPlane]] = {
    "saucer": [_z("saucer", z, (-60.0, 60.0, 5.0, 75.0), outline=True) for z in (20.0, 45.0, 70.0)],
    "spine": [_z("spine", z, (-65.0, 65.0, 5.0, 95.0), outline=True) for z in (105.0, 130.0, 150.0, 170.0)],
    "face": [_z("collar", 178.0, (-100.0, 100.0, -100.0, 100.0), relief=True)],
    "sphere": [_z("sphere", z, ALL, outline=True) for z in (190.0, 215.0, 236.0, 270.0, 310.0, 350.0, 400.0, 418.0, 440.0)],
    "engine_frame": [_z("frame", z, (-115.0, 115.0, -115.0, 115.0), outline=True) for z in (490.0, 505.0)],
    "engines": [*(_z("engines", z, (-90.0, 90.0, -80.0, 80.0), outline=True) for z in (530.0, 560.0, 590.0, 615.0)),
                SectionPlane("engines_y40", 1, 40.0, (-90.0, 90.0, 470.0, 634.0), outline=True)],
}
OPEN_PLANES = (SectionPlane("whole_x0", 0, 0.0, (-90.0, 640.0, -185.0, 185.0), outline=True),)
GEAR_PLANES = tuple(_z("gears", z, ALL) for z in (341.0, 345.0, 349.0))
HOLD_Z = (260.0, 280.0, 300.0, 325.0)  # where the hold's wall is measured
LOOSE = 77518  # the second command section, by its number of faces
SLIDES = {"fore": -ship.OPEN_M, "spine_pipe": -ship.OPEN_M, "pin": -ship.PINS_OPEN_M}


def model(open_: bool = False) -> np.ndarray:
    """The model's triangles, its parts slid apart as the ship's are when it stands open."""
    out = []
    for shell in source.shells():
        if len(shell.tris) == LOOSE:
            continue
        lo, hi = shell.box()
        name = shell.name or ("pin" if _is_pin(lo, hi) else "")
        out.append(shell.tris + [0.0, 0.0, SLIDES.get(name, 0.0) if open_ else 0.0])
    return np.concatenate(out)


def gears() -> np.ndarray:
    """The model's gears, on the ship's axis."""
    return np.concatenate([s.tris for s in source.shells() if s.name.startswith("gear_")]) - [*source.GEARS_XY, 0.0]


def hold_radius(z: float) -> float:
    """How far from the axis the model's hold wall stands at ``z``."""
    (fore,) = (s.tris for s in source.shells() if s.name == "fore")
    points = cut_segments(fore, 2, z).reshape(-1, 2)
    r = hypot(points[:, 0], points[:, 1])
    return float(np.median(r[(r > 100.0) & (r < ship.sphere_r(z) - 2.0)]))


def _is_pin(lo: np.ndarray, hi: np.ndarray) -> bool:
    return bool(hi[2] - lo[2] > 80.0 and (hi - lo)[:2].max() < 8.0)


__all__ = ["GEAR_PLANES", "HOLD_Z", "OPEN_PLANES", "PLANES", "SLIDES", "gears", "hold_radius", "model"]
