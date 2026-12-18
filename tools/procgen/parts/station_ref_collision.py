"""The reference station's collision shapes (``assets/babylon5_station_ref.py``), measured from the model at build time.

The round bodies are frusta along their own radius profile. The rest (the Cobra arms, the spine and its prongs, the vanes and their
booms, the truss's tubes) is cut into hulls that follow it (``station_ref_shapes.py``). The two openings ships use stay open because
the parts round them are split by the openings' own sides first: the main docking bay's tunnel, whose shut doors are solid, and the
cargo bay in the frame's bow. Lengths in meters, in the station frame (bow at z 0, aft along +z, the drum's axis at x = y = 0).
"""

from __future__ import annotations

import math
from collections.abc import Mapping, Sequence

import numpy as np

from ..core import collision as col
from ..core.geometry import rotation_z
from ..core.portable_math import hypot
from ..core.sections import SectionCut
from . import station_ref_shapes as rs

MAX_SHAPES = 192  # a piece, as the 8 km station's
# The docking tunnel: its long side lies at 45 degrees between +x and +y. Its doors are shut, so it ends at them.
TUNNEL_DEG = 45.0
TUNNEL_MOUTH_Z, TUNNEL_DOORS_Z = 1291.0, 1647.0
TUNNEL_BAND = (70.0, 24.0)  # half the free width and height between the mouth's frames: a wide band across a taller core
TUNNEL_CORE = (36.0, 32.0)
# The cargo bay, open to the bow: its mouth's half width, floor and roof, the mouth's plane and its back wall.
CARGO_HALF_X, CARGO_Y, CARGO_Z = 80.0, (784.0, 868.0), (1043.0, 1420.0)
TUNNEL_WALLS = (76.7, 43.5)  # half the tunnel behind the mouth's frames, along its long side and its short one
CARGO_ROOM_X, CARGO_ROOM_Y = 145.0, (768.0, 889.0)  # the compartment behind the throat
DRUM_END_Z = 12123.4
HUB_Z = (11887.0, 14290.0)
TRUSS_Z = (14290.0, 17070.0)
REACTOR_Z = (17070.0, 20549.5)
TRUSS_TUBES = 12  # tubes round the truss's core, evenly spaced
COLLAR_Z, COLLAR_TOP_Y, COLLAR_SECTORS = (1300.0, 1660.0), 440.0, 12  # the frame's hoop round the drum's front, under its pylon
ARM_FORE_Z = 1900.0  # ahead of the Cobra arms
ARM_NECK_Z = 2790.0  # where an arm's neck comes down to the level its hatches lie in
ARMS = (90.0, 0.0, 270.0, 180.0)  # the Cobra arms' angles about the axis: top, starboard, bottom, port

PROFILE_STEP_M = 25.0
DRUM_TOL_M, HUB_TOL_M, REACTOR_TOL_M = 10.0, 14.0, 22.0  # how closely each round body's profile is followed
PROUD_M = 15.0  # parts that stand less than this off a round body are left to it
APART_M = 30.0  # parts with a gap wider than about this get shapes of their own
SMALL_M = 60.0  # and those smaller than this get none
FITTING_M = 200.0  # the same for the parts on the cone and the reactor
WIDE_R = 950.0  # a round body wider than this takes two halves a frustum, so its sides stay near the round
TOL_M = 20.0  # how far a hull may stand off the mesh before it is cut again
STEP_M, VOXEL_M, CLOUD_M = 20.0, 6.0, 15.0  # sample spacing on the mesh, and what the fits and the checks keep of it
ARM_SHAPES, SIDE_SHAPES, FRONT_SHAPES = 11, 20, 22  # shapes for one Cobra arm, one side's boom and vanes, the drum's front
SIDE_X, VANE_Y = 470.0, 650.0  # beyond this far to the side it is the booms' and the fins'; this far up or down, a vane's blade


Piece = tuple[str, np.ndarray]  # a shape's name and its points, in the station frame


def clouds(triangles: Mapping[str, np.ndarray]) -> dict[str, np.ndarray]:
    """Surface points of each of the model's objects, from its triangles in the station frame."""
    return {name: rs.samples(t, STEP_M, VOXEL_M) for name, t in triangles.items()}


def tunnel_axes() -> tuple[np.ndarray, np.ndarray]:
    """The docking tunnel's long and short directions."""
    turn = rotation_z(math.radians(TUNNEL_DEG))
    return turn[:, 0], turn[:, 1]


