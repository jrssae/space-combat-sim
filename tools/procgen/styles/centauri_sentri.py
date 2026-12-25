"""The Sentri's look: the Centauri texture pack (``styles/centauri.py``: fine seams, an even tint, little wear)
in the fighter's own paint, after its stills: dark purple-maroon plating with plain faces, and a gold-bronze lattice framing dark bays in the
crescent's leading edge (no gold ribs across the faces). The lattice, the bays and their walls are the source model's own faces
(``parts/centauri_sentri_hull.py`` names each one's role); the panels and scrolls are the generator's.

The bells' insides hold the drive's light, painted as at full thrust: the game dims it as the ship coasts (``drive``). It wears
the subtle seams of every new style; the plates are sized for a 15 m fighter. Colors are sRGB as the show reads lit;
``capture_albedo`` turns them into the paint that shows them in the game.
"""

from __future__ import annotations

from dataclasses import replace

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import SEAM_DEPTH_SHARE, SEAM_LINE_DARKNESS, SEAM_WIDTH_SHARE, Style
from .centauri import CENTAURI, GLOW_SRGB, _lin
from .earthforce import EARTHFORCE

RIB = 0xA67C3A  # the gold-bronze lattice that frames the leading edge's bays
GOLD = 0x7C542C  # the panels on the wing roots and the pod, and the scroll on each wing
SMUDGE = 0x1C0F18  # soft dark clouds over the paint
COAT = {"share": 0.2, "roughness": 0.5}  # its part of the hulls' clear coat: it whitens the glint; more turns the black bays and the maroon gray
PAINT_METAL, PAINT_ROUGHNESS = 0.6, 0.43  # a satin metal paint: a broad pale glint where the star glances off, the paint's own color elsewhere
DULL_ROUGHNESS = 0.16  # what the paint's dull streaks add to it: they break the glint up along the crescent
GOLD_ROUGHNESS, GOLD_METAL = 0.17, 0.1  # what the gold adds: it stays duller than the purple round it
THROAT_STRENGTH, CORE_STRENGTH = 0.16, 2.2  # the drive's light at full thrust: the bells' walls, and the hot core at their floor
GUN_GLOW_STRENGTH = 0.8  # the faint light on each gun bore's floor, the drive's pink-white
TIP_LAMP_STRENGTH = 2.0  # the small warm lamp at each horn's tip
PAINT = {"hull": 0x4E2A35, "hull_panel": 0x46252F, "hull_dark": 0x28151D, "stripe": GOLD}  # as the stills show them, lit

# The cockpit's surfaces (linear), after the stills of the show's Centauri cabins: slate-violet window frames, near-black plum walls, lit
# lilac panes in gold lattices, a teal seat. ``MeshMaterials.cockpit`` in the game gives the lit ones their glow by name.
COCKPIT = {
    "dark": (0.018, 0.012, 0.022), "metal": (0.040, 0.034, 0.055), "wall": (0.030, 0.014, 0.036), "purple": (0.085, 0.030, 0.105), "frame": (0.050, 0.058, 0.150),
    "bevel": (0.085, 0.095, 0.215), "gold": (0.46, 0.27, 0.075), "lilac": (0.30, 0.13, 0.42), "pane": (0.62, 0.46, 0.80), "amber": (0.80, 0.42, 0.10),
    "teal": (0.010, 0.032, 0.075), "rim": (0.95, 0.62, 0.25), "red": (0.30, 0.17, 0.05),
}  # fmt: skip


def sheen(hex_rgb: int) -> tuple[float, float, float]:
    """The linear albedo with which the metal paint, lit from the camera's side, shows a color read off a still: what the neutral part of its
    sheen adds taken off, then divided by how much the game's warm star brightens each channel (both measured on the look sheets)."""
    r, g, b = (max(shown - 0.0085, 0.0) / gain for shown, gain in zip(_lin(hex_rgb), (1.77, 1.4, 1.0), strict=True))
    return (r, g, b)


