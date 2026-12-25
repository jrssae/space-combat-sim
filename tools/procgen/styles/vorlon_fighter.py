"""The Vorlon fighter's look: a plain gray skin, for its shape alone, and the light of its gravity drive. Colors are linear RGB."""

from __future__ import annotations

from ..core.geometry import Material
from . import Style
from .organic import organic_style

GRAY = (0.30, 0.30, 0.30)
DRIVE_GLOW, DRIVE_STRENGTH = (1.0, 0.62, 0.10), 5.0  # the stern slots' yellow at full thrust; at rest the game shows a fifth (`engine_idle_glow`)
ROUGHNESS = 0.5


def _fighter() -> Style:
    base = organic_style("vorlon_fighter", GRAY, GRAY, GRAY, 0.0, ROUGHNESS)
    materials = {
        **base.materials,
        "skin": Material("vf_skin", GRAY, roughness=ROUGHNESS),
        "tendril": Material("vf_tendril", GRAY, roughness=ROUGHNESS),
        "petal": Material("vf_petal", GRAY, roughness=ROUGHNESS),
        "petal_inside": Material("vf_petal_inside", GRAY, roughness=ROUGHNESS),
        "drive": Material("vf_drive", GRAY, roughness=ROUGHNESS, drive=True),
    }
    return Style(**{**base.__dict__, "name": "vorlon_fighter", "materials": materials})


VORLON_FIGHTER = _fighter()

__all__ = ["DRIVE_GLOW", "DRIVE_STRENGTH", "VORLON_FIGHTER"]
