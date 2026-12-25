"""The paints the Drazi ships share: calm gray plating that leans to violet, dull red, and the way their skin wears.

The gray and the reds come from the show's Sunhawk, in the untracked ``references/`` (nothing of it is copied). Each paint is read as a
share of the gray beside it in the same light. The game's key star is warm, so every paint is a little bluer than it reads.
"""

from __future__ import annotations

import dataclasses

from collections.abc import Mapping, Sequence
from typing import Any

from ..core.geometry import Material
from . import Style
from .capital import CapitalStyle
from .centauri import _lin
from .ea_omega import EDGE_BAND, MOTTLE
from .patch_skin import PatchSkin

Vec3 = tuple[float, float, float]
METAL = 0.165  # the linear albedo a share of 1 stands for
STAR: Vec3 = (0.93, 1.0, 1.16)  # what the warm key star asks of a paint to read neutral
GRAY: Vec3 = (0.76, 0.69, 0.92)
RED: Vec3 = (1.0, 0.108, 0.112)
ROUGHNESS, METALLIC = 0.88, 0.40
WEAR = (0.14, 0.10, 0.08)  # edge wear, streaks, grime
COAT = {"share": 0.0, "roughness": 0.8}  # its part of the hulls' clear coat: the usual one makes the plates read as plastic


def shade(share: float) -> Vec3:
    """The hull's gray, lighter or darker."""
    return tuple(share * c for c in GRAY)  # type: ignore[return-value]


@dataclasses.dataclass(frozen=True)
class Paints:
    """Makes one ship's materials: ``prefix`` starts their names, ``skin`` is the plating whose near tile darkens every paint, ``rough`` and
    ``enamel`` how rough the plating and the reds are where a role names nothing else."""

    prefix: str
    skin: PatchSkin
    rough: float = ROUGHNESS
    enamel: float = 0.82

    def of(self, share: Vec3 | float) -> Vec3:
        """A paint by its share of ``METAL``, brightened by what the near tile darkens it."""
        s = (share, share, share) if isinstance(share, float) else share
        return tuple(min(1.0, METAL * a * b / self.skin.tile.mean()) for a, b in zip(s, STAR, strict=True))  # type: ignore[return-value]

    def paint(self, role: str, share: Vec3 | float, rough: float | None = None, metal: float = METALLIC) -> Material:
        return Material(f"{self.prefix}_{role}", self.of(share), paneled=True, metallic=metal, roughness=self.rough if rough is None else rough)

    def red(self, role: str) -> Material:
        return self.paint(role, RED, self.enamel, 0.10)

    def black(self, role: str) -> Material:
        return Material(f"{self.prefix}_{role}", _lin(0x030303), metallic=0.6, roughness=0.9)


def plated(name: str, materials: Mapping[str, Material], skin: PatchSkin, banded: Sequence[str], band: tuple[float, float], fill_m: float, **surface: Any) -> CapitalStyle:
    """A ship's style: its materials by role, worn as every Drazi hull is, with a dark band along the edges of the ``banded`` roles, ``band``
    its width (m) and what it leaves of the paint. ``surface`` is what the game reads of the hull's surface beside the band and the coat."""
    wear, streaks, grime = WEAR
    band_m, band_shade = band
    style = Style(
        name=name,
        materials=dict(materials),
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.03,
        edge_wear=wear,
        streaks=streaks,
        grime=grime,
        extra={"bare_metal": 0.05, "smudge": 0.08, "smudge_scale_m": 0.6, "speckle": 0.0, "streak_length_m": 0.35, "clean_edges": 1.0, **MOTTLE,
               "crease_band_m": band_m, "crease_band_shade": band_shade, "crease_band_rough": 0.08, "crease_band_in_shader": True, "crease_band_fill_m": fill_m, "crease_band_face_m": 1.0e6,
               "crease_band_fill_materials": tuple(materials[role].name for role in banded)},
    )  # fmt: skip
    return CapitalStyle(name, style, skin, {"edge_band": {**EDGE_BAND, "shade": band_shade, "rough": 0.08}, "coat": dict(COAT), **surface})


__all__ = ["COAT", "GRAY", "METAL", "METALLIC", "RED", "ROUGHNESS", "STAR", "WEAR", "Paints", "plated", "shade"]
