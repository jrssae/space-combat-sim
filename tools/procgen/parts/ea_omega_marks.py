"""The Omega's paint and lamps (M10-T68), placed as the show's stills (``references/show/m10/ea_omega/``) and the Agamemnon model's
layout (Chris Kuhn's, a style reference only: nothing copied or sampled) place them:

* **name**: the ship's own name in black block print on a board of the hull's own gray in a thin black frame, on each shield's
  vertical panel where the Agamemnon model has its board (the stills' AGAMEMNON, ZEUS and TALOS);
* **emblem**: the Earth Alliance emblem (``core/hull_decals.py``) on each vertical panel under the name, where the Agamemnon has it;
* **floods**: over the name a lamp out on an arm, shining down the panel, its light on the name and the board too; under the emblem
  one on a short bracket, shining up; their pools baked into the panel's maps;
* **beacons**: red lamps beside the dorsal mast's tip, the keel mast's tip and the probe's tip;
* **warning stickers**: black and yellow stripes on the spine's core beside the fore collar and the housing;
* **ladder**: the rungs across the opening in the tail beam's middle, light on a dark patch baked into what shows there;
* **bow lamp**: a red lamp on the deck block's face beside the bay;
* **bay post lamps**: a small red point at the tip of each of the four posts that reach ahead of the launch bay's corners.

The letter on the lower panel stays in ``parts/ea_omega_bow.py``. Frame and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

import dataclasses

from ..core import collision as col

from ..core import hull_decals
from ..core.textures import Marking
from ..styles import Style
from . import capital as cp
from . import capital_fittings as fittings
from . import capital_solids as cs
from . import capital_lofts as lofts
from .ea_hyperion import Flood
from .ea_hyperion_marks import arm_flood
from .ea_nova_marks import BEACON_RED, FLOOD_LAMP, FLOOD_RGB, NAME_INK, PROBE_TIP_M, TIP_PALE, _linear
from .ea_omega import HULL_GRAY, PANEL

RIGHT = (1.0, 0.0, 0.0)
NAME_BOARD = (HULL_GRAY, (0.03, 0.03, 0.03))  # the hull's own gray in a thin black frame, as the stills' AGAMEMNON
PLATE_X = 66.0  # the shield's vertical panel's outer face
NAME_HEIGHT_M, NAME_AT = 11.0, (33.6, 287.4)  # its letters' height (the board is 19 m high round them) and its centre's y and z
NAME_STRETCH = 1.15  # the print widened to the Agamemnon's (its AGAMEMNON fills a 97 m board)
EMBLEM_WIDTH_M, EMBLEM_AT = 57.4, (-24.6, 297.3)  # its width and its centre's y and z: the Agamemnon's emblem (57 by 20.5 m)
EMBLEM_HEIGHT_M = EMBLEM_WIDTH_M * hull_decals.DESIGN_H / hull_decals.DESIGN_W
# The beacons (name, at, section): beside each tip, facing out, so they add nothing to the hull's size.
BEACONS = (("light_mast_top", (0.0, 177.7, 236.65), (0.0, 1.0, 0.0), "bridge"), ("light_mast_keel", (0.0, -304.7, 228.75), (0.0, -1.0, 0.0), "bow"),
           ("light_probe", (-25.96, -136.1, 1.0), (1.0, 0.0, 0.0), "bow"))  # on the masts' tips and the barrel's side at its tip (M10-T68)
# The warning stickers (each a strip four times as long as it is high): the core's flank x, the sticker's centre z, its section.
STICKERS = (("sticker_fore", 63.0, 492.0, "spine_fore"), ("sticker_aft", 63.0, 1226.0, "spine_aft"))  # on the raised flank plates
STICKER_SIZE_M, STICKER_Y = (16.0, 4.0), 12.0  # under the red fittings, clear of the flank's panels
BOW_LAMP_AT = (44.0, 31.0, 204.1)  # its foot just into the deck block's face (at z 204) beside and above the bay (the stills' red lamp)
POST_TIP = (27.82, 19.17, 113.17)  # the starboard upper post's tip round the launch bay; the other three mirror it across the bay's axis


def post_lamps() -> tuple[cp.Hardpoint, ...]:
    """The warm yellow lamps at the tips of the four posts round the launch bay, points the game draws as it does the Nova's (``CapitalTipLights``)."""
    x, y, z = POST_TIP
    return tuple(fittings.tip_light(f"tip_post_{row}_{side}", (sx * x, sy * y, z), (0.0, 0.0, -1.0), TIP_PALE, PROBE_TIP_M)
                 for row, sy in (("top", 1.0), ("low", -1.0)) for side, sx in (("r", 1.0), ("l", -1.0)))


