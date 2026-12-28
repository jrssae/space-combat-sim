"""The Narn defense platform's paint: the Narn stations' plating and shades (``narn_station.py``), with plates for a hull of a hundred meters,
and the colors of its own the show's still gives: warm red sides, a gray deck, and the crescent's red and black panes between pale lines.
Nothing of the still is copied; colors are sRGB."""

from __future__ import annotations

import dataclasses

from ..core.geometry import Material
from . import Style
from .capital import CapitalStyle
from .centauri import _lin
from .narn_station import BLACKENED, SKIN, narn_station, paint
from .patch_skin import Patches

PREFIX = "ndp"
RED, DEEP_RED, STONE, PALE, MACHINE, DARK, BLACK = 0x5E1510, 0x360D0B, 0x767070, 0xA39B98, 0x3A2320, 0x2A2524, 0x100C0D
STEEL, VEIN, RIM, SCRIPT, MISSILE, BAND, LAMP = 0x6A6462, 0x958A85, 0x8C8784, 0x98201A, 0x7E1A12, 0xB4A79C, 0xFFE9DC
BARREL = 0x857F7C
COAT = {"share": 0.0, "roughness": 0.8}
BAND_M = 0.30  # the dark band along the edges
PLATES = dataclasses.replace(SKIN, plate_scale=0.45, patches=(Patches((5.0, 3.0), 0.18, ((0.5, 0.14), (0.3, 0.24))), Patches((2.0, 1.2), 0.14, ((0.6, 0.12), (0.3, 0.20)))), proud=0.05, tile_m=8.0)


def _bare(role: str, color: int, rough: float = 0.55, metal: float = 0.4) -> Material:
    """A paint without plates of its own, for the parts that are drawn as shapes."""
    return Material(f"{PREFIX}_{role}", paint(color), metallic=metal, roughness=rough)


def narn_platform() -> CapitalStyle:
    """The platform's style."""
    fields = {"stone": STONE, "red": RED, "red_dark": DEEP_RED, "joint": DARK, "machine": MACHINE, "post": STONE}
    extra = {
        "slot": _bare("slot", BLACK, 0.8, BLACKENED), "pale": _bare("pale", PALE), "steel": _bare("steel", STEEL, 0.45, 0.7), "spike": _bare("spike", DARK, 0.5, 0.7), "barrel": _bare("barrel", BARREL, 0.55, 0.35),
        "rib": _bare("rib", DARK, 0.45, 0.7), "script": _bare("script", SCRIPT, 0.7, 0.1), "vein": _bare("vein", VEIN, 0.5, 0.5), "rim": _bare("rim", RIM, 0.45, 0.6), "black": _bare("black", BLACK, 0.6, 0.3),
        "missile": _bare("missile", MISSILE, 0.5, 0.2), "band": _bare("band", BAND, 0.6, 0.1),
        "lamp": Material(f"{PREFIX}_lamp", tuple(0.3 * c for c in _lin(LAMP)), emissive=_lin(LAMP), emissive_strength=1.6, roughness=0.5),
    }  # fmt: skip
    made = narn_station("narn_platform", PREFIX, fields, extra)
    style = dataclasses.replace(made.style, extra={**made.style.extra, "crease_band_m": BAND_M, "crease_band_fill_m": 0.15})
    return dataclasses.replace(made, style=style, skin=PLATES)


def gun_style() -> Style:
    """The gun house's paint: the hull's as it reads under its near tile, which the house goes without, and with no edge band."""
    style, mean = narn_platform().style, SKIN.tile.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(c * mean for c in m.albedo)) for k, m in style.materials.items()}
    return dataclasses.replace(style, materials=materials, extra={**style.extra, "crease_band_m": 0.0})


__all__ = ["COAT", "PREFIX", "gun_style", "narn_platform"]
