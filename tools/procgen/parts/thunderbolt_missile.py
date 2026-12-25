"""The Thunderbolt's missile: a slim finned round, six of which hang under the lower wings' racks. A small model of its own
(``assets/ea_thunderbolt.py`` writes it beside the hull): the game draws one at each station that is still full, so it is never part of
the hull. Local frame as every part's: nose toward -z, its middle at the origin, meters.
"""

from __future__ import annotations

import math

from ..core.geometry import Mesh, rotation_z
from ..core.primitives import lathe, tapered_box
from ..styles import Style

LENGTH_M = 2.5
RADIUS_M = 0.080
FIN_TIP_M = 0.155  # from the middle line: three hang 23 cm apart, their fins between each other's
FIN_THICK_M = 0.012
SEGMENTS = 14
# Its outline from the seeker's tip aft, (z, radius), and what each stretch is painted: dark seeker, white body, one red band, a dark motor.
NOSE, TAIL = -0.5 * LENGTH_M, 0.5 * LENGTH_M
OUTLINE = ((NOSE, 0.0), (NOSE + 0.03, 0.034), (NOSE + 0.10, 0.058), (NOSE + 0.22, RADIUS_M), (NOSE + 0.55, RADIUS_M), (NOSE + 0.67, RADIUS_M), (TAIL - 0.10, RADIUS_M),
           (TAIL, 0.066), (TAIL - 0.01, 0.050), (TAIL - 0.06, 0.0))
ROLES = ("hull_dark", "hull_dark", "hull_dark", "hull", "stripe", "hull", "bare_trim", "bare_trim", "nozzle")
CREASES = (3, 4, 5, 6, 7, 8)
# Its fins, all at 45 degrees so they clear the rail above: (front z, back z, their tips' reach at the front and at the back).
FINS = ((0.72, 1.17, 0.085, FIN_TIP_M), (-0.62, -0.38, 0.085, 0.135))


def missile(style: Style) -> Mesh:
    """One round."""
    parts = [lathe(OUTLINE, SEGMENTS, [style.material(role) for role in ROLES], CREASES)]
    for front, back, reach_front, reach_back in FINS:
        root = 0.6 * RADIUS_M  # inside the body
        fin = tapered_box(back - front, (FIN_THICK_M, reach_front - root), (FIN_THICK_M, reach_back - root), style.material("hull_panel"),
                          center=(0.0, root + 0.5 * (reach_front - root), 0.5 * (front + back)), offset_b=(0.0, 0.5 * (reach_back - reach_front)))
        parts += [fin.transformed(rotation_z(math.radians(45.0 + 90.0 * k))) for k in range(4)]
    return Mesh.concatenate(parts)


__all__ = ["FIN_TIP_M", "LENGTH_M", "RADIUS_M", "missile"]
