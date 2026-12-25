"""The Nova's marks and lamps, placed as the show's stills place them on the command block's armour:

* **name**: the ship's own name in black block print on a light grey board ringed in black, high on each vertical plate under its top
  edge, clear of the guns (the stills' SCHWARZKOPF and PATTON);
* **emblem**: the Earth Alliance emblem (``core/hull_decals.py``) low on each vertical plate, under the guns;
* **letter**: the first letter of the ship's name, light grey rimmed in black, on the lower half of each lower plate;
* **X**: the renegades' red X on each vertical plate and the roof, which only a renegade ship wears;
* **floods**: a lamp on a short bracket under the name, shining up the plate, its pool baked into the plate's maps;
* **running lights and beacons**: green to starboard, red to port, white on the roof, red-orange under the keel and at the stern, small
  red ones along the spine's corners, a soft one on the bow's face;
* **tip lights**: a small red point at the tip of every mast, of the nose boom and of the long aerials, and a pale one on each of the four
  probes round the launch bay: the tips the reference renders light.

Frame and numbers as ``parts/ea_nova_hull.py``'s. Each plate is drawn on its own side, so its marks are placed on each side too.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core import hull_decals
from ..core.color import srgb_to_linear
from ..core.geometry import Material, Mesh, box
from ..core.markings import Marking
from ..styles import Style
from . import Part
from . import capital as cp
from . import capital_fittings as fittings
from . import capital_solids as cs
from .ea_hyperion import Flood
from .ea_omega import PANEL, RENEGADE_RED

PLATE_X = {"r": 55.67, "l": 55.39}  # each vertical plate's outer face, out from the center
# The lower plates' outer face: its edges' heights and x there, and its z from and to at the top and at the keel.
LOWER_Y, LOWER_X, LOWER_Z = (-51.8, -168.25), {"r": (55.67, 15.65), "l": (55.39, 15.3)}, ((190.53, 364.69), (190.53, 270.4))
PROUD_M = 0.05
NAME_INK = (0.04, 0.04, 0.04)  # the stills' black print
NAME_BOARD = ((0.8, 0.81, 0.8), (0.03, 0.03, 0.03))  # the board's light grey and the black line round it
NAME_HEIGHT_M, NAME_AT = 9.7, (46.3, 276.0)  # its height; its center's y and z (the board's top just under the plate's)
EMBLEM_WIDTH_M, EMBLEM_AT = 54.0, (-37.5, 292.0)  # its width; its center's y and z (under the guns)
EMBLEM_HEIGHT_M = EMBLEM_WIDTH_M * hull_decals.DESIGN_H / hull_decals.DESIGN_W
LETTER_M, LETTER_INK = 35.0, (0.8, 0.81, 0.82)
X_M, X_AT, X_ROOF = 29.0, (30.0, 322.0), (0.8, 82.95, 229.5)
FLOOD_LAMP = (1.0, 0.92, 0.82)  # the Hyperion's warm white
FLOOD_RGB = (244, 240, 232)
BEACON_RED = (1.0, 0.22, 0.05)  # the show's red-orange (the Omega's running red)
RED_GLOW = (1.0, 0.12, 0.04)
UP, DOWN, RIGHT, LEFT, AHEAD = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (1.0, 0.0, 0.0), (-1.0, 0.0, 0.0), (0.0, 0.0, -1.0)
# The tip lights by the module that carries them: name, the tip, the way it points, its color and radius (m).
TIP_RED, TIP_PALE = (1.0, 0.05, 0.03), (1.0, 0.72, 0.3)
TIP_M, PROBE_TIP_M = 1.6, 1.0
_AFT, _AHEAD, _UP, _DOWN = (0.0, 0.0, 1.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), (0.0, -1.0, 0.0)
TIPS = {
    "boom": (("tip_boom", (-21.6, -114.2, 0.0), _AHEAD, TIP_RED, TIP_M),),
    "fittings_bridge": (("tip_mast_top_fore", (-9.9, 174.1, 230.7), _UP, TIP_RED, TIP_M), ("tip_mast_top_aft", (7.4, 174.1, 271.5), _UP, TIP_RED, TIP_M),
                        *((f"tip_probe_{'top' if y > 0.0 else 'low'}_{'r' if x > 0.0 else 'l'}", (x, y, 132.2), _AHEAD, TIP_PALE, PROBE_TIP_M) for x in (-23.2, 24.2) for y in (-14.75, 16.37))),
    "fittings_bow": (("tip_mast_keel_fore", (-8.6, -258.1, 241.85), _DOWN, TIP_RED, TIP_M), ("tip_mast_keel_aft", (-8.6, -222.5, 253.15), _DOWN, TIP_RED, TIP_M),
                     ("tip_aerial_top", (26.4, 77.0, 101.6), _AHEAD, TIP_RED, TIP_M), ("tip_aerial_keel", (0.3, -160.7, 91.9), _AHEAD, TIP_RED, TIP_M),
                     ("tip_aerial_aft_l", (-6.0, -162.1, 348.5), _AFT, TIP_RED, TIP_M), ("tip_aerial_aft_r", (6.6, -162.1, 348.5), _AFT, TIP_RED, TIP_M)),
}  # fmt: skip
# The running lights on the outer edges of the spine's fins, above and below the axis: each stretch's z from and to, and its section.
RUNNING_AT, RUNNING_PITCH_M, RUNNING_SIZE_M = (54.3, 43.2), 17.5, 1.0
RUNNING = ((395.0, 430.0, "spine_fore"), (470.0, 535.0, "spine_fore"), (725.0, 790.0, "spine_mid"), (828.0, 895.0, "spine_mid"), (934.0, 1060.0, "spine_aft"))
BOW_LAMP_AT = (30.0, 24.0, 191.4)  # on the face of the deck beside and above the bay (the stills' lamp)


def _linear(rgb: tuple[int, int, int]) -> tuple[float, float, float]:
    return tuple(float(c) for c in srgb_to_linear(np.asarray(rgb, dtype=float) / 255.0))  # type: ignore[return-value]


def _out(side: str) -> tuple[float, float, float]:
    return RIGHT if side == "r" else LEFT


def _flood(name: str, side: str, target_y: float, z: float, below: float, outer: float, inner: float, range_m: float) -> Flood:
    """A lamp ``below`` m under ``target_y`` on a short bracket off a vertical plate, shining up the plate (written to starboard)."""
    x, y = PLATE_X[side], target_y - below
    return Flood(name, (x + 3.0, y, z), (x, target_y, z), outer, inner, range_m, FLOOD_RGB, 0.9, parts=("armour",), bracket=((x - 0.5, y - 1.4, z - 1.4), (x + 2.6, y + 0.15, z + 1.4)),
                 section="bow")


def floods(side: str) -> tuple[Flood, ...]:
    """The lamps lighting the plate's markings: the name's only, as the emblem's lamp would sit as a bright dot just under it."""
    return (_flood("flood_name", side, NAME_AT[0] + 5.0, NAME_AT[1], 15.5, 60.0, 22.0, 45.0),)


