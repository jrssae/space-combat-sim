"""The Vree Xill's hull as capital modules: its source model's closed bodies (``parts/vree_xill_source.py``) cut into damage sections,
with the collision, the belly battery's seats and the gravity drive's two engines (docs/assets-capital/ships/vree_xill.md).

Authored frame: x to starboard, y up, z aft from the bow; meters. Three pieces turn about the same upright through the ship's middle: the
fixed ``hull``, the ``drive`` ring between its dome and its rim, and the ``hub`` under the belly. Everything here is laid round that
upright, so a place is an angle from the bow, a distance out and a height.
"""

from __future__ import annotations

import functools

import numpy as np

from ..core import collision as col
from ..core.geometry import Mesh
from ..core.seams import EMPTY
from ..styles import Style
from . import Part
from . import capital as cp
from . import vree_xill_rim as rim
from . import vree_xill_source as source

MIDDLE_Z = source.MIDDLE_Z
DRIVE_PIECE, HUB_PIECE = "drive", "hub"
# How many times a body's round bands get twice their corners.
ROUNDS = {"core": 1, "rim": 1, "drive": 1, "battery": 3, "top_dish": 1}
# What each body is painted as above and below; the walls between the bodies are "interior".
ROLES = {"core": ("hull", "hull_dark"), "rim": ("hull", "hull_dark"), "drive": ("ring", "hull_dark"), "battery": ("barrel", "barrel"), "top_dish": ("hull_panel", "hull_panel"),
         "rods": ("fin", "fin"), "rim_blocks": ("steel_low", "steel_low"), "windows": ("window", "window"), "frames": ("steel", "steel_low"), "lanes": ("nozzle_throat", "nozzle_throat")}  # fmt: skip
# Down to where the bright paint of the top reaches: over the rim's outer edge, on the rest to its own foot.
TOP_DOWN_TO = {"rim": -8.3}
BOWL_Y, BOWL_FACING = -62.0, -0.35  # the hub's underside, paler than its collar

# Where the damage sections part: the dome over the bridge, and the drive ring's top and belly.
BRIDGE_Y, DRIVE_Y = 47.2, -10.0

# The battery: fifteen cannons evenly round the hub's flat belly ring, each looking straight down.
CANNONS, CANNON_RING_M, CANNON_Y, BARREL_M, SWING_DEG = 15, 30.6, -68.9, 1.5, 10.0
WEAPON = "vree_antimatter"
DOWN = (0.0, -1.0, 0.0)
# The gravity drive pushes from the middle of its ring: one half of it lights the lanes on top, the other those on the belly.
ENGINES = (("engine_top", "drive_top", 15.0), ("engine_belly", "drive_belly", -55.0))
ENGINE_RADIUS_M = 30.0

WEDGE_POINTS, WEDGE_WAYS = 32, 96


def bearing(p: np.ndarray) -> np.ndarray:
    """How far round points lie from the bow, to starboard, in degrees (-180 to 180)."""
    return np.degrees(np.arctan2(p[..., 0], MIDDLE_Z - p[..., 2]))


def _inside(soup: np.ndarray) -> np.ndarray:
    """The faces that lie on the walls between the bodies, which only show down a joint."""
    r, y = source.reach(soup[..., :3]), soup[..., 1]
    out = np.zeros(len(soup), dtype=bool)
    for line in source.INSIDE_WALLS:
        for (r0, y0), (r1, y1) in zip(line[:-1], line[1:], strict=True):
            on = (np.abs(r - r0) < 0.02) if r0 == r1 else (np.abs(y - y0) < 0.02)
            within = (r > min(r0, r1) - 0.02) & (r < max(r0, r1) + 0.02) & (y > min(y0, y1) - 0.02) & (y < max(y0, y1) + 0.02)
            out |= (on & within).all(axis=1)
    return out


def _roles(name: str, faces: np.ndarray) -> np.ndarray:
    """Each face's paint on one body."""
    above, below = ROLES[name]
    top = faces[..., 1].mean(axis=1) > TOP_DOWN_TO.get(name, 0.0)
    if name == "rim":
        top &= faces[..., 4].mean(axis=1) > -0.9  # the gallery's ceiling is as dark as the belly
    out = np.where(top, above, below).astype(object)
    if name == "battery":
        out[(faces[..., 1].mean(axis=1) < BOWL_Y) & (faces[..., 4].mean(axis=1) < BOWL_FACING)] = "bowl"
    return out


