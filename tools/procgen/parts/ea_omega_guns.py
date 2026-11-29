"""The Omega's gun houses (M10-T68, the spec's ``gun_houses`` region): twelve in three rings of four at z 424, 1 016 and 1 139,
each a house on a platform over a spine's corner. The houses' fittings are the measured ones; the pulse turrets that stand on
them (``assets/ea_omega.py``, unchanged until the maintainer settles the weapons) wear :func:`gun_house`. Also the numbers the
weapon mounts take their places from: the red pod grids (missiles and interceptors on them) and the greeble wrapper.
Frame and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

import numpy as np

from ..core.geometry import Mesh
from ..styles import Style
from . import capital as cp
from . import capital_solids as cs
from . import ea_omega as om
from .capital_hull import HullRoles

REGION = "gun_houses"
# The red pod grids on the spines' flanks (two rows a flank, six to a grid): a pod's radius, how far out it stands, its base,
# its rows' height, the pitch along a grid and the count; each grid's name, section and first pod's z (the Agamemnon's).
POD_R, POD_OUT, POD_BASE, POD_ROW_Y, POD_PITCH, POD_COUNT = 4.7, 65.2, (62.3, 13.0), 9.0, 14.12, 6
POD_GRIDS = (("pods_fore_r", "spine_fore", 381.8), ("pods_mid_r", "magazine", 985.8), ("pods_aft_r", "spine_aft", 1108.4))
GUN_HOUSE = (13.5, (3.0, 17.0), (-16.0, 2.0))  # the house's half width, its height from and to, and its square front's z from and to


def greeble(name: str, meshes: list[Mesh], section: str, side: str = cp.CENTRE) -> cp.Module:
    """``meshes`` as one greeble part in ``section``: drawn and painted, shots pass through it."""
    mesh = Mesh.concatenate(meshes)
    part = cp.Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return cp.Module(part, (), (), None, side, 1.0, section, cp.SKIN_FITTING, False)


def _cyl(a: tuple[float, float, float], b: tuple[float, float, float], r: float, s: Style, role: str = "hull_dark", sides: int = 8) -> Mesh:
    length = float(np.linalg.norm(np.subtract(b, a)))
    return cs.round_body("pipe", a, b, [(0.0, 0.0), (0.0, r), (length, r), (length, 0.0)], s, s.material(role), sides=sides,
                         skin=cp.SKIN_FITTING).part.mesh


def gun_house(s: Style) -> Mesh:
    """The pulse turret's gun house in the turret's own frame (up +y, forward -z, its middle at z 0), the Agamemnon's 27 x 16 x
    32 m: a barbette, a house with a rounded back, a mantlet and one fat gun ending in a big muzzle ring."""
    w, (y0, y1), (z0, z1) = GUN_HOUSE
    out = [cs.round_body("barbette", (0.0, 0.0, 0.0), (0.0, y0, 0.0), [(0.0, 0.0), (0.0, 12.0), (y0, 11.0), (y0, 0.0)], s, s.material("hull_dark"),
                         sides=16, skin=cp.SKIN_FITTING).part.mesh,
           cs.box("house", (-w, y0, z0), (w, y1, z1), s, HullRoles(), skin=cp.SKIN_FITTING).part.mesh,
           cs.round_body("house_back", (0.0, y0, z1), (0.0, y1, z1), [(0.0, 0.0), (0.0, w), (y1 - y0, w), (y1 - y0, 0.0)], s, s.material("hull"),
                         sides=20, skin=cp.SKIN_FITTING).part.mesh,
           cs.box("mantlet", (-5.0, 6.0, z0 - 3.0), (5.0, 14.0, z0), s, om.DARK, skin=cp.SKIN_FITTING).part.mesh,
           _cyl((0.0, 10.0, z0 - 3.0), (0.0, 10.0, z0 - 18.0), 2.8, s, "barrel", 12),
           cs.round_body("muzzle", (0.0, 10.0, z0 - 18.0), (0.0, 10.0, z0 - 23.0), [(0.0, 0.0), (0.0, 5.0), (5.0, 5.0), (5.0, 3.0), (4.4, 2.0), (4.4, 0.0)], s,
                         s.material("barrel"), sides=16, skin=cp.SKIN_FITTING).part.mesh]
    return Mesh.concatenate(out)


def modules(s: Style) -> list[cp.Module]:
    """The gun houses' measured fittings (platforms, houses and barrels), by section."""
    return om.fitting_modules(REGION, s, "gun_house_fittings", roles=om.DARK)


__all__ = ["GUN_HOUSE", "POD_BASE", "POD_COUNT", "POD_GRIDS", "POD_OUT", "POD_PITCH", "POD_R", "POD_ROW_Y", "greeble", "gun_house", "modules"]
