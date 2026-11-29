"""The Omega's collars (M10-T68, the spec's ``collar_fore`` and ``collar_aft`` regions): the two rings either side of the rotating
section, on the fixed hull (the fore one with the fore spine, the aft one with the magazine). Frame and numbers as
``parts/ea_omega.py``'s.
"""

from __future__ import annotations

from ..styles import Style
from . import capital as cp
from . import ea_omega as om

REGION = "collars"


def modules(s: Style) -> list[cp.Module]:
    """The two collars' shells and their fittings."""
    shells = om.shell_modules(REGION, s, {"collar_fore": [("collar_fore", "", "spine_fore")], "collar_aft": [("collar_aft", "", "magazine")]})
    return [*shells, *om.fitting_modules(REGION, s, "collar_fittings")]


__all__ = ["modules"]
