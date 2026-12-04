"""``minbari_nial``: the Minbari Nial heavy fighter, a pooled AI fighter (M10-T39, Q106; docs/assets-fighters.md, "Nial").

Composition only: parts from ``parts/nial.py`` in the Nial's paint on the Minbari texture pack (``styles/minbari_nial.py``), the
hexagonal grid drawn by ``layouts.nial()``, and every output derived from the placed parts by the faction fighters' shared writer
(``faction_fighter``), so the mesh, the OBJ, the hardpoints and the chunks agree by construction.

The shape is the reference model's (``references/Minbari Liara fighter.stl`` at 22.23 m, Q49; never committed), held to the 90 %
rule. The rounded, petalled bulb is the bow and the forked blades the stern (the maintainer, Q113; T39 had them the other way
round). Measured frame, metres, in which every table below is written: the reference's ship frame from the fork's tips (z = 0)
towards the bulb, x and y on the reference's box centre; the hull is built round an axis ``AXIS_Y`` below it. ``turned`` takes the
measured frame into the build frame, end for end: the needles' points at z = 0 and +z aft (Godot's -Z forward). Three-fold as the
reference is:

* the body, a spindle swelling to 2.5 m across near the bow, a ring of twelve petals round the bulb and a cap on its nose; its
  pointed tail inside the fork glows (the gravitic drive);
* four rails along it (up, down, and down and out either side), each an octagon growing towards the bow; aft, the upper and lower
  ones curve up into the fork, whose two blades fill the curve, the side ones run aft into thin prongs;
* three fins at 120 degrees (one up, two down and out), each a plate with a glowing rim along its outer edge and a leaf across
  its tip (the fin pods); twin spindles under the lower leaves and the top leaf's nose;
* a small leaf on each rail behind the fins (the side ones with twin spindles), two spikes down and aft under the body, and a
  needle forward from each lower leaf past the bulb.

The sample set is exactly mirror-symmetric in x; the samples' centroid's y and z are moved to the origin, so the hardpoints frame
equals the rendered frame. Class budget (M10 Q38): a fighter, one 2 048 px atlas with a 4 096 px normal map; the low texture set a
mip level down, its glow map included (Q52).
"""

from __future__ import annotations

from typing import Any

import numpy as np

from ..core.color import capture_albedo
from ..styles.ea_civilian import lin
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh, lathe
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking
from ..parts import Part, layouts
from ..parts.frazi import fitted_box
from ..parts.frazi import outward
from ..parts.nial import (LEAF, OCTAGON, ROUND, RadialStation, at, body, loft_boxes, plate, radial_axes, radial_basis, radial_loft, radial_rings,
                          stations)
from ..parts.starfury import section_loft
from ..parts.propulsion import pilot_tags
from ..styles import Style
from ..styles.minbari_nial import BLUE, GLOW_SRGB, HEX_M, HEX_TONE, NIAL, RIM_GLOW_STRENGTH, VIOLET
from .faction_fighter import FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "minbari_nial"
STYLE = NIAL
GENERATOR_VERSION = 2
TEXEL_M = 0.012  # the packer grows it until the hull fits the atlas

# The reference model: its file's axes onto (right, up, aft) at T01's length; the 90 % rule scores against it.
REFERENCE_LENGTH_M = 22.23
REFERENCE_MAPPING = ("-x", "+z", "+y")  # the bulb is the bow (Q113)

DEFAULT_SPACING_M = 0.06  # the surface samples' spacing: the centroid, the buried faces, the chunks, the inertia
BURIED_MARGIN_M = 0.01
CHASE_ANCHOR = (0.0, 5.0, 24.0)  # behind and above the centroid
CHUNK_ORDER = ("hull", "fin_top", "fin_l", "fin_r")
FIN_KINDS = ("fin", "rim", "leaf", "lobes", "guns", "needle")
MUZZLE_ORDER = ("top", "left", "right")  # a fusion cannon in each of the three rails round the bulb, taking turns (ALTERNATING)
NAV_LIGHT_CLEARANCE_M = 0.12
NAV_LAMP_HEIGHT_M = 2.2
NAV_LAMP_RANGE_M = 6.0
NAV_CABIN_RANGE_M = 1.4
BODY_SEGMENTS = 16

# --- the parametric description (measured frame; taken off the reference's sections) --------------------------------------
AXIS_Y = -0.043  # the body's axis below the box centre
UP, DOWN, LOWER = 90.0, 270.0, -30.0  # the radial planes: the upper fin and rail, the lower rail, the starboard fin and rail
SPIKE = -71.3  # the starboard spike's plane, which runs a little outboard of the axis
SPIKE_TANG = 0.04
EYE = (0.0, AXIS_Y + 0.75, 19.75)  # just over the bulb's nose, where a pilot would look out

# The body, (z, radius) from its pointed tail, the cap on the bulb's nose and the glowing drive sheathing the tail.
BODY = ((2.80, 0.0), (5.49, 0.374), (7.97, 0.428), (9.72, 0.512), (11.39, 0.67), (12.88, 0.854), (14.01, 1.052), (15.09, 1.203),
        (16.47, 1.258), (17.88, 1.194), (18.90, 1.037), (19.25, 0.905), (19.52, 0.725), (19.73, 0.434), (19.89, 0.0))  # fmt: skip
