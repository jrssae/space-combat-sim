"""What is painted and lit on the Hyperion: the ship's name on the bow's roof and the tower's flanks, its two-character number on the forward
hull, the Earth Alliance emblem, the renegades' red X, the running lights and the flood lamps with the pools they throw on the hull."""

from __future__ import annotations

import dataclasses
from collections.abc import Sequence

import numpy as np

from ..core import glyphs, hull_decals
from ..core.color import srgb_to_linear
from ..core.portable_math import hypot
from ..core.textures import Marking
from ..styles import Style
from . import capital as cp
from . import capital_fittings as fittings
from . import capital_lofts as lofts
from . import capital_solids as cs
from .ea_hyperion_dims import BLADE_Z, BLOCK_W, BLOCK_Y, BLOCK_Z, DECK_TOP, HALF_W, PANEL, ROOF_Y, TOWER_BANDS, TOWER_BOTTOM, TOWER_FRONT, TOWER_TOP, WING_PLAN, WING_Z, at
from .ea_hyperion_tower import CROWN_Z, DRUM_FOOT, DRUM_ZS, SAUCER, flank

FLOOD_LAMP = (1.0, 0.92, 0.82)  # a flood lamp's warm white face
RUNNING_RED = (1.0, 0.22, 0.05)  # the show's red-orange
NAME_BLUE = (0.082, 0.161, 0.541)  # a shade darker than the bands (03.jpg; sRGB)
NAME_LIGHT = (0.365, 0.395, 0.44)  # reads as the hull's gray, a tenth lighter (01.jpg)
SHADOW = (0.09, 0.09, 0.11)  # the dark print under the bow's light letters, a little to one side (01.jpg)
DECK_INK = (0.102, 0.110, 0.125)  # the small names along the roof
# The number: hull-gray digits in a thin black line, over a black print to their right and below ((6), 02.jpg).
NUMBER_FACE, NUMBER_SHADOW, NUMBER_OFF_M, NUMBER_LINE = (0.31, 0.34, 0.38), (0.0, 0.0, 0.0), (5.1, 5.1), 0.04

# The bow's name spans the roof between the nose ring and the bow band, in letters as tall as fit the longest name of the class (01.jpg).
NAME_ROOF_Z, NAME_ROOF_SPAN_M, NAME_ROOF_MAX_M, SHADOW_OFF_M = 125.0, 90.0, 20.0, (0.95, 0.95)
NAME_DECK_X, NAME_DECK_Z, NAME_DECK_SPAN_M, NAME_DECK_MAX_M = 56.5, 289.0, 88.0, 8.0  # small and dark along the roof outboard of the blue line (01.jpg)
NAME_TOWER_Y, NAME_TOWER_Z, NAME_TOWER_SPAN_M, NAME_TOWER_MAX_M = 60.5, 523.0, 60.0, 13.0  # (6), 03.jpg
LONGEST = "HEPHAESTUS"  # the widest name in data/ships/names.json's list for this class (a test compares them)
EMBLEM_Y, EMBLEM_WIDTH_M, EMBLEM_HEIGHT_M = 38.5, 41.0, 23.0  # (6), 03.jpg
NUMBER_Z, NUMBER_Y, NUMBER_HEIGHT_M = 250.0, -5.0, 35.0  # (6), 02.jpg
X_HEIGHT_M = 26.0


def text_width(text: str) -> float:
    """How wide a text prints, in letter heights (as the game lays it out)."""
    return sum(glyphs.SPACE if c == " " else glyphs.width(c) for c in text) + glyphs.TRACKING * (len(text) - 1)


def _name_height(span: float, most: float) -> float:
    return round(min(most, span / text_width(LONGEST)), 2)