def in_tunnel(points: np.ndarray) -> np.ndarray:
    """Which points lie in the docking tunnel, its walls and doors among them."""
    long, short = tunnel_axes()
    z, grow = points[:, 2], 3.0
    return ((np.abs(points @ long) < TUNNEL_WALLS[0] + grow) & (np.abs(points @ short) < TUNNEL_WALLS[1] + grow)
            & (z > TUNNEL_MOUTH_Z + 1.0) & (z < TUNNEL_DOORS_Z + 4.0))


def in_cargo_bay(points: np.ndarray) -> np.ndarray:
    """Which points lie in the cargo bay, its walls among them."""
    x, y, z = points.T
    grow = 3.0
    return ((np.abs(x) < CARGO_ROOM_X + grow) & (y > CARGO_ROOM_Y[0] - grow) & (y < CARGO_ROOM_Y[1] + grow)
            & (z > CARGO_Z[0] + 4.0) & (z < CARGO_Z[1] + grow))


def _leaves(label: str, points: np.ndarray, planes: Sequence[float], whole_m: float = 750.0) -> list[rs.Leaf]:
    """A part as one leaf a section: cut at the section planes when it is long, else whole."""
    lo, hi = points[:, 2].min(), points[:, 2].max()
    inner = [p for p in planes if lo + 30.0 < p < hi - 30.0] if hi - lo > whole_m else []
    out = []
    for z0, z1 in zip([-np.inf, *inner], [*inner, np.inf], strict=True):
        mine = points[(points[:, 2] >= z0 - rs.LAP_M) & (points[:, 2] <= z1 + rs.LAP_M)]
        if len(mine) >= 8:
            out.append(rs.Leaf(label, mine, np.array([-np.inf, -np.inf, z0]), np.array([np.inf, np.inf, z1])))
    return out


def _parts(label: str, points: np.ndarray, planes: Sequence[float], small_m: float = SMALL_M) -> list[rs.Leaf]:
    """The leaves of every part of a cloud that stands apart from the others and is not small."""
    return [leaf for part in rs.clusters(points, APART_M) if np.ptp(part, axis=0).max() > small_m for leaf in _leaves(label, part, planes)]


def _round(name: str, points: np.ndarray, z0: float, z1: float, share: float, tol: float, planes: Sequence[float]) -> tuple[list[Piece], np.ndarray]:
    """A round body's frusta, cut at the section planes, and the profile they follow."""
    profile = rs.radius_profile(points, z0, z1, PROFILE_STEP_M, share)
    profile[1:-1, 1] = np.median(np.stack([profile[:-2, 1], profile[1:-1, 1], profile[2:, 1]]), axis=0)  # no narrow groove or rib
    profile[[0, -1], 0] = z0, z1
    profile = rs.simplified(profile, tol)
    zs = np.unique(np.concatenate([profile[:, 0], [p for p in planes if z0 < p < z1]]))
    rows = np.column_stack([zs, np.interp(zs, profile[:, 0], profile[:, 1])])
    out = []
    for (za, ra), (zb, rb) in zip(rows[:-1], rows[1:], strict=True):
        halves = rs.half_frusta(za, ra, zb, rb) if max(ra, rb) > WIDE_R else [rs.frustum(za, ra, zb, rb)]
        out += [(name, half) for half in halves]
    return out, profile


def _pieces(leaves: Sequence[rs.Leaf]) -> list[Piece]:
    return [(leaf.label, leaf.shape.points) for leaf in leaves]


def _copied(pieces: Sequence[Piece], turns: Mapping[str, np.ndarray]) -> list[Piece]:
    """The pieces once for each turn or mirroring, named after it."""
    return [(f"{name}_{suffix}", pts @ m.T) for suffix, m in turns.items() for name, pts in pieces]


def tunnel_regions(points: np.ndarray) -> list[rs.Leaf]:
    """The drum's front split round the docking tunnel: above, below and beside its free outline, and its four stepped corners."""
    long, short = tunnel_axes()
    a, b = points @ long, points @ short
    (wide, band), (core, tall) = TUNNEL_BAND, TUNNEL_CORE
    chosen = [("bay_top", b >= tall), ("bay_bottom", b <= -tall), ("bay_right", (a >= wide) & (np.abs(b) <= tall)),
              ("bay_left", (a <= -wide) & (np.abs(b) <= tall))]
    chosen += [("bay_corner", (sa * a >= core) & (sa * a <= wide) & (sb * b >= band) & (sb * b <= tall)) for sa in (1, -1) for sb in (1, -1)]
    return [rs.Leaf(name, points[k]) for name, k in chosen if int(k.sum()) >= 8]


