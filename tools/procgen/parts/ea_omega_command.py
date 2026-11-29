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


def modules(s: Style) -> list[cp.Module]:
    """The command block's shell (the roof, ``command_roof``) and its fittings, the yard among them."""
    # Its back lies on the fore spine's front and the launch bay's hall runs through both: left out. Its front is drawn only
    # round the bow block, which closes the rest. Its collision leaves the hall open.
    (roof,) = om.shell_modules(REGION, s, {"command_block": [("command_roof", "", "bridge")]},
                               hidden={"command_block": (om.loft.CAP, om.loft.CAP_AFT)}, more={"command_block": (_front(), om.loft.CAP)},
                               hall=("command_block",))
    roof = dataclasses.replace(roof, hardpoints=(renegade_x("mark_x_roof", ROOF_X_AT, (0.0, 1.0, 0.0), (0.0, 0.0, -1.0)),))
    return [roof, *om.fitting_modules(REGION, s, "command_fittings")]


__all__ = ["modules"]
