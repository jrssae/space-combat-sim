"""The Omega's engines (M10-T68, the spec's ``engines`` and ``tail`` regions, z 1 425 to 1 714.3): four engines on their axes
(x +-49.3, y +-45.2), each with its bore and its hardpoint at the mouth, the cowls between each side's pair, the stern
and the tail blades. One engine is measured; the other three are its mirror images. Frame and numbers as
``parts/ea_omega.py``'s.
"""

from __future__ import annotations

import dataclasses

import numpy as np

from ..styles import Style
from . import capital as cp
from . import capital_solids as cs
from . import ea_omega as om
from . import ea_omega_loft as loft

REGION = "engines"
# The rings round the stern barrels' ends (the spec's 7.0 x 7.0 x 3.0 m pieces): parts with collision of their own, so the
# barrels' ends are covered (the barrels are the stern guns, ``assets/ea_omega.stern_guns``).
RING_SIZE = (6.98, 7.0, 2.99)
GLOW = {loft.HOLE: "nozzle_throat", loft.HOLE_END: "nozzle_throat"}  # the bore's wall and floor, dark: the game lights them
THROAT = cp.throat(16.5, 16.0, 0.73, 26.5)  # the bore's mouth, floor and depth
HOUSING = cp.housing(27.5, 76.0)  # the bell back to where the engine's barrel widens
# The bars across the opening in the tail beam, twelve a side: their two sides (x), the foremost one's middle, how far apart they stand, and
# how far they reach up and down, a metre into the beam's cheeks.
BAR_X, BAR_Z, BAR_PITCH_M, BARS, BAR_REACH_M = (75.19, 77.1), 1473.05, 4.096, 12, 5.6
ENGINES = (("engine_top_r", "", "engine_r", 1.0, 1.0), ("engine_top_l", "x", "engine_l", -1.0, 1.0),
           ("engine_low_r", "y", "engine_r", 1.0, -1.0), ("engine_low_l", "xy", "engine_l", -1.0, -1.0))


def _hardpoint(name: str, sx: float, sy: float) -> cp.Hardpoint:
    x, y = om.ENGINE_XY
    return cp.Hardpoint(name, cp.ENGINE, (sx * x, sy * y, om.ENGINE_MOUTH_Z), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"share": 0.25, "radius_m": 20.0, "throat": THROAT, "housing": HOUSING})


def tail_bars(s: Style) -> list[cp.Module]:
    """The bars across the tail beam's opening, both sides: eight-sided and without the end faces that the cheeks hide. In the plain gray that
    takes no edge band, which would darken parts this narrow whole."""
    bars, half = [], 0.5 * (BAR_X[1] - BAR_X[0])
    for sx in (1.0, -1.0):
        x0, x1 = sorted(sx * x for x in BAR_X)
        for z in BAR_Z + BAR_PITCH_M * np.arange(BARS):
            tris = loft.piece_triangles((x0, -BAR_REACH_M, z - half), (x1, BAR_REACH_M, z + half), loft.BAR)
            bars.append(tris[np.ptp(tris[..., 1], axis=1) > 0.01])
    return om.fitting_list("tail_bars", [], s, special=lambda lo, hi: "casing", shaped=bars)


def modules(s: Style) -> list[cp.Module]:
    """The four engines (each carrying its hardpoint), the two cowls and the engines' and tail's fittings."""
    engines = om.shell_modules(REGION, s, {"engine_up_r": [(name, mirror, section) for name, mirror, section, _, _ in ENGINES]}, special=GLOW)
    points = {name: _hardpoint(name, sx, sy) for name, _, _, sx, sy in ENGINES}
    engines = [dataclasses.replace(m, hardpoints=(points[m.name],)) for m in engines]
    cowls = om.shell_modules(REGION, s, {"cowl_up": [("cowl_top", "", "reactor"), ("cowl_low", "y", "reactor")]})
    rings, rest = [], []
    for p in om.loft.region(REGION)["pieces"]:
        lo, hi = np.asarray(p[0:3]), np.asarray(p[3:6])
        (rings if np.allclose(hi - lo, RING_SIZE, atol=0.05) else rest).append((lo, hi, p))
    rings.sort(key=lambda r: tuple(np.round(r[0], 1)))
    ring_modules = []
    for k, (lo, hi, _) in enumerate(rings):
        section = "engine_r" if lo[0] > 0.0 else "engine_l"
        ring_modules.append(cs.box(f"stern_ring_{k + 1}", tuple(lo), tuple(hi), s, om.DARK).in_section(section).on_side(cp.LONE))
    return [*engines, *cowls, *ring_modules, *om.fitting_list("engine_fittings", [p for _, _, p in rest], s, shaped=om.shaped_fittings(REGION)), *tail_bars(s)]


__all__ = ["BARS", "BAR_PITCH_M", "BAR_REACH_M", "BAR_X", "BAR_Z", "ENGINES", "modules", "tail_bars"]