CAP = ((19.53, 0.0), (19.54, 0.53), (19.70, 0.50), (19.85, 0.418), (20.0, 0.245), (20.07, 0.0))
DRIVE = ((2.62, 0.0), (2.70, 0.035), (2.80, 0.045), (3.50, 0.127), (4.20, 0.225), (4.25, 0.0))
PETAL_DEG = tuple(30.0 * k for k in range(12))
PETAL = stations((
    (17.73, 1.15, 1.15, 0.0), (17.8, 1.116, 1.182, 0.05), (18.0, 1.105, 1.211, 0.114), (18.3, 1.051, 1.206, 0.173), (18.6, 0.985, 1.175, 0.215),
    (18.9, 0.901, 1.112, 0.241), (19.2, 0.791, 1.011, 0.243), (19.5, 0.649, 0.862, 0.208), (19.7, 0.434, 0.698, 0.128), (19.78, 0.45, 0.45, 0.0),
))  # fmt: skip

# The rails: z, from rho to rho out from the axis, half width across. Every rail is the same from z = 7 to the bow; aft of it the
# upper and lower rails curve up into the fork's tips, the side rails run aft as prongs.
RAIL_FORE = (
    (7.0, 0.391, 0.729, 0.237), (9.5, 0.459, 0.890, 0.301), (11.0, 0.585, 1.074, 0.340), (12.0, 0.697, 1.225, 0.367), (13.0, 0.827, 1.397, 0.393),
    (14.5, 1.065, 1.692, 0.432), (15.5, 1.18, 1.835, 0.458), (16.0, 1.201, 1.875, 0.471), (17.0, 1.177, 1.887, 0.497), (18.5, 1.123, 1.885, 0.535),
    (18.6, 1.148, 1.857, 0.503), (18.7, 1.255, 1.763, 0.391), (18.74, 1.51, 1.51, 0.0),
)  # fmt: skip
RAIL_FORK = stations((
    (0.71, 2.70, 2.70, 0.0), (0.75, 2.707, 2.79, 0.054), (1.0, 2.609, 2.703, 0.061), (1.25, 2.488, 2.599, 0.068), (1.5, 2.342, 2.47, 0.076),
    (1.75, 2.154, 2.309, 0.084), (2.0, 1.897, 2.095, 0.092), (2.25, 1.481, 1.791, 0.104), (2.5, 1.119, 1.384, 0.116), (2.75, 0.891, 1.116, 0.125),
    (3.0, 0.747, 0.954, 0.133), (3.25, 0.662, 0.867, 0.139), (3.5, 0.619, 0.83, 0.146), (4.0, 0.531, 0.761, 0.159), (4.5, 0.456, 0.702, 0.172),
    (5.0, 0.401, 0.667, 0.185), (5.5, 0.387, 0.669, 0.198), (6.0, 0.375, 0.677, 0.211), *RAIL_FORE,
))  # fmt: skip
RAIL_SIDE = stations((
    (0.72, 0.478, 0.478, 0.0), (0.75, 0.439, 0.517, 0.054), (1.0, 0.434, 0.522, 0.061), (2.0, 0.415, 0.541, 0.088), (3.0, 0.396, 0.56, 0.115),
    (4.0, 0.376, 0.58, 0.142), (4.5, 0.37, 0.593, 0.156), (5.0, 0.37, 0.612, 0.169), (5.5, 0.37, 0.632, 0.183), (6.0, 0.371, 0.651, 0.196),
    (6.5, 0.378, 0.678, 0.21), *RAIL_FORE,
))  # fmt: skip

# The flat plates, (z, rho) round their outlines: the fork's blades (up and down alike), the fins, the spikes.
FORK_BLADE = ((3.684, 0.366), (1.581, 0.659), (0.0, 0.822), (0.696, 1.043), (1.094, 1.211), (1.316, 1.456), (1.323, 1.767), (1.145, 2.209),
              (0.78, 2.731), (1.744, 2.24), (2.168, 1.751), (2.641, 1.099), (3.407, 0.708), (5.168, 0.463))  # fmt: skip
UPPER_FIN = ((18.251, 1.031), (18.318, 1.783), (18.919, 3.55), (15.664, 3.395), (14.77, 2.477), (13.76, 2.334), (12.192, 2.65),
             (10.959, 2.377), (10.193, 1.894), (9.05, 1.293), (9.735, 1.207), (11.576, 0.373), (14.325, 0.923))  # fmt: skip
LOWER_FIN = ((18.251, 1.031), (18.318, 1.783), (17.557, 2.173), (16.859, 2.567), (16.419, 3.095), (16.246, 3.557), (16.213, 3.949),
             (14.596, 3.768), (14.222, 2.967), (13.539, 2.134), (12.605, 1.608), (11.542, 1.304), (9.115, 1.11), (8.573, 0.39), (11.576, 0.373),
             (14.325, 0.923))  # fmt: skip
