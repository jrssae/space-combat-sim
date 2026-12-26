"""The Omega's two bow gun housings (the spec's ``beam_pods`` region): one on each shield (|x| 66 to 97, z 180 to 250), the port one
the starboard one mirrored. Each has two barrels, side by side in open slots and firing ahead: the larger on top, the pulse
cannon's, and the smaller below, the fore beam's (:data:`PULSE_MUZZLE`, :data:`BEAM_MUZZLE`; ``assets/ea_omega.py`` puts the mounts there).
The disc and the drum on the shield are the spec's measured pieces; the housing and the barrels are drawn here in the same places
and sizes. Frame and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

import numpy as np

from ..styles import Style
from . import capital as cp
from . import ea_omega_gunworks as gw
from . import ea_omega_loft as loft

REGION = "beam_pods"
FOOT = ("trim_9042", "piece_9061")  # the round disc on the shield and the drum the housing turns on, in the measured table
PULSE_AXIS, BEAM_AXIS = (83.47, 9.67), (87.8, -7.45)  # each barrel's middle: x, y
PULSE_MUZZLE, BEAM_MUZZLE = (*PULSE_AXIS, 191.0), (*BEAM_AXIS, 203.1)  # the barrels' tips
# The housing from above (x, z): a wedge that opens toward the bow, with its back corners cut.
PLAN = ((73.1, 200.1), (83.4, 200.1), (91.2, 221.5), (96.5, 224.7), (96.5, 238.0), (90.6, 244.2), (78.0, 244.2), (73.1, 239.0))
KEEL_Y, LOW_SLOT_Y, HIGH_SLOT_Y, ROOF_Y = -18.3, (-11.6, -3.4), (1.0, 18.4), 19.7  # up the housing: its floor, its two slots, its roof
FLOOR_FACE_Y, ROOF_FACE_Y, BEVEL = -21.4, 22.8, 0.76  # its beveled faces below and above, their share of the plan
HIGH_BACK_Z, LOW_BACK_Z = 230.7, 227.6  # the slots' back walls
HIGH_WALL_X, LOW_WALL_X = 75.0, 83.8  # their inner walls
HOUSE, SLOT, BAND, BARREL, BORE = "casing", "casing_dark", "casing", "casing_dark", "bore"  # the housing wears the hull's grey, its slots and barrels are darker


def _cut(axis: int, at: float, above: bool) -> list[tuple[float, float]]:
    """The housing's plan on one side of a line across it."""
    out = []
    keep = lambda p: (p[axis] - at) * (1.0 if above else -1.0) >= 0.0  # noqa: E731
    for p, q in zip(PLAN, (*PLAN[1:], PLAN[0]), strict=True):
        if keep(p):
            out.append(p)
        if keep(p) != keep(q):
            t = (at - p[axis]) / (q[axis] - p[axis])
            out.append(tuple(a + t * (b - a) for a, b in zip(p, q, strict=True)))
    return out


def housing() -> list[gw.Piece]:
    """The starboard housing: three decks with a slot for a barrel between each two, closed behind, and its lugs and hinges."""
    low, high = LOW_SLOT_Y, HIGH_SLOT_Y
    x0, z0 = np.mean(PLAN, axis=0)
    inset = [(x0 + BEVEL * (x - x0), z0 + BEVEL * (z - z0)) for x, z in PLAN]
    ring = lambda y, plan=PLAN: [(x, y, z) for x, z in plan]  # noqa: E731
    decks = [gw.loft_block([ring(low[1]), ring(high[0])], HOUSE)]
    for slot, edge, face in ((low[0], KEEL_Y, FLOOR_FACE_Y), (high[1], ROOF_Y, ROOF_FACE_Y)):  # the floor and the roof, beveled all round
        decks.append(gw.loft_block([ring(slot), ring(edge), ring(face, inset)], HOUSE))
    walls = [gw.slab(_cut(0, HIGH_WALL_X, False), "y", high, SLOT), gw.slab(_cut(1, HIGH_BACK_Z, True), "y", high, SLOT),
             gw.slab(_cut(1, LOW_BACK_Z, True), "y", low, SLOT),
             gw.slab([p for p in _cut(0, LOW_WALL_X, False) if p[1] <= LOW_BACK_Z] + [(LOW_WALL_X, LOW_BACK_Z), (73.1, LOW_BACK_Z)], "y", low, SLOT)]
    lugs = [gw.block((79.0, ROOF_FACE_Y - 0.4, 226.9), (87.0, ROOF_FACE_Y + 1.0, 237.1), BAND),
            gw.block((79.0, FLOOR_FACE_Y - 0.6, 226.9), (87.0, FLOOR_FACE_Y + 0.4, 237.1), BAND)]
    hinges = [gw.block((89.5, y0, 224.6), (95.4, y1, 231.2), BAND) for y0, y1 in ((1.9, 6.3), (12.6, 17.0))]
    return [*decks, *walls, *lugs, *hinges, gw.block((79.4, -15.7, 243.6), (89.6, 17.9, 245.6), BAND)]


