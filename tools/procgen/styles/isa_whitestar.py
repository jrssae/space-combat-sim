"""The White Star's colors: pale lavender gray veins over purple, a faint sheen that turns from blue through green to violet, dark gun metal
and yellow wing lights.

The colors are read off the show stills in the untracked ``references/`` (nothing of them is copied). Every still is lit in its own color,
so none is taken as seen: within one still the pale paint and the deep paint are compared where the same light falls on both, which leaves
the light out, and the set hangs on the pale paint of the stills whose light is whitest. As sRGB, before the light.
"""

from __future__ import annotations

from dataclasses import dataclass

from ..core.geometry import Material
from ..core.seams import SeamLayout
from ..core.sheen import Sheen, sh_from_lobes
from . import Style
from .capital import CapitalStyle, HexGrid, Vec3
from .centauri import _lin

PREFIX = "white_star"
PALE = 0x7C8096
PAINTS = {
    "violet": 0x6A54A4,  # the ground the fields are laid on
    "purple": 0x4F28A8,  # the fields between the veins
    "pink": 0x805B9A,  # and the strokes in them
    "blue": 0x4840BC,
    "deep": 0x2D1268,
    "vein": 0x9188A7,  # the thin pale lines through the fields
    "shade": 0x443F60,  # soft clouds
    "light": 0xA7A3B1,
    "mech_dark": 0x121317,
    "mech_light": 0x4A4E56,
    "mech_black": 0x030304,
    "gun_dark": 0x2A2E38,  # and on the guns, which are lighter metal than the rest
    "gun_light": 0x676E7E,
}
STRENGTH = {"violet": 0.55, "purple": 0.9, "pink": 0.6, "blue": 0.55, "deep": 0.92, "fray": 0.8, "seam": 0.35, "shade": 0.34, "light": 0.35}
ROUGHNESS, METALLIC = 0.25, 0.5  # smooth, so the back holds one long, hard, white highlight and the paint beside it its color
MECH, GUN = 0x25282D, 0x4B5160
WING_LIGHT, WING_STRENGTH, SPILL_STRENGTH = 0xFFE64A, 1.35, 0.4
WINDOW_LIGHT, WINDOW_STRENGTH = 0xCFDDFF, 0.9
HALL_LIGHT, HALL_STRENGTH = 0xC58CFF, 2.2
SHEEN = Sheen(
    iri_sh=sh_from_lobes((0.10, 0.10, 0.20), (((0.6, 0.5, -0.6), (0.05, 0.16, 0.62), 100.0), ((-0.6, 0.5, 0.6), (0.05, 0.40, 0.30), 95.0), ((0.0, -0.8, 0.3), (0.34, 0.06, 0.62), 110.0))),
    iri_strength=0.24, iri_base=0.02, iri_power=3.0, iri_view=0.6, iri_metal=0.35, coat=1.0,
)  # fmt: skip


@dataclass(frozen=True)
class Scales(HexGrid):
    """The Minbari's hexagons for a look from close by only: they lie in the near tile, which the game's smaller pictures of it average
    away with distance, and not in the hull's own maps."""

    name: str = "hex_grid"
    line_m: float = 0.06
    groove_m: float = 0.014
    tile_m: float = 4.2  # hexagons 0.6 m across their flats
    tile_width: float = 1.0
    tile_soft: float = 0.6

    def hull_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        return SeamLayout.of([])

    def fitting_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        return SeamLayout.of([])


def _paint(role: str, srgb: int, rough: float = ROUGHNESS, metal: float = METALLIC, bare: bool = False, door: bool = False) -> Material:
    """A painted surface; ``bare`` metal is drawn apart from the skin, which alone has the hexagons and the sheen, and so is the shut ``door``."""
    return Material(f"{PREFIX}_{role}", _lin(srgb), paneled=True, metallic=metal, roughness=rough, lamp=bare, door=door)


def _light(role: str, srgb: int, strength: float, lamp: bool = False) -> Material:
    return Material(f"{PREFIX}_{role}", _lin(0x2A2A2E), emissive=_lin(srgb), emissive_strength=strength, roughness=0.5, lamp=lamp)


