"""The Omega's spines (M10-T68, the spec's ``spine_fore`` and ``spine_aft`` regions, z 372 to 540 and 896 to 1 240): the
octagonal spine with its flank relief, the launch cells on its flanks (a round red cap on a grey block each), the gun houses' platforms' feet and the dorsal dome. The
fore spine is one section; the aft one is the magazine (its forward part, to z 1 085) and the aft spine. The red pods are not
guns: only their caps wear the style's ``pod_red``. Frame and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

import numpy as np

from ..styles import Style
from . import capital as cp
from . import ea_omega as om
from . import ea_omega_gunworks as gw
from . import ea_omega_loft as loft
from .ea_omega_guns import POD_GRIDS, POD_PITCH, POD_COUNT

CAP_SIDES = 10  # a launch cell's round cap; its back, against the block, is left out
POD_REACH = (58.0, 70.0, 26.0)  # a red pod's box lies on a flank: |x| from, to, and within this |y| of the axis


def _is_cell(lo: np.ndarray, hi: np.ndarray) -> bool:
    """A fitting on a pod grid's footprint: a launch cell's block or its cap."""
    x, y, z = 0.5 * (lo + hi)
    x0, x1, half_y = POD_REACH
    on_grid = any(z0 - 8.0 <= z <= z0 + POD_PITCH * (POD_COUNT - 1) + 8.0 for _, _, z0 in POD_GRIDS)
    return bool(on_grid and x0 <= abs(x) <= x1 and abs(y) <= half_y and float(np.max(hi - lo)) < 14.0)


def _cell_paint(lo: np.ndarray, hi: np.ndarray) -> str:
    """The block round a launch cell's cap wears the hull's grey (without the edge band, which would paint one this small dark)."""
    return "casing" if _is_cell(lo, hi) else ""


def _fittings(region: str, s: Style) -> list[cp.Module]:
    """A spine's fittings, the launch cells' caps drawn round and red instead of as the table's six-sided discs."""
    pieces, caps = [], {}
    for p in loft.region(region)["pieces"]:
        lo, hi = np.asarray(p[0:3], dtype=float), np.asarray(p[3:6], dtype=float)
        if p[6] and _is_cell(lo, hi):
            x, y, z = 0.5 * (lo + hi)
            r, out = 0.5 * float(hi[1] - lo[1]), 1.0 if x > 0.0 else -1.0
            face, back = (hi[0], lo[0]) if out > 0.0 else (lo[0], hi[0])
            ring = ((back, r, "pod_red"), (face - 0.8 * out, r, "pod_red"), (face, r - 0.8, "pod_red"), (face, 0.0, "pod_red"))
            caps.setdefault(om.section_at(np.array([x, y, z])), []).extend(gw.turned((0.0, y, z), "x", ring if out > 0.0 else ring[::-1], CAP_SIDES))
        else:
            pieces.append(p)
    out = om.fitting_list(f"{region}_fittings", pieces, s, special=_cell_paint, shaped=om.shaped_fittings(region))
    for section, drawn in caps.items():
        mesh = gw.mesh(drawn, s)
        part = cp.Part(f"{region}_cell_caps_{section}", mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
        out.append(cp.Module(part, (), (), None, cp.LONE, 1.0, section, cp.SKIN_FITTING, False))
    return out


def modules(s: Style) -> list[cp.Module]:
    """Both spines' shells (``spine_fore_core``, ``spine_mid_core`` over the magazine, ``spine_aft_core``) and their fittings."""
    # The fore spine's fore end meets the command block where the launch bay's hall runs through it: left out; the hall runs on
    # to its back wall inside the spine, so its collision is cut out.
    shells = om.shell_modules("spine_fore", s, {"spine_fore_core": [("spine_fore_core", "", "spine_fore")]}, hidden={"spine_fore_core": (om.loft.CAP,)},
                              hall=("spine_fore_core",))
    shells += om.shell_modules("spine_aft", s, {"spine_mid_core": [("spine_mid_core", "", "magazine")],
                                                "spine_aft_core": [("spine_aft_core", "", "spine_aft")]})
    return [*shells, *_fittings("spine_fore", s), *_fittings("spine_aft", s)]


__all__ = ["modules"]
