"""The Earth Alliance Hyperion-class heavy cruiser's style: a different class from the Omega, so its own paint and plating on the fleet's
machinery (``ea_capital.capital_style``: the same roles, lit red bays, blue-white engines).

The show paints it light gray with broad royal-blue bands round the forward hull and the command tower; the ``stripe`` role is the band.

The finish is painted metal: panels of mixed sizes with joints that line up, whole panels a little apart in tone and gloss, fine streaks along them
(``styles/panel_skin.py``), over a near tile of fine chips and scratches in the Omega's manner, and only a little of the hulls' clear coat. The light runs
broad and soft along the rounded edges. The paint is a cool gray, which the key light warms; the blue is the same metal under a second paint. The
beams, domes and tanks are plain dark steel. ``livery`` repaints roles as
``ea_capital``'s does.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Mapping

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import Style
from .capital import CapitalStyle
from .ea_capital import Look, bay_metal_materials, capital_style
from .ea_civilian import lin
from .panel_skin import Panels, PanelSkin
from .patch_skin import PatchTile

PREFIX = "eah"
SMOOTH_ROLES = ("barrel", "bore")

METALLIC = 0.6
LOOKS: dict[str, Look] = {
    "a": Look("a", "Show livery: gray panels, broad royal-blue bands", {}, plate_tone=0.14, plate_grime=0.15, metallic=METALLIC, edge_wear=0.35, streaks=0.0, grime=0.12),
}
DEFAULT_LOOK = "a"
# The plating's paint (linear from these as they are, not darkened as a capture) and each one's roughness.
PAINT = {"hull": (0x727D8A, 0.42), "hull_panel": (0x6C7582, 0.44), "hull_dark": (0x22252A, 0.62), "stripe": (0x164AB0, 0.42)}
PANELS = Panels(flank=(50.0, 85.0, 515.0))  # the forward hull's sides: staggered joints there read as masonry
TILE = PatchTile(alpha=0.6, plates=((0.08, 0.95), (0.02, 0.9)), plate_m=(0.3, 1.6), hairlines=120, hair_dark=0.14, chip_dark=0.7, target_mean=0.92)
SEAM_SHADE = 0.8  # the paint left in a joint between panels
COAT = {"share": 0.25, "roughness": 0.8}  # its part of the hulls' clear coat
CREASE_BAND = {"crease_band_m": 0.7, "crease_band_shade": 0.93, "crease_band_rough": 0.05, "crease_band_in_shader": True}  # barely there: the show's edges have no dark outline
SKIN = PanelSkin(PANELS, TILE)
EDGE_BAND = {"threshold": 0.5, "shade": CREASE_BAND["crease_band_shade"], "rough": CREASE_BAND["crease_band_rough"]}


def ea_hyperion(look: str = DEFAULT_LOOK, livery: Mapping[str, int] | None = None) -> CapitalStyle:
    """The Hyperion's style in one of the looks, any role repainted by ``livery``."""
    if look not in LOOKS:
        raise ValueError(f"ea_hyperion has no look {look!r}; it has {sorted(LOOKS)}")
    chosen = LOOKS[look]
    plain = {role: 0x808080 for role in PAINT}  # every plated role is painted below
    style = capital_style(dataclasses.replace(chosen, paint=plain), f"ea_hyperion_{look}", PREFIX, SKIN, livery)
    materials = {**smooth_barrels(style.style.materials), **trim_materials(f"{PREFIX}_{look}"), **bay_metal_materials(style.style.materials["hull"].name.removesuffix("_hull"))}
    for role, (rgb, rough) in PAINT.items():
        paint = {} if role in (livery or {}) else {"albedo": lin(rgb)}
        materials[role] = dataclasses.replace(materials[role], roughness=rough, **paint)
    throat = materials["nozzle_throat"]
    materials["nozzle_throat"] = dataclasses.replace(throat, name=f"{PREFIX}_{look}_nozzle_throat", emissive_strength=THROAT_GLOW * throat.emissive_strength)
    lift = 1.0 / TILE.mean()  # the tile darkens what it covers by its mean
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(min(1.0, c * lift) for c in m.albedo)) for k, m in materials.items()}
    extra = {**style.style.extra, "speckle": 0.0, "smudge": 0.12, "smudge_scale_m": 1.2, "bare_metal": 0.12, "streak_length_m": 0.8, "clean_edges": 1.0, **CREASE_BAND}
    return dataclasses.replace(style, style=dataclasses.replace(style.style, materials=materials, panel_line_darkness=SEAM_SHADE, extra=extra), surface={"edge_band": dict(EDGE_BAND), "coat": dict(COAT)})


