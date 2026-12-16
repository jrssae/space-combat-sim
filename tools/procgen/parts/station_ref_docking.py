"""The reference Babylon 5's main docking bay inner doors: two toothed leaves across the model's docking tunnel, as the maintainer
asked after the show (2026-12-15).

The model's tunnel runs from its mouth to a shut back wall, ringed every 20 m by wall frames that narrow it to the mouth's own
outline (a wide band across a taller core, turned 45 degrees about the axis). The show's captures of the tunnel ("docking bay red
lights inner doors closing" most) count three frames between the mouth's and the inner doors, so the doors stand in the fourth
frame past the mouth's, 82.5 m in. The rest of the tunnel, 273.5 m to the back wall (261.5 m to the lane's end), is the bay behind
them: the model's own walls, lit red by the tunnel's floods, deep enough for a 131 m hull with room at both ends (``MIN_BAY_M``).

Each leaf is a plate across the frame's opening from the sawtooth seam on the axis to past the core's top or bottom, its edges
inside the frame; the game slides the upper one up the tunnel's short side and the lower one down (``AirlockLeaves``), into the
frame, until the opening is clear. Frames: the station frame (x starboard, y up, z aft from the bow tip), and the leaves' own frame
(x along the tunnel's long side, y along its short side, z aft), turned to the tunnel by ``station_ref_collision.tunnel_axes``.
"""

from __future__ import annotations

import math

import numpy as np

from ..core.geometry import Mesh
from ..core.near_props import PropGroup, PropKind
from . import station_props as sp
from . import station_ref_cobra as cobra
from . import station_ref_collision as sc

FRAME_PITCH_M = 20.0  # the model's tunnel frames, middle to middle
MOUTH_FRAME_Z = 1293.5  # the middle of the mouth's own frame
SHOW_FRAMES = 3  # the frames the show's captures count between the mouth's and the inner doors
DOORS_Z = MOUTH_FRAME_Z + (SHOW_FRAMES + 1) * FRAME_PITCH_M  # the doors' plane: the middle of the next frame
FRAME_HALF = (69.8, 35.9)  # the frame's free half width across the band and half height up the core
LEAF_HALF_X = 74.0  # a leaf's half width along the long side: 4 m into the frame's sides
LEAF_FAR = 46.0  # its far edge from the axis, 10 m into the frame past the core
LEAF_HALF_Z = 1.0  # half its thickness along the tunnel
TOOTH_PERIOD, TOOTH_DEPTH, TOOTH_FLAT = 24.0, 10.0, 6.0  # the show's big trapezoid teeth, six across the doorway
OPEN_M = FRAME_HALF[1] + 0.5 * TOOTH_DEPTH + 1.0  # how far each leaf slides: its teeth end inside the frame
MIN_BAY_M = 152.0  # the bay behind the doors: the Vorlon transport's 131 m with the game's 10 m to spare at each end, and a metre more
LEAF_RANGE_M = cobra.LEAF_RANGE_M


def kind(upper: bool) -> str:
    """The 8 km station's names, so the game's ``AirlockLeaves`` finds them."""
    return sp.airlock_kind(upper)


def seam_line() -> list[tuple[float, float]]:
    """The seam's corners (x along the long side, y along the short side) from one end of the leaf to the other."""
    amp, flank = 0.5 * TOOTH_DEPTH, 0.5 * (TOOTH_PERIOD - 2.0 * TOOTH_FLAT)
    if flank <= 0.0:
        raise ValueError("the teeth's flats leave no room for their flanks")
    corners: list[tuple[float, float]] = []
    count = int(math.ceil(LEAF_HALF_X / TOOTH_PERIOD)) + 1
    for k in range(-count, count + 1):
        c = k * TOOTH_PERIOD
        corners += [(c - 0.5 * TOOTH_FLAT, -amp), (c + 0.5 * TOOTH_FLAT, -amp),
                    (c + 0.5 * TOOTH_PERIOD - 0.5 * TOOTH_FLAT, amp), (c + 0.5 * TOOTH_PERIOD + 0.5 * TOOTH_FLAT, amp)]
    xs, ys = [c[0] for c in corners], [c[1] for c in corners]
    ends = [(x, float(np.interp(x, xs, ys))) for x in (-LEAF_HALF_X, LEAF_HALF_X)]
    return [ends[0]] + [c for c in corners if -LEAF_HALF_X + 1e-9 < c[0] < LEAF_HALF_X - 1e-9] + [ends[1]]


def leaf(upper: bool) -> Mesh:
    """One leaf, shut, in its own frame on the doors' plane: from the seam out to its far edge, up (``upper``) or down the short
    side. Grey metal faces, as the tunnel's walls; dark steel edges."""
    away = 1.0 if upper else -1.0
    far, h = away * LEAF_FAR, LEAF_HALF_Z
    b = cobra._Builder()
    line = seam_line()
    for (xa, ya), (xc, yc) in zip(line[:-1], line[1:], strict=True):
        for z, facing in ((-h, -1.0), (h, 1.0)):
            b.quad([[xa, ya, z], [xc, yc, z], [xc, far, z], [xa, far, z]], (0.0, 0.0, facing), cobra.MACHINERY)
        b.quad([[xa, ya, -h], [xc, yc, -h], [xc, yc, h], [xa, ya, h]], (away * (yc - ya), -away * (xc - xa), 0.0), cobra.STEEL)
    b.quad([[-LEAF_HALF_X, far, -h], [LEAF_HALF_X, far, -h], [LEAF_HALF_X, far, h], [-LEAF_HALF_X, far, h]], (0.0, away, 0.0), cobra.STEEL)
    for (x, y), facing in ((line[0], -1.0), (line[-1], 1.0)):
        b.quad([[x, y, -h], [x, far, -h], [x, far, h], [x, y, h]], (facing, 0.0, 0.0), cobra.STEEL)
    return b.mesh()


def kinds() -> list[PropKind]:
    # The leaves stand inside the tunnel, out of the sun; they are the doors, drawn as far as the hull.
    return [PropKind(kind(upper), leaf(upper), LEAF_RANGE_M, interior=True) for upper in (True, False)]


def turn() -> np.ndarray:
    """The leaves' frame in the station's: its x the tunnel's long side, its y the short side."""
    long, short = sc.tunnel_axes()
    return np.column_stack([long, short, [0.0, 0.0, 1.0]])


def groups(section: str, shift: np.ndarray) -> list[PropGroup]:
    """The two leaves, one instance each, shut, in the frame of ``section``: the station frame moved by ``shift``."""
    t = turn()
    at = np.array([0.0, 0.0, DOORS_Z]) - shift
    return [PropGroup(kind(upper), section, (np.column_stack([t, at]),)) for upper in (True, False)]


__all__ = ["DOORS_Z", "FRAME_HALF", "FRAME_PITCH_M", "LEAF_FAR", "LEAF_HALF_X", "MIN_BAY_M", "MOUTH_FRAME_Z", "OPEN_M", "SHOW_FRAMES",
           "groups", "kind", "kinds", "leaf", "seam_line", "turn"]
