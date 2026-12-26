"""The Vorlon heavy cruiser's look: the Vorlon ships' living skin (``styles/vorlon_ship.py``) at a mile's length, and what this ship has beside it.

Yellow-green with near-black blotches some six meters across; about one ship in five is red-based. Gray plates line the claws' inner faces
under rows of blue teeth with olive knobs between them; deep blue skin shows between the claws' roots. A gray band with pale edges
crosses every claw's root and carries a red mark of our own drawing. Teeth, band and mark are not skin: they wear no blotches and keep their
colors on a red ship, as do the dark bands round the spine and the head and the patches on the aft lobes. Pale ribs cross the claws' skin. Colors are linear RGB.
"""

from __future__ import annotations

from ..core.geometry import Material
from . import vorlon_ship as ship
from .capital import CapitalStyle
from .vorlon_destroyer import PRONG, SKIN
from .vorlon_ship import DRIVE_GLOW, ROUGHNESS, TUBE_GLOW

LINING = (0.115, 0.12, 0.115)  # the gray plates on the claws' inner faces, and the frames that carry the teeth
LEAF = (0.03, 0.06, 0.34)
KNOB = (0.13, 0.14, 0.02)
BAND, BAND_DARK, BAND_EDGE = (0.085, 0.09, 0.092), (0.055, 0.058, 0.06), (0.36, 0.37, 0.35)
DARK = (0.034, 0.037, 0.05)  # the plain bands round the spine and the head, and the patches on the aft lobes
RIB = (0.60, 0.60, 0.36)  # the pale ribs across the claws: skin still, with its blotches
MARK, MARK_EDGE = (0.42, 0.014, 0.012), (0.40, 0.40, 0.37)
BLOTCH_M, TONE_M = 6.0, 12.0
SKIN_METAL = 0.05  # paint with less metal than this is no skin: the blotches and the second coloring leave it alone
PLAIN_ROUGHNESS = 0.55
BAND_DULL = PLAIN_ROUGHNESS - ROUGHNESS  # how much duller than the skin the band is
END_DULL = 0.6  # and the flat ends of the claws' tails
# The lights, as (color, strength): the drive (its scoops are far larger than the transport's slots, so each place in them is dimmer), the blue skin between the roots, and the hall behind a forming opening.
SCOOP_GLOW = (DRIVE_GLOW[0], 0.45 * DRIVE_GLOW[1])
ROOT_GLOW = ((0.08, 0.26, 1.0), 0.09)
HALL_GLOW = ((0.12, 0.30, 1.0), 0.3)
HALL = (0.004, 0.006, 0.02)  # its walls: near black, so that it looks deep
RED_LIGHT = (1.0, 0.24, 0.05)  # the drive's light on a red ship, where yellow would look foreign
SHEEN = ship.sheen(BLOTCH_M, pattern_dark=0.8, pattern_edge=0.65)  # a finer, softer mottle than the transport's: a hull this long would look dressed in camouflage


def vorlon_heavy_cruiser(red: bool = False) -> CapitalStyle:
    """The cruiser's capital style; ``red`` puts every ship in the second coloring, for a look sheet (in the game its name decides)."""
    plain = {"metallic": 0.0, "roughness": PLAIN_ROUGHNESS, "paneled": True}
    inside = {"metallic": ship.METALLIC, "roughness": ship.INSIDE_ROUGHNESS, "paneled": True}
    materials = {
        "skin": Material("vc_skin", SKIN, **ship.WET),
        "claw": Material("vc_claw", PRONG, **ship.WET),
        "root": Material("vc_root", ship.INSIDE, **inside),
        "hall": Material("vc_hall", HALL, **{**plain, "roughness": ship.INSIDE_ROUGHNESS}),
        "lining": Material("vc_lining", LINING, **plain),
        "leaf": Material("vc_leaf", LEAF, **{**plain, "roughness": 0.4}),
        "knob": Material("vc_knob", KNOB, **{**plain, "roughness": 0.4}),
        "mouth": Material("vc_mouth", ship.MOUTH, metallic=ship.METALLIC, roughness=0.6),
        "drive": Material("vc_drive", ship.DRIVE, metallic=ship.METALLIC, roughness=0.6, drive=True),
    }
    return ship.ship_style("vorlon_heavy_cruiser", SKIN, PRONG, materials, TONE_M, SHEEN, red, {"clean_edges": 1.0, "clean_finish": 1.0}, skin_metal=SKIN_METAL, variant_light=list(RED_LIGHT))


__all__ = ["BAND", "BAND_DULL", "BAND_DARK", "BAND_EDGE", "DARK", "END_DULL", "HALL_GLOW", "MARK", "MARK_EDGE", "PLAIN_ROUGHNESS", "RED_LIGHT", "RIB", "ROOT_GLOW", "SCOOP_GLOW", "SHEEN", "SKIN_METAL", "TUBE_GLOW",
           "vorlon_heavy_cruiser"]
