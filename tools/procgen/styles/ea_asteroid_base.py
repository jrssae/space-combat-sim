"""The Earth asteroid base's two paint sets over one rock (``assets/ea_asteroid_base.py`` and ``assets/ea_asteroid_colony.py``).

* **military:** Babylon 5's grays without its blue-violet, panels a few tones apart, a satin finish, warm windows and red bay lamps.
  Dark red is an accent alone: a stripe, an edge, a few panels.
* **colony:** the mining transport's paint (``styles/ea_mining_transport.py``): dusty gray-white, a worker's orange, yellow and black
  stripes, chalky and chipped, warm work lights.

The rock's own roles, finish and near tile are the same in both, so its maps are too. Roles beside the fleet's: ``rock``; ``bay_wall``,
``bay_rib``, ``lip`` and ``lock`` in the bays; ``door``, ``slot`` and ``hinge`` the shuttle bay's doors; ``dish``; the lamps ``bay_lamp``
and ``work_lamp``. Where each paint is worn or marked is ``parts/ea_asteroid_base_paint.py``'s.
"""

from __future__ import annotations

import dataclasses
import functools
from dataclasses import dataclass

import numpy as np

from ..core.color import capture_albedo, linear_to_srgb
from ..core.geometry import Material
from ..core.portable_math import hypot
from . import ea_mining_transport as mining
from .capital import CapitalStyle
from .ea_capital import Look, capital_style
from .ea_civilian import lin
from .patch_skin import Patches, PatchSkin, PatchTile, _wrapped_noise

MILITARY, COLONY = "military", "colony"
ROCK = 0x6A6660
DARK_RED = 0x6A3832
WINDOW, BAY_LAMP, WORK_LAMP = 0xFFD68C, 0xFF2818, 0xFFE2B0
# So dim a glow is stored as a gray of 8 in 255, one the game's texture compression keeps; the steps beside it come out green.
HALL_GLOW = 0.0097
MILITARY_PAINT = {"hull": 0x9A9DA2, "hull_panel": 0x6E7178, "hull_dark": 0x434547, "stripe": DARK_RED}
# role: color, metal, roughness
MILITARY_ROLES = {"bay_wall": (0x6B6D72, 0.4, 0.55), "bay_rib": (0x434547, 0.4, 0.6), "lip": (0x949497, 0.42, 0.5), "lock": (0x545660, 0.35, 0.5),
                  "door": (0x8B8D92, 0.35, 0.5), "slot": (0x333438, 0.3, 0.66), "hinge": (0x545660, 0.42, 0.46), "dish": (0xA2A4A8, 0.3, 0.55)}
COLONY_ROLES = {"bay_wall": (0x8E9096, 0.1, 0.8), "bay_rib": (0x54565B, 0.1, 0.8), "lip": (0x868A93, 0.1, 0.85), "lock": (0xC4601E, 0.05, 0.9),
                "door": (0xC0BDB3, 0.05, 0.9), "slot": (0x3A3C40, 0.1, 0.85), "hinge": (0xC4601E, 0.05, 0.85), "dish": (0xC0BDB3, 0.05, 0.9)}
SATIN = PatchTile(alpha=0.5, plates=((0.12, 0.95), (0.04, 0.9)), plate_m=(0.3, 2.0), hairlines=40, hair_dark=0.06, chip_share=0.05, chip_dark=0.4, target_mean=0.94, relief=0.0015)
# The towers are 40 m across, so the plating is finer than a warship's: these are laid at two fifths (``PatchSkin.fitting_layout``).
MILITARY_SKIN = PatchSkin(name="patch_plates", tile_m=12.0, tone=0.09, tile=SATIN, proud=0.16, scratches=0.0, sheen=0.05, patches=(
    Patches((18.0, 11.5), 0.34, ((0.6, 0.12), (0.4, 0.22))), Patches((7.2, 4.8), 0.3, ((0.7, 0.10), (0.3, 0.2))), Patches((2.8, 6.0), 0.16, ((1.0, 0.12),))))