@functools.lru_cache(maxsize=1)
def bodies() -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """Every body of the ship, rounded and shaded, with each face's paint role."""
    out = {}
    for name, soup in source.solids().items():
        turned = name in ROUNDS
        faces = source.shaded(source.rounded(soup, ROUNDS[name]) if turned else soup, turned)
        role = _roles(name, faces)
        if turned:
            role[_inside(faces)] = "interior"
        out[name] = (faces, role)
    return out


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """The ship cut into its modules, by name: the faces and their roles. The rim is cut in four, crosswise and along the middle line."""
    all_bodies = bodies()

    def cut(names: tuple[str, ...], *planes: tuple[int, float, bool]) -> tuple[np.ndarray, np.ndarray]:
        soups, roles = [], []
        for name in names:
            faces, role = all_bodies[name]
            for kind in sorted(set(role)):
                own = faces[role == kind]
                for axis, at, above in planes:
                    own = source.clipped(own, axis, at, above)
                soups.append(own)
                roles.append(np.full(len(own), kind, dtype=object))
        return np.concatenate(soups), np.concatenate(roles)

    band = ("rim", "rim_blocks")
    return {
        "dome": cut(("core", "top_dish"), (1, BRIDGE_Y, True)),
        "core": cut(("core", "top_dish"), (1, BRIDGE_Y, False)),
        "rods": all_bodies["rods"],
        "rim_fore_r": cut(band, (2, MIDDLE_Z, False), (0, 0.0, True)), "rim_fore_l": cut(band, (2, MIDDLE_Z, False), (0, 0.0, False)),
        "rim_aft_r": cut(band, (2, MIDDLE_Z, True), (0, 0.0, True)), "rim_aft_l": cut(band, (2, MIDDLE_Z, True), (0, 0.0, False)),
        "drive_top": cut(("drive", "frames"), (1, DRIVE_Y, True)), "drive_belly": cut(("drive", "frames"), (1, DRIVE_Y, False)),
        "lanes_top": cut(("lanes",), (1, DRIVE_Y, True)), "lanes_belly": cut(("lanes",), (1, DRIVE_Y, False)),
        "battery": cut(("battery", "windows")),
    }  # fmt: skip


SECTION_OF = {"dome": "bridge", "core": "reactor", "rods": "reactor", "lanes_top": "drive_top", "lanes_belly": "drive_belly"}
UNCOVERED = ("rods", "lanes_top", "lanes_belly")  # thin fins on the belly plate, and floors that lie on the drive ring: shots pass through them


def _mesh(soup: np.ndarray, role: np.ndarray, s: Style) -> Mesh:
    """A soup with normals as a mesh in its faces' paints; corners alike in place and normal are one vertex, so neighbors unwrap into
    one chart."""
    names = sorted(set(role))
    index = {r: k for k, r in enumerate(names)}
    corners = soup.reshape(-1, 6)
    keys = np.column_stack([np.round(corners[:, :3] / 1e-3), np.round(corners[:, 3:] / 0.02)]).astype(np.int64)
    _, first, faces = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    vertices, normals = corners[first, :3], corners[first, 3:]
    normals = normals / np.maximum(np.sqrt((normals * normals).sum(axis=1, keepdims=True)), 1e-12)
    faces = faces.reshape(-1, 3)
    at = vertices[faces]
    cross = np.cross(at[:, 1] - at[:, 0], at[:, 2] - at[:, 0])
    keep = np.sqrt((cross * cross).sum(axis=1)) > 1e-4
    return Mesh(vertices, faces[keep], np.array([index[r] for r in role])[keep], tuple(s.material(r) for r in names), vertex_normal=normals)


# --- the collision ------------------------------------------------------------------------------------------------------------------
def _wedges(name: str, points: np.ndarray, count: int, start: float = -180.0, span: float = 360.0) -> list[col.Shape]:
    """Convex hulls round ``points`` (their outline from the upright), one a slice of the way round."""
    r, y = source.reach(points), points[..., 1]
    lean = np.radians(np.arange(0.0, 360.0, 45.0))
    flat = np.column_stack([r.reshape(-1), y.reshape(-1)])
    outline = np.unique(np.round(flat[np.unique(np.argmax(flat @ np.stack([np.cos(lean), np.sin(lean)]), axis=0))], 3), axis=0)
    out = []
    for k in range(count):
        turn = np.radians(start + span * (k + np.linspace(0.0, 1.0, 4)) / count)
        ring = np.concatenate([np.column_stack([a * np.sin(turn), np.full(4, h), MIDDLE_Z - a * np.cos(turn)]) for a, h in outline])
        out.append(col.hull(f"{name}_{k}", ring, WEDGE_POINTS, strict=False))
    return out


