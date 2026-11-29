"""The Omega's reactor housing (M10-T68, the spec's ``reactor_housing`` region, z 1 240 to 1 425): the housing widening aft to its
flat aft face at z 1 419, the fins along its flanks and its fittings, the reactor section. Frame and numbers as
``parts/ea_omega.py``'s.
"""

from __future__ import annotations

from ..styles import Style
from . import capital as cp
from . import ea_omega as om

REGION = "reactor_housing"


def modules(s: Style) -> list[cp.Module]:
    """The housing's shell (``housing``), the flank fins and the fittings."""
    shells = om.shell_modules(REGION, s, {"housing": [("housing", "", "reactor")],
                                          "housing_fin_r": [("housing_fin_r", "", "reactor"), ("housing_fin_l", "x", "reactor")]})
    return [*shells, *om.fitting_modules(REGION, s, "housing_fittings")]


__all__ = ["modules"]
