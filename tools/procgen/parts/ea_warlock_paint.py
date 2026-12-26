"""What the Warlock wears over its base coat: the diamond pattern on the upper hull's armor, the boom's trim, its lights, and its marks.
All of it is drawn here as distances on the hull; nothing is copied from a picture.

* **Diamonds** (:class:`Diamonds`): the armor plates carry a lattice of diamonds standing on their points along the ship, each a
  shade of its own in a faint seam. The plates' own edges, which the model draws as steps, are darkened by the style's crease band.
* **Trim**: the boom's tip yellow, a dark red band behind it, and the torpedo tubes' lids dark in their gray rims.
* **Light**: white bars behind the flanks' braces, the torpedo pods' recesses amber round their tubes, rows of small warm windows
  under the lower block's deck and of white ones along the shoulders' top; red lamp pairs on the roof and a green lamp on the bow's
  crossbar (tip lights, which the game draws).
* **Marks**: the ship's name on an upper flank plate each side and the Earth Alliance emblem on an aft one (the game prints them). Over
  each name a flood lamp stands out on an arm; the name stands in the pool it throws on the plate.

Frame: the hull's (``parts/ea_warlock_hull.py``). The model is the same on both sides where these lie, so port mirrors starboard.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core import hull_decals
from ..core.markings import Marking
from ..core.portable_math import hypot
from ..core.seams import Feature, Relief, SeamLayout, _keyed_hash, _smooth
from ..styles import Style
from . import capital as cp
from . import capital_fittings as fittings
from . import capital_lofts as lofts
from . import capital_solids as cs
from . import ea_warlock_fore as fore
from . import ea_warlock_guns as guns
from . import ea_warlock_hull as hull
from .capital_hull import HullRoles
from .ea_hyperion_marks import FLOOD_LAMP, arm_flood
from .ea_nova_marks import FLOOD_RGB, _linear

Vec3 = tuple[float, float, float]

BLEND_M = 0.9  # a diamond's shade fades out over this towards its edges, so no edge steps along the texels
SEAM_DARK = 0.3  # how much darker than the diamonds the seam between two is painted
SEAM_M = 1.5  # its width: about two of the atlas's texels, so one running across them does not break into dots


@dataclass(frozen=True)
class Lattice:
    """How the diamonds are drawn: a diamond's length from point to point (m), how far its shade wanders from the paint's (``tone``,
    a share of it), the share drawn darker and by how much, and how far its sheen wanders."""

    across_m: float = 8.0
    tone: float = 0.13
    dark: float = 0.14
    dark_share: float = 0.22
    sheen: float = 0.05


def diamond(p: np.ndarray, n: np.ndarray, across_m: float) -> tuple[np.ndarray, np.ndarray]:
    """The diamond each point lies on (a key) and its distance to the diamond's nearest edge. A plate's diamonds are laid in its own
    plane: along the ship and across it."""
    level = hypot(n[:, 0], n[:, 1])
    upright = level > 1e-3
    wx = np.where(upright, n[:, 1] / np.maximum(level, 1e-9), 1.0)
    wy = np.where(upright, -n[:, 0] / np.maximum(level, 1e-9), 0.0)
    along, across = p[:, 2], p[:, 0] * wx + p[:, 1] * wy
    a, b = (along + across) / across_m, (along - across) / across_m
    row, column = np.floor(a), np.floor(b)
    fa, fb = a - row, b - column
    edge = np.minimum(np.minimum(fa, 1.0 - fa), np.minimum(fb, 1.0 - fb)) * across_m / np.sqrt(2.0)
    plane = np.round(np.degrees(np.arctan2(wy, wx)) / 5.0).astype(np.int64) + 64
    key = ((row.astype(np.int64) + 4096) * 8192 + column.astype(np.int64) + 4096) * 128 + plane
    return key, edge


@dataclass(frozen=True)
class Diamonds(Feature):
    """The armor's lattice: a seam round each diamond (level 2), or the diamonds' own shades and sheen (``shades``, level 3)."""

    lattice: Lattice = Lattice()
    shades: bool = False

    def _paint_all(self, p: np.ndarray, n: np.ndarray, line_m: float, depth_m: float, out: Relief, ok: np.ndarray) -> None:
        key, edge = diamond(p, n, self.lattice.across_m)
        if self.shades:
            inside = np.clip(edge / BLEND_M, 0.0, 1.0)
            out.tint *= 1.0 + inside * self.lattice.tone * (2.0 * _keyed_hash(key, 401) - 1.0)
            out.tint *= 1.0 - inside * self.lattice.dark * (_keyed_hash(key, 503) < self.lattice.dark_share)
            out.rough += self.lattice.sheen * (2.0 * _keyed_hash(key, 607) - 1.0)
            return
        s = _smooth(1.0 - edge / (0.5 * SEAM_M))
        out.height -= depth_m * self.depth * s
        out.tint *= 1.0 - self.dark * s


def armor(lattice: Lattice = Lattice()) -> SeamLayout:
    """The pattern the armor plates are drawn with."""
    return SeamLayout.of([Diamonds(level=2, dark=SEAM_DARK, depth=0.5, lattice=lattice), Diamonds(level=3, lattice=lattice, shades=True, depth=0.0, dark=0.0)])


# --- the trim and the baked light: how much of each lies on a point, 0..1 -----------------------------------------------------------
UP, DOWN, AHEAD, RIGHT, LEFT = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (0.0, 0.0, -1.0), (1.0, 0.0, 0.0), (-1.0, 0.0, 0.0)
BOOM_HALF_W, BOOM_TOP_Y = 20.0, -40.0  # the boom ahead of its root lies within this
TIP_Z, BAND_Z = 50.0, (150.0, 157.0)  # the yellow tip's end, at the boom's first joint, and the red band
# The braced openings along each flank: the slats behind the braces lie between these.
SLATS_X, SLATS_Y, SLATS_Z = (77.5, 79.0), (-24.0, -14.0), (616.0, 883.0)
BAR_M, BAR_GAP_M = 3.0, 1.2  # the white bars on them: a bar's height and the dark between two
# A torpedo pod's recess round its tubes: its box, and a lid's radius.
POD_X, POD_Y, POD_Z, LID_M, RIM_M = (146.0, 227.5), (-94.1, -36.5), (980.0, 1029.5), 7.0, 8.4
WHITE_GLOW, AMBER_GLOW, WINDOW_GLOW = 0.6, 0.55, 1.0


def _in(v: np.ndarray, span: tuple[float, float]) -> np.ndarray:
    return (v > span[0]) & (v < span[1])


def _on_boom(p: np.ndarray) -> np.ndarray:
    return (np.abs(p[:, 0]) < BOOM_HALF_W) & (p[:, 1] < BOOM_TOP_Y)


def boom_tip(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return (_on_boom(p) & (p[:, 2] < TIP_Z)).astype(float)


def boom_band(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return (_on_boom(p) & _in(p[:, 2], BAND_Z)).astype(float)


def _from_tube(p: np.ndarray) -> np.ndarray:
    """Each point's distance from the nearest torpedo tube's axis."""
    x = np.abs(p[:, 0])
    return np.min([hypot(x - tx, p[:, 1] - ty) for tx in guns.POD_TUBE_X for ty in guns.POD_TUBE_Y], axis=0)


def tube_lids(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return ((_from_tube(p) < LID_M) & (n[:, 2] < -0.5) & (np.abs(p[:, 2] - fore.LID_Z) < 0.5)).astype(float)


def pod_light(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The recess round the tubes, lit from within: brightest on its back wall, the tubes themselves dark."""
    inside = _in(np.abs(p[:, 0]), POD_X) & _in(p[:, 1], POD_Y) & _in(p[:, 2], POD_Z) & (_from_tube(p) > RIM_M + 3.0)
    return inside * np.where(n[:, 2] < -0.5, 1.0, 0.12)