def gun_style(look: str = DEFAULT_LOOK) -> Style:
    """The paint of a gun that is a model of its own: the hull's, as it reads under its near tile, which the gun goes without, and with no
    edge band."""
    style, mean = ea_hyperion(look).style, TILE.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(c * mean for c in m.albedo)) for k, m in style.materials.items()}
    return dataclasses.replace(style, materials=materials, extra={**style.extra, "crease_band_m": 0.0})


# The roles only this hull paints: (sRGB, metallic, roughness, plain without weathering).
TRIM: dict[str, tuple[int, float, float, bool]] = {
    "antenna": (0x3A3C40, 0.6, 0.45, True), "teal": (0x3E6E74, 0.25, 0.6, False),
    "saucer_blue": (0x23306E, 0.3, 0.5, False), "dish_pale": (0xE4C9C2, 0.1, 0.6, True),
    "bell": (0x55585C, 0.6, 0.45, False), "bell_inside": (0x2A2B2E, 0.4, 0.6, True), "bell_rib": (0x8A8D91, 0.5, 0.5, True),
}
# The structure's own metals, plain steel without panels: the beams and chords a shade under the hull's gray, the blocks' near-black end faces, the
# tanks, the turrets' domes and hoods, the torpedo covers. (sRGB as painted, metallic, roughness.)
STEEL: dict[str, tuple[int, float, float]] = {"spine_beam": (0x454A52, METALLIC, 0.46), "end_face": (0x1A1B1F, 0.8, 0.6), "dark_steel": (0x202327, METALLIC, 0.5), "tank_steel": (0x30343A, METALLIC, 0.42),
                                        "turret_dome": (0x343940, METALLIC, 0.4), "turret_hood": (0x454A52, METALLIC, 0.44), "cover_lid": (0x4E545C, METALLIC, 0.44)}
SAUCER_BAND, SAUCER_GLOW = 0xF2D21A, ((1.0, 0.62, 0.12), 0.42)  # the yellow band round the crown's saucer gives light, a shaded gold and no flare ((6), 04.jpg)
THROAT_GLOW = 1.0  # the painted light in the engines' throats as a share of the fleet's; at 0 the nozzles are dark and only a plume lights them
SAUCER_EDGE = 0.45  # the share of that glow along the band's lower edge
# The lit ones: (linear glow, strength).
LAMPS: dict[str, tuple[tuple[float, float, float], float]] = {"white_lamp": ((1.0, 0.97, 0.9), 0.45), "well_lamp": ((1.0, 0.97, 0.9), 0.35), "beam_lens": ((1.0, 0.16, 0.08), 1.2)}


def trim_materials(tag: str) -> dict[str, Material]:
    """The Hyperion's own trim: its turrets' domes and hoods, the spine's beam, the crown's colors, the bells and the lamps."""
    out = {role: Material(f"{tag}_{role}", capture_albedo(rgb), metallic=metallic, roughness=rough, smooth=plain) for role, (rgb, metallic, rough, plain) in TRIM.items()}
    out |= {role: Material(f"{tag}_{role}", lin(rgb), metallic=metallic, roughness=rough, smooth=True) for role, (rgb, metallic, rough) in STEEL.items()}
    out["saucer_yellow"] = Material(f"{tag}_saucer_yellow", capture_albedo(SAUCER_BAND), emissive=SAUCER_GLOW[0], emissive_strength=SAUCER_GLOW[1], roughness=0.55, smooth=True)
    out["saucer_edge"] = dataclasses.replace(out["saucer_yellow"], name=f"{tag}_saucer_edge", emissive_strength=SAUCER_EDGE * SAUCER_GLOW[1])
    return out | {role: Material(f"{tag}_{role}", capture_albedo(0xD8D8D4), emissive=glow, emissive_strength=strength, smooth=True) for role, (glow, strength) in LAMPS.items()}


def smooth_barrels(materials: Mapping[str, Material]) -> dict[str, Material]:
    """The guns' barrels and bores are plain smooth metal, no weathering on them."""
    return {role: dataclasses.replace(m, smooth=True) if role in SMOOTH_ROLES else m for role, m in materials.items()}


__all__ = ["COAT", "DEFAULT_LOOK", "LOOKS", "PAINT", "SKIN", "SMOOTH_ROLES", "ea_hyperion", "gun_style", "smooth_barrels", "trim_materials"]