def _mirror(v: Sequence[float], side: str) -> tuple[float, float, float]:
    return (float(v[0]) * (1.0 if side == "r" else -1.0), float(v[1]), float(v[2]))


def plate_marks(side: str) -> list[cp.Hardpoint]:
    """One side's armour: the name, the emblem in its flood's light, the letter and the renegades' X."""
    out, x = _out(side), PLATE_X[side] + PROUD_M
    at = lambda y, z: _mirror((x, y, z), side)  # noqa: E731
    (top, keel), (xa, xb), (za, zb) = LOWER_Y, LOWER_X[side], LOWER_Z
    normal = np.array([top - keel, xb - xa, 0.0])  # square to the plate, out and down
    normal = normal / np.sqrt((normal * normal).sum())
    up = np.array([-normal[1], normal[0], 0.0])
    down = 0.72  # the letter's middle, this far down the plate
    mid = np.array([xa + down * (xb - xa), top + down * (keel - top), 0.5 * (za[0] + za[1] + down * (zb[0] + zb[1] - za[0] - za[1]))]) + PROUD_M * normal
    return [
        fittings.hull_mark(f"mark_name_{side}", at(*NAME_AT), out, UP, NAME_HEIGHT_M, colour=NAME_INK, text="name", placard=NAME_BOARD),
        fittings.hull_image(f"mark_emblem_{side}", at(*EMBLEM_AT), out, UP, hull_decals.EMBLEM, EMBLEM_WIDTH_M, EMBLEM_HEIGHT_M),
        fittings.hull_mark(f"mark_initial_{side}", _mirror(mid, side), _mirror(normal, side), _mirror(up, side), LETTER_M, colour=LETTER_INK, outline=True),
        fittings.hull_mark(f"mark_x_{side}", at(*X_AT), out, UP, X_M, colour=RENEGADE_RED, text="X", only_faction="renegades"),
    ]