def _on_tower(y: float, z: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A point on the tower's starboard flank a hair proud of it, the flank's normal and the way up along it."""
    w, slope = flank(y)
    n, up = np.array([1.0, -slope, 0.0]), np.array([slope, 1.0, 0.0])
    return np.array([w + 0.06, y, z]), n / np.linalg.norm(n), up / np.linalg.norm(up)


def _both(make, spot: tuple[np.ndarray, np.ndarray, np.ndarray]) -> list[cp.Hardpoint]:  # noqa: ANN001 - (suffix, at, normal, up) -> Hardpoint
    flip = np.array([-1.0, 1.0, 1.0])
    return [make("r", *(tuple(float(c) for c in v) for v in spot)), make("l", *(tuple(float(c) for c in v * flip) for v in spot))]


def tower_marks() -> list[cp.Hardpoint]:
    """The name, the emblem under it and the renegades' X on each flank of the tower."""
    height = _name_height(NAME_TOWER_SPAN_M, NAME_TOWER_MAX_M)
    out = _both(lambda k, p, n, up: fittings.hull_mark(f"mark_name_{k}", p, n, up, height, colour=NAME_BLUE, text="name"), _on_tower(NAME_TOWER_Y, NAME_TOWER_Z))
    spot = _on_tower(EMBLEM_Y, NAME_TOWER_Z)
    glow = _emblem_flood().glow(*spot)
    out += _both(lambda k, p, n, up: fittings.hull_image(f"mark_emblem_{k}", p, n, up, hull_decals.EMBLEM_WIDE, EMBLEM_WIDTH_M, EMBLEM_HEIGHT_M, glow), spot)
    out += _both(lambda k, p, n, up: fittings.hull_mark(f"mark_x_{k}", p, n, up, X_HEIGHT_M, colour=(0.78, 0.09, 0.07), text="X", only_faction="renegades"), _on_tower(108.0, 527.0))
    return out


def bow_marks() -> list[cp.Hardpoint]:
    """The name across the bow's roof, reading from ahead: light letters over a dark print a little to one side; and the number on each
    flank, leaning with the widening hull, as raised digits read: a hull-gray face in a thin black line over a black print to its right and below."""
    height, (dx, dz) = _name_height(NAME_ROOF_SPAN_M, NAME_ROOF_MAX_M), SHADOW_OFF_M
    out = [fittings.hull_mark(name, (x, ROOF_Y + lift, z), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0), height, colour=ink, text="name", layer=layer)
           for layer, (name, x, z, lift, ink) in enumerate((("mark_name_roof_shadow", dx, NAME_ROOF_Z - dz, 0.03, SHADOW), ("mark_name_roof", 0.0, NAME_ROOF_Z, 0.09, NAME_LIGHT)))]
    span = 0.5 * NUMBER_HEIGHT_M
    slope = (at(NUMBER_Z + span, HALF_W) - at(NUMBER_Z - span, HALF_W)) / (2.0 * span)
    n = np.array([1.0, 0.0, -slope]) / hypot(1.0, slope)
    spot = (np.array([at(NUMBER_Z, HALF_W) + 0.3, NUMBER_Y, NUMBER_Z]), n, np.array([0.0, 1.0, 0.0]))

    def print_under(k: str, p: tuple, m: tuple, up: tuple) -> cp.Hardpoint:
        off = NUMBER_OFF_M[0] * np.cross(up, m) - NUMBER_OFF_M[1] * np.asarray(up)
        return fittings.hull_mark(f"mark_number_shadow_{k}", tuple(np.asarray(p) + off), m, up, NUMBER_HEIGHT_M, colour=NUMBER_SHADOW, text="number")
    face = _both(lambda k, p, m, up: fittings.hull_mark(f"mark_number_{k}", tuple(np.asarray(p) + 0.05 * np.asarray(m)), m, up, NUMBER_HEIGHT_M, colour=NUMBER_FACE, text="number",
                                                      outline=NUMBER_LINE, layer=1), spot)
    return out + _both(print_under, spot) + face


def roof_marks() -> list[cp.Hardpoint]:
    """The name once more, small and dark, along the roof on each side, its letters' feet to the middle."""
    height = _name_height(NAME_DECK_SPAN_M, NAME_DECK_MAX_M)
    return [fittings.hull_mark(f"mark_name_deck_{k}", (sx * NAME_DECK_X, ROOF_Y + 0.06, NAME_DECK_Z), (0.0, 1.0, 0.0), (sx, 0.0, 0.0), height, colour=DECK_INK, text="name")
            for k, sx in (("r", 1.0), ("l", -1.0))]


def deck_marks() -> list[cp.Hardpoint]:
    return [fittings.hull_mark("mark_x_roof", (0.0, DECK_TOP[-1][1] + 0.08, 402.0), (0.0, 1.0, 0.0), (0.0, 0.0, -1.0), X_HEIGHT_M, colour=(0.78, 0.09, 0.07), text="X", only_faction="renegades")]


