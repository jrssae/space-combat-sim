"""The Narn Jastat station's paint, on the Narn stations' shared style (``styles/narn_station.py``): bare stone round fields of blue, teal
and violet, a hub toward blue, and machinery painted as the G'Quan's core (``styles/narn_gquan.py``), lit red from inside.

The fields' colors were read from a show still in the untracked ``references/`` by their ratio to the stone beside them, then taken a little
darker, since on the whole station they read lighter than in the still.
"""

from __future__ import annotations

from ..core.geometry import Material
from ..parts.narn_jastat_marks import Lights, Trims
from . import narn_station as station
from .capital import CapitalStyle
from .centauri import _lin
from .narn_gquan import BLACKENED, METAL

PREFIX = "njs"
BLUE, TEAL, VIOLET, HUB = 0x364A66, 0x2B4A52, 0x4E4660, 0x4E5A6E
FIELD_SHARE, STONE_SHARE = 0.72, 0.82  # darker than read

LIGHTS = Lights(red=((1.0, 0.035, 0.015), 0.6), neck=(_lin(0xFFC890), 0.16))


def _core(role: str, share: float, rough: float, metal: float) -> Material:
    """A paint of the G'Quan's machinery, by its share of that ship's bare metal."""
    return Material(f"{PREFIX}_{role}", station.paint((METAL, METAL, METAL), share), paneled=True, metallic=metal, roughness=rough)


def _coat(role: str, color: int, share: float, rough: float = station.ROUGHNESS, metal: float = station.METALLIC) -> Material:
    return Material(f"{PREFIX}_{role}", station.paint(color, share), paneled=True, metallic=metal, roughness=rough)


def narn_jastat() -> CapitalStyle:
    """The Jastat's style."""
    extra = {
        "hull": _coat("hull", station.STONE, STONE_SHARE), "hull_panel": _coat("hull_panel", station.PALE, 0.62), "pale": _coat("pale", station.PALE, 0.85),
        "ring_wall": _coat("ring_wall", HUB, 0.35), "fin": _coat("fin", station.STEEL, 0.9, 0.55, 0.7),
        "machine": _core("machine", 0.12, 0.55, BLACKENED), "trench": _core("trench", 0.06, 0.9, BLACKENED), "tube": _core("tube", 0.17, 0.5, 0.5),
        "core_steel": _core("core_steel", 3.0, 0.42, 0.85), "steel_bright": _core("steel_bright", 4.8, 0.40, 0.85), "tank": _core("tank", 1.5, 0.45, 0.7),
        "lamp_red": Material(f"{PREFIX}_lamp_red", (0.3, 0.01, 0.005), emissive=(1.0, 0.025, 0.012), emissive_strength=2.6, roughness=0.6),
        "fitting": _core("fitting", 0.5, 0.6, 0.7), "bore_lip": _core("bore_lip", 0.5, 0.6, 0.7),
    }  # fmt: skip
    return station.narn_station("narn_jastat", PREFIX, {"ring": HUB}, extra)


def trims() -> Trims:
    """What is painted over the stone."""
    share = FIELD_SHARE
    return Trims(station.paint(BLUE, share), station.paint(TEAL, share), station.paint(VIOLET, share), station.paint(station.PALE, 0.8), station.paint(station.BLACK), station.paint(0x1C1A18))


__all__ = ["LIGHTS", "narn_jastat", "trims"]
