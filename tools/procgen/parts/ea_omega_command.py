"""The Omega's command block (M10-T68, the spec's ``command_block`` region, z 260 to 372): the block behind the shields with its
roof deck and the yard across the bow (x +-136 at z 320 to 340). The roof wears the renegades' X (M10-T02). Frame
and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

import dataclasses

import numpy as np

from ..styles import Style
from . import capital as cp
from . import ea_omega as om
from .ea_omega_bow import renegade_x
from .ea_omega_marks import EMBLEM_AT, EMBLEM_HEIGHT_M, EMBLEM_WIDTH_M, PLATE_X

REGION = "command_block"
ROOF_X_AT = (0.0, om.ROOF_TOP, 310.0)


def _front() -> np.ndarray:
    """The command block's front face round the bow block's back (the bay's hall runs on through)."""
    block = next(t for t in om.loft.region(REGION)["shells"] if t["name"] == "command_block")
    bow = next(t for t in om.loft.region("bow_face")["shells"] if t["name"] == "bow_block")
    tris, tags = om.loft.shell_parts(block)
    front = tris[tags == om.loft.CAP].reshape(-1, 3)
    theirs, their_tags = om.loft.shell_parts(bow)
    back = theirs[their_tags == om.loft.CAP_AFT].reshape(-1, 3)
    return om.loft.ring_face(front, back, float(front[:, 2].min()), facing_aft=False)


def _emblem_backing(lo: np.ndarray, hi: np.ndarray) -> bool:
    """The raised plate behind the Earth Alliance emblem on either vertical shield panel and what stands on it, which the show
    leaves off (the maintainer, 2026-11-29, Q109): a fitting within the emblem's own rectangle on the panel's face. The emblem is
    painted flush on the plating."""
    half = np.array([3.0, 0.5 * EMBLEM_HEIGHT_M + 1.5, 0.5 * EMBLEM_WIDTH_M + 0.6])  # the backing is a little taller than the emblem
    centre = np.array([PLATE_X - 1.0, *EMBLEM_AT])
    return any(bool(np.all(lo >= c - half) and np.all(hi <= c + half)) for c in (centre, centre * np.array([-1.0, 1.0, 1.0])))


def _fittings(s: Style) -> list[cp.Module]:
    """The region's measured fittings less the emblem's backing."""
    pieces = [p for p in om.loft.region(REGION)["pieces"] if not _emblem_backing(np.asarray(p[0:3]), np.asarray(p[3:6]))]
    shaped = []
    for t in om.shaped_fittings(REGION):
        corners = om.loft.shell_triangles(t).reshape(-1, 3)
        if not _emblem_backing(corners.min(0), corners.max(0)):
            shaped.append(t)
    return om.fitting_list("command_fittings", pieces, s, shaped=shaped)


def modules(s: Style) -> list[cp.Module]:
    """The command block's shell (the roof, ``command_roof``) and its fittings, the yard among them."""
    # Its back lies on the fore spine's front and the launch bay's hall runs through both: left out. Its front is drawn only
    # round the bow block, which closes the rest. Its collision leaves the hall open.
    (roof,) = om.shell_modules(REGION, s, {"command_block": [("command_roof", "", "bridge")]},
                               hidden={"command_block": (om.loft.CAP, om.loft.CAP_AFT)}, more={"command_block": (_front(), om.loft.CAP)},
                               hall=("command_block",))
    roof = dataclasses.replace(roof, hardpoints=(renegade_x("mark_x_roof", ROOF_X_AT, (0.0, 1.0, 0.0), (0.0, 0.0, -1.0)),))
    return [roof, *_fittings(s)]


__all__ = ["modules"]