def marks_on(key: str) -> list[cp.Hardpoint]:
    """The marks painted on a module of the hull and the lights on its tips."""
    return [*_painted(key), *(fittings.tip_light(*tip) for tip in TIPS.get(key, ()))]


def _painted(key: str) -> list[cp.Hardpoint]:
    if key in ("armour_r", "armour_l"):
        return plate_marks(key[-1])
    if key == "decks_bridge":
        return [fittings.hull_mark("mark_x_roof", X_ROOF, UP, AHEAD, 22.0, colour=RENEGADE_RED, text="X", only_faction="renegades")]
    return []


# --- the lamps ---------------------------------------------------------------------------------------------------------------------
def lamps() -> list[cp.Module]:
    """The running lights and the floods' lamps."""
    lamp = fittings.lamp
    out = [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), 400.0, 4.0).mounted((PLATE_X["r"], 48.5, 350.0), RIGHT).in_section("bow"),
        lamp("light_port", "port", (1.0, 0.05, 0.03), 400.0, 4.0).mounted((-PLATE_X["l"], 48.5, 350.0), LEFT).in_section("bow"),
        lamp("light_top", "top", (1.0, 1.0, 1.0), 400.0, 4.0).mounted((20.0, 82.85, 269.0), UP).in_section("bridge"),
        lamp("light_keel", "beacon", BEACON_RED, 600.0, 4.0).mounted((0.0, -131.85, 270.0), DOWN).in_section("bow"),
        lamp("light_stern", "beacon", BEACON_RED, 600.0, 4.0).mounted((0.0, 96.0, 1254.0), UP).in_section("reactor"),
        lamp("light_bow", "beacon", BEACON_RED, 60.0, 2.4).mounted(BOW_LAMP_AT, AHEAD, UP).in_section("bridge"),
    ]  # fmt: skip
    for side in "rl":
        out += [lamp(f"{f.name}_{side}", "flood", FLOOD_LAMP, f.range_m, 1.6, 0.6).mounted(_mirror(f.lamp, side), _mirror(f.direction(), side)).in_section("bow") for f in floods(side)]
    return [m.on_side(cp.LONE) for m in out]


def brackets(s: Style) -> list[cp.Module]:
    """The brackets the floods' lamps stand on."""
    out = []
    for side in "rl":
        for f in floods(side):
            (x0, y0, z0), (x1, y1, z1) = f.bracket
            xs = sorted((x0, x1)) if side == "r" else sorted((-x0, -x1))
            out.append(cs.box(f"{f.name}_bracket_{side}", (xs[0], y0, z0), (xs[1], y1, z1), s, PANEL, skin=cp.SKIN_FITTING).in_section("bow").on_side(cp.LONE))
    return out


def running_lights() -> list[cp.Module]:
    """The small red lamps along the spine's starboard corners, glowing paint only, one part a stretch (each gets a port twin)."""
    out: list[cp.Module] = []
    x, y = RUNNING_AT
    glow = Material("glow_running_lights", tuple(0.4 * c for c in RED_GLOW), emissive=RED_GLOW, emissive_strength=4.0)
    for k, (z0, z1, section) in enumerate(RUNNING):
        for tag, sign in (("top", 1.0), ("low", -1.0)):
            mesh = Mesh.concatenate(box((RUNNING_SIZE_M,) * 3, glow, (x, sign * y, float(z))) for z in np.arange(z0, z1 + 1e-6, RUNNING_PITCH_M))
            name = f"running_lights_{k + 1}_{tag}_r"
            out.append(cp.Module(Part(name, mesh, {}, [], 0.0, ""), (), (), None, cp.RIGHT, 1.0, section, cp.SKIN_NONE, False))
    return out


def flood_pools() -> list[tuple[str, Marking]]:
    """Each flood's pool of light baked into its vertical plate."""
    return [(f"armour_{side}", Marking.flood("", _mirror(f.lamp, side), _mirror(f.direction(), side), f.outer_deg, f.inner_deg, f.range_m, _linear(f.colour), f.strength)) for side in "rl"
            for f in floods(side)]


__all__ = ["BEACON_RED", "EMBLEM_AT", "EMBLEM_WIDTH_M", "FLOOD_LAMP", "FLOOD_RGB", "LETTER_M", "NAME_AT", "NAME_INK", "PLATE_X", "PROBE_TIP_M", "TIPS", "TIP_RED", "brackets", "flood_pools", "floods", "lamps", "marks_on",
           "plate_marks", "running_lights"]
