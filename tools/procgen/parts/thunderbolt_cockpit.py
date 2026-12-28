"""The Thunderbolt's cockpit interior, after the show's one view of it: two broad brown struts leaning out in a V from a low brown
console, amber bars and lamps beside the screens, high sills along the side windows. The layout is the Starfury's (``parts/cockpit``):
the same three screens and lamp row in the same places, so the pilot finds everything where it always is; frame, dash and colors differ.

Over and behind the pilot the ship's own glass decides: its panes run from the nose over the seat to well behind it, so there is no
roof. The struts run on as two slim beams along the edges of the top pane, to one hoop behind the seat, and the side windows go down to
the sills until a low coaming rises to the wall at the pilot's back.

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
    aft=0.62,
)
# The glasshouse, meters from the eye. The beams' edges beside the seat (x); the hoop's inner edge from the middle down to the sill, how
# broad and deep it is and where it stands; the coaming's top edge from the sill beside the seat round to the middle of the back wall.
BEAM_X = (0.238, 0.278)
HOOP_Z, HOOP_WIDTH, HOOP_DEPTH = 0.44, 0.035, 0.05
HOOP = ((0.0, 0.228), (0.262, 0.222), (0.50, 0.13), (0.65, -0.09))
COAMING = ((0.72, -0.39, 0.02), (0.72, -0.21, 0.27), (0.67, -0.075, 0.50), (0.46, 0.015, 0.62), (0.0, 0.02, 0.62))
HEADREST = (0.15, (-0.30, 0.045), 0.50)  # half its width, its reach up and down, and its front face's z
# The cabin's stretch of the hull (authored frame): what the interior stands in for when seen from inside.
CLEAR_Z, CLEAR_Y = (1.25, 6.2), -1.30
# The amber: a dark plate on each sill, outboard of the side screen, with bars of several heights. 1080p pixels from the middle.
PLATE_PX = (835.0, -418.0, 62.0, 38.0)  # its middle and half its size
BARS_PX = tuple((790.0 + 18.0 * i, height) for i, height in enumerate((34.0, 48.0, 41.0, 58.0, 30.0, 52.0)))  # each one's x and height
BAR_HALF_PX = 4.5


def screens(eye: tuple[float, float, float] | np.ndarray) -> dict[str, dict]:
    """The console's three screens and where the game builds them."""
    return base.cockpit_screens(SPEC, eye)


def _glasshouse(s: base._Shell, spec: base.CockpitSpec, style: Style) -> None:
    """What stands over and behind the pilot: beams, hoop, coaming, back wall and headrest."""
    strut, dim = style.material("cockpit_red"), style.material("cockpit_red_dim")
    dark, metal = style.material("cockpit_dark"), style.material("cockpit_metal")
    top = spec.ceiling_y
    up = np.array([0.0, 0.03, 0.0])
    # The beams take over from the struts where the eye sees those end, in the plane of the roof.
    rails = base.strut_rails(spec)
    inner, split, outer = (rails[name][1] * (top / rails[name][1][1]) for name in ("inner", "red", "outer"))
    split = 0.5 * (inner + outer) + 0.35 * (split - 0.5 * (inner + outer))
    beside = [np.array([x, top, 0.0]) for x in (BEAM_X[0], 0.45 * BEAM_X[0] + 0.55 * BEAM_X[1], BEAM_X[1])]
    aft = [np.array([p[0], top, HOOP_Z]) for p in beside]
    for (a0, a1, a2), (b0, b1, b2) in (((inner, split, outer), beside), (beside, aft)):
        s.both([a0, a1, b1, b0], strut)
        s.both([a1, a2, b2, b1], dark)
        s.both([a0, b0, b0 + up, a0 + up], dim)
    # The hoop's face, and its inner edge, which the pilot sees from below.
    ring = [np.array([x, y, HOOP_Z]) for x, y in HOOP]
    out = [p + HOOP_WIDTH * n for p, n in zip(ring, (np.array([0.0, 1.0, 0.0]), np.array([0.2, 0.98, 0.0]), np.array([0.68, 0.74, 0.0]), np.array([0.85, 0.53, 0.0])))]
    back = np.array([0.0, 0.0, HOOP_DEPTH])
    for a, b, c, d in zip(ring, ring[1:], out, out[1:]):
        s.both([a, b, d, c], strut)
        s.both([a, b, b + back, a + back], dark)
    # The coaming, its lip, and the wall below it down to the floor.
    rim = [np.array(p) for p in COAMING]
    for a, b in zip(rim, rim[1:]):
        lip = np.array([0.0, 0.016, 0.0])
        s.both([a, b, np.array([b[0], spec.floor_y, b[2]]), np.array([a[0], spec.floor_y, a[2]])], dark)
        inward = 0.985
        s.both([a * inward, b * inward, b * inward - lip, a * inward - lip], strut)
    half, (low, high), face = HEADREST
    front = [np.array([x, y, face]) for x, y in ((0.0, low), (half, low), (half, high - 0.03), (half - 0.04, high), (0.0, high))]
    s.both(front, metal)
    deep = np.array([0.0, 0.0, spec.aft - face])
    for a, b in zip(front[1:], front[2:]):
        s.both([a, b, b + deep, a + deep], dark)
    pad = np.array([0.0, 0.0, -0.004])
    s.both([np.array([x, y, face]) + pad for x, y in ((0.0, high - 0.16), (half - 0.03, high - 0.16), (half - 0.03, high - 0.045), (0.0, high - 0.045))], dim)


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
    return Mesh.concatenate([base.cockpit_interior(SPEC, eye, style, _glasshouse), bars.mesh().translated(np.asarray(eye, dtype=float))])


__all__ = ["BARS_PX", "CLEAR_Y", "CLEAR_Z", "PLATE_PX", "SPEC", "interior", "screens"]