def _whole(name: str, points: np.ndarray) -> col.Shape:
    """One convex hull round points, from the corners farthest out some way round."""
    points = np.unique(np.round(points.reshape(-1, 3), 3), axis=0)
    k = np.arange(WEDGE_WAYS) + 0.5
    height, turn = 1.0 - 2.0 * k / WEDGE_WAYS, np.pi * (1.0 + 5.0**0.5) * k
    flat = np.sqrt(1.0 - height * height)
    ways = np.stack([np.cos(turn) * flat, height, np.sin(turn) * flat], axis=1)
    return col.hull(name, points[np.unique(np.argmax(points @ ways.T, axis=0))], WEDGE_POINTS, strict=False)


def _shapes(key: str, soup: np.ndarray) -> list[col.Shape]:
    p = soup[..., :3]
    y = p[..., 1]
    if key.startswith("rim"):
        start = {"rim_fore_r": 0.0, "rim_aft_r": 90.0, "rim_aft_l": -180.0, "rim_fore_l": -90.0}[key]
        return _wedges(key, p, 4, start, 90.0)
    if key.startswith("drive"):
        # The ring's skin only: its inner walls reach across to the other half.
        own = p[(y > 0.0) if key == "drive_top" else (y < -37.0)]
        return _wedges(key, own.reshape(-1, 3), 8)
    if key == "core":
        # The belly plate's shaft, the wider one over it, and the dome's foot.
        step = source.CORE_INSIDE[1][1]
        return [_whole("core_plate", p[y < step + 0.1]), _whole("core_shaft", p[(y > step - 0.1) & (y < 26.0)]), _whole("core_foot", p[y > 25.0])]
    return [_whole(key, p)]


# --- the battery and the drive ------------------------------------------------------------------------------------------------------
def cannon_place(k: int) -> tuple[tuple[float, float, float], tuple[float, float, float]]:
    """The seat of cannon ``k`` (1 to 15, from the bow round by starboard) and the way out from the upright there."""
    turn = 2.0 * np.pi * (k - 1) / CANNONS
    out = (round(float(np.sin(turn)), 6), 0.0, round(float(-np.cos(turn)), 6))
    return (round(CANNON_RING_M * out[0], 3), CANNON_Y, round(MIDDLE_Z + CANNON_RING_M * out[2], 3)), out


def battery_points() -> list[cp.Hardpoint]:
    """Every cannon's seat and its mount: fixed straight down, with a little swing round that line."""
    params = {"weapon": WEAPON, "traverse_deg": SWING_DEG, "elevation_deg": [-SWING_DEG, SWING_DEG], "barrel_m": BARREL_M, "barrels": 1}
    out = []
    for k in range(1, CANNONS + 1):
        at, way = cannon_place(k)
        out += [cp.Hardpoint(f"cannon_{k}_seat", cp.SEAT, at, DOWN, way, {}), cp.Hardpoint(f"cannon_{k}", cp.TURRET, at, DOWN, way, dict(params))]
    return out


def engine_points(key: str) -> list[cp.Hardpoint]:
    return [cp.Hardpoint(name, cp.ENGINE, (0.0, y, MIDDLE_Z), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"share": 0.5, "radius_m": ENGINE_RADIUS_M})
            for name, section, y in ENGINES if section == key]  # fmt: skip


def modules(s: Style) -> list[cp.Module]:
    """Every module in its place and section, all built as authored: the rim's quarters are cut from the model, not mirrored."""
    out = []
    for quarter, mesh in rim.meshes(s).items():
        part = Part(f"rim_lights_{quarter}", mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "", EMPTY)
        out.append(cp.Module(part, (), (), None, cp.LONE, 1.0, f"rim_{quarter}", cp.SKIN_NONE, False))
    for key, (soup, role) in regions().items():
        mesh = _mesh(soup, role, s)
        part = Part(key, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "", EMPTY)
        points = battery_points() if key == "battery" else engine_points(key)
        covered = key not in UNCOVERED
        out.append(cp.Module(part, tuple(_shapes(key, soup)) if covered else (), tuple(points), None, cp.LONE, 1.0, SECTION_OF.get(key, key), cp.SKIN_NONE, covered))
    return out


__all__ = ["CANNONS", "DRIVE_PIECE", "HUB_PIECE", "MIDDLE_Z", "SWING_DEG", "battery_points", "bearing", "bodies", "cannon_place", "engine_points", "modules", "regions"]
