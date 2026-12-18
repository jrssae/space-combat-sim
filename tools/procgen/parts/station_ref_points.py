"""The reference station's hardpoints (``assets/babylon5_station_ref.py``): the 8 km station's, name for name
(``station_hardpoints.py``), moved onto this model.

The bays are this model's own: its shut Cobra hatches, its docking tunnel up to the shut doors, its cargo bay. Mounts, lights and tour
points are the 8 km station's, carried over section by section along the axis and grown with it, then set on this model's skin.
Built in the station frame (meters, x to starboard, y up, z aft from the bow tip) and written in the frame of the piece that
carries them, as the 8 km station's are.
"""

from __future__ import annotations

import math
from collections.abc import Mapping, Sequence

import numpy as np

from ..core import collision as col
from . import station_hardpoints as sh
from . import station_ref as ref
from . import station_ref_cobra as cobra
from . import station_ref_cobra_hall as cobra_hall
from . import station_ref_collision as sc
from . import station_ref_cargo_doors as cargo_doors
from . import station_ref_docking as docking
from . import station_ref_lights as rl
from ..core.portable_math import hypot
from .station_hardpoints import DRUM, FRAME, Frames, _arm_axes, _arm_turn, _r

SCALE = ref.LENGTH_M / 8000.0  # how much longer than the 8 km station
# The Cobra hatches on an arm's outer face (``station_ref_cobra``): seven, the foremost, under the arm's neck, shut; the six aft of it
# open onto the launch hall. Their pitch along the arm, the face's radius and half an opening (across the arm, along it).
HATCHES, FIRST_HATCH = cobra.HATCHES, cobra.FIRST_HATCH
HATCH_PITCH_M, HATCH_R, HATCH_HALF = cobra.PITCH_M, 659.7, cobra.OPEN_HALF
ARM_HALF_M, ARM_FACE_HALF_M = 113.0, 48.0  # the arm's half width at the row, and its flat outer face's
# The docking tunnel: a ship ends its lane this far short of the tunnel's back wall, in the bay behind the inner doors.
DOORS_CLEAR_M = 12.0
APPROACH_M = sh.APPROACH_M
# The way into the cargo bay: its middle's height, the free throat, where a pod leaves the world.
CARGO_MID_Y = 826.0
CARGO_CLEAR_X, CARGO_CLEAR_Y, POD_HALF_M = 64.0, (793.0, 860.0), 50.0
FRAME_CLEAR_M = 2.0  # how near the frame a dropping fighter may pass
ARM_HEAD_Z = 2230.0  # the middle of the arms' heads, whose slanted sides carry the light pulse cannons
TOWER_Z = 1395.0  # the bow's tower, with an interceptor on its top
VANE_Z = (10130.0, 10995.0, 11862.0)  # the middles of the three pairs of vanes
PAD_M = 9.0  # half the flat spot looked for under a mount
MOUNTS_APART_M = 60.0
BURIED_M = 64.0  # how far above a mount's spot it is checked for collision shapes in the way


# --- the model's skin ------------------------------------------------------------------------------------------------------------


