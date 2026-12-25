"""The Drazi Sunhawk's paint: the Drazi ships' gray plating that leans to violet (``styles/drazi_plating.py``) with a satin sheen, a yellow band
with dark red-brown bars round the waist, a red prow, red panels on the pods, pale pod noses, and a stern bulb of glowing orange cells in a red
web that brightens with the drive.

The colors are read off the show's stills in the untracked ``references/`` as shares of the gray beside them (nothing of them is copied).
"""

from __future__ import annotations

from ..core.geometry import Material
from ..parts.drazi_hawk_paint import Marks
from ..parts.drazi_sunhawk_marks import Lights
from .capital import CapitalStyle
from .centauri import _lin
from .drazi_plating import GRAY, Paints, Vec3, plated, shade
from .patch_skin import Patches, PatchSkin, PatchTile

PREFIX = "sh"
SKIN = PatchSkin(tone=0.07, patches=(Patches((14.0, 8.0), 0.18, ((0.5, 0.05), (0.25, 0.09))), Patches((6.0, 3.6), 0.14, ((0.5, 0.04), (0.2, 0.08)))), proud=0.06, scratches=0.08, sheen=0.12,
                 tile_m=16.0, tile=PatchTile(plates=((0.28, 0.94), (0.13, 0.87)), plate_m=(0.35, 2.2), chip_dark=0.65, target_mean=0.92))  # fmt: skip
ROUGHNESS, ENAMEL = 0.55, 0.56  # satin plating: broad white highlights with soft edges; how rough the painted colors are
GLINT = {"specular": 0.65, "grazing_rough": 0.85}  # its mirroring, and how rough it is seen edge-on, so no plate flares against a low star
BAND = (0.7, 0.62)  # the dark band along the edges: its width (m) and what it leaves of the paint
RED: Vec3 = (0.68, 0.062, 0.078)
CAP: Vec3 = (1.75, 1.40, 1.45)  # the pods' pale noses
YELLOW: Vec3 = (1.80, 1.45, 0.72)
BAR: Vec3 = (0.21, 0.030, 0.016)
LIGHTS = Lights(cell=(_lin(0xF0684A), 1.0), web=(_lin(0xCB2E1A), 0.5), window=(_lin(0xFFE2C4), 0.5), lamp=(_lin(0xFFB4AA), 0.9))

PAINTS = Paints(PREFIX, SKIN)


def drazi_sunhawk() -> CapitalStyle:
    """The Sunhawk's style."""
    black = PAINTS.black
    window, strength = LIGHTS.window
    paint = lambda role, share, rough=ROUGHNESS, metal=0.40: PAINTS.paint(role, share, rough, metal)  # noqa: E731
    enamel = lambda role, share: paint(role, share, ENAMEL, 0.10)  # noqa: E731
    materials = {
        "hull": paint("hull", GRAY), "hull_panel": paint("hull_panel", shade(0.8)), "hull_dark": paint("hull_dark", shade(0.3)), "pod": paint("pod", shade(0.95)),
        "canopy_frame": paint("canopy_frame", shade(0.95)), "cap": enamel("cap", CAP), "tip": enamel("tip", RED), "stripe": enamel("stripe", RED), "bar": paint("bar", BAR, ENAMEL, 0.55),
        "steel": paint("steel", shade(0.42), 0.40, 0.7), "barrel": paint("barrel", shade(0.5), 0.40, 0.65), "muzzle": paint("muzzle", shade(0.22), 0.40, 0.6),
        "nozzle": paint("nozzle", shade(0.35), 0.40, 0.6), "nozzle_throat": paint("nozzle_throat", 0.12, 0.7, 0.45), "rcs": paint("rcs", shade(0.25), 0.7, 0.5),
        "hazard": paint("hazard", 1.6), "hazard_dark": paint("hazard_dark", 0.15), **{role: black(role) for role in ("bore", "interior")},
        "drive": Material(f"{PREFIX}_drive", (0.16, 0.012, 0.008), roughness=1.0, metallic=0.85, drive=True),
        "window": Material(f"{PREFIX}_window", (0.05, 0.05, 0.05), roughness=0.3, emissive=window, emissive_strength=strength),
        "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.009), roughness=0.6),
    }  # fmt: skip
    return plated("drazi_sunhawk", materials, SKIN, ("hull", "hull_panel", "pod", "canopy_frame"), BAND, 0.4, glint=dict(GLINT))


def red() -> Vec3:
    """The prow's and the pod panels' red."""
    return PAINTS.of(RED)


def marks() -> Marks:
    """What is painted over the plating."""
    return Marks(joint=PAINTS.of(shade(0.35)), dirt=PAINTS.of(shade(0.3)), yellow=PAINTS.of(YELLOW), grime=0.24)


__all__ = ["ENAMEL", "GLINT", "LIGHTS", "ROUGHNESS", "SKIN", "drazi_sunhawk", "marks", "red"]