SPIKE_OUTLINE = ((17.782, 1.14), (17.365, 1.525), (15.291, 2.919), (13.022, 4.121), (12.833, 4.121), (14.787, 2.919), (16.377, 1.525),
                 (16.377, 1.14))  # fmt: skip
BLADE_M, FIN_M, SPIKE_M = 0.04, 0.152, 0.08  # the plates' thickness

# The fins' glowing rims along their outer edges.
UPPER_RIM = stations((
    (6.42, 1.27, 1.27, 0.0), (6.8, 1.233, 1.313, 0.04), (7.6, 1.17, 1.273, 0.052), (8.4, 1.165, 1.291, 0.063), (8.8, 1.203, 1.344, 0.069),
    (9.2, 1.284, 1.455, 0.075), (9.6, 1.498, 1.686, 0.082), (10.0, 1.707, 1.906, 0.088), (10.4, 1.942, 2.18, 0.095), (10.8, 2.2, 2.421, 0.102),
    (11.2, 2.337, 2.561, 0.108), (11.6, 2.417, 2.648, 0.114), (12.0, 2.451, 2.691, 0.12), (12.4, 2.439, 2.691, 0.126), (12.8, 2.387, 2.654, 0.132),
    (13.2, 2.314, 2.592, 0.138), (13.6, 2.256, 2.544, 0.144), (14.0, 2.238, 2.538, 0.149), (14.4, 2.281, 2.602, 0.155), (14.8, 2.426, 2.803, 0.162),
    (15.2, 2.7, 3.185, 0.175), (15.6, 3.023, 3.414, 0.199), (16.0, 3.098, 3.494, 0.285), (16.4, 3.107, 3.532, 0.372), (16.8, 3.075, 3.531, 0.456),
    (17.2, 3.04, 3.526, 0.528), (17.6, 3.001, 3.516, 0.582), (18.0, 2.966, 3.507, 0.618), (18.4, 2.938, 3.502, 0.616), (18.8, 2.916, 3.498, 0.592),
    (19.2, 2.903, 3.497, 0.514), (19.6, 2.999, 3.426, 0.309), (19.65, 3.2, 3.2, 0.0),
))  # fmt: skip
LOWER_RIM = stations((
    (9.11, 1.12, 1.12, 0.0), (9.4, 1.093, 1.173, 0.04), (10.2, 1.13, 1.265, 0.067), (11.0, 1.167, 1.356, 0.094), (11.4, 1.185, 1.402, 0.108),
    (11.8, 1.252, 1.506, 0.122), (12.2, 1.353, 1.635, 0.136), (12.6, 1.453, 1.78, 0.15), (13.0, 1.645, 2.025, 0.165), (13.4, 1.854, 2.269, 0.18),
    (13.8, 2.149, 2.781, 0.2), (14.2, 2.606, 3.468, 0.221), (14.6, 3.208, 3.936, 0.252), (15.0, 3.495, 3.945, 0.265), (16.2, 3.45, 3.972, 0.306),
    (16.44, 3.71, 3.71, 0.0),
))  # fmt: skip

# The leaves across the fins' tips (the gun pods) and on the rails behind the fins.
TOP_LEAF = stations((
    (14.48, 3.414, 3.414, 0.0), (14.85, 3.433, 3.475, 0.103), (15.2, 3.465, 3.518, 0.16), (15.55, 3.497, 3.561, 0.218), (15.9, 3.529, 3.604, 0.275),
    (16.25, 3.538, 3.645, 0.356), (16.6, 3.546, 3.685, 0.438), (16.95, 3.541, 3.73, 0.564), (17.3, 3.524, 3.779, 0.736), (17.65, 3.488, 3.84, 1.027),
    (18.0, 3.436, 3.911, 1.36), (18.35, 3.387, 3.974, 1.659), (18.7, 3.376, 3.995, 1.756), (19.05, 3.393, 3.983, 1.634), (19.4, 3.444, 3.935, 1.344),
    (19.75, 3.539, 3.841, 0.807), (19.88, 3.69, 3.69, 0.0),
))  # fmt: skip
LOWER_LEAF = stations((
    (11.36, 3.894, 3.894, 0.0), (11.75, 3.903, 3.937, 0.074), (12.1, 3.922, 3.966, 0.115), (12.45, 3.942, 3.995, 0.155), (12.8, 3.956, 4.024, 0.201),
    (13.15, 3.955, 4.05, 0.258), (13.5, 3.954, 4.077, 0.317), (13.85, 3.937, 4.109, 0.422), (14.2, 3.912, 4.147, 0.566), (14.55, 3.877, 4.191, 0.715),
    (14.9, 3.834, 4.239, 0.815), (15.25, 3.806, 4.273, 0.859), (15.6, 3.796, 4.285, 0.825), (15.95, 3.807, 4.276, 0.728), (16.3, 3.829, 4.255, 0.603),
    (16.65, 3.861, 4.223, 0.454), (17.0, 3.907, 4.177, 0.284), (17.22, 4.042, 4.042, 0.0),
))  # fmt: skip
RAIL_LEAF = (
    (0.0, 1.2, 1.2, 0.0), (0.39, 1.21, 1.234, 0.072), (0.74, 1.224, 1.256, 0.113), (1.09, 1.239, 1.277, 0.154), (1.44, 1.245, 1.297, 0.204),
    (1.79, 1.244, 1.317, 0.263), (2.14, 1.237, 1.339, 0.346), (2.49, 1.222, 1.366, 0.47), (2.84, 1.194, 1.401, 0.658), (3.19, 1.156, 1.443, 0.777),
    (3.54, 1.135, 1.468, 0.802), (3.89, 1.136, 1.468, 0.711), (4.24, 1.161, 1.445, 0.528), (4.59, 1.205, 1.401, 0.283), (4.73, 1.3, 1.3, 0.0),
)  # (z from the leaf's aft point, ...)  # fmt: skip
RAIL_LEAF_Z = {UP: 4.06, LOWER: 6.23}

