"""Babylon 5's render sections and texel tiers, as the 8 km station named them; the reference model keeps them.

Each piece is cut across its length into sections; each tier is a run of sections with an atlas of its own, so the places seen up
close (the docking sphere and its bay, the Cobra arms, the bow and the command section) get a finer texel than the long bands and
the aft end. The near tiers' colour maps take the better compression: the usual one's colour noise showed as green and purple
blotches up close.
"""

from __future__ import annotations

from ..core.pieces import Tier

DRUM_ATLAS_PX = 4096
FRAME_ATLAS_PX = 4096
NEAR_TEXEL_M = 0.25

DRUM_SECTIONS = ("aperture", "sphere_fore", "sphere_aft", "waist", "fwd_body", "fwd_band", "green_1", "green_2", "green_band", "green_3",
                 "green_4", "aft_band")
FRAME_SECTIONS = ("bow", "bow_ring", "spine_sphere", "ramp", "radiators", "cargo_1", "cargo_2", "cargo_3", "vanes_1", "vanes_2", "vanes_3",
                  "hub", "cone", "truss", "torus_shaft", "reactor")
DRUM_TIERS = (Tier("near_a", ("aperture", "sphere_fore", "sphere_aft"), DRUM_ATLAS_PX, 1, NEAR_TEXEL_M, True),
              Tier("near_b", ("waist", "fwd_body"), DRUM_ATLAS_PX, 1, NEAR_TEXEL_M, True),
              Tier("far", DRUM_SECTIONS[5:], DRUM_ATLAS_PX, 1))
FRAME_TIERS = (Tier("near", ("bow", "bow_ring", "spine_sphere"), FRAME_ATLAS_PX, 1, NEAR_TEXEL_M, True),
               Tier("far", FRAME_SECTIONS[3:], FRAME_ATLAS_PX, 1))