def bow_lamp() -> cp.Module:
    """The red lamp on the bow's face beside the bay (the stills' bright red point right of the mouth), half sunk in the deck block's
    face so the block's collision covers it."""
    return fittings.lamp("light_bow", "beacon", BEACON_RED, 80.0, 1.6).mounted(BOW_LAMP_AT, (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)).in_section("bridge").on_side(cp.LONE)


def _flood(name: str, target_y: float, z: float, below: float, outer: float, inner: float, range_m: float) -> Flood:
    """A lamp ``below`` m under ``target_y`` on a short bracket off the vertical panel, shining up the panel."""
    y = target_y - below
    return Flood(name, (PLATE_X + 3.0, y, z), (PLATE_X, target_y, z), outer, inner, range_m, FLOOD_RGB, 0.9, parts=("shield_mid",),
                 bracket=((PLATE_X - 0.5, y - 1.4, z - 1.4), (PLATE_X + 3.2, y + 0.1, z + 1.4)), section="bow")  # up into the lamp's foot


NAME_FLOOD = arm_flood("flood_name", (PLATE_X, *NAME_AT), 64.0, 24.0, 22.0, 8.0, 76.0, 5.0, 105.0, FLOOD_RGB, 2.4, ("shield_mid", "shield_upper"), "bow")
FLOODS = (NAME_FLOOD,
          _flood("flood_emblem", EMBLEM_AT[0] + 6.0, EMBLEM_AT[1], 20.0, 55.0, 20.0, 45.0))


def name_mark() -> cp.Hardpoint:
    """The ship's name on the starboard vertical panel, reading toward the bow (its port twin, toward the stern), in its lamp's light."""
    at, up = (PLATE_X + 0.05, *NAME_AT), (0.0, 1.0, 0.0)
    return fittings.hull_mark("mark_name_r", at, RIGHT, up, NAME_HEIGHT_M, colour=NAME_INK, text="name", stretch=NAME_STRETCH, placard=NAME_BOARD,
                              glow=NAME_FLOOD.glow(at, RIGHT, up))


def emblem_mark() -> cp.Hardpoint:
    """The emblem on the starboard vertical panel, lit by the flood under it."""
    at, up = (PLATE_X + 0.05, *EMBLEM_AT), (0.0, 1.0, 0.0)
    return fittings.hull_image("mark_emblem_r", at, RIGHT, up, hull_decals.EMBLEM, EMBLEM_WIDTH_M, EMBLEM_HEIGHT_M, FLOODS[1].glow(at, RIGHT, up))


def stickers(name: str, x: float, z: float) -> tuple[cp.Hardpoint, ...]:
    """A block's warning stickers: one on each flank above the axis (the block is one part on the axis, so both sides are its own;
    one a flank keeps the close-up draws down)."""
    w, h = STICKER_SIZE_M
    return tuple(fittings.hull_image(f"mark_{name}_{side}", (sx * (x + 0.05), STICKER_Y, z), (sx, 0.0, 0.0), (0.0, 1.0, 0.0), hull_decals.HAZARD, w, h)
                 for side, sx in (("r", 1.0), ("l", -1.0)))


