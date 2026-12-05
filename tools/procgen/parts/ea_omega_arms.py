"""The Omega's rotating arms (M10-T68, the spec's ``drum_arm_faces`` and ``drum_arm_sides`` regions): at rest one arm up (the
hangar ``hangar_r``) and one down (``hangar_l``), 54 to 310 m from the axis, each two halves either side of a slot down its
middle, with recessed end faces inside 18 m end frames. One half is measured; its twin and the lower arm are its mirror images.
The end frames are greebles (shots pass through them to the end faces behind), which keeps the hull within its shape budget. Frame and numbers as
``parts/ea_omega.py``'s.
"""

from __future__ import annotations

import dataclasses

from ..styles import Style
from . import capital as cp
from . import ea_omega as om

REGION = "drum_arms"


def _hangar(p) -> str:
    return "hangar_r" if p[1] > 0.0 else "hangar_l"


def modules(s: Style) -> list[cp.Module]:
    """Both arms' halves and their fittings, each in its arm's hangar section."""
    halves = (("up_r", "", "hangar_r"), ("up_l", "x", "hangar_r"), ("low_r", "y", "hangar_l"), ("low_l", "xy", "hangar_l"))
    names = {table: [(f"{prefix}_{half}", mirror, section) for half, mirror, section in halves]
             for table, prefix in (("arm_up_r", "arm"), ("arm_rim_fore_r", "arm_rim_fore"), ("arm_rim_aft_r", "arm_rim_aft"))}
    # The end frames' backs lie on the arm's core's ends, which the frames' recess floors (the end faces' panels) cover; the
    # floors go with the core, whose collision ends on them (the frames are greebles).
    hidden = {"arm_rim_fore_r": (om.loft.CAP_AFT, om.loft.HOLE_END), "arm_rim_aft_r": (om.loft.CAP, om.loft.HOLE_END),
              "arm_up_r": (om.loft.CAP, om.loft.CAP_AFT)}
    adopt = {"arm_up_r": (("arm_rim_fore_r", om.loft.HOLE_END), ("arm_rim_aft_r", om.loft.HOLE_END))}
    shells = om.shell_modules(REGION, s, names, hidden=hidden, adopt=adopt)
    # The cores sampled twice as fine: behind the frames their floors and walls' ends are the only skin near their collision.
    shells = [dataclasses.replace(m, fine=0.5) if m.covered else m for m in shells]
    return [*shells, *om.fitting_modules(REGION, s, "arm_fittings", section_of=_hangar)]


__all__ = ["modules"]
