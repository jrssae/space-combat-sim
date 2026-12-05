"""The Omega's spines (M10-T68, the spec's ``spine_fore`` and ``spine_aft`` regions, z 372 to 540 and 896 to 1 240): the
octagonal spine with its flank relief, the red pod grids on its flanks, the gun houses' platforms' feet and the dorsal dome. The
fore spine is one section; the aft one is the magazine (its forward part, to z 1 085) and the aft spine. The red pods are not
guns (the maintainer): their fittings wear the style's ``pod_red``. Frame and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

import numpy as np

from ..styles import Style
from . import capital as cp
from . import ea_omega as om
from .ea_omega_guns import POD_GRIDS, POD_PITCH, POD_COUNT

POD_REACH = (58.0, 70.0, 26.0)  # a red pod's box lies on a flank: |x| from, to, and within this |y| of the axis


def _red_pod(lo: np.ndarray, hi: np.ndarray) -> str:
    """A fitting on a pod grid's footprint wears the pods' red."""
    x, y, z = 0.5 * (lo + hi)
    x0, x1, half_y = POD_REACH
    on_grid = any(z0 - 8.0 <= z <= z0 + POD_PITCH * (POD_COUNT - 1) + 8.0 for _, _, z0 in POD_GRIDS)
    return "pod_red" if on_grid and x0 <= abs(x) <= x1 and abs(y) <= half_y and float(np.max(hi - lo)) < 14.0 else ""


def modules(s: Style) -> list[cp.Module]:
    """Both spines' shells (``spine_fore_core``, ``spine_mid_core`` over the magazine, ``spine_aft_core``) and their fittings."""
    # The fore spine's fore end meets the command block where the launch bay's hall runs through it: left out; the hall runs on
    # to its back wall inside the spine, so its collision is cut out.
    shells = om.shell_modules("spine_fore", s, {"spine_fore_core": [("spine_fore_core", "", "spine_fore")]}, hidden={"spine_fore_core": (om.loft.CAP,)},
                              hall=("spine_fore_core",))
    shells += om.shell_modules("spine_aft", s, {"spine_mid_core": [("spine_mid_core", "", "magazine")],
                                                "spine_aft_core": [("spine_aft_core", "", "spine_aft")]})
    fit = om.fitting_modules("spine_fore", s, "spine_fore_fittings", special=_red_pod)
    fit += om.fitting_modules("spine_aft", s, "spine_aft_fittings", special=_red_pod)
    return [*shells, *fit]


__all__ = ["modules"]