@dataclass(frozen=True)
class RockTile:
    """The rock's near tile: broken stone under dust, with the small craters of a body that has no air. It tiles turned any way, as the
    hulls' tiles do, so nothing in it runs in one direction."""

    name: str = "stone"
    turnable: bool = True
    px: int = 1024
    tile_m: float = 18.0
    darkest: float = 0.55
    relief_m: float = 0.07  # the standard deviation of its height
    craters: tuple[tuple[int, float], ...] = ((5, 1.5), (22, 0.7), (90, 0.32), (320, 0.14))  # how many, and about how wide across half, m

    @functools.cache  # noqa: B019 (one tile)
    def height(self, seed: int) -> np.ndarray:
        """Its height in standard deviations."""
        rng = np.random.default_rng(seed)
        hills, edges, grain = (_even_noise(self.px, slope, low, rng) for slope, low in ((3.6, 2.0), (3.1, 5.0), (1.5, 60.0)))
        height = 0.75 * hills - 0.65 * np.abs(edges) + 0.03 * grain  # stone breaks along edges
        for count, radius_m in self.craters:
            for x, y, size in zip(*(rng.random((2, count)) * self.px), rng.uniform(0.6, 1.4, count), strict=True):
                _dig(height, x, y, size * radius_m * self.px / self.tile_m, 2.6 * (radius_m / 1.5) ** 0.75)
        return (height - height.mean()) / height.std()

    def _factor(self, height: np.ndarray) -> np.ndarray:
        """Its light: dust lies pale on what stands out, hollows are darker."""
        broad = height - _even_blur(height, 14.0)
        return np.clip(0.82 + 0.05 * height + 0.16 * broad, self.darkest, 1.0)

    def mean(self, seed: int = 42) -> float:
        return float(self._factor(self.height(seed)).mean())

    def maps(self, seed: int) -> dict[str, np.ndarray]:
        height = self.height(seed)
        texel = self.tile_m / self.px
        rgb = np.clip(linear_to_srgb(self._factor(height)), 0.0, 1.0)
        rise = self.relief_m * height
        across, down = ((np.roll(rise, -1, axis=a) - np.roll(rise, 1, axis=a)) / (2.0 * texel) for a in (1, 0))
        normal = np.stack([-across, down, np.ones_like(rise)], axis=-1)
        normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
        to8 = lambda x: np.clip(np.rint(x * 255.0), 0, 255).astype(np.uint8)  # noqa: E731
        return {"albedo": to8(np.concatenate([np.repeat(rgb[..., None], 3, axis=-1), np.ones((*rise.shape, 1))], axis=-1)), "normal": to8(0.5 * normal + 0.5)}


def _waves(px: int) -> np.ndarray:
    """How many waves across a tile each part of its spectrum has."""
    return hypot(np.fft.fftfreq(px)[:, None], np.fft.rfftfreq(px)[None, :]) * px


def _even_noise(px: int, slope: float, low: float, rng: np.random.Generator) -> np.ndarray:
    """Noise that tiles and has no direction, of ``low`` waves across the tile and more, each finer one weaker by ``slope``."""
    k = _waves(px)
    share = np.where(k >= low, np.maximum(k, 1.0) ** (-0.5 * slope), 0.0) * (k <= 0.5 * px)
    out = np.fft.irfft2(np.fft.rfft2(rng.standard_normal((px, px))) * share, s=(px, px))
    return out / out.std()


def _even_blur(values: np.ndarray, waves: float) -> np.ndarray:
    return np.fft.irfft2(np.fft.rfft2(values) * np.exp(-0.5 * (_waves(len(values)) / waves) ** 2), s=values.shape)


def _dig(height: np.ndarray, x: float, y: float, radius: float, depth: float) -> None:
    """A crater in ``height``: a bowl with a raised rim that runs out round it, across the tile's edges too."""
    reach = int(np.ceil(1.8 * radius))
    rows, cols = np.arange(int(y) - reach, int(y) + reach + 1), np.arange(int(x) - reach, int(x) + reach + 1)
    r = hypot(rows[:, None] - y, cols[None, :] - x) / max(radius, 1.0)
    bowl = np.where(r < 1.0, 1.25 * r**2 - 1.0, 0.25 * np.clip((1.8 - r) / 0.8, 0.0, 1.0) ** 2)
    height[np.ix_(rows % len(height), cols % len(height))] += depth * bowl


