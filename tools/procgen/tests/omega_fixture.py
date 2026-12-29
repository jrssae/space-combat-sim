"""What the Omega's test modules share (M10-T68): the expected numbers and the cached module build, so each ``test_ea_omega_*``
file builds the hull's modules once per look and drum angle and runs in about 5 minutes or less (docs/howto-capital-ship.md).

The expected numbers are typed in from docs/assets-capital.md, data/capitals/loadouts.json and the generator's docstring.
"""

from __future__ import annotations

import functools
from pathlib import Path

import numpy as np

from tools.procgen.assets import ea_omega as eo
from tools.procgen.parts import ea_omega_fidelity as fid
from tools.procgen.styles.ea_capital import DEFAULT_LOOK

ROOT = Path(__file__).resolve().parents[3]
REFERENCE = ROOT / "references" / fid.REFERENCE
TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128}  # the default sample spacing: the coverage check needs it; the fittings' charts need 1 024 px
LENGTH, SPAN, HEIGHT = 1714.3, 272.0, 616.0  # T01's length; the yard across the bow (the Agamemnon's); the drum's reach up and down (at rest)
SHAPE_BUDGET = 400  # the hull's collision shapes, all sections (the maintainer, M10-T68)
FLOAT_GAP_M = 0.05  # no drawn part further than this from the rest of the hull (review 11)
DRAWN_BUDGET = 100_000  # LOD0 triangles the game draws (hull, drum, bay hall; the break-up chunks do not count: the maintainer, M10-T68)
SECTIONS = ("bow", "bridge", "fuel", "spine_fore", "drum_hub", "hangar_r", "hangar_l", "magazine", "spine_aft", "reactor",
            "engine_r", "engine_l")
DRUM_SECTIONS = ["drum_hub", "hangar_r", "hangar_l"]
MOUNTS = {"turret": 18, "beam": 6, "missile": 2, "interceptor": 6}
BAYS, STARFURIES = 1, 32
MARK_CLEAR_OF_CUTS_M = 10.0  # a mark this far from every cut plane rides one section whole (the cut plan)

# The forward thrusters' slots (the Agamemnon's ring tanks): their middles, heights to look in at, the mouth and the floor.
OVAL_X, OVAL_LOOKS_Y, OVAL_MOUTH_Z, OVAL_FLOOR_Z = 18.0, (-112.0, -94.0, -76.0), 165.4, 245.6
OVAL_RIM = (-7.5, 7.5)  # where its wall's fore edge lies, beside the slot

_UNCACHED = eo.modules


def cache_modules() -> None:
    """Builds the Omega's modules once per look and drum angle for a whole test module (each build takes about a minute): every
    test, and ``spec`` and ``build`` inside them, reads the same modules, each time as a list of its own. One key however the
    look and the angle are passed: ``build`` passes both, a bare ``modules()`` neither, and keyed apart they built twice."""
    cached = functools.lru_cache(maxsize=4)(_UNCACHED)

    def modules(look: str = DEFAULT_LOOK, drum_deg: float = eo.REST_DRUM_DEG) -> list:
        return list(cached(str(look), float(drum_deg)))

    eo.modules = modules


def uncache_modules() -> None:
    eo.modules = _UNCACHED


def first_face_aft(tris: np.ndarray, x: float, y: float) -> tuple[float, int, np.ndarray]:
    """How far aft (z) the first face turned to the bow lies along the line at ``x``, ``y``, which it is, and its corners' shares there."""
    normal_z = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])[:, 2]
    a = tris[:, :, :2] - np.array([x, y])
    part = np.stack([a[:, i, 0] * a[:, j, 1] - a[:, i, 1] * a[:, j, 0] for i, j in ((1, 2), (2, 0), (0, 1))], axis=1)
    whole = part.sum(axis=1)
    share = part / np.where(np.abs(whole) > 1e-9, whole, 1.0)[:, None]
    met = (normal_z < 0.0) & (np.abs(whole) > 1e-9) & np.all(share >= 0.0, axis=1)
    z = np.where(met, (share * tris[:, :, 2]).sum(axis=1), np.inf)
    face = int(np.argmin(z))
    return float(z[face]), face, share[face]


def box(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> np.ndarray:
    """A closed box as triangles (n, 3, 3)."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    v = np.array([[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0], [x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]], float)
    quads = ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (3, 7, 6, 2), (0, 4, 7, 3), (1, 2, 6, 5))
    return np.array([t for a, b, c, d in quads for t in ([v[a], v[b], v[c]], [v[a], v[c], v[d]])])
