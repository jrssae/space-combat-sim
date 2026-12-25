"""The Narn G'Quan's paint: bare gray plating round fields of dull red with dark brown zigzags edged in tan, a green band amidships, near-black
trenches with bright steel machinery in them. The engines are dark: the game lights them under thrust.

The colors come from the show's stills in the untracked ``references/`` (nothing of them is copied). A still shows paint times light, so each
paint is read as a share of the bare metal beside it that faces the same way: in both stills that gives the red about (1.0, 0.21, 0.17) of the
metal, the dark (0.26, 0.24, 0.20) to (0.40, 0.37, 0.27), the tan (1.9, 1.45, 1.3) and the green (0.17, 0.37, 0.23). The bare metal is neutral in both; how
light it is, is set so the game shows it as bright as the stills do. The game's key star is warm, so every paint is a little bluer than it
reads.
"""

from __future__ import annotations

from ..core.geometry import Material
from ..parts.narn_gquan_marks import Lights, Trims
from . import Style
from .capital import CapitalStyle
from .centauri import _lin
from .ea_omega import EDGE_BAND, MOTTLE
from .patch_skin import Patches, PatchSkin, PatchTile

PREFIX = "ngq"
Vec3 = tuple[float, float, float]

SKIN = PatchSkin(tone=0.13, patches=(Patches((24.0, 13.0), 0.18, ((0.5, 0.16), (0.3, 0.30))), Patches((9.0, 5.0), 0.14, ((0.6, 0.14), (0.3, 0.26)))), proud=0.10, scratches=0.1, sheen=0.05,
                 tile_m=16.0, tile=PatchTile(plates=((0.28, 0.88), (0.13, 0.76)), plate_m=(0.35, 2.2), chip_dark=0.6, target_mean=0.86))  # fmt: skip
METAL = 0.165  # the bare metal's linear albedo
STAR: Vec3 = (0.93, 1.0, 1.16)  # what the warm key star asks of a paint to read neutral
RED, DARK, GREEN, TAN = (0.98, 0.165, 0.125), (0.215, 0.21, 0.165), (0.17, 0.42, 0.25), (1.90, 1.45, 1.20)  # shares of the bare metal
ROUGHNESS, METALLIC = 0.90, 0.50  # half metal: a plain paint throws back 4 % of the light uncolored, which grays the reds and the blacks
BLACKENED = 0.92  # how metallic the near-black parts are
WEAR = (0.16, 0.12, 0.08)  # edge wear, streaks, grime
BAND_M, BAND_SHADE = 1.2, 0.6  # the dark band along the edges: its width and what it leaves of the paint
COAT = {"share": 0.0, "roughness": 0.8}  # its part of the hulls' clear coat: the usual one makes the plates read as plastic

LIGHTS = Lights(
    window=(_lin(0xF2F6FF), 2.2), window_glow=0.09, amber=(_lin(0xE0701A), 0.5), bay=(_lin(0xFFE0C0), 0.10),
    red_lamp=(tuple(0.8 * c for c in _lin(0xFF2412)), 6.5), red_core=(_lin(0xFFB0A0), 1.8), pod_lamp=(_lin(0xF2F6FF), 1.5),
)  # fmt: skip


def _paint_of(share: Vec3 | float) -> Vec3:
    """A paint by its share of the bare metal, brightened by what the near tile darkens it."""
    s = (share, share, share) if isinstance(share, float) else share
    return tuple(min(1.0, METAL * a * b / SKIN.tile.mean()) for a, b in zip(s, STAR, strict=True))  # type: ignore[return-value]


def _paint(role: str, share: Vec3 | float, rough: float = ROUGHNESS, metal: float = METALLIC, paneled: bool = True) -> Material:
    return Material(f"{PREFIX}_{role}", _paint_of(share), paneled=paneled, metallic=metal, roughness=rough)


def _lamp(role: str, color: Vec3, strength: float) -> Material:
    return Material(f"{PREFIX}_{role}", tuple(0.3 * c for c in color), emissive=color, emissive_strength=strength, roughness=0.6)


