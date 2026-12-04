"""The looks of the Earth Alliance's working ships: the Panama-class transport and the construction tender (M10-T51 and
M10-T55; docs/assets-civilian.md, "`ea_panama` and `ea_construction_tender`").

Both wear the ``ea_civilian`` language (``styles/ea_civilian.py``): plates of mixed size with fine seams, edges worn to
primer. A :class:`WorkLook` adds the paint over it. The maintainer chose both from A/B/C sheets (2026-11-21); colours are
sRGB read off the stills in ``references/show/m10/`` (gitignored).

Panama (repainted to the show's stills in M10-T97, Q130): a pale cream roof quilted in a large checker of cream, grey and brown
squares over a darker grey-brown keel and sides; dark charcoal-brown edge tubes, tanks and machinery; orange-tan domes at the
stern; an accent band along the rounded starboard edge and rings on the edge tubes, in a colour picked per ship as the Asimov
liners' bands are (Q86): the show's red first.
Construction tender: the still's work pods, yellow ochre all over with grey machinery, the claws yellow striped black.
"""

from __future__ import annotations

from dataclasses import dataclass, replace

from ..core.color import capture_albedo
from . import Style
from .ea_asimov import Livery
from .ea_civilian import ea_civilian
from .ea_shuttle import Look
from .pattern_tiers import MID_HULL

ENGINE_GLOW_PANAMA = 0xFFC8A0  # the warm white of the transport's two bells
ENGINE_GLOW_TENDER = 0xBFD8FF  # the cold blue-white of the work pods' thrusters
STRIPE_DARK = 0x1E1E1E


@dataclass(frozen=True)
class WorkLook(Look):
    """A working ship's surface: the style and its bands (:class:`Look`), then ``stripes``, the colour of the hazard stripes
    across the tender's claws and round its pods (``None``: none)."""

    stripes: int | None = None


def _style(name: str, paint: dict[str, int], glow: int, panel_m: float, **wear: float) -> Style:
    """The EA civilian pack repainted, its panels sized for the hull."""
    return replace(ea_civilian(paint, glow), name=name, panel_size_m=panel_m, **wear)


# The Panama's accent colours (sRGB): the show's red first, the default and the colour its band and rings are baked in; the game
# repaints them per ship from its name (``band_tint``, ``BandTintMaterial``), as the Asimov liners' bands (Q86).
PANAMA_LIVERIES: tuple[Livery, ...] = (
    Livery("red", "the show's red", 0xB3241E),
    Livery("blue", "deep blue", 0x2450B8),
    Livery("green", "green", 0x2FA03A),
    Livery("teal", "teal", 0x14918C),
    Livery("amber", "amber", 0xD89A1E),
)
PANAMA_NAMES_TYPE = "ea_panama"  # no names list: a ship's colour is a stable pick from its name's letters
PANAMA_PAINT = {"hull": 0xCFC6B0, "hull_panel": 0x5E554D, "hull_patch": 0x857B70, "hull_dark": 0x2F2A27, "hazard": 0xB9814A,
                "stripe": PANAMA_LIVERIES[0].band, "band_light": 0x9C9A95}  # fmt: skip
# The roof's checker (cream is the roof's own paint) and the keel's darker one: (sRGB, share of the squares).
ROOF_CHECKER = ((0x9C978E, 0.3), (0x7E6A57, 0.28))
KEEL_CHECKER = ((0x70675D, 0.3), (0x4A423B, 0.3))
PANAMA_PATTERN = MID_HULL  # the pattern's size: a mid-size hull's, between a fighter's and a capital's
CHECKER_M = PANAMA_PATTERN.square_m  # a square's length along the hull and its width across


def _linear(srgb: int) -> list[float]:
    return [round(float(c), 5) for c in capture_albedo(srgb)]


def panama_band_tint() -> dict:
    """The manifest's ``band_tint`` entry: the baked accent colour, every livery's (linear) and the names list a ship's is read from."""
    return {"base": _linear(PANAMA_PAINT["stripe"]), "liveries": [livery.key for livery in PANAMA_LIVERIES],
            "colours": [_linear(livery.band) for livery in PANAMA_LIVERIES], "names_type": PANAMA_NAMES_TYPE}


PANAMA_LOOK = WorkLook(
    _style("ea_panama", PANAMA_PAINT, ENGINE_GLOW_PANAMA, PANAMA_PATTERN.panel_m, panel_line_width_m=PANAMA_PATTERN.line_m, edge_wear=0.4,
           grime=0.12, streaks=0.2),
    plate_tone=0.08, plate_grime=0.12,
)  # fmt: skip
TENDER_LOOK = WorkLook(
    _style("ea_construction_tender", {"hull": 0xC29A2C, "hull_panel": 0xA5852A, "hull_dark": 0x45464A, "hazard": 0xD6AE2A, "band_light": 0xB9BBB8},
           ENGINE_GLOW_TENDER, 0.9, edge_wear=0.55, grime=0.14, streaks=0.22),
    plate_tone=0.1, plate_grime=0.16, stripes=STRIPE_DARK,
)  # fmt: skip
