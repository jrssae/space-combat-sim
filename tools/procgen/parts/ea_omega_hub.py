"""The Omega's rotating hub (M10-T68, the spec's ``drum_hub`` region, z 562 to 876, |x| and |y| under 92 m): the hub's drum, its
core block, the long bars down its four chamfers and its fittings. Built at rest (the arms up and down, the spec's pose) in the
section ``drum_hub``; ``assets/ea_omega.py`` turns the whole rotating section. Frame and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

from ..styles import Style
from . import capital as cp
from . import ea_omega as om

REGION = "drum_hub"
SECTION = "drum_hub"
FOUR = (("", "1"), ("x", "2"), ("y", "3"), ("xy", "4"))  # a chamfer bar and its copies on the other three chamfers


def modules(s: Style) -> list[cp.Module]:
    """The hub's shells and fittings, all in the hub's section."""
    names = {"hub": [("hub", "", SECTION)], "hub_core": [("hub_core", "", SECTION)]}
    for bar in ("hub_bar_a_1", "hub_bar_a_2", "hub_bar_b", "hub_bar_c"):
        names[bar] = [(f"{bar}_{k}", mirror, SECTION) for mirror, k in FOUR]
    shells = om.shell_modules(REGION, s, names)
    return [*shells, *om.fitting_modules(REGION, s, "hub_fittings", section_of=lambda _: SECTION)]


__all__ = ["modules"]
