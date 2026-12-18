"""The Hyperion's measured table: the reference model's lengths, widths and heights, the bays, the paint roles and the small
outline helpers every part of ``parts/ea_hyperion.py`` builds from."""

from __future__ import annotations

import numpy as np

from . import capital as cp
from .capital_hull import HullRoles

LENGTH_M = 1025.39
BOW_Z, FORE_END_Z = 50.0, 411.5  # the forward hull's face and its square aft end
FORE_BANDS = ((95.0, 137.0), (336.0, 367.0))  # the bow band and the aft band, at the reference's grooves
NOSE_RING = (50.3, 58.0)  # the blue ring round the nose, just behind its grey face (the stills)
# The face's centre is set back inside a lip round its edge, as the V5c's is (its recess 3.26 m deep). Its lip is 7 to 11.5 m wide;
# ours is narrower so the array's outer rods, out to 32.1 m from the axis, still root inside the recess.
NOSE_RECESS_M, NOSE_LIP_M = 3.25, 3.0
NOSE_FLOOR_Z = BOW_Z + NOSE_RECESS_M
ROOF_Y = 17.2
DECK_W, DECK_H = 29.0, 46.2  # the raised deck's half width and its top
DECK_Z = (104.0, 188.0, 352.0)  # its slope's foot and top, and its end inside the tower
TOWER_Z = (346.0, 468.0)  # the tower's front at the hull and its flat aft face
TOWER_TOP, TOWER_BOTTOM = 105.0, -127.0
TOWER_BANDS = ((50.0, 78.0), (-98.0, -75.0))
TOWER_DRUM_Y, TOWER_DRUM_Z = 142.0, 438.0  # the top of the drum the tower's turret stands on, and its axis
FIN_BOTTOM = -161.0  # the big pod's foot
NECK_END_Z = 492.0
MODULE_Z = (669.0, 725.5)
MODULE_W, MODULE_Y = 66.0, (-19.8, 52.5)
BLOCK_Z = (907.3, 964.5)
BLOCK_W, BLOCK_Y = 127.2, (-82.0, 60.5)
ENGINE_Y = -12.9
NOZZLE_XS = (-76.2, 0.0, 76.2)  # the port bell is the starboard one's twin
NOZZLE_R = 38.0
SPONSON_Z = (346.0, 416.5)
SPONSON_X = 89.5
SPONSON_Y = (-25.0, -69.2)
GIRDER_W, GIRDER_Y = 13.0, (21.5, 39.5)  # the spine's girder: half width, foot and top
BOX_W, BOX_Y = 19.8, (4.5, 21.5)  # the spine's lower box
BUMP_Z, BUMP_TOP = (510.0, 532.0, 645.0, 668.0), 51.2  # the hangar bump: its slopes' feet and tops
# Three single-Starfury bays in each flank of the bump, one Starfury each, opening outward. Their doors sit in the V5c's
# three proud frames (28.5 x 18.5 m, standing out to x = 16.5), sized for a 17.9 x 8.1 m Starfury with 2 m clear;
# the halls are 15.5 m deep, their backs either side of a 1 m wall on the axis.
FURY_BAY_ZS = (555.25, 590.25, 625.75)
FURY_BAY_Y, FURY_BAY_MOUTH, FURY_BAY_DEPTH, FURY_BAY_WALL = 35.0, (21.9, 12.1), 15.5, 0.5  # the in-game Starfury is 15.4 m across, 7.5 m tall, 9.8 m long
FURY_FRAME, FURY_FRAME_X = (28.5, 18.5), 16.5  # each frame's size (along z, up) and its face, where the door is
# The shuttle bay in the tower's aft face, launching aft over the Starfury bays. One shuttle at a time in its 42 m hall:
# the 38 m crew shuttle backs in tail first so it launches nose first; the Kestrel docks with its wings folded up.
SHUTTLE_BAY_Y, SHUTTLE_BAY_MOUTH, SHUTTLE_BAY_DEPTH, SHUTTLE_BAY_WALL = 82.0, (28.0, 24.0), 42.0, 2.0
STARFURIES_PER_BAY, SHUTTLES_PER_BAY = 1, 2
# How each craft sits in the shuttle bay, for the docking and launch code: which way in; how far behind the bay's craft
# point its origin goes so its length sits mid-hall (both origins are well aft of mid-length); and the Kestrel's folded wings,
# each turned up 90 degrees about its root joint (in its own frame), leaving it 23.3 m across, 19.5 m tall, clear of deck and roof
# (the Kestrel as rebuilt from its reference).
SHUTTLE_POSES = {
    "ea_shuttle": {"entry": "tail_first", "inset_m": 4.5},
    "ea_atmo_shuttle": {"entry": "tail_first", "inset_m": 4.53, "wings": "folded_up", "fold_deg": 90.0, "fold_joint_m": [10.77, -1.064],
                        "folded_size_m": [23.3, 19.5, 29.0], "folded_y_m": [-5.53, 13.98]},
}
FURY, SHUTTLE = "starfury_ally", "ea_shuttle"

