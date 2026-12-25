"""The Shadow fighter's and scout's skin: the battlecrab's (``styles/shadow_battlecrab.py``), at the sizes the small craft need.

The scout wears the battlecrab's skin, its cells a little larger along the limbs, as on the show's model, and its net a trace violet.

The fighter's stills show the same hide from close by, with the net raised: matte, dark violet strands about 0.4 m wide, and low
cells between them, 0.78 m from middle to middle all over the hull. So its cells are dished (``cell_relief`` below zero) and its
strands wider. The cells hardly lean and their shine is broad, violet where it is faint and pearl where it is bright (``pearl``):
the whole lit back shines, each cell evenly. The shine's limit and the fill light are the battlecrab's own.

Two things are the fighter's alone (:class:`CraftSkin`; off on every other hull):

* the light deep in its snout: a dim purple, blue-white for a moment before each shot (``shot``, 0 to 1, per ship);
* the view from inside: the cells clear, the strands a thin veil that is gone round the aim point
  (``hull_shadow_skin_inside.gdshader``, worn only in the cockpit view).

Colors are linear RGB; lengths are meters in the hull's authored frame.
"""

from __future__ import annotations

import dataclasses
from dataclasses import dataclass

from .capital import CapitalStyle
from .organic import organic_style
from .shadow_battlecrab import PAINT, RGB, SKIN, ShadowSkin, Vec3
from .shadow_battlecrab import style as crab_style


@dataclass(frozen=True)
class CraftSkin(ShadowSkin):
    """The battlecrab's numbers and the fighter's own."""

    pearl: float = 0.0  # how far the shine turns from its own color to `pearl_colour` where it is brightest
    pearl_colour: RGB = (1.0, 0.92, 0.96)
    web_far: float = 0.1  # the share of the net's paint left where the net is too small to draw
    bore_mouth: Vec3 = (0.0, 0.0, 0.0)  # the middle of the snout's rim; the tube runs aft from it
    bore_radius_m: float = 1.2
    bore_depth_m: float = 4.9
    bore_colour: RGB = (0.32, 0.07, 0.62)
    bore_energy: float = 0.0  # 0: the hull has no such light
    shot_colour: RGB = (0.55, 0.75, 1.0)
    shot_energy: float = 1.7
    inside_colour: RGB = (0.045, 0.028, 0.12)  # the strands against the sky, seen from within
    inside_opacity: float = 0.10  # at the view's edges
    inside_clear: float = 0.0  # the share of that left round the aim point,
    inside_clear_deg: float = 25.0  # this far from it, and
    inside_full_deg: float = 40.0  # full from here
    inside_light: float = 0.06  # how much of the snout's light its wall lets through to the pilot


# A fortieth of the battlecrab: the lengths of its leaving shrink with the ship.
_LEAVING = 0.05

FIGHTER = CraftSkin(
    cell_m=0.78, cell_steps=1, body_centre=(0.0, 0.3, 17.0), body_radii=(7.0, 4.5, 15.0),
    cell_relief=-0.45, cell_lean=0.08, web_width=0.6, web_colour=(0.0052, 0.0030, 0.0120), web_shine=0.1, web_far=0.5,
    shine_colour=(0.066, 0.054, 0.090), pearl=0.7, pearl_colour=(1.0, 0.92, 0.97), hide_share=1.65, hide_roughness=0.66,
    wet_share=0.9, wet_roughness=0.34, swell_m=3.6, swell_relief=0.1, wet_patch_m=2.6,
    glow_energy=0.0, glow_reach_m=8.0, glow_radii=(6.0, 4.0, 13.0), glow_cell_m=2.0,
    ripple_m=SKIN.ripple_m * _LEAVING, ripple_length_m=SKIN.ripple_length_m * _LEAVING, ripple_speed_mps=SKIN.ripple_speed_mps * _LEAVING,
    fade_wisp_m=SKIN.fade_wisp_m * _LEAVING, fade_drift_mps=SKIN.fade_drift_mps * _LEAVING,
    bore_mouth=(0.0, 0.31, 0.0), bore_energy=0.35,
)

# The scout's limbs are as thick as the battlecrab's and its cells there larger; the places are its own.
_SCOUT_SHARE = 0.2
SCOUT = dataclasses.replace(
    SKIN, cell_steps=2, web_colour=(0.0095, 0.0065, 0.0145), body_centre=(0.0, -10.0, 100.0), body_radii=(42.0, 26.0, 62.0),
    glow_energy=0.0, glow_reach_m=40.0, glow_radii=(36.0, 22.0, 56.0),
    **{name: round(_SCOUT_SHARE * getattr(SKIN, name), 3) for name in ("ripple_m", "ripple_length_m", "ripple_speed_mps", "fade_wisp_m", "fade_drift_mps")},
)

# The fighter's maps hold the bake's shading alone; the pattern is the shader's.
FIGHTER_STYLE = organic_style("shadow_fighter", PAINT, PAINT, PAINT, metallic=0.0, roughness=0.5)


def scout_style() -> CapitalStyle:
    """The scout's capital style: the battlecrab's paint under the scout's numbers."""
    return dataclasses.replace(crab_style(SCOUT), name="shadow_scout")


__all__ = ["FIGHTER", "FIGHTER_STYLE", "SCOUT", "CraftSkin", "scout_style"]