def pulse_barrel() -> list[gw.Piece]:
    """The larger barrel: a flared muzzle, a narrow neck and a banded sleeve, turning on a drum at the slot's back."""
    x, y = PULSE_AXIS
    profile = ((214.0, 0.0, BORE), (214.0, 4.3, BORE), (191.6, 5.9, BORE), (191.0, 6.4, BAND), (191.0, 7.9, BAND), (191.5, 8.5, BAND), (197.6, 8.5, BARREL),
               (198.6, 6.4, BARREL), (204.6, 7.0, BAND), (205.1, 8.2, BAND), (207.3, 8.2, BARREL), (207.5, 7.6, BARREL), (214.6, 7.6, BAND),
               (214.9, 8.2, BAND), (223.1, 8.2, BARREL), (225.5, 6.7, BARREL), (225.5, 0.0, BARREL))
    drum = ((high := HIGH_SLOT_Y)[0], 0.0, SLOT), (high[0], 8.5, SLOT), (high[1], 8.5, SLOT), (high[1], 0.0, SLOT)
    clips = [gw.block((x + 7.6 * u - w, y + 7.6 * v - h, 196.8), (x + 7.6 * u + w, y + 7.6 * v + h, 206.0), BAND)
             for u, v, w, h in ((1.0, 0.0, 1.1, 1.6), (0.0, 1.0, 1.6, 1.1), (0.0, -1.0, 1.6, 1.1))]  # over the neck, one turned to the shield left out
    return [*clips, *gw.turned((x, y, 0.0), "z", profile, 16), *gw.turned((83.5, 0.0, 225.3), "y", drum, 14)]


def beam_barrel() -> list[gw.Piece]:
    """The smaller barrel: a thin emitter tube out of a thicker sleeve, a round breech behind it."""
    x, y = BEAM_AXIS
    profile = ((210.0, 0.0, BORE), (210.0, 1.7, BORE), (203.1, 2.0, BAND), (203.1, 2.5, BAND), (211.2, 2.5, BAND), (211.6, 3.2, BARREL), (222.0, 3.2, BARREL),
               (222.3, 3.9, BAND), (228.0, 3.9, BAND), (228.0, 0.0, BAND))
    return gw.turned((x, y, 0.0), "z", profile, 12)


def modules(s: Style) -> list[cp.Module]:
    """The starboard housing with its foot and barrels, in the bow section; the port one is its mirrored twin. Shots pass through it."""
    tables = {t["name"]: t for t in loft.region(REGION)["shells"]}
    foot = [(loft.shell_triangles(tables[name]), "hull_dark") for name in FOOT]
    mesh = gw.mesh([*foot, *housing(), *pulse_barrel(), *beam_barrel()], s)
    part = cp.Part("bow_guns_r", mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return [cp.Module(part, (), (), None, cp.RIGHT, 1.0, "bow", cp.SKIN_FITTING, False)]


__all__ = ["BEAM_MUZZLE", "PULSE_MUZZLE", "beam_barrel", "housing", "modules", "pulse_barrel"]