HULL = HullRoles(side="hull", deck="hull_panel", keel="hull")  # the show's ship is light all over, its keel too
DARK = HullRoles(side="hull_dark", deck="hull_dark", keel="hull_dark")
PANEL = HullRoles(side="hull_panel", deck="hull_panel", keel="hull_panel")
BAND = HullRoles(side="stripe", deck="stripe", keel="stripe", cap="stripe")


def _put(section: str, m: cp.Module, side: str = cp.CENTRE) -> cp.Module:
    return m.in_section(section).on_side(side)


def _lerp(z: float, table: list[tuple[float, float]]) -> float:
    return float(np.interp(z, [a for a, _ in table], [b for _, b in table]))


def _ring(outline: list[tuple[float, float]], z: float) -> list[tuple[float, float, float]]:
    return [(x, y, z) for x, y in outline]


def _rounded(w: float, top: float, bottom: float, r: float, r_low: float | None = None, n: int = 3) -> list[tuple[float, float]]:
    """A rectangle ``w`` either side of the axis from ``bottom`` to ``top`` with its corners rounded (``r`` above, ``r_low`` below)."""
    rl = r if r_low is None else r_low
    out = []
    for cx, cy, rad, a0 in ((w - r, top - r, r, 0.0), (-w + r, top - r, r, 90.0), (-w + rl, bottom + rl, rl, 180.0), (w - rl, bottom + rl, rl, 270.0)):
        out += [(cx + rad * np.cos(np.radians(a)), cy + rad * np.sin(np.radians(a))) for a in np.linspace(a0, a0 + 90.0, n + 1)]
    return out


def _rounded_outside(w: float, top: float, bottom: float, r: float) -> list[tuple[float, float]]:
    """``_rounded``'s outline with each corner cut by one straight edge that touches the arc: eight points that hold the rounded
    outline, at most ``r * (1 / cos 22.5 deg - 1)`` outside it. A collision hull's points, few enough to keep every corner."""
    cut = r * np.tan(np.radians(22.5))
    out = []
    for cx, cy, a0 in ((w - r, top - r, 0.0), (-w + r, top - r, 90.0), (-w + r, bottom + r, 180.0), (w - r, bottom + r, 270.0)):
        for a, along in ((a0, 1.0), (a0 + 90.0, -1.0)):
            c, s = np.cos(np.radians(a)), np.sin(np.radians(a))
            out.append((cx + r * c - along * cut * s, cy + r * s + along * cut * c))
    return out


def _clip(outline: list[tuple[float, float]], keep) -> list[tuple[float, float]]:  # noqa: ANN001 - a linear function of a point
    """The part of a convex outline where ``keep(p)`` is not negative."""
    out: list[tuple[float, float]] = []
    for a, b in zip(outline, outline[1:] + outline[:1], strict=True):
        fa, fb = keep(a), keep(b)
        if fa >= 0.0:
            out.append(a)
        if (fa >= 0.0) != (fb >= 0.0):
            t = fa / (fa - fb)
            out.append((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])))
    return out


def _painted(z0: float, z1: float, bands: tuple[tuple[float, float], ...]) -> bool:
    return any(lo <= z0 and z1 <= hi for lo, hi in bands)