# The twin spindles: under the lower leaves, beside the side rails' leaves and on the top leaf's nose, ``SPINDLE_TANG`` either side.
TIP_GUN = stations((
    (13.69, 3.706, 3.706, 0.0), (13.7, 3.604, 3.809, 0.108), (14.0, 3.505, 3.907, 0.211), (14.5, 3.452, 3.968, 0.271), (15.0, 3.496, 3.968, 0.258),
    (15.5, 3.572, 3.935, 0.172), (16.0, 3.675, 3.846, 0.056), (16.18, 3.762, 3.762, 0.0),
))  # fmt: skip
RAIL_GUN = stations((
    (7.94, 0.973, 0.973, 0.0), (7.95, 0.87, 1.077, 0.109), (8.5, 0.736, 1.211, 0.25), (9.0, 0.732, 1.242, 0.27), (9.5, 0.8, 1.222, 0.22),
    (10.0, 0.885, 1.168, 0.12), (10.43, 1.03, 1.03, 0.0),
))  # fmt: skip
TOP_LOBE = stations((
    (18.21, 3.65, 3.65, 0.0), (18.25, 3.549, 3.75, 0.11), (18.5, 3.482, 3.826, 0.188), (19.0, 3.387, 3.93, 0.297), (19.5, 3.352, 3.969, 0.338),
    (19.9, 3.422, 3.9, 0.262), (20.0, 3.475, 3.847, 0.2), (20.003, 3.661, 3.661, 0.0),
))  # fmt: skip
SPINDLE_TANG = 0.28
LOBE_TANG = 0.545
NEEDLE = stations(((16.4, 3.667, 3.847, 0.09), (22.23, 3.757, 3.757, 0.0)))

# The fusion cannons in the bow ends of the three rails 120 degrees apart round the bulb (the maintainer, Q113; the lower rail
# carries none): each rail's rounded tip is cut back to a chamfered face at BORE_FACE_Z with a round bore in it, a dark barrel
# BORE_DEPTH_M deep whose floor glows faintly; the muzzle sits at the bore's mouth. And the drive: the mains at the glowing tail's
# point, the retros on the cap.
BORE_STATION_Z = 18.6  # the last rail station kept; its section frames the face
BORE_FACE_Z = 18.66
BORE_LIP = 0.8  # the face's octagon as a share of that section: the chamfer round the mouth
BORE_R = 0.15
BORE_DEPTH_M = 0.3  # stops short of the fins' bow edges, which run through the rails just behind
MUZZLE_OUT_M = 0.02  # how far ahead of the mouth a bolt starts
OCT16 = np.repeat(OCTAGON, 2, axis=0)
OCT16[1::2] = 0.5 * (OCTAGON + np.roll(OCTAGON, -1, axis=0))  # the rails' octagon with its sides' midpoints, so a round bore fits it
MAIN_X, MAIN_Z, MAIN_R = 0.1, 2.62, 0.15
RETRO_X, RETRO_Z, RETRO_R = 0.25, 20.07, 0.15
TURN = np.diag([1.0, 1.0, -1.0])  # the measured frame's z runs to the bow, the build frame's aft


def turned(points) -> np.ndarray:
    """Measured-frame points in the build frame: end for end, so the bulb leads."""
    return np.asarray(points, dtype=float) @ TURN + np.array([0.0, 0.0, REFERENCE_LENGTH_M])


# --- parts ------------------------------------------------------------------------------------------------------------------
def _loft(rows, theta: float, shape: np.ndarray, material, name: str, runs, tang: float = 0.0, smooth: bool = True, box: str = ""):
    part, solid = radial_loft(rows, theta, shape, material, name, AXIS_Y, tang, smooth)
    return Part(name, part.mesh, collision=loft_boxes(rows, theta, shape, AXIS_Y, runs, box, tang)), solid


def _bore_axis(rows) -> float:
    """How far out from the axis a gun rail's bore runs: the middle of the section framing its face."""
    s = next(r for r in rows if r.z == BORE_STATION_Z)
    return 0.5 * (s.rho_lo + s.rho_hi)


