"""The Omega's collars (M10-T68, the spec's ``collar_fore`` and ``collar_aft`` regions): the two rings either side of the rotating
section, on the fixed hull (the fore one with the fore spine, the aft one with the magazine). The measured fittings that stand on
the rotating section's fore face (its arms' lattice) belong to the drum and turn with it (:func:`drum_modules`). Frame and
numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

from ..styles import Style
from . import capital as cp
from . import ea_omega as om

REGION = "collars"
DRUM_SECTIONS = ("hangar_r", "hangar_l")


def _section(p) -> str:
    """A fitting inside the drum's span is its arm's lattice, in that arm's hangar; any other is the fixed hull's."""
    if om.DRUM_Z[0] < p[2] < om.DRUM_Z[1]:
        return "hangar_r" if p[1] > 0.0 else "hangar_l"
    return om.section_at(p)


def _fittings(s: Style) -> list[cp.Module]:
    return om.fitting_modules(REGION, s, "collar_fittings", section_of=_section)


def modules(s: Style) -> list[cp.Module]:
    """The two collars' shells and their fittings on the fixed hull."""
    shells = om.shell_modules(REGION, s, {"collar_fore": [("collar_fore", "", "spine_fore")], "collar_aft": [("collar_aft", "", "magazine")]})
    return [*shells, *(m for m in _fittings(s) if m.section not in DRUM_SECTIONS)]


def drum_modules(s: Style) -> list[cp.Module]:
    """The fittings on the drum's fore face: its arms' lattice, built at rest with the arms."""
    return [m for m in _fittings(s) if m.section in DRUM_SECTIONS]


__all__ = ["drum_modules", "modules"]