def lamps(s: Style) -> list[cp.Module]:
    """The floods' lamps each on its bracket, one part (starboard; their port twins follow), and the red beacons at the tips. The short
    bracket has one hull; shots pass through the name's long arm."""
    lamp = fittings.lamp
    out = []
    for f in FLOODS:
        light = lamp(f"{f.name}_r", "flood", FLOOD_LAMP, f.range_m, 1.6, 6.0).mounted(f.lamp, tuple(f.direction()))
        bracket = cs.box(f"{f.name}_bracket_r", *f.bracket, s, PANEL, skin=cp.SKIN_FITTING)
        both = cs.compound(f"{f.name}_r", [light, bracket])
        both = lofts.greeble(both) if f is NAME_FLOOD else dataclasses.replace(both, shapes=(col.hull(both.name, both.part.mesh.vertices),))
        out.append(both.in_section(f.section).on_side(cp.RIGHT))
    out += [lamp(name, "beacon", BEACON_RED, 150.0, 1.0).mounted(at, normal).in_section(section).on_side(cp.LONE) for name, at, normal, section in BEACONS]
    return out


def flood_pools() -> list[tuple[str, Marking]]:
    """Each flood's pool of light baked into its vertical panel, both sides. Where two pools meet the bake takes the stronger lamp's strength
    for both, so all are given that one and the weaker lamp a darker color for it."""
    most = max(f.strength for f in FLOODS)
    return [(f"{part}_{tag}", Marking.flood("", (sx * f.lamp[0], f.lamp[1], f.lamp[2]), tuple(f.direction(sx)), f.outer_deg, f.inner_deg, f.range_m,
                                            tuple(c * f.strength / most for c in _linear(f.colour)), most))
            for f in FLOODS for part in f.parts for tag, sx in (("r", 1.0), ("l", -1.0))]


# The tail beam's opening and the rungs across it, as the Agamemnon has them: the foremost rung's middle, how far apart they stand, how many
# and how wide; the opening's ends, and how far over the cheeks above and below it the rungs reach.
RUNG_Z, RUNG_PITCH_M, RUNGS, RUNG_M = 1473.0, 4.1, 12, 1.95
LADDER_Z, LADDER_Y = (1467.1, 1520.8), 7.3
LADDER_X = 77.4
LADDER_SOFT_M = 1.0  # a texel, so that every rung comes out as wide as the next
LADDER_PARTS = (("engine_fittings_engine_r", 1.0), ("engine_fittings_engine_l", -1.0))  # not the cross frame that stands before the bars
GAP = _linear((0x0C, 0x0C, 0x0C))  # near black, as the hull's recesses are under their edge band


def ladder(rung: tuple[float, float, float]) -> list[tuple[str, Marking]]:
    """The rungs across the tail beam's opening, painted on what faces outward there (the cheeks beside it and the bars behind it): one dark
    patch, and the rungs on it in ``rung``. Markings and no base coat, so that the edge band leaves them light."""
    def patch(sx: float, z: float, length_m: float, colour: tuple[float, float, float]) -> Marking:
        return Marking.rect("", (sx * LADDER_X, 0.0, z), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), (sx, 0.0, 0.0), (length_m, 2.0 * LADDER_Y), colour, LADDER_SOFT_M)

    fore, aft = LADDER_Z
    return [(part, mark) for part, sx in LADDER_PARTS
            for mark in (patch(sx, 0.5 * (fore + aft), aft - fore, GAP), *(patch(sx, RUNG_Z + k * RUNG_PITCH_M, RUNG_M, rung) for k in range(RUNGS)))]


__all__ = ["BEACONS", "EMBLEM_AT", "EMBLEM_WIDTH_M", "FLOODS", "NAME_AT", "NAME_BOARD", "POST_TIP", "STICKERS",
           "bow_lamp", "emblem_mark", "flood_pools", "ladder", "lamps", "name_mark", "post_lamps", "stickers"]