def drum_pieces(cloud: Mapping[str, np.ndarray], planes: Sequence[float]) -> list[Piece]:
    """What turns: the round hull behind the docking doors, its front round the tunnel, the parts that stand off it, the arms."""
    hull = np.concatenate([cloud["Main_Cylinder"], cloud["Main_Cylinder_Accessories"]])
    out, profile = _round("body", hull, TUNNEL_DOORS_Z, DRUM_END_Z, 0.3, DRUM_TOL_M, planes)

    def buried(p: np.ndarray) -> np.ndarray:
        return rs.outside(profile, p) < 0.0

    long, short = tunnel_axes()
    turn = np.stack([long, short, [0.0, 0.0, 1.0]])  # cuts follow the tunnel's sides, not x and y
    front = hull[hull[:, 2] < TUNNEL_DOORS_Z + rs.LAP_M] @ turn.T
    regions = [rs.Leaf(leaf.label, leaf.points @ turn.T) for leaf in tunnel_regions(front @ turn)]
    out += [(n, p @ turn) for n, p in _pieces(rs.decompose(regions, FRONT_SHAPES, TOL_M, col._thinned(front, CLOUD_M)))]

    thin = col._thinned(hull, CLOUD_M)
    proud = thin[(rs.outside(profile, thin) > PROUD_M) & (thin[:, 2] > TUNNEL_DOORS_Z) & (thin[:, 2] < DRUM_END_Z)]
    out += _pieces(rs.decompose(_parts("ridge", proud, ()), 0, TOL_M, thin, buried))

    bays = cloud["Cobra_Bays"]
    top = bays[bays[:, 1] > np.abs(bays[:, 0])]
    cuts = sorted([*planes, ARM_NECK_Z])  # no hull slopes from the neck down over the hatches
    arm = rs.decompose(_leaves("arm", top, cuts), ARM_SHAPES, TOL_M, col._thinned(top, CLOUD_M), buried)
    return out + _copied(_pieces(arm), {str(int(deg)): rotation_z(math.radians(deg - 90.0)) for deg in ARMS})


def bow_regions(points: np.ndarray) -> list[rs.Leaf]:
    """The frame's bow split round the cargo bay and the way into it from ahead: over, under, beside and behind it; and the hoop
    round the drum's front in sectors, so it stays a hoop."""
    x, y, z = points.T
    (floor, roof), back = CARGO_Y, CARGO_Z[1]
    r = hypot(x, y)
    collar = (z > COLLAR_Z[0]) & (z < COLLAR_Z[1]) & (y < COLLAR_TOP_Y) & (r < 700.0)
    sector = np.floor(np.arctan2(y, x) / (2.0 * np.pi) * COLLAR_SECTORS).astype(int)
    level = (y > floor) & (y < roof) & ~collar
    ahead = z < CARGO_Z[0] - 20.0  # the prongs stand apart ahead of the bay
    chosen = [("cargo_roof", (y >= roof) & (z < back)), ("cargo_floor", (y <= floor) & (z < back) & ~collar & ~ahead),
              ("prong_right", ahead & (y <= floor) & (x > 0.0)), ("prong_left", ahead & (y <= floor) & (x <= 0.0)),
              ("cargo_right", level & (x >= CARGO_HALF_X) & (z < back)), ("cargo_left", level & (x <= -CARGO_HALF_X) & (z < back)),
              ("cargo_back", (z >= back) & ~collar)]
    chosen += [("collar", collar & (sector == k)) for k in np.unique(sector[collar])]
    return [rs.Leaf(name, points[k]) for name, k in chosen if int(k.sum()) >= 8]


