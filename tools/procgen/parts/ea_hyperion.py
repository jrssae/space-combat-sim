"""The Hyperion-class heavy cruiser's structure: every part of the hull, by where it stands.

Bow to stern: ``ea_hyperion_fore`` (the nose with its antenna array, the wedge, the raised deck, the keel pod with the chin array and the stubby side
wings), ``ea_hyperion_tower`` (the command tower, its fin with the lit windows, the docking port, the crown and the gun drums under it),
``ea_hyperion_aft`` (the spine and its truss, the hangar bump with the Starfury bays, the reactor module, the tanks and the engine block),
``ea_hyperion_guns`` and ``ea_hyperion_marks``. The sizes, and which picture or model each comes from, are in ``ea_hyperion_dims``.

Every function returns modules already named for their damage section and side; ``assets/ea_hyperion.py`` stands the guns on them.
"""

from __future__ import annotations

from ..styles import Style
from . import capital as cp
from .ea_hyperion_aft import aft_spine, engines, module, tanks, truss
from .ea_hyperion_dims import LENGTH_M
from .ea_hyperion_fore import deck, fore_hull, keel, side_wings
from .ea_hyperion_marks import FLOODS, Flood, flood_pools, lights, marks_on
from .ea_hyperion_tower import tower


def structure(s: Style) -> list[cp.Module]:
    """The hull without its guns: the centre parts and the starboard one of each pair."""
    parts = [*fore_hull(s), *deck(s), *keel(s), *side_wings(s), *tower(s), *truss(s), *module(s), *aft_spine(s), *tanks(s), *engines(s)]
    return [*marks_on(parts), *lights(s)]


__all__ = ["FLOODS", "Flood", "LENGTH_M", "flood_pools", "structure"]
