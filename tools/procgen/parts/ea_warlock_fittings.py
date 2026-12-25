"""Everything that stands on the Warlock's hull at a ship's size, put together: the fittings of the fore hull and of the stern, the bays'
frames, and the plating of the walls left blank (``parts/ea_warlock_fore.py``, ``_stern``, ``_bays`` and ``_dress``).

They are drawn and painted, and shots pass through the small ones to the hull; the big solid ones, such as the bays' frames, the bow
cannon and the engines' bells, have collision hulls of their own.
"""

from __future__ import annotations

import functools

import numpy as np

from ..styles import Style
from . import capital as cp
from . import ea_warlock_bays as bays
from . import ea_warlock_dress as dress
from . import ea_warlock_fore as fore
from . import ea_warlock_hull as hull
from . import ea_warlock_paint as paint
from . import ea_warlock_source as source
from . import ea_warlock_stern as stern
from .capital import Part
from .ea_warlock_kit import Kit, Shape

SEAT_M = {source.BIG: 14.5, source.SMALL: 7.5}  # a turret turns within this of its seat
DRESS_CLEAR_M = 2.5  # and the plating keeps this much farther off


def _keep_clear() -> np.ndarray:
    """The boxes that stay free of plating: the turrets' seats, the painted windows and the marks."""
    lo, hi = [], []
    for seat in source.seats():
        r = SEAT_M[seat["kind"]] + DRESS_CLEAR_M
        lo.append(np.asarray(seat["pivot"]) - r)
        hi.append(np.asarray(seat["pivot"]) + r)
    for middle, half in paint.clear_boxes():
        lo.append(np.asarray(middle) - half)
        hi.append(np.asarray(middle) + half)
    return dress.boxes(np.array(lo), np.array(hi))


def _under_turret(shape: Shape) -> bool:
    """Whether a shape stands where a turret turns."""
    points = shape.tris.reshape(-1, 3)
    lo, hi = points.min(axis=0), points.max(axis=0)
    for seat in source.seats():
        at, r = np.asarray(seat["pivot"]), SEAT_M[seat["kind"]]
        top = hi[1] - at[1] if seat["side"] > 0 else at[1] - lo[1]
        base = lo[1] - at[1] if seat["side"] > 0 else at[1] - hi[1]
        near = np.maximum(np.maximum(lo - at, at - hi), 0.0)
        if top > 0.4 and base < 14.0 and near[0] ** 2 + near[2] ** 2 < r * r:
            return True
    return False


@functools.lru_cache(maxsize=1)
def kit() -> tuple[Kit, tuple[tuple[float, float, float], ...]]:
    """Every fitting, and the masts' tips, where their lamps stand."""
    out = Kit()
    bays.frames(out)
    tips = fore.fittings(out)
    stern.fittings(out)
    s = hull.surface()
    of_plate = np.empty(len(s.area), dtype=object)
    of_plate[s.plate] = hull.kinds(s)
    dress.walls(out, s.soup, s.plate, s.area, s.normal, of_plate == hull.PLATES, _keep_clear())
    armor = of_plate == hull.ARMOR
    dress.gaps(out, s.lo[armor], s.hi[armor], s.normal[armor], s.middle[armor])
    out.shapes = [(shape, section) for shape, section in out.shapes if not _under_turret(shape)]
    return out, tuple(tuple(float(v) for v in tip) for tip in tips)


def modules(s: Style) -> list[cp.Module]:
    """The fittings, for each section one module of those shots pass through and one of the solid ones with their hulls."""
    out = []
    for kind, solid in ((hull.FITTINGS, False), (hull.FRAMES, True)):
        for section, mesh in kit()[0].meshes(s, hull.section_at, solid).items():
            part = Part(hull.key(section, kind), mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
            out.append(cp.Module(part, hull.frame_shapes()[section] if solid else (), (), None, cp.LONE, 1.0, section, cp.SKIN_FITTING, solid))
    return out


__all__ = ["kit", "modules"]