def wing_light() -> Vec3:
    """The wing lights' color, linear."""
    return _lin(WING_LIGHT)


def paints() -> dict[str, tuple[float, float, float]]:
    """The coats' colors, linear."""
    return {k: _lin(v) for k, v in PAINTS.items()}


def white_star() -> CapitalStyle:
    """The White Star's style."""
    mech = lambda role, srgb: _paint(role, srgb, 0.36, 0.82, bare=True)  # noqa: E731
    # Black metal gives back no light at all, where a black paint still shines a little.
    black = {role: Material(f"{PREFIX}_{role}", _lin(0x040406), metallic=1.0, roughness=1.0) for role in ("bore", "interior", "nozzle_throat")}
    materials = {
        "hull": _paint("hull", PALE), "hull_panel": _paint("hull_panel", PALE), "hull_dark": mech("hull_dark", MECH), "stripe": _paint("stripe", PAINTS["purple"]),
        "hazard": _paint("hazard", PALE), "hazard_dark": mech("hazard_dark", 0x181C27), "barrel": _paint("barrel", GUN, 0.36, 0.5, bare=True), "nozzle": mech("nozzle", 0x24262B), "rcs": mech("rcs", MECH),
        "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.012), metallic=0.4, roughness=0.12), "canopy_frame": _paint("canopy_frame", PALE), **black,
        "lens": Material(f"{PREFIX}_lens", _lin(0x0C1016), metallic=0.5, roughness=0.14), "lining": _paint("lining", 0x2A2540, 0.7, 0.2), "skirt": _paint("skirt", 0x1D1A2C, 0.8, 0.1), "door_edge": _paint("door_edge", PAINTS["deep"], 0.6, 0.3),
        # The shut door: the skin's own paint and the machinery's own metal, on surfaces the game can leave out.
        "door_skin": _paint("door_skin", PALE, door=True), "door_works": _paint("door_works", MECH, 0.36, 0.82, bare=True, door=True), "door_inside": _paint("door_inside", 0x1D1A2C, 0.8, 0.1, door=True),
        "wing_light": _light("wing_light", WING_LIGHT, WING_STRENGTH), "window": _light("window", WINDOW_LIGHT, WINDOW_STRENGTH),
        # The strip round the bay's mouth is a surface of its own, so the game can light it only while the door is open.
        "rim_light": _light("rim_light", WING_LIGHT, WING_STRENGTH, lamp=True),
        "hall": _paint("hall", 0x4A3F66, 0.7, 0.2), "hall_back": _paint("hall_back", 0x40365C, 0.7, 0.2), "hall_rib": _paint("hall_rib", 0x6B6480, 0.45, 0.6), "hall_deck": _paint("hall_deck", 0x5C5B6A, 0.6, 0.3),
        "hall_deck_light": _paint("hall_deck_light", 0x716F80, 0.6, 0.3), "hall_deck_dark": _paint("hall_deck_dark", 0x45445A, 0.6, 0.3), "hall_machine": _paint("hall_machine", 0x24242C, 0.4, 0.7),
        "hall_strut": _paint("hall_strut", 0x3A3A48, 0.4, 0.7), "hall_door": _paint("hall_door", 0x342C50, 0.6, 0.3),
        "hall_lamp": _light("hall_lamp", HALL_LIGHT, HALL_STRENGTH), "hall_lamp_small": _light("hall_lamp_small", HALL_LIGHT, HALL_STRENGTH * 1.3),
    }  # fmt: skip
    style = Style(name="isa_whitestar", materials=materials, panel_size_m=0.5, panel_line_width_m=0.035, panel_tint_jitter=0.0, edge_wear=0.0, streaks=0.0, grime=0.02,
                  extra={"clean_edges": 1.0, "bare_metal": 0.0, "smudge": 0.05, "smudge_scale_m": 3.0, "speckle": 0.02, "streak_length_m": 3.0})  # fmt: skip
    return CapitalStyle(style.name, style, Scales(), {"sheen": SHEEN.to_json()})


__all__ = ["PAINTS", "SHEEN", "STRENGTH", "Scales", "paints", "white_star", "wing_light"]
