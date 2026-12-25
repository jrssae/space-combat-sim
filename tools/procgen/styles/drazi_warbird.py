"""The Drazi Warbird's paint: the Drazi ships' calm gray plating that leans to violet (``styles/drazi_plating.py``), red racks round the waist,
red-brown bars on a yellow ring, and what tells it from the Sunhawk: a red nose cone, red strips along the pods, and a dark cowl over the stern
whose windows glow orange and red with the drive.

The gray, the reds and the glow come from the show's Sunhawk, the places of the reds from a picture of the hull, both in the untracked
``references/`` (nothing of them is copied).
"""

from __future__ import annotations

from ..core.geometry import Material
from ..parts.drazi_hawk_paint import Marks
from ..parts.drazi_warbird_marks import Lights
from .capital import CapitalStyle
from .centauri import _lin
from .drazi_plating import GRAY, RED, Paints, plated, shade
from .patch_skin import Patches, PatchSkin, PatchTile

PREFIX = "wb"
SKIN = PatchSkin(tone=0.08, patches=(Patches((14.0, 8.0), 0.18, ((0.5, 0.06), (0.25, 0.11))), Patches((6.0, 3.6), 0.14, ((0.5, 0.05), (0.2, 0.10)))), proud=0.06, scratches=0.08, sheen=0.12,
                 tile_m=16.0, tile=PatchTile(plates=((0.28, 0.94), (0.13, 0.87)), plate_m=(0.35, 2.2), chip_dark=0.65, target_mean=0.92))  # fmt: skip
BAND = (0.7, 0.62)  # the dark band along the edges: its width (m) and what it leaves of the paint
ROUGHNESS, ENAMEL = 0.38, 0.36  # polished plating: long white streaks along the curves; how rough the reds and the pale ends are
GLINT = {"specular": 0.8, "grazing_rough": 0.85}  # its mirroring, and how rough it is seen edge-on, so no plate flares against a low star
CAP = (1.7, 1.35, 1.5)  # the pods' pale front ends
YELLOW, BAR = (1.2, 0.99, 0.43), (0.42, 0.10, 0.085)
LIGHTS = Lights(cell=(_lin(0xEF7055), 1.7), web=(_lin(0xCB2E1A), 1.3))

PAINTS = Paints(PREFIX, SKIN, ROUGHNESS, ENAMEL)


def drazi_warbird() -> CapitalStyle:
    """The Warbird's style."""
    paint, black, red = PAINTS.paint, PAINTS.black, PAINTS.red
    materials = {
        "hull": paint("hull", GRAY), "hull_panel": paint("hull_panel", shade(0.8)), "hull_dark": paint("hull_dark", shade(0.3)), "pod": paint("pod", shade(0.92)),
        "cowl": paint("cowl", shade(0.46)), "cage": paint("cage", shade(0.85)), "reveal": paint("reveal", shade(0.14), 0.9, 0.3), "cap": paint("cap", CAP, ENAMEL, 0.1),
        "band": red("band"), "tip": red("tip"), "stripe": red("stripe"), "bar": paint("bar", BAR, ENAMEL, 0.10),
        "steel": paint("steel", shade(0.42), 0.33, 0.7), "barrel": paint("barrel", shade(0.5), 0.33, 0.65), "muzzle": paint("muzzle", shade(0.22), 0.33, 0.6),
        "nozzle": paint("nozzle", shade(0.35), 0.33, 0.6), "nozzle_throat": paint("nozzle_throat", 0.12, 0.7, 0.45), "rcs": paint("rcs", shade(0.25), 0.7, 0.5),
        "hazard": paint("hazard", 1.6), "hazard_dark": paint("hazard_dark", 0.15), **{role: black(role) for role in ("bore", "interior")},
        "drive": Material(f"{PREFIX}_drive", (0.03, 0.005, 0.004), roughness=0.8, drive=True),
        "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.009), roughness=0.6), "canopy_frame": paint("canopy_frame", GRAY),
    }  # fmt: skip
    return plated("drazi_warbird", materials, SKIN, ("hull", "hull_panel", "pod", "cowl", "cage"), BAND, 0.4, glint=dict(GLINT))


def red() -> tuple[float, float, float]:
    """The nose cone's and the pod strips' red."""
    return PAINTS.of(RED)


def marks() -> Marks:
    """What is painted over the plating."""
    return Marks(joint=PAINTS.of(shade(0.35)), dirt=PAINTS.of(shade(0.3)), yellow=PAINTS.of(YELLOW), grime=0.34)


__all__ = ["ENAMEL", "GLINT", "LIGHTS", "ROUGHNESS", "SKIN", "drazi_warbird", "marks", "red"]
