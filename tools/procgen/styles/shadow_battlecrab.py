"""The Shadow battlecrab's style: the blackest skin, wet hide of glossy plates in a matte net.

Read from the show's stills (docs/assets-capital/ships/shadow_battlecrab.md "Skin"):

* the hull is black and wet: glossy plates (the cells) in a matte net. A broad shine and a tighter one from the film over it
  light the plates in bands that follow the body's shape, with the net dark between them; outside the light the plates are
  black and the net shows faintly, a cool gray. No place goes white, and nothing glows at rest;
* the plates are domed a little and lean a little, so that a band breaks up softly over them and does not turn them into
  separate mirrors; thin patches of the film and slow swells of the flesh break it up further;
* the shine is neutral, a shade to the cool side, so it is not warm under a yellow star; the violet of the stills is the
  beam's own light;
* the cells are largest on the body's middle and finer out along the limbs, one size passing softly into the next, and
  the same sizes in meters on every hull of the family;
* nothing else: no seams, panels, windows, lamps, wear or grime (Q46).

Two states ride on the same skin, each one number a ship's material drives (0 to 1), neither animated here:

* ``vein_glow``: a coarser net of thick, smoky, broken veins lights up pale violet over the body, strongest round the
  place the jump point weapon's ball forms, and only while it fires (0 at rest); the limbs keep a thin rim of light;
* ``phase``: 1 the ship is here, 0 it is gone; between them the hull wavers and thins out, as it does when it leaves for
  hyperspace without a jump point. The limbs' roots stay solid throughout.

The numbers go to the manifest as every opaque surface's ``shadow_skin`` entry, for ``hull_shadow_skin.gdshader``.
Colors are linear RGB.
"""

from __future__ import annotations

import dataclasses
from dataclasses import dataclass
from typing import Any

from .capital import CapitalStyle, Seamless
from .organic import organic_style

RGB = tuple[float, float, float]
Vec3 = tuple[float, float, float]


@dataclass(frozen=True)
class ShadowSkin:
    """The skin's numbers. Lengths in meters in the hull's authored frame. The cells and the veins keep their size on a
    bigger hull; the places on it (``body_centre``, ``body_radii``, ``glow_origin``, ``glow_radii``, ``glow_reach_m``) and
    the waves of its leaving grow with it."""

    cell_m: float = 5.0  # the largest cells, on the body's middle
    cell_step: float = 0.68  # each finer step's cell as a share of the one before
    cell_steps: int = 4  # so the finest cells, far out on the limbs, are 1.6 m
    body_centre: Vec3 = (0.0, 52.0, 335.0)  # how far out a place is: 1 on this ellipsoid
    body_radii: Vec3 = (178.0, 78.0, 118.0)
    fine_from: float = 0.5  # the cells are the largest inside this, and
    fine_to: float = 1.9  # the finest beyond this
    cell_relief: float = 0.26  # how far a cell (a glossy plate) is domed: the lean of the normal one cell from its middle
    cell_lean: float = 0.22  # how far whole plates lean, each its own way: little, or they would be mirrors again
    cell_round: float = 9.0  # how sharply one plate's slope turns into the next: lower is rounder
    web_width: float = 0.5  # the net between the plates: 0 none, 1 no plates left
    web_colour: RGB = (0.0083, 0.0086, 0.0125)  # its matte paint, the only paint on the hull
    web_shine: float = 0.2  # how much of the plates' shine it has
    swell_m: float = 15.0  # the slow swells of the flesh under the cells, and
    swell_relief: float = 0.2  # how steep they are
    hide_colour: RGB = (0.001, 0.0011, 0.0012)  # the plates' paint: as good as none
    shine_colour: RGB = (0.037, 0.043, 0.051)  # what the skin throws back head on
    ambient_share: float = 0.2  # the share of the scene's fill light the skin takes
    hide_share: float = 0.6  # the broad shine that lights the plates in a band, and
    hide_roughness: float = 0.45
    wet_share: float = 1.4  # the film's tighter shine in it: the wetness
    wet_roughness: float = 0.2
    wet_patch_m: float = 11.0  # the size of the film's patches, and
    wet_break: float = 0.6  # how much of the film is missing between them
    shine_limit: float = 0.55  # what a highlight's brightness bends toward and never passes
    glow_colour: RGB = (0.5, 0.45, 1.0)
    glow_energy: float = 0.7
    glow_origin: Vec3 = (0.0, 0.0, 0.0)  # where the ball forms: the veins are brightest round it
    glow_reach_m: float = 170.0  # how far from it they are still at their brightest share
    glow_radii: Vec3 = (150.0, 58.0, 112.0)  # the body as the veins know it (round ``body_centre``): they
    glow_limb_from: float = 0.75  # start to fade this far out of it, and
    glow_limb_to: float = 1.05  # are gone here, a short way up the limbs
    glow_cell_m: float = 22.0  # a mesh of the veins' net
    glow_width: float = 0.1  # half a vein's width as a share of its mesh, on average
    glow_break: float = 0.3  # the share of the net that is missing
    glow_haze: float = 0.05  # the faint light between the veins
    glow_rim: float = 0.25  # the rim of the ball's light on the limbs
    ripple_m: float = 9.0  # how far the hull's skin is thrown as it leaves (at phase 0.5)
    ripple_length_m: float = 120.0
    ripple_speed_mps: float = 260.0
    fade_wisp_m: float = 45.0  # the size of the wisps the hull thins out in
    fade_drift_mps: float = 30.0  # how fast they drift

    def grown(self, k: float) -> ShadowSkin:
        """The skin on a hull ``k`` times as big: the places on it move with it, the pattern keeps its size."""
        scale = lambda v: tuple(round(k * c, 3) for c in v)  # noqa: E731
        lengths = ("glow_reach_m", "ripple_m", "ripple_length_m", "ripple_speed_mps", "fade_wisp_m", "fade_drift_mps")
        return dataclasses.replace(self, body_centre=scale(self.body_centre), body_radii=scale(self.body_radii), glow_origin=scale(self.glow_origin),
                                   glow_radii=scale(self.glow_radii), **{name: round(k * getattr(self, name), 3) for name in lengths})

    def to_json(self) -> dict[str, Any]:
        return {f.name: list(v) if isinstance(v := getattr(self, f.name), tuple) else v for f in dataclasses.fields(self)}


SKIN = ShadowSkin()
# What the atlas holds under the skin: black. The pattern itself is the shader's, at any distance.
PAINT: RGB = (0.008, 0.008, 0.008)


def style(skin: ShadowSkin = SKIN) -> CapitalStyle:
    """The battlecrab's capital style with ``skin``'s numbers on every surface."""
    paint = organic_style("shadow_battlecrab", PAINT, PAINT, PAINT, metallic=0.0, roughness=0.5)
    return CapitalStyle("shadow_battlecrab", paint, Seamless(), {"shadow_skin": skin.to_json()})


__all__ = ["PAINT", "SKIN", "ShadowSkin", "style"]
