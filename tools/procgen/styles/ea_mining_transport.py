"""The Earth Alliance mining transport's style: the liner's sister in working clothes, on the same skin (``styles/ea_asimov.py``: the
paint wanders over big plates under small darker patches, no seam lines) and the same blue windows and black bores.

Its finish is rougher than the liner's: chalky paint with no clear coat, chipped along its edges, and a near tile of fine chips and
scratches. Where it is scraped, dusty or mended is ``parts/ea_mining_transport_wear.py``'s.

Roles beside the liner's: ``warning`` and ``warning_dark`` the stripes along the doors, ``hold`` and ``hold_dark`` the hold's walls and
its rims, ``gear`` and ``gear_teeth`` the crusher, ``rod`` the pins and axles, ``work_light`` the lights on the rims.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Mapping

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import ea_asimov as liner
from .capital import CapitalStyle
from .ea_capital import Look, capital_style
from .ea_civilian import lin
from .patch_skin import PatchTile

PREFIX = "eam"
# The liner's grays, a sphere of bare dusty gray-white in place of its cool white, and the ring in a worker's orange.
PAINT = {"hull": 0xC0BDB3, "hull_panel": 0x868A93, "hull_dark": 0x4A4D54, "stripe": 0xC4601E}
WARNING = {"warning": 0xD6A51C, "warning_dark": 0x26262A}
WORK_LIGHT, WORK_LIGHT_STRENGTH = 0xFFE2B0, 1.4  # faint enough to keep its color, and lit day and night as a window is
LOOK = Look("mining", "dusty gray-white and orange", PAINT, plate_tone=liner.SKIN.tone, plate_grime=0.03, metallic=0.05, edge_wear=0.24, streaks=0.0, grime=0.06)
CHALK = 0.9  # how rough the paint is: a broad dull light and no hot spot; the bare steel alone catches the star
COAT, GLINT = {"share": 0.0}, {"specular": 0.3}  # no clear coat, and less of the paint's own highlight
CHIPPED = 0.55  # how much steel shows where the machinery's paint is chipped off an edge
SMOOTH = ("hull", "stripe", *WARNING, "hold", "hold_dark", "gear", "gear_teeth", "rod")
TILE = PatchTile(alpha=0.7, plates=((0.1, 0.95), (0.03, 0.9)), plate_m=(0.3, 2.2), hairlines=110, hair_dark=0.14, chip_share=0.3, chip_dark=0.75, target_mean=0.92, relief=0.002)
LIFT = 1.0 / TILE.mean()  # the near tile darkens what it covers by its mean: every paint is lifted by as much
SKIN = dataclasses.replace(liner.SKIN, tile_m=16.0, tile=TILE)
# The bare metal inside: its color, how metallic and how rough.
METAL = {"hold": (0x8E9096, 0.1, 0.8), "hold_dark": (0x54565B, 0.1, 0.8), "gear": (0x807C74, 0.15, 0.72), "gear_teeth": (0xB2ACA0, 0.3, 0.6), "rod": (0x9A9B9C, 0.7, 0.45)}


def ea_mining_transport(livery: Mapping[str, int] | None = None) -> CapitalStyle:
    """The mining transport's style, any role repainted by ``livery``."""
    style = capital_style(LOOK, "ea_mining_transport", PREFIX, SKIN, livery)
    own = liner.ea_asimov().style.materials
    materials = dict(style.style.materials)
    materials |= {role: dataclasses.replace(materials[role], roughness=CHALK) for role in PAINT}
    materials |= {role: dataclasses.replace(own[role], name=f"{PREFIX}_{role}") for role in ("window", "window_front", "bell_lip", "nozzle", "nozzle_throat")}
    materials |= {role: Material(f"{PREFIX}_{role}", capture_albedo(color), paneled=True, metallic=0.05, roughness=CHALK) for role, color in WARNING.items()}
    materials |= {role: Material(f"{PREFIX}_{role}", capture_albedo(color), paneled=True, metallic=metal, roughness=rough) for role, (color, metal, rough) in METAL.items()}
    materials["work_light"] = Material(f"{PREFIX}_work_light", capture_albedo(0xE8E4DA), emissive=lin(WORK_LIGHT), emissive_strength=WORK_LIGHT_STRENGTH)
    materials = {role: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(min(1.0, c * LIFT) for c in m.albedo)) for role, m in materials.items()}
    # Chipped edges are the machinery's alone: on the sphere, in the hold and on the gears they would draw a line round every part.
    materials = {role: dataclasses.replace(m, smooth=True) if role in SMOOTH else m for role, m in materials.items()}
    extra = {**style.style.extra, "speckle": 0.05, "smudge": 0.12, "bare_metal": CHIPPED}
    return dataclasses.replace(style, style=dataclasses.replace(style.style, materials=materials, extra=extra), surface={"coat": dict(COAT), "glint": dict(GLINT)})


__all__ = ["LIFT", "LOOK", "METAL", "PAINT", "WARNING", "ea_mining_transport"]