ROCK_TILE = RockTile()


def ea_asteroid_base(form: str) -> CapitalStyle:
    """The base's style: ``military`` or ``colony``."""
    if form not in (MILITARY, COLONY):
        raise ValueError(f"the asteroid base has no paint set {form!r}")
    military = form == MILITARY
    prefix = "eab" if military else "eac"
    if military:
        look = Look("base", "station gray, dark red accents", MILITARY_PAINT, plate_tone=MILITARY_SKIN.tone, plate_grime=0.03, metallic=0.35, edge_wear=0.12, streaks=0.0, grime=0.05)
        style = capital_style(look, "ea_asteroid_base", prefix, MILITARY_SKIN)
        surface, roles, tile = {"coat": {"share": 0.2, "roughness": 0.7}}, MILITARY_ROLES, SATIN
    else:
        style = mining.ea_mining_transport()
        surface, roles, tile = dict(style.surface), COLONY_ROLES, mining.TILE
    lift = 1.0 / tile.mean() if hasattr(tile, "mean") else 1.0
    painted = lambda color: tuple(min(1.0, lift * float(c)) for c in capture_albedo(color))  # noqa: E731
    materials = dict(style.style.materials)
    if military:
        materials |= {role: dataclasses.replace(materials[role], albedo=painted(color), roughness=rough) for (role, color), rough in zip(MILITARY_PAINT.items(), (0.5, 0.56, 0.62, 0.55), strict=True)}
    materials |= {role: Material(f"{prefix}_{role}", painted(color), paneled=True, metallic=metal, roughness=rough) for role, (color, metal, rough) in roles.items()}
    rock = tuple(float(c) / ROCK_TILE.mean() for c in capture_albedo(ROCK))
    materials["rock"] = Material("asteroid_rock", rock, paneled=True, metallic=0.0, roughness=0.95, smooth=True)
    materials["window"] = Material(f"{prefix}_window", capture_albedo(0x2A2824), emissive=lin(WINDOW), emissive_strength=1.4)
    if military:  # the guns' own, as on the Omega
        materials["casing"] = dataclasses.replace(materials["hull_panel"], name="eab_casing", paneled=False)
        materials["casing_dark"] = dataclasses.replace(materials["hull_dark"], name="eab_casing_dark", paneled=False)
    bay = BAY_LAMP if military else WORK_LAMP
    materials["bay_lamp"] = Material(f"{prefix}_bay_lamp", capture_albedo(0x7A2A24 if military else 0xE8E4DA), emissive=lin(bay), emissive_strength=3.0)
    materials["work_lamp"] = Material(f"{prefix}_work_lamp", capture_albedo(0xE8E4DA), emissive=lin(WORK_LAMP), emissive_strength=2.4)
    # The rig lights few lamps at a time, so the halls' walls have a little light of their own.
    for hall in ("bay_hall", "shuttle_hall"):
        materials[hall] = dataclasses.replace(materials["bay_wall"], name=f"{prefix}_{hall}", emissive=(1.0, 1.0, 1.0), emissive_strength=HALL_GLOW)
    # What the bake adds everywhere is the same in both forms, or the rock's maps would differ.
    extra = {**style.style.extra, "speckle": 0.05, "smudge": 0.1, "smudge_scale_m": 0.6, "streak_length_m": 0.35, "bare_metal": 0.2 if military else mining.CHIPPED}
    made = dataclasses.replace(style.style, name=f"ea_asteroid_{form}", materials=materials, streaks=0.0, extra=extra)
    skin = style.skin if not military else MILITARY_SKIN
    return CapitalStyle(f"ea_asteroid_{form}", made, skin, surface)


__all__ = ["COLONY", "DARK_RED", "MILITARY", "ROCK", "ROCK_TILE", "WINDOW", "RockTile", "ea_asteroid_base"]