def _circle(theta: float, rho: float, z: float, r: float) -> np.ndarray:
    """A ring of the bore at ``z``, its points at the octagon's own angles so it lofts onto the rail's sections."""
    a = np.arctan2(OCT16[:, 1], OCT16[:, 0])
    return at(theta, rho + r * np.sin(a), r * np.cos(a), np.full(len(a), z), AXIS_Y)


def _gun_rail(rows, theta: float, material, name: str, runs, box: str = ""):
    """A rail carrying a gun: its rounded bow tip cut back to a chamfered face, open where the bore goes in. The collision and the
    burial test stay the whole rail's, so the bore changes neither."""
    kept = tuple(r for r in rows if r.z <= BORE_STATION_Z)
    rho = _bore_axis(rows)
    last = kept[-1]
    lip = RadialStation(BORE_FACE_Z, rho - BORE_LIP * 0.5 * (last.rho_hi - last.rho_lo), rho + BORE_LIP * 0.5 * (last.rho_hi - last.rho_lo),
                        BORE_LIP * last.half_t)
    rings = [*radial_rings((*kept, lip), theta, OCT16, AXIS_Y), _circle(theta, rho, BORE_FACE_Z, BORE_R)]
    mesh = outward(section_loft(rings, [material] * len(OCT16), material, creases=[]))
    mesh = mesh.face_subset(np.arange(mesh.face_count) < mesh.face_count - len(OCT16))  # the last cap would close the mouth
    _, solid = radial_loft(rows, theta, OCTAGON, material, name, AXIS_Y)
    return Part(name, mesh, collision=loft_boxes(rows, theta, OCTAGON, AXIS_Y, runs, box)), solid


def _bore(rows, theta: float, style: Style, name: str) -> Part:
    """A gun's barrel seen from its mouth: a dark tube into the rail and a faintly glowing floor."""
    rho = _bore_axis(rows)
    rings = [_circle(theta, rho, BORE_FACE_Z, BORE_R), _circle(theta, rho, BORE_FACE_Z - BORE_DEPTH_M, BORE_R)]
    n = len(OCT16)
    tube = outward(section_loft(rings, [style.material("bore")] * n, style.material("gun_glow"), creases=[]))
    mouth = (np.arange(tube.face_count) >= 2 * n) & (np.arange(tube.face_count) < 3 * n)  # the first ring's cap
    return Part(name, tube.face_subset(~mouth).flipped())  # seen from inside


def _shifted(rows: tuple[tuple[float, float, float, float], ...], dz: float):
    return stations(tuple((z + dz, a, b, c) for z, a, b, c in rows))


def _pair(rows, theta: float, tang: float, material, name: str):
    """Twin spindles either side of a plane, as one part in one box."""
    left, ls = radial_loft(rows, theta, ROUND, material, name, AXIS_Y, -tang)
    right, rs = radial_loft(rows, theta, ROUND, material, name, AXIS_Y, tang)
    mesh = Mesh.concatenate([left.mesh, right.mesh])
    return Part(name, mesh, collision=[fitted_box(mesh.vertices, "", radial_basis(theta))]), (ls, rs)


def _centre_parts(style: Style) -> tuple[list[Part], dict[str, Any]]:
    """The parts on the centre plane (both sides at once) and their burial tests."""
    hull, deep, glow = style.material("hull"), style.material("hull_dark"), style.material("edge")
    out, solids = [], {}
    part, solids["body"] = body(BODY, BODY_SEGMENTS, hull, "body", AXIS_Y)
    out.append(part)
    cap = lathe(CAP, BODY_SEGMENTS, deep).translated((0.0, AXIS_Y, 0.0))
    out.append(Part("cap", cap))  # inside the body's box at the bow
    drive = lathe(DRIVE, BODY_SEGMENTS, style.material("nozzle_throat")).translated((0.0, AXIS_Y, 0.0))
    out.append(Part("drive", drive))  # a sheath over the body's tail, in its box at the stern
    petals, petal_solids = [], []
    for deg in PETAL_DEG:
        p, s = radial_loft(PETAL, deg, ROUND, deep, "petals", AXIS_Y)
        petals.append(p.mesh)
        petal_solids.append(s)
    out.append(Part("petals", Mesh.concatenate(petals)))
    solids["petals"] = petal_solids
    runs = ((0, 9), (9, 22), (22, 30))  # the fork's curve, along the body, the bow
    up, su = _gun_rail(RAIL_FORK, UP, hull, "rails", runs, box="up")
    down, sd = _loft(RAIL_FORK, DOWN, OCTAGON, hull, "rails", runs, box="down")
    out.append(Part("rails", Mesh.concatenate([up.mesh, down.mesh]), collision=[*up.collision, *down.collision]))
    solids["rails"] = [su, sd]
    out.append(_bore(RAIL_FORK, UP, style, "bore_top"))
    blades = [plate(FORK_BLADE, deg, BLADE_M, hull, "fork", AXIS_Y, box=box) for deg, box in ((UP, "up"), (DOWN, "down"))]
    out.append(Part("fork", Mesh.concatenate([b.mesh for b in blades]), collision=[c for b in blades for c in b.collision]))
    out.append(plate(UPPER_FIN, UP, FIN_M, hull, "fin_top", AXIS_Y))
    rim, solids["rim_top"] = _loft(UPPER_RIM, UP, OCTAGON, glow, "rim_top", ((0, 8), (8, 20), (20, 32)))
    out.append(rim)
    leaf, solids["leaf_top"] = _loft(TOP_LEAF, UP, LEAF, hull, "leaf_top", ((0, 9), (9, 16)))
    out.append(leaf)
    lobes, solids["lobes_top"] = _pair(TOP_LOBE, UP, LOBE_TANG, deep, "lobes_top")
    out.append(lobes)
    rail_leaf, solids["rail_leaf_top"] = _loft(_shifted(RAIL_LEAF, RAIL_LEAF_Z[UP]), UP, LEAF, hull, "rail_leaf_top", ((0, 14),))
    out.append(rail_leaf)
    return out, solids


