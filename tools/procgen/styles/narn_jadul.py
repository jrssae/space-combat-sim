"""The Jadul station's paint: the shared Narn station look (``styles/narn_station.py``) with dark red deck plates in stone frames, pale side
panels and a city of dark, even slate."""

from __future__ import annotations

import functools

from ..core.geometry import Material
from .capital import CapitalStyle
from .narn_station import PALE, STEEL, STONE, narn_station, paint

RED, SLATE = 0x4B2322, 0x3D3C47
PREFIX = "nj"


@functools.lru_cache(maxsize=1)
def narn_jadul() -> CapitalStyle:
    fields = {
        "red": RED, "red_dark": paint(RED, 0.55), "frame": paint(STONE, 1.25), "collar": paint(PALE, 0.70), "dome": paint(STEEL, 0.44), "horn": paint(STONE, 0.22),
        "ledge": paint(RED, 0.7), "slab": paint(SLATE, 0.62), "slab_b": paint(SLATE, 0.53), "tower": paint(STONE, 0.42), "rod": paint(STEEL, 0.9), "rib": paint(STEEL, 0.48),
    }  # fmt: skip
    glass = Material(f"{PREFIX}_glass", (0.010, 0.011, 0.014), metallic=0.0, roughness=0.3)
    return narn_station("narn_jadul", PREFIX, fields, {"glass": glass})


__all__ = ["PREFIX", "RED", "SLATE", "narn_jadul"]