def frame_pieces(cloud: Mapping[str, np.ndarray], planes: Sequence[float]) -> list[Piece]:
    """What stands still: the round hub, cone, truss core and reactor with the parts that stand off them, one side's boom and vanes
    and their mirror image, and the spine."""
    aft = np.concatenate([cloud["Base_Assembly"], cloud["Reactor_Assembly"]])
    core = float(np.median(rs.radius_profile(aft, *TRUSS_Z, PROFILE_STEP_M, 0.2)[:, 1]))  # the truss's, between its clamps
    out, profiles = [("truss", rs.frustum(TRUSS_Z[0], core, TRUSS_Z[1], core))], [np.array([[TRUSS_Z[0], core], [TRUSS_Z[1], core]])]
    for name, (z0, z1), share, tol in (("hub", HUB_Z, 0.05, HUB_TOL_M), ("reactor", REACTOR_Z, 0.4, REACTOR_TOL_M)):
        made, profile = _round(name, aft, z0, z1, share, tol, planes)
        out += made
        profiles.append(profile)

    def standing(p: np.ndarray) -> np.ndarray:
        return np.min([rs.outside(profile, p) for profile in profiles], axis=0)

    def buried(p: np.ndarray) -> np.ndarray:
        return standing(p) < 0.0

    thin = col._thinned(aft, CLOUD_M)
    in_truss = (thin[:, 2] > TRUSS_Z[0] + 60.0) & (thin[:, 2] < TRUSS_Z[1])
    tubes = thin[in_truss & (standing(thin) > PROUD_M)]
    tube = np.floor(np.arctan2(tubes[:, 1], tubes[:, 0]) / (2.0 * np.pi) * TRUSS_TUBES + 0.5).astype(int) % TRUSS_TUBES
    out += [("truss_tube", col.convex_points(tubes[tube == k], strict=False)[0]) for k in range(TRUSS_TUBES)]  # approximates the mesh

    proud = thin[~in_truss & (standing(thin) > PROUD_M)]
    side = proud[(proud[:, 0] > SIDE_X) & (proud[:, 2] < TRUSS_Z[0])]
    blades = [("vane", side[side[:, 1] > VANE_Y]), ("vane", side[side[:, 1] < -VANE_Y]), ("boom", side[np.abs(side[:, 1]) <= VANE_Y])]
    wings = rs.decompose([leaf for name, points in blades for leaf in _parts(name, points, planes, FITTING_M)], SIDE_SHAPES, TOL_M, thin, buried)
    out += _copied(_pieces(wings), {"right": np.eye(3), "left": np.diag([-1.0, 1.0, 1.0])})
    rest = proud[(proud[:, 2] >= TRUSS_Z[0]) | (np.abs(proud[:, 0]) <= SIDE_X)]
    out += _pieces(rs.decompose(_parts("fitting", rest, planes, FITTING_M), 0, TOL_M, thin, buried))

    chassis = cloud["Main_Chassis"]
    bow_end = next(p for p in planes if p > COLLAR_Z[1])
    bow = [part for leaf in bow_regions(chassis[chassis[:, 2] < bow_end + rs.LAP_M]) for part in _leaves(leaf.label, leaf.points, planes)]
    spine = _leaves("spine", chassis[chassis[:, 2] > bow_end - rs.LAP_M], planes)
    left = MAX_SHAPES - len(out)
    return out + _pieces(rs.decompose(bow + spine, left, TOL_M, col._thinned(chassis, CLOUD_M), buried))


def section_shapes(pieces: Sequence[Piece], cuts: Sequence[SectionCut], shift: np.ndarray) -> tuple[list[col.Shape], dict[str, list[int]]]:
    """The pieces moved by ``-shift`` into their piece's frame, as hulls named ``<section>/<part>.<n>`` in the sections' order, and
    each section's span of the list (first index, count)."""
    planes = np.array([c.z0 for c in cuts[1:]])
    by_section: list[list[col.Shape]] = [[] for _ in cuts]
    for k, (name, points) in enumerate(pieces):
        p = np.asarray(points, dtype=float) - shift
        s = int(np.searchsorted(planes, 0.5 * (p[:, 2].min() + p[:, 2].max()), side="right"))
        by_section[s].append(col.hull(f"{cuts[s].name}/{name}.{k}", p))
    first = np.cumsum([0] + [len(group) for group in by_section])
    return [s for group in by_section for s in group], {c.name: [int(first[k]), len(by_section[k])] for k, c in enumerate(cuts)}


__all__ = ["CARGO_HALF_X", "CARGO_Y", "CARGO_Z", "MAX_SHAPES", "TUNNEL_BAND", "TUNNEL_CORE", "TUNNEL_DEG", "TUNNEL_DOORS_Z", "TUNNEL_MOUTH_Z",
           "TUNNEL_WALLS", "bow_regions", "clouds", "drum_pieces", "frame_pieces", "in_cargo_bay", "in_tunnel", "section_shapes", "tunnel_axes",
           "tunnel_regions"]