class Skin:
    """A piece's triangles (station frame), asked where a ray first meets them."""

    def __init__(self, triangles: np.ndarray) -> None:
        self.triangles = np.asarray(triangles, dtype=float)

    def hits(self, origins: np.ndarray, direction: Sequence[float]) -> tuple[np.ndarray, np.ndarray]:
        """How far along ``direction`` each ray goes to its first triangle (infinite: none), and that triangle's normal, turned
        against the ray."""
        d = np.asarray(direction, dtype=float) / np.linalg.norm(direction)
        u = np.cross(d, [0.0, 0.0, 1.0] if abs(d[2]) < 0.9 else [1.0, 0.0, 0.0])
        u /= np.linalg.norm(u)
        basis = np.stack([u, np.cross(d, u), d])
        o = np.asarray(origins, dtype=float).reshape(-1, 3) @ basis.T
        flat = self.triangles @ basis[:2].T
        near = np.all((flat.max(axis=1) >= o[:, :2].min(axis=0)) & (flat.min(axis=1) <= o[:, :2].max(axis=0)), axis=1)
        tris = self.triangles[near] @ basis.T
        reach, normals = np.full(len(o), np.inf), np.tile(-d, (len(o), 1))
        e1, e2 = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
        n = np.cross(e1, e2)
        real = np.abs(n[:, 2]) > 1e-9 * np.maximum(np.linalg.norm(n, axis=1), 1e-30)
        tris, e1, e2, n = tris[real], e1[real], e2[real], n[real]
        for k, p in enumerate(o):
            s = p[:2] - tris[:, 0, :2]
            a = (s[:, 0] * e2[:, 1] - s[:, 1] * e2[:, 0]) / n[:, 2]
            b = (e1[:, 0] * s[:, 1] - e1[:, 1] * s[:, 0]) / n[:, 2]
            t = tris[:, 0, 2] + a * e1[:, 2] + b * e2[:, 2] - p[2]
            ok = np.flatnonzero((a >= -1e-9) & (b >= -1e-9) & (a + b <= 1.0 + 1e-9) & (t >= 0.0))
            if len(ok):
                first = ok[np.argmin(t[ok])]
                reach[k] = t[first]
                facing = n[first] / np.linalg.norm(n[first])
                normals[k] = (facing if facing[2] < 0.0 else -facing) @ basis
        return reach, normals

    def drop(self, at: Sequence[float], inward: Sequence[float], back_m: float = 1500.0) -> tuple[np.ndarray, np.ndarray]:
        """The skin under a point: where a ray through it along ``inward``, from ``back_m`` outside, first lands, and the normal."""
        d = np.asarray(inward, dtype=float) / np.linalg.norm(inward)
        start = np.asarray(at, dtype=float) - back_m * d
        reach, normals = self.hits(start[None], d)
        if not np.isfinite(reach[0]):
            raise ValueError(f"no skin under {np.round(at, 1).tolist()} along {np.round(d, 3).tolist()}")
        return start + reach[0] * d, normals[0]

    def seat(self, at: Sequence[float], inward: Sequence[float], search_m: float = 45.0,
             cover: Sequence[col.Shape] = (), taken: Sequence[np.ndarray] = ()) -> tuple[np.ndarray, np.ndarray]:
        """The flattest spot of skin near a point for something to stand on: its middle and its normal (the plane through the pad's
        own points). Of spots about as flat, the nearest, and the one the collision shapes ``cover`` bury least; none
        within ``MOUNTS_APART_M`` of the places ``taken``."""
        d = np.asarray(inward, dtype=float) / np.linalg.norm(inward)
        along = np.array([0.0, 0.0, 1.0]) if abs(d[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
        along = along - d * (along @ d)
        along /= np.linalg.norm(along)
        across = np.cross(d, along)
        steps = np.arange(-search_m, search_m + 0.1, 0.5 * PAD_M)
        n = len(steps)
        grid = np.array([a * along + b * across for a in steps for b in steps])
        reach = self.hits(np.asarray(at, dtype=float) + grid - 1500.0 * d, d)[0].reshape(n, n)
        out = np.arange(4.0, BURIED_M, 4.0)
        best: tuple[float, np.ndarray, np.ndarray] | None = None
        for i in range(2, n - 2):
            for j in range(2, n - 2):
                pad = reach[i - 2 : i + 3, j - 2 : j + 3].ravel()
                if not np.isfinite(pad).all():
                    continue
                own = np.array([[steps[i + a], steps[j + b], 1.0] for a in range(-2, 3) for b in range(-2, 3)])
                plane = np.linalg.lstsq(own, pad, rcond=None)[0]
                rough = float(np.abs(own @ plane - pad).max())
                cost = max(rough, 0.5) + 0.05 * math.hypot(steps[i], steps[j]) + 2.0 * math.hypot(plane[0], plane[1])
                if best is not None and cost >= best[0]:
                    continue
                normal = plane[0] * along + plane[1] * across - d
                spot = np.asarray(at, dtype=float) + steps[i] * along + steps[j] * across + (reach[i, j] - 1500.0) * d
                if any(np.linalg.norm(spot - other) < MOUNTS_APART_M for other in taken):
                    continue
                if cover:
                    rod = spot + out[:, None] * normal / np.linalg.norm(normal)
                    cost += float(_covered(rod, cover).sum())
                if best is None or cost < best[0]:
                    best = (cost, spot, normal / np.linalg.norm(normal))
        if best is None:
            raise ValueError(f"no flat skin near {np.round(at, 1).tolist()}")
        return best[1], best[2]


def _covered(points: np.ndarray, shapes: Sequence[col.Shape]) -> np.ndarray:
    """Which points lie inside any of the shapes."""
    inside = np.zeros(len(points), dtype=bool)
    for shape in shapes:
        lo, hi = shape.bounds()
        near = np.flatnonzero(~inside & np.all((points >= lo) & (points <= hi), axis=1))
        if len(near):
            inside[near] = shape.distance(points[near]) <= 0.0
    return inside


# --- from the 8 km station to this one --------------------------------------------------------------------------------------------


class Map:
    """Where a point of the 8 km station lies on this one: along the axis by section, outward by the one scale."""

    def __init__(self, planes: Mapping[str, Sequence[tuple[float, float]]]) -> None:
        self.knots = {body: ([0.0, *(old for _, old in pairs), 8000.0], [0.0, *(new * SCALE for new, _ in pairs), 8000.0 * SCALE])
                      for body, pairs in planes.items()}

    def z(self, body: str, z: float) -> float:
        old, new = self.knots[body]
        if z < 0.0 or z > 8000.0:
            return z * SCALE if z < 0.0 else new[-1] + (z - 8000.0) * SCALE
        return float(np.interp(z, old, new))

    def point(self, body: str, p: Sequence[float]) -> np.ndarray:
        return np.array([p[0] * SCALE, p[1] * SCALE, self.z(body, p[2])])


def surface_velocity(p: Sequence[float]) -> list[float]:
    """The drum's surface velocity at ``p`` (drum frame, the axis +z)."""
    return _r(ref.DRUM_SPIN_RAD_S * np.cross([0.0, 0.0, 1.0], [p[0], p[1], 0.0]))


# --- the bays --------------------------------------------------------------------------------------------------------------------


def hatch_centres() -> list[float]:
    """The middles of the six hatches launched from, along the arm, the one nearest the bow first."""
    return cobra.door_centres()


def cobra_bays(f: Frames) -> list[dict]:
    """The 24 launch doors with the 8 km station's names, six an arm: each door in its hatch (``station_ref_cobra``) with its two
    leaves, the hang point over it (the rail from where a fighter hangs in its carriage to the door), the release past the frames, and
    the second wave's slot on the track a slot aft, from which the whole track moves it forward over the door (``conveyor``)."""
    out = []
    for arm, (name, angle) in enumerate(zip(sh.ARM_NAMES, sc.ARMS, strict=True)):
        turn = _arm_turn(angle)
        wing = sh.WINGS[arm]

        def at(x: float, r: float, z: float, turn: np.ndarray = turn) -> np.ndarray:
            return turn @ np.array([x, r, z])

        radial, across = turn @ np.array([0.0, 1.0, 0.0]), turn @ np.array([1.0, 0.0, 0.0])
        leaves = [{"leaf": side, "slide": _r(sx * across), "travel_m": round(cobra.LEAF_TRAVEL, 4), "reach_m": round(cobra.LEAF_REACH, 4)}
                  for side, sx in (("r", 1.0), ("l", -1.0))]
        for door, z in enumerate(hatch_centres()):
            release = at(0.0, cobra.RELEASE_R, z)
            path = [at(0.0, cobra.HANG_R, z + cobra.TRACK_SLOT_M), at(0.0, cobra.HANG_R, z)]
            out.append({
                "name": f"cobra_bay_{wing}_{door + 1}", "wing": wing, "arm": name, "door_number": door + 1, "body": DRUM,
                "door": f.to(DRUM, at(0.0, cobra.DOOR_R, z)), "door_half_m": list(HATCH_HALF), "normal": _r(radial),
                "across": _r(across), "leaves": leaves,
                "rail_start": f.to(DRUM, path[-1]), "rail_end": f.to(DRUM, at(0.0, cobra.DOOR_R, z)),
                "release": f.to(DRUM, release), "release_direction": _r(radial), "surface_velocity": surface_velocity(release),
                "forward": [0.0, 0.0, -1.0], "up": _r(-radial),
                "staging": f.to(DRUM, path[0]), "staging_path": [f.to(DRUM, p) for p in path], "conveyor": True,
            })
    return out


def blocked_sectors(shapes: Sequence[col.Shape], centres: Sequence[float], radius: float, clear_m: float, step_deg: float = 0.5
                    ) -> list[list[float]]:
    """The arm angles at which a Starfury's box, going radially out from ``radius`` over any of the doors, would come within
    ``FRAME_CLEAR_M`` of the frame's ``shapes`` before it is ``clear_m`` out; widened by the margin each side."""
    half_span, half_length = sh.FURY_HALF
    t = np.arange(0.0, clear_m + 1e-6, 8.0)
    zs = np.array([z + d for z in centres for d in (-half_length, half_length)])
    angles = np.arange(0.0, 360.0, step_deg)
    theta = np.radians(angles)
    n, tangent = np.stack([np.cos(theta), np.sin(theta)], axis=1), np.stack([np.sin(theta), -np.cos(theta)], axis=1)
    xy = (n[:, None, None] * (radius + t)[None, :, None, None] + tangent[:, None, None] * np.array([-half_span, 0.0, half_span])[None, None, :, None])
    xy = xy.reshape(len(angles), -1, 2)
    blocked = np.zeros(len(angles), dtype=bool)
    for k in range(len(angles)):
        pts = np.concatenate([np.column_stack([xy[k], np.full(len(xy[k]), z)]) for z in zs])
        blocked[k] = any(float(s.distance(pts).min()) < FRAME_CLEAR_M for s in shapes)
    sectors = []
    for k in np.flatnonzero(blocked & ~np.roll(blocked, 1)):
        end = k
        while blocked[(end + 1) % len(angles)] and (end + 1) % len(angles) != k:
            end += 1
        a0, a1 = angles[k] - sh.CLEAR_MARGIN_DEG, angles[end % len(angles)] + step_deg + sh.CLEAR_MARGIN_DEG
        sectors.append([round(float(a0) % 360.0, 2), round(float(a1) % 360.0, 2)])
    return sectors


def launch_clearance(frame_shapes: Sequence[col.Shape]) -> dict:
    """Where a launch must wait, as the 8 km station gives it: the arm angles at which the frame's collision (``frame_shapes``, in the
    station frame) lies over the doors, and how far out it reaches there."""
    centres = hatch_centres()
    z_lo, z_hi = centres[0] - sh.FURY_HALF[1] - FRAME_CLEAR_M, centres[-1] + sh.FURY_HALF[1] + FRAME_CLEAR_M
    over = [s for s in frame_shapes if s.bounds()[1][2] >= z_lo and s.bounds()[0][2] <= z_hi]
    reach = max((float(hypot(*s.corners()[:, :2].T).max()) for s in over), default=cobra.DOOR_R)
    clear = math.ceil((reach - cobra.DOOR_R) / 10.0) * 10.0 + 10.0
    return {
        "blocked_sectors_deg": blocked_sectors(over, centres, cobra.DOOR_R, clear),
        "clear_distance_m": clear,
        "margin_deg": sh.CLEAR_MARGIN_DEG,
        "ship_clearance_m": FRAME_CLEAR_M,
        "angle": "an arm's outward normal about the drum's axis, from +x toward +y in the frame's coordinates: its cobra_arm.arms[]"
                 ".angle_deg plus the drum's turn (pieces.drum.spin_rad_s x time, about +z); a sector runs from its first angle to its"
                 " second, counter-clockwise, wrapping at 360",
        "applies_to": "every door of the arm (the hatches, z %.0f to %.0f)" % (centres[0] - HATCH_HALF[1], centres[-1] + HATCH_HALF[1]),
    }


def cobra_arm_layout() -> dict:
    """The launch doors' layout on one arm, with the 8 km station's keys: the doors set into the face and the bay under them
    (``station_ref_cobra``), with the deck's narrower well under each door, the track's slot spacing, where the launch arm's bearing
    sits about the hang point (the fighter turns about it) and how far its jaws swing open (``station_ref_cobra_hall``)."""
    centres = hatch_centres()
    row = [centres[0] - 0.5 * HATCH_PITCH_M, centres[-1] + 0.5 * HATCH_PITCH_M]
    x = [-cobra.HALL_HALF_X, cobra.HALL_HALF_X]
    return {
        "frame": "a Cobra arm standing on top of the drum: station frame, x across, y out from the axis, z aft from the bow tip",
        "doors": len(centres), "door_floor_r": cobra.DOOR_R, "door_depth_m": round(cobra.FRAME_TOP_R - cobra.DOOR_R, 4),
        "door_half_m": list(HATCH_HALF), "well_half_m": list(cobra.WELL_HALF), "pitch_m": HATCH_PITCH_M,
        "slot_pitch_m": cobra.TRACK_SLOT_M, "row_z": row, "strip_x": 0.0,
        "centres": [[0.0, round(z, 4)] for z in centres],
        "hall": {"x": x, "z": [round(z, 4) for z in cobra.hall_z()], "floor_r": cobra.DOOR_R, "ceiling_r": cobra.CEILING_R},
        "section": [[-42.0, 497.0], [42.0, 497.0], [ARM_HALF_M, 575.0], [ARM_HALF_M, 617.0], [ARM_FACE_HALF_M, HATCH_R],
                    [-ARM_FACE_HALF_M, HATCH_R], [-ARM_HALF_M, 617.0], [-ARM_HALF_M, 575.0]],
        "creases_x": [-ARM_FACE_HALF_M, ARM_FACE_HALF_M], "hang_r": cobra.HANG_R, "release_r": cobra.RELEASE_R,
        "turn_pivot_m": list(cobra_hall.PIVOT), "jaw_open_deg": cobra_hall.JAW_OPEN_DEG,
        "staging_x": 0.0, "staging_r": cobra.HANG_R,
        "arms": [{"name": n, "wing": w, "angle_deg": a, "bow_view_deg": b, "bays": [f"cobra_bay_{w}_{k + 1}" for k in range(len(centres))]}
                 for n, w, a, b in zip(sh.ARM_NAMES, sh.WINGS, sc.ARMS, sh.BOW_VIEW_DEG, strict=True)],
    }


def tunnel_outline() -> list[np.ndarray]:
    """The docking mouth's free outline about the axis (x, y): the wide band across the taller core, turned as the tunnel is."""
    (a, b), (c, d) = sc.TUNNEL_BAND, sc.TUNNEL_CORE
    corner = [(a, b), (c, b), (c, d)]
    local = corner + [(-x, y) for x, y in reversed(corner)] + [(-x, -y) for x, y in corner] + [(x, -y) for x, y in reversed(corner)]
    long, short = sc.tunnel_axes()
    return [(x * long + y * short)[:2] for x, y in local]


def main_docking_bay(f: Frames) -> dict:
    """The main docking bay: along the axis from far ahead, through the mouth and down the tunnel, through the inner doors
    (``station_ref_docking``) into the bay behind them, ending short of the tunnel's back wall (the ``airlock``). The leaves slide
    ``main_docking_bay_doors_open_m`` along ``up``; ``up`` and ``across`` are the opening's, turned 45 degrees about the axis."""
    far, near = APPROACH_M
    end = sc.TUNNEL_DOORS_Z - DOORS_CLEAR_M
    long, short = sc.tunnel_axes()

    def on(z: float) -> list[float]:
        return f.to(DRUM, (0.0, 0.0, z))

    mouth = sc.TUNNEL_MOUTH_Z
    return {
        "name": "main_docking_bay",
        "body": DRUM,
        "main_docking_bay_approach": [on(mouth - far), on(mouth - near)],
        "main_docking_bay_mouth": on(mouth),
        "main_docking_bay_doors": on(docking.DOORS_Z),
        "main_docking_bay_doors_open_m": round(docking.OPEN_M, 3),
        "main_docking_bay_airlock": on(end),
        "main_docking_bay_path": [on(mouth - far), on(mouth - near), on(mouth), on(end)],
        "main_docking_bay_clear_half_m": [sc.TUNNEL_BAND[0], sc.TUNNEL_CORE[1]],
        "main_docking_bay_opening": [_r(p) for p in tunnel_outline()],
        "main_docking_bay_void_half_m": list(sc.TUNNEL_WALLS),
        "axis": [0.0, 0.0, 1.0],
        "up": _r(short),
        "across": _r(long),
        "spin_axis": [0.0, 0.0, 1.0],
        "spin_rad_s": ref.DRUM_SPIN_RAD_S,
        "pivot": _r(f.drum - f.frame),
        "spin_source": "pieces.drum: axis, spin_rad_s, pivot",
    }


def cargo_bay(f: Frames) -> dict:
    """The cargo bay in the frame's bow: a Saturn holds ahead of the bow tip, as far out as at the 8 km station, and its pods fly
    between the prongs into the bay, through its doors (``station_ref_cargo_doors``: their plane, how far each leaf slides, the
    way the starboard leaf slides) into the room behind them, where they leave or enter the world."""
    y, (front, back) = CARGO_MID_Y, sc.CARGO_Z

    def on(z: float) -> list[float]:
        return f.to(FRAME, (0.0, y, z))

    entry = on(back - POD_HALF_M)
    return {
        "name": "cargo_bay",
        "body": FRAME,
        "cargo_bay_approach": [on(sh.ZG_APPROACH_Z), on(sh.ZG_HOLD_Z)],
        "cargo_bay_hold": on(sh.ZG_HOLD_Z),
        "cargo_bay_hold_forward": [0.0, 0.0, 1.0],
        "cargo_bay_release": on(sh.ZG_RELEASE_Z),
        "cargo_bay_path": [on(sh.ZG_RELEASE_Z), on(sh.ZG_SLOT_Z), on(front - 100.0), on(front), entry],
        "cargo_bay_entry": entry,
        "cargo_bay_clear_min": f.to(FRAME, (-CARGO_CLEAR_X, CARGO_CLEAR_Y[0], front)),
        "cargo_bay_clear_max": f.to(FRAME, (CARGO_CLEAR_X, CARGO_CLEAR_Y[1], back - 2.0)),
        "cargo_bay_doors": on(cargo_doors.DOORS_Z),
        "cargo_bay_doors_open_m": round(cargo_doors.OPEN_M, 3),
        "cargo_bay_doors_across": [1.0, 0.0, 0.0],
        "axis": [0.0, 0.0, 1.0],
        "up": [0.0, 1.0, 0.0],
    }


# --- mounts, lights, tour ---------------------------------------------------------------------------------------------------------


def _inward(body: str, p: Sequence[float]) -> np.ndarray:
    """The way to the hull from outside it: to the axis on the drum, straight down on the spine."""
    return -np.array([p[0], p[1], 0.0]) / math.hypot(p[0], p[1]) if body == DRUM else np.array([0.0, -1.0, 0.0])


def grid_mounts(f: Frames, skins: Mapping[str, Skin], to: Map, cover: Mapping[str, Sequence[col.Shape]]) -> list[dict]:
    """The 23 mounts, each on the flattest skin near its place that the piece's collision shapes (``cover``) leave free, standing
    square to it: a buried mount could not be hit."""
    out: list[dict] = []
    spots: dict[str, list[np.ndarray]] = {DRUM: [], FRAME: []}
    for name, kind, body, p, up in sh.GRID_MOUNTS:
        at = to.point(body, p)
        inward = _inward(body, p)
        if body == DRUM and kind == sh.LIGHT:  # on the head's slanted sides, either side of its flat top
            radial = np.round(np.asarray(p[:2]) / math.hypot(*p[:2]))
            across = np.asarray(p[:2]) - radial * (np.asarray(p[:2]) @ radial)
            at = np.array([*(radial * 830.0 + across / np.linalg.norm(across) * 125.0), ARM_HEAD_Z])
            inward = np.array([*-radial, 0.0])
        elif name == "I5":
            at[2] = TOWER_Z
        spot, normal = skins[body].seat(at, inward, 12.0 if name == "I5" else 45.0 if body == DRUM else 90.0, cover[body], spots[body])
        spots[body].append(spot)
        out.append({"name": name, "kind": kind, "body": body, "position": f.to(body, spot), "up": _r(normal)})
    return out


def _tips(points: np.ndarray, near: Sequence[float], direction: Sequence[float], reach: float) -> np.ndarray:
    """The outermost point along ``direction`` of what lies within ``reach`` of ``near`` square to it."""
    d = np.asarray(direction, dtype=float)
    off = points - np.asarray(near, dtype=float)
    mine = points[np.linalg.norm(off - (off @ d)[:, None] * d, axis=1) < reach]
    return mine[int(np.argmax(mine @ d))]


def _beacon(name: str, frame: np.ndarray) -> np.ndarray:
    """A beacon's place on this model: the prongs' tips, the vanes' tips, the reactor's aft end."""
    sx = -1.0 if "port" in name else 1.0
    if name.startswith("beacon_bow"):
        side = frame[frame[:, 0] * sx > 0.0]
        return side[int(np.argmin(side[:, 2]))]
    if name.startswith("beacon_vane"):
        up = 1.0 if name.endswith("top") else -1.0
        z = VANE_Z[int(name.split("_")[3]) - 1]
        mine = frame[(np.abs(frame[:, 2] - z) < 420.0) & (frame[:, 0] * sx > 0.0)]
        return _tips(mine, (sx * 1372.0, 0.0, z), (0.0, up, 0.0), 420.0)
    end = frame[frame[:, 2] > frame[:, 2].max() - 6.0]
    return end[int(np.argmax(end[:, 1]))]  # the top of its rim


def _placed(light: dict, skins: Mapping[str, Skin], to: Map, cloud: np.ndarray) -> np.ndarray:
    """Where one of the 8 km station's drawn lights or bay lamps sits here."""
    name, body, p = light["name"], light["body"], np.asarray(light["position"], dtype=float)
    long, short = sc.tunnel_axes()
    if light["kind"] == "beacon":
        return _beacon(name, cloud)
    if name.startswith("nav_arm"):
        u, t = _arm_axes(float(name.split("_")[2]))
        side = math.copysign(1.0, float(p @ t))
        z = to.z(body, float(p[2]))
        if "crease" in name:
            return skins[body].drop(u * HATCH_R + t * side * (ARM_FACE_HALF_M - 3.0) + [0.0, 0.0, z], -u, 60.0)[0]
        return skins[body].drop(u * 596.0 + t * side * ARM_HALF_M + [0.0, 0.0, z], -side * t, 60.0)[0]
    if name.startswith("main_docking_bay_red"):
        return np.array([0.0, 0.0, sc.TUNNEL_MOUTH_Z + 45.0 if name.endswith("1") else sc.TUNNEL_DOORS_Z - 60.0])
    if name.startswith("main_docking_bay_entrance"):
        half = (36.6222, 15.0222)  # the 8 km station's mouth, which its lamps ring
        local = long * p[0] / half[0] * sc.TUNNEL_WALLS[0] + short * p[1] / half[1] * sc.TUNNEL_WALLS[1]
        return skins[body].drop(local + [0.0, 0.0, sc.TUNNEL_MOUTH_Z], (0.0, 0.0, 1.0), 40.0)[0]
    if name.startswith("cargo_bay_red"):
        return np.array([0.0, CARGO_MID_Y, 1180.0 if name.endswith("1") else 1330.0])
    if name.startswith("cargo_bay_mouth"):
        y = CARGO_MID_Y + (46.0 if p[1] > sh.sd.ZG_CENTRE_Y else -46.0)
        return skins[body].drop((math.copysign(sc.CARGO_HALF_X - 10.0, p[0]), y, sc.CARGO_Z[0]), (0.0, 0.0, 1.0), 40.0)[0]
    return skins[body].drop(to.point(body, p), _inward(body, p))[0]


def lights(f: Frames, skins: Mapping[str, Skin], to: Map, clouds: Mapping[str, np.ndarray]) -> list[dict]:
    """The 8 km station's lights, name for name but for those this model leaves out (``station_ref_lights.DROPPED``), on this model's skin, their markers and throws grown with it, restyled as the
    lighting references show them here; then the lights the references add (``station_ref_lights``). A carried-over flood's
    fixture is the skin nearest its carried-over place, turned to the carried-over spot it lit."""
    here = Frames(np.zeros(3), np.zeros(3))
    doors = cobra_bays(here)
    bays = {f"bay_light_{b['wing']}_{b['door_number']}": b["door"] for b in doors}
    out = []
    for light in sh.lights(here):
        if light["name"].startswith(rl.DROPPED):
            continue
        body = light["body"]
        made = dict(light)
        if light["kind"] == "flood":
            p, d = np.asarray(light["position"]), np.asarray(light["direction"])
            aim = to.point(body, p + d * 0.7 * light["range_m"])
            at = to.point(body, p)
            cloud = clouds[body]
            spot = cloud[int(np.argmin(np.linalg.norm(cloud - at, axis=1)))]
            made["direction"] = _r((aim - spot) / np.linalg.norm(aim - spot))
            made["range_m"] = round(light["range_m"] * SCALE, 1)
        else:
            spot = np.asarray(bays[light["name"]]) if light["name"] in bays else _placed(light, skins, to, clouds[body])
        if "marker" in light:
            made["marker"] = {**light["marker"], "radius_m": round(light["marker"]["radius_m"] * SCALE, 3)}
        made["position"] = f.to(body, spot)
        out.append(rl.restyle(made))
    return out + rl.extra(skins, doors, f)


def tour_points(f: Frames, to: Map) -> list[dict]:
    """The tour's stops: each looks at its subject here from where the 8 km station's stood to it, grown with the station."""
    subjects = {"main_docking_bay": (0.0, 0.0, sc.TUNNEL_MOUTH_Z), "cargo_bay": (0.0, CARGO_MID_Y, sc.CARGO_Z[0]),
                "cobra_arm": (0.0, HATCH_R, hatch_centres()[2])}
    out = []
    for stop in sh.tour_points(Frames(np.zeros(3), np.zeros(3))):
        body = stop["body"]
        old = np.asarray(stop["look_at"])
        aim = np.asarray(subjects.get(stop["name"], to.point(body, old)), dtype=float)
        at = aim + SCALE * (np.asarray(stop["position"]) - old)
        out.append({"name": stop["name"], "body": body, "position": f.to(body, at), "look_at": f.to(body, aim),
                    "direction": _r((aim - at) / np.linalg.norm(aim - at))})
    return out


def section(f: Frames, planes: Mapping[str, Sequence[tuple[float, float]]], triangles: Mapping[str, np.ndarray],
            clouds: Mapping[str, np.ndarray], shapes: Mapping[str, Sequence[col.Shape]], boxes: Mapping[str, Mapping[str, tuple]]) -> dict:
    """The manifest's ``hardpoints``. ``planes``: each piece's cut planes as (this model, the 8 km station), both on an 8 km length;
    ``triangles`` and ``clouds`` each piece's mesh and points on it, ``shapes`` its collision, all in the station frame;
    ``boxes`` each piece's section boxes in its own frame."""
    skins = {body: Skin(t) for body, t in triangles.items()}
    to = Map(planes)
    return {
        "frames": {"drum": "the drum's frame: on the axis at the drum's pivot, turning with it", "frame": "the asset's frame"},
        "spin_rad_s": ref.DRUM_SPIN_RAD_S,
        "cobra_bays": cobra_bays(f),
        "cobra_arm": cobra_arm_layout(),
        "launch_clearance": launch_clearance(shapes["frame"]),
        "main_docking_bay": main_docking_bay(f),
        "cargo_bay": cargo_bay(f),
        "grid_mounts": grid_mounts(f, skins, to, shapes),
        "lights": lights(f, skins, to, clouds),
        "tour_points": tour_points(f, to),
        "damage_sections": sh.damage_sections(boxes),
    }


__all__ = ["HATCHES", "HATCH_PITCH_M", "HATCH_R", "SCALE", "Map", "Skin", "blocked_sectors",
           "cargo_bay", "cobra_arm_layout", "cobra_bays", "grid_mounts", "hatch_centres", "launch_clearance", "lights", "main_docking_bay", "section",
           "surface_velocity", "tour_points", "tunnel_outline"]
