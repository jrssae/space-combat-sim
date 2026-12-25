"""The Thunderbolt's cockpit interior, after the show's one view of it: two broad brown struts leaning out in a V from a low brown
console, amber bars and lamps beside the screens, high sills along the side windows. The layout is the Starfury's (``parts/cockpit``):
the same three screens and lamp row in the same places, so the pilot finds everything where it always is; frame, dash and colors differ.

Frame: the eye's position plus Godot axes (-Z forward)."""

from __future__ import annotations

import numpy as np

from ..core.geometry import Mesh
from ..styles import Style
from . import cockpit as base

SILL_Y_PX = -345.0  # the side windows' lower edge
SPEC = base.CockpitSpec(
    opening_px_at_horizon=196.0,
    opening_px_per_y=0.330,
    red_px_at_horizon=296.0,
    red_px_per_y=0.520,
    outer_px_at_horizon=338.0,
    outer_px_per_y=0.560,
    pane_floor_px=((240.0, -173.0), (690.0, -200.0), (735.0, SILL_Y_PX), (1340.0, SILL_Y_PX)),
)
# The cabin's stretch of the hull (authored frame): what the interior stands in for when seen from inside.
CLEAR_Z, CLEAR_Y = (1.25, 6.2), -1.30
# The amber: a dark plate on each sill, outboard of the side screen, with bars of several heights. 1080p pixels from the middle.
PLATE_PX = (835.0, -418.0, 62.0, 38.0)  # its middle and half its size
BARS_PX = tuple((790.0 + 18.0 * i, height) for i, height in enumerate((34.0, 48.0, 41.0, 58.0, 30.0, 52.0)))  # each one's x and height
BAR_HALF_PX = 4.5


def screens(eye: tuple[float, float, float] | np.ndarray) -> dict[str, dict]:
    """The console's three screens and where the game builds them."""
    return base.cockpit_screens(SPEC, eye)


def interior(eye: tuple[float, float, float] | np.ndarray, style: Style) -> Mesh:
    """The interior mesh at ``eye``: hard edges, mirrored in x but for the indicator row."""
    bars = base._Shell()
    x, y, half_w, half_h = PLATE_PX
    # Square to the view, as the sill's lamp is, and standing on the sill at its foot, so all of it is clear of the slope.
    knee_px, far_px = SPEC.pane_floor_px[2:]
    knee = base._on(SPEC, *knee_px, base._wing_plane(SPEC))
    sill = base._plane(knee, base._at(SPEC, *far_px, float(-knee[2])), np.array([SPEC.wall_x, float(knee[1]) - base._SILL_AFT_DROP, SPEC.aft]))
    depth = -float(base._on(SPEC, x, y - half_h - 3.0, sill)[2]) - 0.002

    def tile(x0: float, x1: float, y0: float, y1: float, lift: float, role: str) -> None:
        corners = ((x0, y0), (x1, y0), (x1, y1), (x0, y1))
        bars.both([base._at(SPEC, px, py, depth - lift) for px, py in corners], style.material(role))

    tile(x - half_w - 3.0, x + half_w + 3.0, y - half_h - 3.0, y + half_h + 3.0, 0.0, "cockpit_metal")
    tile(x - half_w, x + half_w, y - half_h, y + half_h, 0.001, "cockpit_dark")
    for at, height in BARS_PX:
        tile(at - BAR_HALF_PX, at + BAR_HALF_PX, y - half_h + 7.0, y - half_h + 7.0 + height, 0.002, "cockpit_lamp")
    return Mesh.concatenate([base.cockpit_interior(SPEC, eye, style), bars.mesh().translated(np.asarray(eye, dtype=float))])


__all__ = ["BARS_PX", "CLEAR_Y", "CLEAR_Z", "PLATE_PX", "SPEC", "interior", "screens"]