# --- floods -------------------------------------------------------------------------------------------------------------------------
@dataclasses.dataclass(frozen=True)
class Flood:
    """A hull-mounted flood lamp (starboard, the port one its mirror; or one on the axis when ``centre``), the pool it throws on ``parts``, and
    the bracket it stands on (``bracket``: a box's corners, or none)."""

    name: str
    lamp: tuple[float, float, float]
    aim: tuple[float, float, float]
    outer_deg: float
    inner_deg: float
    range_m: float
    colour: tuple[int, int, int]
    strength: float
    parts: tuple[str, ...] = ("tower",)
    centre: bool = False
    bracket: tuple[tuple[float, float, float], tuple[float, float, float]] | None = None
    section: str = "bridge"

    @property
    def sides(self) -> tuple[float, ...]:
        return (1.0,) if self.centre else (1.0, -1.0)

    def direction(self, sx: float = 1.0) -> np.ndarray:
        d = np.subtract(self.aim, self.lamp) * (sx, 1.0, 1.0)
        return d / np.linalg.norm(d)

    def glow(self, at: Sequence[float], normal: Sequence[float], up: Sequence[float], sx: float = 1.0) -> dict:
        """The lamp's light on a mark at ``at``, in the mark's own frame (right, up, out). A starboard mark that gets a port twin keeps
        these numbers, so its lamp must stand in line with it along the ship."""
        frame = np.stack([np.cross(up, normal), up, normal])
        lamp = frame @ (np.multiply(self.lamp, (sx, 1.0, 1.0)) - np.asarray(at))
        return {"lamp": [round(float(v), 4) + 0.0 for v in lamp], "direction": [round(float(v), 5) + 0.0 for v in frame @ self.direction(sx)],
                "outer_deg": self.outer_deg, "inner_deg": self.inner_deg, "range_m": self.range_m, "colour": [round(c, 5) for c in _linear(self.colour)], "strength": self.strength}


def arm_flood(name: str, spot: tuple[float, float, float], base_x: float, off: float, above: float, aim_below: float, outer: float, inner: float,
              range_m: float, colour: tuple[int, int, int], strength: float, parts: tuple[str, ...], section: str) -> Flood:
    """A flood lamp over a name on an upright plate, in line with its middle ``spot``: ``off`` m out and ``above`` m up on an arm from inside
    the hull at ``base_x``, its axis meeting the plate ``aim_below`` m under the name. Out there it lights the plate and the name, not only
    the paint round its foot."""
    x, y, z = spot
    lamp = (x + off, y + above, z)
    return Flood(name, lamp, (x, y - aim_below, z), outer, inner, range_m, colour, strength, parts=parts,
                 bracket=((base_x, lamp[1] - 1.0, z - 1.4), (lamp[0] + 0.6, lamp[1] + 1.0, z + 1.4)), section=section)


def _linear(rgb: tuple[int, int, int]) -> tuple[float, float, float]:
    return tuple(float(c) for c in srgb_to_linear(np.asarray(rgb, dtype=float) / 255.0))  # type: ignore[return-value]


def _emblem_flood() -> Flood:
    """The lamp over the name, on a bracket off the flank, shining down it: the large white pool the name and the emblem stand in (03.jpg, (6))."""
    y, z = TOWER_BANDS[0][0] + 8.0, NAME_TOWER_Z + 2.0
    x = flank(y)[0]
    return Flood("flood_emblem", (x + 17.0, y, z), (flank(42.0)[0], 42.0, z), 48.0, 4.0, 150.0, (250, 249, 246), 1.4,
                 bracket=((x - 0.5, y - 1.0, z - 1.4), (x + 17.6, y + 1.0, z + 1.4)))


FLOODS = (
    Flood("flood_crown", (23.0, TOWER_TOP + 0.6, 501.0), (0.0, 133.0, CROWN_Z), 26.0, 10.0, 95.0, (255, 232, 206), 0.9, parts=("crown_drum",),
          bracket=((21.7, TOWER_TOP - 2.0, 499.7), (24.3, TOWER_TOP + 0.5, 502.3))),
    _emblem_flood(),
    # On the chin opening's cheeks, shining up at the nose's underside (Pasted image (4), (7)).
    Flood("flood_chin", (22.5, -29.0, 143.5), (6.0, -16.0, 100.0), 52.0, 20.0, 62.0, (228, 236, 255), 2.2, parts=("fore_bow",), section="bow", bracket=((21.3, -31.0, 143.3), (23.7, -28.0, 147.4))),
)