def _sentri() -> Style:
    """The Centauri style repainted: role names stay (the parts ask for them), the paint and the plate sizes are the fighter's."""
    materials = dict(CENTAURI.materials)
    for role, color in PAINT.items():
        materials[role] = replace(materials[role], name=materials[role].name.replace("cn_", "st_"), albedo=sheen(color), metallic=PAINT_METAL, roughness=PAINT_ROUGHNESS)
    glow = _lin(GLOW_SRGB)
    dark = capture_albedo(0x141218)
    materials |= {
        "canopy_glass": Material("st_canopy", capture_albedo(0x1C1428), metallic=0.3, roughness=0.12),
        "canopy_frame": replace(materials["hull"], name="st_canopy_frame"),  # the nose, left out of the cockpit view
        "lattice": Material("st_lattice", capture_albedo(RIB), metallic=0.45, roughness=0.8),
        "bay": Material("st_bay", _lin(0x120A11), metallic=1.0, roughness=1.0),  # the bays' floors: near black, no sheen
        "bay_wall": Material("st_bay_wall", capture_albedo(0x5C4326), metallic=0.4, roughness=0.95),  # and their walls, the lattice's bronze in shade
        "gun": Material("st_gun", capture_albedo(0x6E6242), metallic=0.4, roughness=0.5, smooth=True),
        "nozzle": Material("st_nozzle", capture_albedo(0x4A4350), metallic=0.6, roughness=0.5, smooth=True),
        "band": Material("st_band", capture_albedo(0x7A6038), metallic=0.5, roughness=0.5, smooth=True),
        "pipe": Material("st_pipe", capture_albedo(0x5A5058), metallic=0.5, roughness=0.55, smooth=True),
        "hose": Material("st_hose", capture_albedo(0x2A2028), roughness=0.7, smooth=True),
        "machinery": Material("st_machinery", capture_albedo(0x40353E), metallic=0.4, roughness=0.6),
        "nozzle_throat": Material("st_nozzle_throat", dark, metallic=0.6, emissive=glow, emissive_strength=THROAT_STRENGTH, drive=True),
        "drive_core": Material("st_drive_core", dark, emissive=glow, emissive_strength=CORE_STRENGTH, drive=True),
        "gun_glow": Material("st_gun_glow", dark, emissive=glow, emissive_strength=GUN_GLOW_STRENGTH),
        "tip_lamp": Material("st_tip_lamp", capture_albedo(RIB), emissive=_lin(0xFFB080), emissive_strength=TIP_LAMP_STRENGTH),
    }
    # The deck's and the strut's faces that reach into the cabin, left out of the cockpit view as the nose is.
    materials.update({f"cabin_{role}": replace(materials[role], name=materials[role].name.replace("st_", "st_canopy_")) for role in ("hull", "hull_dark", "lattice", "bay", "bay_wall")})
    materials.update({f"cockpit_{part}": Material(f"st_cockpit_{part}", color) for part, color in COCKPIT.items()})
    materials.update({role: m for role, m in EARTHFORCE.materials.items() if role.startswith("cockpit_ind_")})  # the state lamps the game lights by name
    return replace(CENTAURI, name="centauri_sentri", materials=materials, panel_size_m=0.6, panel_line_width_m=0.025, seam_depth=SEAM_DEPTH_SHARE,
                   seam_width=SEAM_WIDTH_SHARE, panel_line_darkness=SEAM_LINE_DARKNESS, extra={**CENTAURI.extra, "clean_edges": True})


SENTRI = _sentri()

__all__ = ["COAT", "COCKPIT", "CORE_STRENGTH", "DULL_ROUGHNESS", "GOLD", "GOLD_METAL", "GOLD_ROUGHNESS", "GUN_GLOW_STRENGTH", "PAINT", "PAINT_METAL",
           "PAINT_ROUGHNESS", "RIB", "SENTRI", "SMUDGE", "THROAT_STRENGTH", "TIP_LAMP_STRENGTH", "sheen"]