def _starboard_parts(style: Style) -> tuple[list[Part], dict[str, Any]]:
    """The starboard side's own parts (the port side mirrors them) and their burial tests."""
    hull, deep, glow = style.material("hull"), style.material("hull_dark"), style.material("edge")
    out, solids = [], {}
    rail, solids["rail"] = _gun_rail(RAIL_SIDE, LOWER, hull, "rail", ((0, 15), (15, 23)))
    out.append(rail)
    out.append(_bore(RAIL_SIDE, LOWER, style, "bore"))
    out.append(plate(LOWER_FIN, LOWER, FIN_M, hull, "fin", AXIS_Y))
    rim, solids["rim"] = _loft(LOWER_RIM, LOWER, OCTAGON, glow, "rim", ((0, 9), (9, 15)))
    out.append(rim)
    leaf, solids["leaf"] = _loft(LOWER_LEAF, LOWER, LEAF, hull, "leaf", ((0, 9), (9, 17)))
    out.append(leaf)
    guns, solids["guns"] = _pair(TIP_GUN, LOWER, SPINDLE_TANG, deep, "guns")
    out.append(guns)
    rail_leaf, solids["rail_leaf"] = _loft(_shifted(RAIL_LEAF, RAIL_LEAF_Z[LOWER]), LOWER, LEAF, hull, "rail_leaf", ((0, 14),))
    out.append(rail_leaf)
    rail_guns, solids["rail_guns"] = _pair(RAIL_GUN, LOWER, SPINDLE_TANG, deep, "rail_guns")
    out.append(rail_guns)
    needle, _ = _loft(NEEDLE, LOWER, ROUND, deep, "needle", ((0, 1),))
    out.append(needle)
    out.append(plate(SPIKE_OUTLINE, SPIKE, SPIKE_M, deep, "spike", AXIS_Y, SPIKE_TANG))
    return out, solids


def _contains(solid) -> Any:
    """A burial test from one solid or several."""
    if isinstance(solid, (list, tuple)):
        return lambda p, m: np.any([s.contains(p, m) for s in solid], axis=0)
    return solid.contains


def _sided(test):
    def inside(points: np.ndarray, margin: float) -> np.ndarray:
        p = np.array(points, dtype=float).reshape(-1, 3)
        p[:, 0] = np.abs(p[:, 0])
        return test(p, margin)

    return inside


def _turn(p: Placed) -> Placed:
    return Placed(p.part.transformed(TURN, (0.0, 0.0, REFERENCE_LENGTH_M)), p.samples.transformed(TURN, (0.0, 0.0, REFERENCE_LENGTH_M)), p.hull)