def flood_pools() -> list[tuple[str, Marking]]:
    """Each flood's pool of light baked into the hull's glow, on each of its parts, both sides."""
    return [(part, Marking.flood("", (sx * f.lamp[0], f.lamp[1], f.lamp[2]), tuple(f.direction(sx)), f.outer_deg, f.inner_deg, f.range_m, _linear(f.colour), f.strength))
            for f in FLOODS for sx in f.sides for part in f.parts]


def lights(s: Style) -> list[cp.Module]:
    """The running lights (red to port, green to starboard, white on the crown, the show's red beacons under the drums and on the engine block), the white
    lamps the pictures show on the tower and the domes' feet, and the floods' lamps on their brackets."""
    lamp = fittings.lamp
    right, down, up, fore = (1.0, 0.0, 0.0), (0.0, -1.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, -1.0)
    y, wing = TOWER_BOTTOM + 17.0, at(WING_Z[1] - 6.0, WING_PLAN) - 0.1
    out = [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), 300.0, 3.0).mounted((wing, -27.5, WING_Z[1] - 6.0), right).in_section("bridge").on_side(cp.LONE),
        lamp("light_port", "port", (1.0, 0.05, 0.03), 300.0, 3.0).mounted((-wing, -27.5, WING_Z[1] - 6.0), (-1.0, 0.0, 0.0)).in_section("bridge").on_side(cp.LONE),
        lamp("light_top", "top", (1.0, 1.0, 1.0), 300.0, 2.4).mounted((0.0, SAUCER[4] - 0.1, SAUCER[0]), up).in_section("bridge"),
        lamp("light_keel", "beacon", RUNNING_RED, 450.0, 3.0).mounted((0.0, TOWER_BOTTOM, 0.5 * sum(DRUM_ZS)), down).in_section("bridge"),
        lamp("light_stern", "beacon", RUNNING_RED, 450.0, 3.0).mounted((0.0, BLOCK_Y[1], BLOCK_Z[1] - 8.0), up).in_section("engines"),
        lamp("light_stern_r", "beacon", RUNNING_RED, 300.0, 2.4).mounted((BLOCK_W, 45.0, BLOCK_Z[0] + 7.0), right).in_section("engines").on_side(cp.RIGHT),
        lamp("light_tower_low", "flood", FLOOD_LAMP, 160.0, 2.4).mounted((0.0, y, at(y, TOWER_FRONT)), fore, up).in_section("bridge"),
        *(lofts.greeble(lamp(f"{f.name}_lamp" if f.centre else f"{f.name}_lamp_r", "flood", FLOOD_LAMP, f.range_m, 1.8)).mounted(f.lamp, tuple(f.direction()), up if abs(f.direction()[1]) < 0.9 else fore)
          .in_section(f.section).on_side(cp.CENTRE if f.centre else cp.RIGHT) for f in FLOODS),
    ]
    out += [lofts.greeble(cs.box(f"{f.name}_bracket" if f.centre else f"{f.name}_bracket_r", *f.bracket, s, PANEL, skin=cp.SKIN_FITTING)).in_section(f.section).on_side(cp.CENTRE if f.centre else cp.RIGHT)
            for f in FLOODS if f.bracket is not None]
    return out


def marks_on(modules: list[cp.Module]) -> list[cp.Module]:
    """The modules with the painted marks on the parts they are painted on."""
    marks = {"tower": tower_marks(), "fore_bow": bow_marks(), "fore_aft": roof_marks(), "deck_flat": deck_marks()}
    return [dataclasses.replace(m, hardpoints=(*m.hardpoints, *marks[m.name])) if m.name in marks else m for m in modules]


__all__ = ["BLADE_Z", "DRUM_FOOT", "FLOODS", "Flood", "LONGEST", "NUMBER_Z", "TOWER_BANDS", "arm_flood", "bow_marks", "flood_pools", "lights", "marks_on", "text_width", "tower_marks"]