def flank_bars(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """White bars on the slats behind the flanks' braces."""
    on = _in(np.abs(p[:, 0]), SLATS_X) & _in(p[:, 1], SLATS_Y) & _in(p[:, 2], SLATS_Z) & (n[:, 0] * p[:, 0] > 0.0)
    row = (p[:, 1] - SLATS_Y[0]) % (BAR_M + BAR_GAP_M)
    return (on & (row < BAR_M)).astype(float)


# The window rows: (the module's section, centre, right, up, facing, the region's size, the pitch, a window's size, the share lit),
# written to starboard. Along the shoulders' top edge (their plates lean 59.5 degrees out) and under the lower block's deck.
_LEAN = (0.861, 0.509, 0.0)
_UP_LEAN = (-0.509, 0.861, 0.0)
SHOULDER_ROWS = tuple((section, (48.0 + 0.509 * 6.0, 123.2 - 0.861 * 6.0, z), (0.0, 0.0, 1.0), _UP_LEAN, _LEAN, (44.0, 5.0), (3.4, 2.6), (1.5, 0.9), 0.5)
                      for section, z in (("fore", 679.4), ("fore", 795.2), ("fore", 911.0), ("core", 1026.7), ("core", 1142.5)))
DECK_ROW = ("hangar", (66.0, -43.0, 809.5), (0.0, 0.0, 1.0), UP, RIGHT, (146.0, 5.0), (4.2, 2.6), (2.0, 1.1), 0.6)


def _mirrored(v: Vec3) -> Vec3:
    return (-v[0], v[1], v[2])


def markings(trim: dict[str, Vec3], white: Vec3, amber: Vec3) -> tuple[tuple[str, Marking], ...]:
    """What the hull's maps bake over the base coat, by the module each lies on."""
    out: list[tuple[str, Marking]] = []
    for name in ("cannons_works", "cannons_plates", "cannons_fittings", "cannons_frames"):
        out += [(name, Marking.paint(name, trim["yellow"], boom_tip, placed=True)), (name, Marking.paint(name, trim["red"], boom_band, placed=True))]
    for side in "rl":
        for kind in (hull.WORKS, hull.PLATES, hull.FITTINGS):
            name = f"magazine_{kind}_{side}"
            out += [(name, Marking.paint(name, trim["black"], tube_lids, placed=True)), (name, Marking.glow(name, amber, AMBER_GLOW, pod_light))]
    for name in ("hangar_works", "hangar_plates"):
        out.append((name, Marking.glow(name, white, WHITE_GLOW, flank_bars)))
    for section, centre, right, up, facing, size, pitch, window, lit in (*SHOULDER_ROWS, DECK_ROW):
        colour = amber if section == "hangar" else white
        for kind in (hull.ARMOR, hull.PLATES, hull.WORKS):
            name = f"{section}_{kind}"
            out.append((name, Marking.windows(name, centre, right, up, facing, size, pitch, window, colour, WINDOW_GLOW, lit)))
            out.append((name, Marking.windows(name, _mirrored(centre), right, _mirrored(up), _mirrored(facing), size, pitch, window, colour, WINDOW_GLOW, lit)))
    return (*_name_pools(), *out)


def _name_pools() -> list[tuple[str, Marking]]:
    """The names' lamps' pools of light, on all that is in their reach. They go on the first module drawn, so they are laid before any other
    light: what glows by itself in a pool, as the slats under the plate, then keeps its own strength."""
    f, out = NAME_FLOOD, []
    for sx in f.sides:
        pool = Marking.flood("", (sx * f.lamp[0], f.lamp[1], f.lamp[2]), tuple(f.direction(sx)), f.outer_deg, f.inner_deg, f.range_m, _linear(f.colour), f.strength)
        out += [(name, pool) for name in f.parts]
    return out


def clear_boxes() -> list[tuple[Vec3, Vec3]]:
    """Where no fitting may stand on a wall: the window rows and the marks, each a box's middle and half its size."""
    out = []
    for _section, (x, y, z), _right, _up, _facing, (long, _high), *_rest in (*SHOULDER_ROWS, DECK_ROW):
        out += [((sign * x, y, z), (4.0, 4.0, 0.5 * long + 2.0)) for sign in (1.0, -1.0)]
    for (y, z), long in ((NAME_AT, 60.0), (EMBLEM_AT, 40.0)):
        out += [((sign * FLANK_X, y, z), (2.0, 20.0, 0.5 * long)) for sign in (1.0, -1.0)]
    return out


# --- the marks and the lamps -------------------------------------------------------------------------------------------------------
FLANK_X, PROUD_M = 90.0, 0.05  # the upper flank plates' outer face
NAME_AT, NAME_M, NAME_INK = (21.5, 853.1), 6.0, (0.8, 0.81, 0.82)  # the name's middle (y, z) on its plate, its letters' height and paint
EMBLEM_AT, EMBLEM_M = (21.5, 1200.4), 30.0  # the emblem's middle on an aft plate, and its width
# The lamp over the name, on an arm off the plate: its pool lies on the plate and on the walls and armor round it.
NAME_FLOOD = arm_flood("flood_name", (FLANK_X, *NAME_AT), FLANK_X - 1.5, 12.0, 14.0, 6.0, 72.0, 5.0, 80.0, FLOOD_RGB, 2.0,
                       (hull.key("hangar", hull.WORKS),), "fore")
LAMP_PAIRS = ((20.0, 123.4, 640.0), (20.0, 123.4, 1190.0))  # the red lamp pairs on the roof: a lamp each side of the middle
BOW_LAMP = (136.0, 13.5, 384.0)  # on the bow crossbar's starboard end
LAMP_M, HOOD_LAMP_M = 1.3, 3.2
ARM = HullRoles(side="fitting", deck="fitting", keel="fitting", cap="fitting")


def points(red: Vec3, green: Vec3, masts: Sequence[Vec3] = ()) -> list[cp.Hardpoint]:
    """The marks the game prints and the tip lights it draws, one of them on each of ``masts``."""
    out = [fittings.tip_light(f"tip_mast_{k + 1}", tip, UP, red, LAMP_M, clear_m=0.3) for k, tip in enumerate(masts)]
    for side, sign, way in (("r", 1.0, RIGHT), ("l", -1.0, LEFT)):
        x = sign * (FLANK_X + PROUD_M)
        glow = NAME_FLOOD.glow((x, *NAME_AT), way, UP, sign)
        out.append(fittings.hull_mark(f"mark_name_{side}", (x, *NAME_AT), way, UP, NAME_M, colour=NAME_INK, text="name", glow=glow))
        height = EMBLEM_M * hull_decals.DESIGN_H / hull_decals.DESIGN_W
        out.append(fittings.hull_image(f"mark_emblem_{side}", (x, *EMBLEM_AT), way, UP, hull_decals.EMBLEM, EMBLEM_M, height))
        for k, (lx, ly, lz) in enumerate(LAMP_PAIRS):
            out.append(fittings.tip_light(f"tip_roof_{k + 1}_{side}", (sign * lx, ly, lz), UP, red, LAMP_M, clear_m=0.5))
    out.append(fittings.tip_light("tip_hood", fore.HOOD_LAMP, AHEAD, red, HOOD_LAMP_M, clear_m=2.2))
    out.append(fittings.tip_light("tip_bow", BOW_LAMP, RIGHT, green, LAMP_M, clear_m=0.5))
    return out


def lamps(s: Style) -> list[cp.Module]:
    """The names' flood lamps on their arms (starboard; their port twins follow). Shots pass through them."""
    f = NAME_FLOOD
    light = fittings.lamp(f"{f.name}_r", "flood", FLOOD_LAMP, f.range_m, 1.8).mounted(f.lamp, tuple(f.direction()))
    arm = cs.box(f"{f.name}_arm_r", *f.bracket, s, ARM, skin=cp.SKIN_FITTING)
    return [lofts.greeble(m).in_section(f.section).on_side(cp.RIGHT) for m in (light, arm)]


__all__ = ["Diamonds", "Lattice", "NAME_FLOOD", "armor", "clear_boxes", "diamond", "lamps", "markings", "points"]