def narn_gquan() -> CapitalStyle:
    """The G'Quan's style."""
    black = lambda role: Material(f"{PREFIX}_{role}", _lin(0x030303), metallic=0.6, roughness=0.9)  # noqa: E731
    materials = {
        "hull": _paint("hull", (1.12, 1.19, 1.22)), "hull_panel": _paint("hull_panel", 0.8), "hull_dark": _paint("hull_dark", 0.18, metal=BLACKENED), "trench": _paint("trench", 0.06, metal=BLACKENED),
        "pod": _paint("pod", 0.85), "house": _paint("house", (1.75, 1.60, 1.30)), "machine": _paint("machine", 0.12, 0.55, BLACKENED), "tube": _paint("tube", 0.11, 0.55, 0.50), "cell": _paint("cell", 0.42, 0.6, 0.4),
        "steel": _paint("steel", 3.0, 0.42, 0.85), "steel_bright": _paint("steel_bright", 4.8, 0.40, 0.85), "red": _paint("red", (2.2, 0.27, 0.16)), "step": _paint("step", 1.9, metal=0.1),
        "red_tail": _paint("red_tail", (1.15, 0.17, 0.12)),
        "cap": _paint("cap", (3.0, 0.36, 0.10), 0.38, 0.50), "red_trim": _paint("red_trim", (5.4, 0.54, 0.18), 0.60, 0.15), "barrel": _paint("barrel", 0.9, 0.5, 0.6), "rcs": _paint("rcs", 0.6),
        "stripe": _paint("stripe", RED), "hazard": _paint("hazard", TAN), "hazard_dark": _paint("hazard_dark", DARK),
        "nozzle_throat": _paint("nozzle_throat", (0.92, 0.92, 1.0), 0.55, 0.45),
        "bay_wall": _paint("bay_wall", 0.80, 0.8, 0.1), "bay_frame": _paint("bay_frame", 0.13, 0.7, 0.3), "bay_door": _paint("bay_door", (0.8, 0.12, 0.09), 0.7, 0.2),
        "bay_lamp": _lamp("bay_lamp", _lin(0xFFE9CC), 1.5), "bay_window": _lamp("bay_window", _lin(0xFFD9A0), 0.9),
        "lamp_white": _lamp("lamp_white", _lin(0xFFF4DC), 0.52), "window": _lamp("window", *LIGHTS.window), "lens": _lamp("lens", _lin(0xC03A14), 0.10),
        **{role: black(role) for role in ("nozzle", "bore", "interior")},
        "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.009)), "canopy_frame": _paint("canopy_frame", 0.2),
    }  # fmt: skip
    wear, streaks, grime = WEAR
    banded = tuple(materials[role].name for role in ("hull", "hull_panel", "pod", "house", "red", "red_tail"))
    style = Style(
        name="narn_gquan",
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.05,
        edge_wear=wear,
        streaks=streaks,
        grime=grime,
        extra={"bare_metal": 0.05, "smudge": 0.08, "smudge_scale_m": 0.6, "speckle": 0.0, "streak_length_m": 0.35, "clean_edges": 1.0, **MOTTLE, "mottle": 0.14,
               "crease_band_m": BAND_M, "crease_band_shade": BAND_SHADE, "crease_band_rough": 0.08, "crease_band_in_shader": True, "crease_band_fill_m": 0.6, "crease_band_face_m": 1.0e6,
               "crease_band_fill_materials": banded},
    )  # fmt: skip
    return CapitalStyle(style.name, style, SKIN, {"edge_band": {**EDGE_BAND, "shade": BAND_SHADE, "rough": 0.08}, "coat": dict(COAT)})


def trims() -> Trims:
    """What is painted over the bare metal."""
    return Trims(_paint_of(RED), _paint_of(DARK), _paint_of(GREEN), _paint_of(TAN), _paint_of(0.10), _paint_of(0.09), _paint_of((1.9, 1.2, 0.35)), 0.42, 0.35, 0.42, _paint_of((2.9, 0.31, 0.10)), _paint_of(0.03), _paint_of((3.0, 0.42, 0.07)))


__all__ = ["COAT", "LIGHTS", "METAL", "SKIN", "narn_gquan", "trims"]