def build_parts(style: Style, ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part in the build frame (built in the measured frame, then turned), sampled, the port side mirrored from the starboard
    one (so the set is exactly symmetric); samples inside another body are dropped."""
    centre_parts, centre_solids = _centre_parts(style)
    side_parts, side_solids = _starboard_parts(style)
    surface = layouts.nial([p.name for p in centre_parts] + [f"{p.name}_r" for p in side_parts], HEX_M, HEX_TONE)
    tests = {name: _contains(s) for name, s in centre_solids.items()}
    tests |= {f"{name}_r": _sided(_contains(s)) for name, s in side_solids.items()}

    def placed(part: Part, symmetric: bool) -> Placed:
        samples = sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name))
        buried = np.zeros(len(samples), dtype=bool)
        for name, inside in tests.items():
            if name != part.name:
                buried |= inside(samples.positions, BURIED_MARGIN_M)
        samples = samples.subset(~buried)
        return Placed(part, samples.symmetrized("x") if symmetric else samples)

    out = [placed(p.renamed(p.name, group="hull").with_seams(surface[p.name].mirrored_too()), True) for p in centre_parts]
    for part in side_parts:
        right = placed(part.renamed(f"{part.name}_r").with_seams(surface[f"{part.name}_r"]), False)
        left = Placed(right.part.mirrored("x").renamed(f"{part.name}_l"), right.samples.mirrored("x"))
        out += [right, left]
    return [_turn(p) for p in out]


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: a fin with its rim, its leaf and what hangs on the leaf; everything else the hull."""
    kind, _, side = part_name.rpartition("_")
    if kind in FIN_KINDS and side in ("top", "l", "r"):
        return f"fin_{side}"
    return "hull"


# --- paint ----------------------------------------------------------------------------------------------------------------
IRIDESCENT_WAVE_M = 3.5  # how far along the hull the purple comes and goes


def violet_cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """Where the iridescence turns purple over the pale body: soft waves along the hull and round it, more on the faces turned up,
    so the purple comes and goes with no line between it and the pale (Q108: the pale stays the main colour)."""
    p = np.asarray(points, dtype=float)
    n = np.asarray(normals, dtype=float)
    wave = np.sin(p[:, 2] * (2.0 * np.pi / IRIDESCENT_WAVE_M) + 1.3 * np.arctan2(p[:, 1], p[:, 0]))
    v = 0.3 + 0.25 * n[:, 1] - 0.15 * n[:, 2] + 0.5 * wave
    return np.clip(v, 0.0, 1.0) ** 1.5


BLUE_PARTS = ("fork", "fin")  # the fork and the fins a clear blue, as the Flyer's fins


def blue_cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The fork and the fins: blue, paling a little towards their faces turned up."""
    n = np.asarray(normals, dtype=float)
    return np.clip(1.0 - 0.15 * np.maximum(n[:, 1], 0.0), 0.0, 1.0)


RIM_LAMP_STEP_M = 0.7  # lamps along a rim: their pools overlap a little, so the light comes and goes along it
RIM_LAMP_OUT_M = 0.35  # how far outside the rim's outer face each lamp sits, shining back at it
RIM_LAMP_RANGE_M = 0.75


def rim_lamps(rows: tuple[RadialStation, ...], theta: float) -> list[np.ndarray]:
    """Where the lamps that light a rim from within sit (build frame): along its outer face, every ``RIM_LAMP_STEP_M``."""
    zs = np.arange(rows[1].z, rows[-2].z, RIM_LAMP_STEP_M)
    outer = np.interp(zs, [s.z for s in rows], [s.rho_hi for s in rows]) + RIM_LAMP_OUT_M
    return [turned(at(theta, rho, 0.0, z, AXIS_Y)[0]) for rho, z in zip(outer, zs, strict=True)]


def markings_for(placed: list[Placed], offset: np.ndarray) -> dict[str, tuple[Marking, ...]]:
    """What the maps paint on each part beyond its hexagons (centred frame): the purple of the iridescence in waves over the pale
    hull parts, the fork and the fins blue with a touch of it; and the rims' soft glow, pools of light along them that fade and break on
    the hexagons' seams."""
    violet, blue = capture_albedo(VIOLET), capture_albedo(BLUE)
    glow = lin(GLOW_SRGB)
    off = np.asarray(offset, dtype=float)
    rims = {"rim_top": (UPPER_RIM, UP, 1.0), "rim_r": (LOWER_RIM, LOWER, 1.0), "rim_l": (LOWER_RIM, LOWER, -1.0)}
    out: dict[str, tuple[Marking, ...]] = {}
    for p in placed:
        name = p.part.name
        if name in rims:
            rows, theta, sign = rims[name]
            r, _ = radial_axes(theta)
            inward = -r * np.array([sign, 1.0, 1.0])
            out[name] = tuple(Marking.flood(name, lamp * np.array([sign, 1.0, 1.0]) - off, inward, 80.0, 25.0, RIM_LAMP_RANGE_M, glow,
                                            RIM_GLOW_STRENGTH) for lamp in rim_lamps(rows, theta))
        elif p.part.mesh.materials and any(m.name == STYLE.material("hull").name for m in p.part.mesh.materials):
            kind = name.rpartition("_")[0] or name
            if kind in BLUE_PARTS or name in BLUE_PARTS:
                out[name] = (Marking.paint(name, blue, blue_cover), Marking.paint(name, violet, lambda q, n: 0.25 * violet_cover(q, n)))
            else:
                out[name] = (Marking.paint(name, violet, violet_cover),)
    return out


def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    """The hull parts as the textured mesh takes them: mesh, panel phase, markings and drawn surface; no livery."""
    marks = markings_for(placed, offset)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), marks.get(p.part.name, ()), p.part.name, 0, p.part.seams)
            for p in placed if p.hull]


# --- hardpoints -----------------------------------------------------------------------------------------------------------
def _authored(theta: float, rho: float, tang: float, z: float) -> np.ndarray:
    """A point of a radial plane, given in the measured frame, in the build frame."""
    return turned(at(theta, rho, tang, z, AXIS_Y)[0])


