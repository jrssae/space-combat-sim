"""The Centauri blockade platform's paint: a mauve cap worn brown in blotches, a pale rim, a near black body with violet slits, and warm
windows. The colors are read off the show's stills in the untracked ``references/`` (nothing of them is copied), as sRGB."""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core.geometry import Material
from ..core.markings import Marking
from ..parts.centauri_platform_hull import MAUVE
from ..parts.centauri_platform_solids import RING_M
from ..parts.centauri_primus_marks import mottling
from . import Style
from .capital import CapitalStyle
from .centauri import _lin
from .ea_omega import EDGE_BAND, MOTTLE
from .patch_skin import Patches, PatchSkin, PatchTile

PREFIX = "cbp"
MAUVE_PAINT, BROWN, PALE, GROOVE, BODY, UNDER = 0x6A5E7E, 0x281A20, 0xA79DB4, 0x12173A, 0x0B090D, 0x0A080B
FRAME, ARM, STEEL, MAST = 0xD9D4DC, 0x201D24, 0x5A5562, 0x463D50
VIOLET, WARM, SLIT, PORT = 0x8E7CF0, 0xF4E4E0, 0xF0BCA0, 0xA87C78
ROUGHNESS, METALLIC = 0.82, 0.15
WEAR = (0.12, 0.10, 0.10)  # edge wear, streaks, grime
BAND_M, BAND_SHADE = 0.35, 0.62  # the dark band along the edges: its width and what it leaves of the paint
BLOTCH_M, BLOTCH_COVERS, BLOTCH = 13.0, 0.48, 0.9  # the brown blotches on the mauve: their size, the share they cover, their strength
SKIRT_LOW_M = -0.272 * RING_M  # the cap's underside, below this, is dark and clean
COAT = {"share": 0.10, "roughness": 0.8}
SKIN = PatchSkin(tone=0.08, patches=(Patches((7.0, 4.0), 0.22, ((0.4, 0.10), (0.2, 0.18))),), proud=0.08, proud_cell=(3.0, 2.0), scratches=0.1, sheen=0.05, tile_m=8.0,
                 tile=PatchTile(plates=((0.30, 0.85), (0.14, 0.74)), plate_m=(0.5, 2.4), chip_dark=0.5, target_mean=0.87))  # fmt: skip


def _lifted(srgb: int) -> tuple[float, float, float]:
    """A paint, brightened by what the near tile darkens it."""
    lift = 1.0 / SKIN.tile.mean()
    return tuple(min(1.0, float(c) * lift) for c in _lin(srgb))  # type: ignore[return-value]


def _paint(role: str, srgb: int, paneled: bool = True, rough: float = ROUGHNESS, metal: float = METALLIC) -> Material:
    return Material(f"{PREFIX}_{role}", _lifted(srgb), paneled=paneled, metallic=metal, roughness=rough)


def _light(role: str, srgb: int, strength: float) -> Material:
    c = _lin(srgb)
    return Material(f"{PREFIX}_{role}", tuple(0.25 * v for v in c), emissive=c, emissive_strength=strength, roughness=0.6)


def centauri_platform() -> CapitalStyle:
    """The platform's style."""
    mauve = _paint("mauve", MAUVE_PAINT)
    materials = {
        "mauve": mauve, "hull": mauve, "hull_panel": mauve, "body": _paint("body", BODY), "under": _paint("under", UNDER), "hull_dark": _paint("hull_dark", UNDER), "brown": _paint("brown", BROWN),
        "pale": _paint("pale", PALE), "rim": _paint("rim", PALE, False, 0.5, 0.35), "groove": _paint("groove", GROOVE, False), "frame": _paint("frame", FRAME, False, 0.6), "arm": _paint("arm", ARM, False, 0.55, 0.4),
        "steel": _paint("steel", STEEL, False, 0.45, 0.6), "mast": _paint("mast", MAST), "spike": _paint("spike", UNDER, False, 0.6, 0.4), "barrel": _paint("barrel", ARM, False, 0.45, 0.5),
        "rcs": _paint("rcs", STEEL, False), "stripe": _paint("stripe", BROWN), "hazard": _paint("hazard", PALE), "hazard_dark": _paint("hazard_dark", UNDER),
        **{role: Material(f"{PREFIX}_{role}", _lin(0x050405), metallic=0.8, roughness=1.0) for role in ("bore", "nozzle", "nozzle_throat", "interior")},
        "window": _light("window", WARM, 1.6), "violet": _light("violet", VIOLET, 1.9), "violet_dim": _light("violet_dim", VIOLET, 0.35), "slit": _light("slit", SLIT, 0.9),
        "lamp_warm": _light("lamp_warm", WARM, 0.55), "port_warm": _light("port_warm", PORT, 0.25), "lamp": _light("lamp", 0xC8C0D2, 0.35),
        "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.009)), "canopy_frame": _paint("canopy_frame", UNDER),
    }  # fmt: skip
    wear, streaks, grime = WEAR
    banded = tuple(dict.fromkeys(materials[role].name for role in ("mauve", "body", "brown", "pale", "mast")))
    style = Style(
        name="centauri_platform",
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.05,
        edge_wear=wear,
        streaks=streaks,
        grime=grime,
        extra={"bare_metal": 0.05, "smudge": 0.07, "smudge_scale_m": 0.6, "speckle": 0.0, "streak_length_m": 0.35, "clean_edges": 1.0, **MOTTLE,
               "crease_band_m": BAND_M, "crease_band_shade": BAND_SHADE, "crease_band_rough": 0.08, "crease_band_in_shader": True, "crease_band_fill_m": 0.2, "crease_band_face_m": 1.0e6,
               "crease_band_fill_materials": banded},
    )  # fmt: skip
    return CapitalStyle(style.name, style, SKIN, {"edge_band": {**EDGE_BAND, "shade": BAND_SHADE, "rough": 0.08}, "coat": dict(COAT)})


def gun_style() -> Style:
    """The turning guns' paint: the hull's as it reads under its near tile, which they go without, and with no edge band."""
    style, mean = centauri_platform().style, SKIN.tile.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(c * mean for c in m.albedo)) for k, m in style.materials.items()}
    return dataclasses.replace(style, materials=materials, extra={**style.extra, "crease_band_m": 0.0})


def markings() -> tuple[tuple[str, Marking], ...]:
    """The brown blotches worn into the mauve."""
    soft, mauve, brown = mottling(BLOTCH_M, BLOTCH_COVERS), _lifted(MAUVE_PAINT), _lifted(BROWN)
    worn = tuple(b * BLOTCH + m * (1.0 - BLOTCH) for b, m in zip(brown, mauve, strict=True))

    def on_mauve(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        return soft(p, n) * (p[:, 1] > SKIRT_LOW_M)

    return tuple((name, Marking.paint(name, worn, on_mauve if name == "cap" else soft, placed=True)) for name in MAUVE)


__all__ = ["COAT", "PREFIX", "centauri_platform", "gun_style", "markings"]