def _rcs_ports(offset: np.ndarray) -> list[tuple[str, str, np.ndarray, np.ndarray]]:
    """Cosmetic RCS ports (centred frame): up, down and outboard on the side prongs at the stern, up and down on the lower leaves,
    outboard on the bulb; the port side mirrors starboard."""
    r, t = radial_axes(LOWER)
    prong = _authored(LOWER, 0.56, 0.0, 3.0)
    leaf = _authored(LOWER, 4.04, 0.0, 15.25)
    starboard = (
        ("prong_u", prong + 0.05 * t, t), ("prong_d", prong - 0.05 * t, -t), ("prong_x", prong + 0.05 * r, r),
        ("tip_u", leaf + 0.25 * r, r), ("tip_d", leaf - 0.25 * r, -r), ("bulb_x", turned([1.26, AXIS_Y, 16.5]), np.array([1.0, 0.0, 0.0])),
    )  # fmt: skip
    out = []
    for side, sign in (("r", 1.0), ("l", -1.0)):
        flip = np.array([sign, 1.0, 1.0])
        for place, where, exhaust in starboard:
            out.append((f"{side}_{place}", side, np.asarray(where) * flip - offset, np.asarray(exhaust) * flip))
    return out


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centred Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed if p.hull).bounds()
    thrust_y = AXIS_Y - float(offset[1])
    mass = mass_properties(placed, thrust_y)

    pods = []
    for name, side, sign in (("l", "left", -1.0), ("r", "right", 1.0)):
        main = turned([sign * MAIN_X, AXIS_Y, MAIN_Z]) - offset
        retro = turned([sign * RETRO_X, AXIS_Y, RETRO_Z]) - offset
        pods.append({
            "name": name,
            "side": side,
            "center": rounded(0.5 * (main + retro)),
            "main": {"position": rounded(main), "exhaust": rounded((0.0, 0.0, 1.0)), "radius": MAIN_R},
            "retro": {"position": rounded(retro), "exhaust": rounded((0.0, 0.0, -1.0)), "radius": RETRO_R},
        })
    rcs = [{"name": n, "pod": pod, "position": rounded(where), "exhaust": rounded(ex), "tags": pilot_tags(where, ex, mass.center_of_mass)}
           for n, pod, where, ex in _rcs_ports(offset)]
    mouth = BORE_FACE_Z + MUZZLE_OUT_M
    muzzle_at = {"top": _authored(UP, _bore_axis(RAIL_FORK), 0.0, mouth), "right": _authored(LOWER, _bore_axis(RAIL_SIDE), 0.0, mouth)}
    muzzle_at["left"] = muzzle_at["right"] * np.array([-1.0, 1.0, 1.0])
    muzzles = [{"name": n, "position": rounded(muzzle_at[n] - offset), "direction": [0.0, 0.0, -1.0]} for n in MUZZLE_ORDER]

    def fin_joint(theta: float, sign: float) -> np.ndarray:
        return _authored(theta, 1.0, 0.0, 13.5) * np.array([sign, 1.0, 1.0]) - offset

    joints = {"hull": np.array([0.0, thrust_y, 0.0]), "fin_top": fin_joint(UP, 1.0), "fin_l": fin_joint(LOWER, -1.0), "fin_r": fin_joint(LOWER, 1.0)}
    eye = turned(EYE) - offset
    tip = _authored(LOWER, 4.04, 0.86 + NAV_LIGHT_CLEARANCE_M, 15.25) - offset
    top = _authored(UP, 4.0 + NAV_LIGHT_CLEARANCE_M, 0.0, 18.7) - offset
    return {
        "asset_id": ASSET_ID,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(float(hi[2] - lo[2]), 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": mass.mass_kg,
        "inertia_estimate_kg_m2": rounded(mass.inertia),
        "center_of_mass": rounded(mass.center_of_mass),
        "cockpit_camera": {"position": rounded(eye), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": list(CHASE_ANCHOR)},
        "muzzles": muzzles,
        "weapons": [{"name": "guns", "kind": "gun", "weapon": "nial_fusion", "muzzles": list(MUZZLE_ORDER)}],
        "pods": pods,
        "rcs": rcs,
        "collision": collision_entries(placed),
        "nav_lights": {
            "port": rounded(tip * np.array([-1.0, 1.0, 1.0])),
            "starboard": rounded(tip),
            "top": rounded(top),
            "top_lamp": rounded(top + np.array([0.0, NAV_LAMP_HEIGHT_M, 0.0])),
            "top_lamp_range_m": NAV_LAMP_RANGE_M,
            "cabin": rounded(eye),
            "cabin_range_m": NAV_CABIN_RANGE_M,
        },
        "chunks": [{**c, "joint": rounded(joints[c["name"]])} for c in chunks],
    }


# --- build ------------------------------------------------------------------------------------------------------------------
def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the fighter into ``ctx.out_dir``.

    Options: ``spacing`` (m, the surface samples'), ``atlas_px``, ``texel_m``, ``occlusion``.
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    placed, offset = centre(build_parts(STYLE, ctx, spacing))
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, STYLE, CHUNK_ORDER, chunk_of, TEXEL_M)
    return write_fighter(ctx, files, placed, offset, textured_parts(placed, offset), lambda chunks: hardpoints(placed, offset, chunks))


__all__ = ["ASSET_ID", "AXIS_Y", "CHUNK_ORDER", "GENERATOR_VERSION", "MUZZLE_ORDER", "REFERENCE_LENGTH_M", "REFERENCE_MAPPING", "STYLE", "build",
           "build_parts", "chunk_of", "hardpoints", "markings_for", "turned", "violet_cover"]
