"""The EA Nova's hull as capital modules: its source model's own faces (``parts/ea_nova_source.py``) sorted into damage sections, with
the collision, the launch bay's hall, the engines and the paint by part laid out on the measured shells (``parts/ea_nova_data``;
docs/assets-capital/ships/ea_nova.md). The guns, which the model does not have, are ``parts/ea_nova_guns.py``'s.

Authored frame: x to starboard, y up from the spine's axis, z aft from the nose boom's tip; meters. Every shell is drawn on its own
side (no mirrored twins: the bow's two sides differ). The spine is one shell from the bow to the engine housing, cut where the
sections part.
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence

import numpy as np

from ..core import collision as col
from ..core.geometry import Mesh
from ..core.markings import Marking, Vec3
from ..core.portable_math import hypot
from ..styles import Style
from . import Part
from . import capital as cp
from . import ea_nova_source as source

LENGTH_M = 1455.0
HULL_POINTS = 32  # a collision hull keeps at most this many corners
SPINE_CUTS = (("spine_fore", 541.0), ("hangar", 717.6), ("spine_mid", 900.0), ("spine_aft", 1e9))
# The spine's collision, cell by cell: (x from and to, y from and to, z from and to), and the hull round what the shell has there. A cell
# off the center is mirrored to port, one off the axis below it.
CORE_CELLS: dict[str, tuple[tuple[float, float, float, float, float, float], ...]] = {
    "spine_fore": ((-38.2, 38.2, -43.6, 43.6, 320.0, 541.0), (19.5, 54.2, 41.3, 55.8, 347.3, 502.8), (-54.2, 54.2, 41.3, 55.8, 240.0, 347.3), (-54.2, 54.2, -55.8, -41.3, 320.0, 347.3),
                   (-54.2, 54.2, -55.8, 55.8, 502.8, 541.0), (38.0, 54.2, -42.0, 42.0, 320.0, 322.0)),
    "hangar": ((-57.6, 57.6, -58.8, 58.8, 541.0, 717.6), (21.1, 65.7, 41.2, 68.8, 541.0, 717.6), (-21.2, 21.2, 58.3, 68.8, 541.0, 549.3), (-21.2, 21.2, -68.8, -58.3, 541.0, 549.3),
               (-21.2, 21.2, 58.3, 68.8, 709.5, 717.6), (-21.2, 21.2, -68.8, -58.3, 709.5, 717.6), (57.4, 65.7, -42.0, 42.0, 541.0, 551.6), (57.4, 65.7, -42.0, 42.0, 707.2, 717.6),
               (57.4, 65.7, -7.0, 7.0, 551.6, 707.2)),
    "spine_mid": ((-38.2, 38.2, -43.6, 43.6, 717.6, 900.0), (19.5, 54.2, 41.3, 55.8, 755.2, 900.0), (-54.2, 54.2, 41.3, 55.8, 717.6, 755.2), (-54.2, 54.2, -55.8, -41.3, 717.6, 755.2),
                  (-54.2, 54.2, -55.8, 55.8, 717.6, 749.6)),
    "spine_aft": ((-38.2, 38.2, -43.6, 43.6, 900.0, 1068.7), (19.5, 54.2, 41.3, 55.8, 900.0, 1041.6), (-54.2, 54.2, 41.3, 55.8, 1041.6, 1068.7), (-54.2, 54.2, -55.8, -41.3, 1041.6, 1068.7), (38.0, 54.2, -42.0, 42.0, 1066.0, 1068.7)),
}  # fmt: skip
HOUSING_CELLS = ((-96.0, 96.0, -98.0, 98.0, 1067.0, 1201.0), (-60.0, 60.0, 80.0, 98.0, 1201.0, 1266.5), (-60.0, 60.0, 70.0, 98.0, 1266.5, 1323.5), (-60.0, 60.0, 60.0, 76.0, 1323.5, 1396.0))
ARMOUR_CUTS = (-51.8, 57.1)  # where each side's armour folds
# The parts with collision of their own, a hull round each; the rest of the small parts are drawn only, and shots pass through them.
HULLED = ("wing", "stub", "rail", "block", "strake", "tank", "retro", "blade", "blade_root", "beam", "deck")
ROUND_CELLS = {  # a turned part's collision: (z from, to, its radius there, and at the far end where it tapers)
    "engine": ((1177.4, 1253.4, 25.3), (1253.4, 1271.2, 25.3, 33.0), (1271.2, 1296.6, 33.0), (1296.6, 1326.9, 33.0, 25.3), (1326.9, 1409.3, 25.3, 20.3)),
    "corner_pod": ((1186.6, 1272.6, 10.6),),
    "boom": ((0.0, 98.0, 1.5), (98.0, 113.0, 5.5), (113.0, 153.0, 3.6), (153.0, 212.3, 7.5)),
    "chin_tube": ((170.8, 202.6, 4.7),),
}

# The launch bay: the model's own octagonal tube. Its box (the middle's x and y, width, height), the mouth's and the back wall's z, what
# its six ribs leave clear (half width, low and high y), the deck laid over them, and the hidden lift in it.
HALL_AT, HALL_SIZE, HALL_Z = (0.5, 0.75), (64.6, 29.5), (176.63, 318.2)
HALL_CLEAR = (30.6, -12.25, 13.75)
HALL_CORNER_M = 9.4  # how far the hall's corners are cut
DECK_Y, DECK_HALF_M, DECK_Z = -12.1, 22.6, (181.0, 317.0)
LIFT_Z, LIFT_TRAVEL_M = 298.0, 30.0
CRAFT, STARFURIES = "starfury_ally", 24

ENGINE_XY, ENGINE_MOUTH_Z, ENGINE_FLOOR_Z, ENGINE_MOUTH_R, ENGINE_FLOOR_R = 39.4, 1409.3, 1397.0, 18.2, 16.1
ENGINE_RED_Z, ENGINE_COLLAR_Z, ENGINE_TIP_Z = 1253.4, 1366.0, 1396.5  # the nacelle's red, then its blue collar to the nozzle's lip
# The chin's fittings: each retro oval's middle and half its straight run, and the outer tanks' middles and radius.
RETRO_XY, RETRO_RUN_M, RETRO_FACE_Z = (13.8, -77.1), 14.0, 159.8
RETRO_PLATE_Z, RETRO_PLATE_R = 166.0, 6.9  # the plate a few meters in from each oval's mouth that carries its lamp rings
TANK_XYZ, TANK_R = (38.7, -42.9, 195.9), 13.0
RETRO_RINGS = (4.5, 10.5, 16.5)  # the nozzle rings' distances either way along the oval, from its middle
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)

PAINT = {
    "armour": "hull", "core": "hull", "housing": "hull", "wing": "hull", "strake": "hull_panel", "rail": "hull", "block": "hull", "stub": "hull", "beam": "hull_panel", "bracket": "hull",
    "housing_rib": "hull", "deck": "hull_panel", "blade": "hull", "blade_root": "hull_panel", "stern_lug": "hull_panel", "tank": "pale", "retro": "casing", "retro_plate": "retro_floor", "canister": "canister_red",
    "canister_seat": "hull_dark", "dome": "casing", "boom": "steel", "mast": "steel", "aerial": "steel", "keel_aerial": "steel", "probe": "steel", "chin_tube": "steel", "ball": "steel",
    "prong": "steel", "pipe": "steel", "rod": "steel", "capsule": "casing", "corner_pod": "casing", "hall_rib": "bay_metal", "hall_box": "bay_metal", "hall_lamp": "bay_lamp",
}  # fmt: skip


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.sqrt((v * v).sum(axis=-1, keepdims=True)), 1e-12)


def _flat(soup: np.ndarray) -> np.ndarray:
    """Each face's own normal."""
    return _unit(np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3]))


# --- the paint by part -------------------------------------------------------------------------------------------------------------
def roles_of(name: str, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell: its part's, and the recesses, the hall's inside and the engines' throats apart."""
    n, c = _flat(soup), soup[..., :3].mean(axis=1)
    role = np.full(len(soup), PAINT.get(name, "hull_panel"), dtype=object)
    x, y, z = np.abs(c[:, 0]), np.abs(c[:, 1]), c[:, 2]
    if name == "core":
        fore_aft = (z < 541.0) | (z > 717.5)
        flank = fore_aft & (x > 37.0) & (x < 53.9) & (y < 43.7) & ((np.abs(n[:, 0]) > 0.9) | (np.abs(n[:, 1]) > 0.95) | (z > 320.5))
        channel = (x < 21.3) & (y > 40.0) & (np.where(fore_aft, y < 54.2, y < 68.3) | (np.abs(n[:, 0]) > 0.9)) & (np.abs(n[:, 2]) < 0.9)
        role[flank | channel] = "hull_dark"
        role[~fore_aft & (np.abs(n[:, 0]) > 0.9) & (x < 58.5) & (x > 57.0)] = "hull_panel"
    elif name == "housing":
        role[(n[:, 2] > 0.9) & (z > 1195.0) & (z < 1196.5)] = "hull_dark"
    elif name == "armour":
        role[n[:, 0] * np.sign(c[:, 0]) < -0.5] = "hull_panel"
    elif name == "hall":
        out = c[:, :2] - np.asarray(HALL_AT)
        role[:] = "hull_dark"
        role[(out * n[:, :2]).sum(axis=1) < -0.2] = "bay_metal"
        role[(n[:, 2] < -0.9) & (z < HALL_Z[0] + 0.5)] = "hull"
    elif name == "engine":
        reach, inward = _from_engine(c, n)
        role[:] = "hull_panel"
        role[(z > ENGINE_RED_Z) & (z < ENGINE_COLLAR_Z)] = "engine_red"
        role[(z >= ENGINE_COLLAR_Z) & (z < ENGINE_TIP_Z)] = "engine_blue"
        role[z >= ENGINE_TIP_Z] = "steel"
        role[(z > ENGINE_FLOOR_Z - 0.5) & (inward | (reach < ENGINE_FLOOR_R - 0.1))] = "nozzle_throat"
    elif name == "canister_seat":
        size = soup[..., 1:3].reshape(-1, 2).max(axis=0) - soup[..., 1:3].reshape(-1, 2).min(axis=0)
        if size.min() > 10.0:  # the square seat behind a canister, not its stem: the dark recess the red sits in
            role[:] = "nozzle"  # a finish with no sheen: under a lamp, a dark paint would show as light as the hull
    elif name == "retro":
        mid = 0.5 * (soup[..., :2].reshape(-1, 2).min(axis=0) + soup[..., :2].reshape(-1, 2).max(axis=0))
        off = c[:, :2] - mid
        off[:, 1] = np.sign(off[:, 1]) * np.maximum(np.abs(off[:, 1]) - 14.0, 0.0)  # from the oval's middle line
        role[(off * n[:, :2]).sum(axis=1) < -0.5] = "retro_wall"  # its inside walls, dark grey so the recess keeps its depth
        role[(n[:, 2] < -0.9) & (z > 170.0)] = "retro_floor"
    return role


def _from_engine(p: np.ndarray, n: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far points lie from their engine's axis, and whether they look toward it."""
    u, v = np.abs(p[:, 0]) - ENGINE_XY, np.abs(p[:, 1]) - ENGINE_XY
    reach = hypot(u, v)
    return reach, (u * np.sign(p[:, 0]) * n[:, 0] + v * np.sign(p[:, 1]) * n[:, 1]) < -0.2 * reach


def _fade(x: np.ndarray) -> np.ndarray:
    """e to the power ``x``, the same bits on every machine (``core/portable_math``)."""
    return np.expm1(x) + 1.0


def _in_throat(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Which points lie in an engine's throat (by place alone, so the light has no edge at a face), how far off its axis, and how far
    up the bell's inside."""
    reach = hypot(np.abs(p[:, 0]) - ENGINE_XY, np.abs(p[:, 1]) - ENGINE_XY)
    up = p[:, 2] - ENGINE_FLOOR_Z
    return (up > -0.6) & (p[:, 2] < ENGINE_MOUTH_Z - 0.2) & (reach < ENGINE_MOUTH_R + 0.8), reach, np.maximum(up, 0.0)


def engine_core(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The engines' hot middle: a soft spot on each throat's floor."""
    inside, reach, up = _in_throat(p)
    return inside * _fade(-((reach / 7.0) ** 2)) * _fade(-up / 2.0)


def engine_halo(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The light round it: over the rest of the floor and gone up the bell's inside."""
    inside, reach, up = _in_throat(p)
    return inside * (0.12 + 0.88 * _fade(-((reach / 12.0) ** 2))) * _fade(-up / 5.0)


def _from_retro(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far points lie from their retro oval's middle line, and how far along it."""
    along = p[:, 1] - RETRO_XY[1]
    return hypot(np.abs(p[:, 0]) - RETRO_XY[0], np.maximum(np.abs(along) - RETRO_RUN_M, 0.0)), along


def retro_trim(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The yellow band round each retro oval's mouth, on its front face."""
    reach, _ = _from_retro(p)
    return ((p[:, 2] < RETRO_FACE_Z + 1.5) & (n[:, 2] < -0.5) & (reach > 6.4) & (reach < 9.2)).astype(float)


def retro_rings(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The column of nozzle rings down each oval's floor, three either side of the middle."""
    _, along = _from_retro(p)
    dx = np.abs(p[:, 0]) - RETRO_XY[0]
    ring = np.min([hypot(dx, np.abs(along) - at) for at in RETRO_RINGS], axis=0)
    return ((n[:, 2] < -0.9) & (np.abs(p[:, 2] - RETRO_PLATE_Z) < 1.0) & (ring > 1.6) & (ring < 2.8)).astype(float)


def retro_holes(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark holes in the middle of each nozzle ring."""
    _, along = _from_retro(p)
    dx = np.abs(p[:, 0]) - RETRO_XY[0]
    hole = np.min([hypot(dx, np.abs(along) - at) for at in RETRO_RINGS], axis=0)
    return ((n[:, 2] < -0.9) & (np.abs(p[:, 2] - RETRO_PLATE_Z) < 1.0) & (hole <= 1.6)).astype(float)


def retro_lit(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The plate in each oval but its rings' holes, faintly lit."""
    return ((n[:, 2] < -0.9) & (np.abs(p[:, 2] - RETRO_PLATE_Z) < 1.0)).astype(float) * (1.0 - retro_holes(p, n))


def retro_plate(sign: float) -> np.ndarray:
    """The flat oval plate inside a retro oval's mouth, facing ahead, as a shell's faces (points and normals)."""
    x, y = sign * RETRO_XY[0], RETRO_XY[1]
    rim = [(x + RETRO_PLATE_R * np.cos(a), y + np.sign(np.sin(a)) * RETRO_RUN_M + RETRO_PLATE_R * np.sin(a)) for a in np.linspace(0.0, 2.0 * np.pi, 49)[:-1]]
    out = []
    for k in range(len(rim)):
        tri = [(x, y), rim[(k + 1) % len(rim)], rim[k]]  # wound to face ahead (-z)
        out.append([(u, v, RETRO_PLATE_Z, 0.0, 0.0, -1.0) for u, v in tri])
    return np.asarray(out, dtype=float)


def tank_rings(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The red ring round the outer tanks' fronts, about a grey hub."""
    off = hypot(np.abs(p[:, 0]) - TANK_XYZ[0], p[:, 1] - TANK_XYZ[1])
    return ((np.abs(p[:, 0]) > 24.0) & (p[:, 2] < TANK_XYZ[2]) & (off > 0.22 * TANK_R) & (off < 0.42 * TANK_R)).astype(float)


# The canisters' rows: from and to along the ship, and up; the wall they stand on shows between their seats.
CANISTER_WALL_X, CANISTER_ROWS = 38.1, {"core_spine_fore": (379.7, 468.6, -16.9, 15.2), "core_spine_mid": (789.4, 878.3, -16.2, 15.9), "core_spine_aft": (913.0, 1001.9, -16.2, 15.9)}


def canister_frames(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The wall between and round the canisters' seats, painted as light frames."""
    out = np.zeros(len(p))
    for z0, z1, y0, y1 in CANISTER_ROWS.values():
        out[(p[:, 2] > z0) & (p[:, 2] < z1) & (p[:, 1] > y0) & (p[:, 1] < y1)] = 1.0
    return out * ((np.abs(np.abs(p[:, 0]) - CANISTER_WALL_X) < 0.6) & (np.abs(n[:, 0]) > 0.9))


def markings(trim: dict[str, Vec3], lamp: tuple[Vec3, float], core: tuple[Vec3, float], halo: tuple[Vec3, float]) -> tuple[tuple[str, Marking], ...]:
    """What the hull's maps bake: the throats' light, its hot middle and what is round it; the outer tanks' red rings; and the retro
    ovals' yellow trim and nozzle rings."""
    out = [("tanks_fuel", Marking.paint("tanks_fuel", trim["red"], tank_rings, placed=True))]
    out += [(name, Marking.paint(name, trim["frame"], canister_frames, placed=True)) for name in CANISTER_ROWS]
    for name in ("retro_r", "retro_l"):
        out += [(name, Marking.paint(name, trim["yellow"], retro_trim, placed=True)), (name, Marking.paint(name, trim["ring"], retro_rings, placed=True)), (name, Marking.paint(name, trim["hole"], retro_holes, placed=True)),
                (name, Marking.glow(name, *lamp, retro_lit))]
    for name in ENGINES:
        out += [(name, Marking.glow(name, *halo, engine_halo)), (name, Marking.glow(name, *core, engine_core))]
    return tuple(out)


ENGINES = ("engine_top_r", "engine_low_r", "engine_top_l", "engine_low_l")


# --- the meshes --------------------------------------------------------------------------------------------------------------------
def _mesh(soup: np.ndarray, role: np.ndarray, s: Style) -> Mesh:
    """A soup with normals as a mesh in its faces' paints; corners alike in place and normal are one vertex, so neighbors unwrap into
    one chart."""
    names = sorted(set(role))
    index = {r: k for k, r in enumerate(names)}
    corners = soup.reshape(-1, 6)
    keys = np.column_stack([np.round(corners[:, :3] / 1e-3), np.round(corners[:, 3:] / 0.02)]).astype(np.int64)
    _, first, faces = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    vertices, normals = corners[first, :3], _unit(corners[first, 3:])
    faces = faces.reshape(-1, 3)
    at = vertices[faces]
    cross = np.cross(at[:, 1] - at[:, 0], at[:, 2] - at[:, 0])
    keep = np.sqrt((cross * cross).sum(axis=1)) > 1e-4
    return Mesh(vertices, faces[keep], np.array([index[r] for r in role])[keep], tuple(s.material(r) for r in names), vertex_normal=normals)


def key_of(entry: dict) -> str:
    """The module a shell is drawn in: the big parts on their own, the rest with their section's other small parts."""
    name, section, box = entry["name"], entry["section"], entry["box"]
    x, y = box[0] + box[3], box[1] + box[4]
    side, top = "r" if x > 0.0 else "l", "top" if y > 0.0 else "low"
    if name in ("armour", "strake", "retro", "blade", "blade_root", "wing"):
        return f"{name}_{side}"
    if name in ("engine", "corner_pod"):
        return f"{name}_{top}_{side}"
    if name in ("housing", "boom", "stub"):
        return name
    if name in ("hall", "hall_rib", "hall_box", "hall_lamp"):
        return "hall"
    if name in HULLED or name == "chin_tube":
        return f"{name}s_{section}"
    if name == "bracket":
        return f"brackets_{section}"
    return f"fittings_{section}"


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, tuple[str, list[tuple[str, np.ndarray]]]]:
    """Every module's section and its shells, each with its part's name; the spine cut into its sections."""
    out: dict[str, tuple[str, list[tuple[str, np.ndarray]]]] = {}
    for entry, soup in source.drawn():
        if entry["name"] == "core":
            for section, end in SPINE_CUTS:
                out[f"core_{section}"] = (section, [("core", source.clipped(soup, 2, end, False))])
                soup = source.clipped(soup, 2, end, True)
            continue
        out.setdefault(key_of(entry), (entry["section"], []))[1].append((entry["name"], soup))
    for key, sign in (("retro_r", 1.0), ("retro_l", -1.0)):
        out[key][1].append(("retro_plate", retro_plate(sign)))
    return out


# --- the collision -----------------------------------------------------------------------------------------------------------------
def _cell(soup: np.ndarray, cell: Sequence[float]) -> np.ndarray:
    for axis in range(3):
        soup = source.clipped(source.clipped(soup, axis, cell[2 * axis], True), axis, cell[2 * axis + 1], False)
    return soup


def _hull(name: str, points: np.ndarray) -> col.Shape | None:
    """A hull round points, or None where they lie in a plane."""
    points = np.unique(np.round(points.reshape(-1, points.shape[-1])[:, :3], 3), axis=0)
    if len(points) < 4 or np.ptp(points, axis=0).min() < 0.5:
        return None
    return col.hull(name, points, HULL_POINTS, strict=False)


def _mirrored(cells: Sequence[Sequence[float]]) -> list[tuple[float, ...]]:
    """The cells with those off the center mirrored to port, and of those the ones off the axis below it."""
    out = []
    for x0, x1, y0, y1, z0, z1 in cells:
        here = [(x0, x1, y0, y1, z0, z1)]
        if x0 > 0.0:
            here += [(-x1, -x0, y0, y1, z0, z1)]
            here += [(a, b, -y1, -y0, z0, z1) for a, b, *_ in here] if y0 > 0.0 else []
        out += here
    return out


def _core_shapes(key: str, soup: np.ndarray) -> list[col.Shape | None]:
    """The spine's hulls, each behind a cut reaching a meter over it into the section ahead, so the two leave no slit."""
    out, cuts = [], [z for _, z in SPINE_CUTS]
    for k, c in enumerate(_mirrored(CORE_CELLS[key.removeprefix("core_")])):
        p = _cell(soup, c)[..., :3].reshape(-1, 3)
        over = p[p[:, 2] < c[4] + 0.01] - (0.0, 0.0, 1.0) if c[4] in cuts else p[:0]
        out.append(_hull(f"{key}_{k}", np.concatenate([p, over])))
    return out


def _housing_shapes(soup: np.ndarray) -> list[col.Shape | None]:
    cells = [HOUSING_CELLS[0], *(c for a in HOUSING_CELLS[1:] for c in (a, (a[0], a[1], -a[3], -a[2], a[4], a[5])))]
    return [_hull(f"housing_{k}", _cell(soup, c)) for k, c in enumerate(cells)]


def _bracket_shapes(key: str, soup: np.ndarray, k: int) -> list[col.Shape | None]:
    """An open bracket: its arm off the spine, its flat plate outboard and the slanted leg between them, so the window stays open."""
    p = soup[..., :3].reshape(-1, 3)
    (_, _, z0), (_, _, z1) = p.min(axis=0), p.max(axis=0)
    side, up = np.sign(p[:, 0].mean()), np.sign(p[:, 1].mean())
    far, near = np.abs(p[:, 1]).max(), np.abs(p[:, 1]).min()
    outlines = (((23.4, near), (55.5, near), (55.5, far), (23.4, far)), ((55.5, near), (70.4, near), (69.0, near + 1.6), (55.5, near + 1.6)),
                ((55.5, far - 1.6), (87.0, far - 1.6), (89.2, far), (55.5, far)), ((69.0, near), (73.0, near + 1.4), (89.2, far), (84.5, far)))  # fmt: skip
    return [_hull(f"{key}_{k}_{j}", np.array([(side * x, up * y, z) for x, y in o for z in (z0, z1)])) for j, o in enumerate(outlines)]


def _round_shapes(key: str, name: str, soup: np.ndarray, k: int) -> list[col.Shape | None]:
    """A turned part's collision: twelve-sided steps along its axis."""
    p = soup[..., :3].reshape(-1, 3)
    x, y, _ = 0.5 * (p.min(axis=0) + p.max(axis=0))
    return [_hull(f"{key}_{k}_{j}", col.prism_points((x, y, 0.0), (0.0, 0.0, 1.0), ((z0, r), (z1, *far)) if far else ((z0, r), (z1, r)), 12)) for j, (z0, z1, r, *far) in enumerate(ROUND_CELLS[name])]


def _hall_shapes() -> list[col.Shape | None]:
    """The hall's floor, roof, sides, corners and back, so the bay stays open between its ribs' inner edges."""
    (z0, _), back = HALL_Z, 320.0
    half, low, high = HALL_CLEAR
    cx, out_x, out_low, out_high = HALL_AT[0], 35.2, -17.2, 18.6
    cut = HALL_CORNER_M

    def bar(name: str, outline: Sequence[tuple[float, float]], a: float = z0, b: float = back) -> col.Shape | None:
        return _hull(f"hall_{name}", np.array([(x, y, z) for x, y in outline for z in (a, b)]))

    out = [bar("floor", ((cx - 24.0, out_low), (cx + 24.0, out_low), (cx + 24.0, low), (cx - 24.0, low))), bar("roof", ((cx - 24.0, high), (cx + 24.0, high), (cx + 24.0, out_high), (cx - 24.0, out_high))),
           bar("back", ((cx - 33.0, -8.0), (cx - 24.0, -16.0), (cx + 24.0, -16.0), (cx + 33.0, -8.0), (cx + 33.0, 9.5), (cx + 24.0, 17.5), (cx - 24.0, 17.5), (cx - 33.0, 9.5)), HALL_Z[1])]  # fmt: skip
    for side in (1.0, -1.0):
        out.append(bar(f"side_{side:+.0f}", [(cx + side * x, y) for x, y in ((half, low + cut), (out_x, low + cut - 2.0), (out_x, high - cut + 2.0), (half, high - cut))]))
        for tag, y, wall in (("low", low, out_low), ("high", high, out_high)):
            inner, away = (y + cut, -4.5) if tag == "low" else (y - cut, 4.5)
            out.append(bar(f"corner_{tag}_{side:+.0f}", [(cx + side * x, v) for x, v in ((half, inner), (out_x, inner), (out_x, inner + away), (27.0, wall), (half - cut, y))]))
    return out


def _shapes(key: str, parts: list[tuple[str, np.ndarray]]) -> tuple[col.Shape, ...]:
    """A module's collision; none for the small parts drawn only."""
    out: list[col.Shape | None] = []
    for k, (name, soup) in enumerate(parts):
        if name == "core":
            out += _core_shapes(key, soup)
        elif name == "housing":
            out += _housing_shapes(soup)
        elif name == "armour":
            low, high = ARMOUR_CUTS
            rest = source.clipped(soup, 1, low, True)
            out += [_hull(f"{key}_{j}", c) for j, c in enumerate((source.clipped(soup, 1, low, False), source.clipped(rest, 1, high, False), source.clipped(rest, 1, high, True)))]
        elif name in ROUND_CELLS:
            out += _round_shapes(key, name, soup, k)
        elif name == "bracket":
            out += _bracket_shapes(key, soup, k)
        elif name == "stub":  # a wedge out of each flank of the hangar block
            out += [_hull(f"{key}_{j}", source.clipped(soup, 0, 50.0 * side, side > 0.0)) for j, side in enumerate((1.0, -1.0))]
        elif name in ("tank", "retro"):  # rounder than one hull's corners can follow
            mid = float(soup[..., 2].min() + soup[..., 2].max()) / 2.0
            out += [_hull(f"{key}_{k}_{j}", source.clipped(soup, 2, mid, j > 0)) for j in (0, 1)]
        elif name in HULLED:
            out.append(_hull(f"{key}_{k}", soup))
    if key == "hall":
        out += _hall_shapes()
    return tuple(s for s in out if s is not None)


# --- the launch bay ----------------------------------------------------------------------------------------------------------------
def _plate(corners: Sequence[tuple[float, float, float]], normal: Vec3) -> np.ndarray:
    """A convex flat plate as a soup with normals, looking along ``normal``."""
    p = np.asarray(corners, dtype=float)
    tris = np.stack([np.broadcast_to(p[0], (len(p) - 2, 3)), p[1:-1], p[2:]], axis=1)
    if float(np.cross(p[1] - p[0], p[2] - p[0]) @ np.asarray(normal)) < 0.0:
        tris = tris[:, ::-1]
    return np.concatenate([tris, np.broadcast_to(np.asarray(normal, dtype=float), tris.shape)], axis=2)


def hall_plates() -> list[tuple[str, np.ndarray]]:
    """What the model's tube lacks: a back wall, and a deck over its ribs for the fighters."""
    (cx, cy), (w, h), cut, z = HALL_AT, HALL_SIZE, HALL_CORNER_M, HALL_Z[1]
    x, y = 0.5 * w + 0.3, 0.5 * h + 0.3
    ring = [(sx * a, sy * b) for sx, sy, a, b in ((1, 1, x, y - cut), (1, 1, x - cut, y), (-1, 1, x - cut, y), (-1, 1, x, y - cut), (-1, -1, x, y - cut), (-1, -1, x - cut, y), (1, -1, x - cut, y), (1, -1, x, y - cut))]
    back = _plate([(cx + a, cy + b, z) for a, b in ring], AHEAD)
    (z0, z1), half = DECK_Z, DECK_HALF_M
    deck = _plate([(cx - half, DECK_Y, z0), (cx + half, DECK_Y, z0), (cx + half, DECK_Y, z1), (cx - half, DECK_Y, z1)], UP)
    sill = _plate([(cx - half, DECK_Y, z0), (cx + half, DECK_Y, z0), (cx + half, DECK_Y - 1.95, z0), (cx - half, DECK_Y - 1.95, z0)], AHEAD)
    return [("back", back), ("deck", deck), ("deck", sill)]


def bay_points(glow: Vec3) -> list[cp.Hardpoint]:
    """The launch bay's hardpoint and its light: a fighter starts in the middle of the hall and leaves through the mouth."""
    (cx, cy), (w, h), (z0, z1) = HALL_AT, HALL_SIZE, HALL_Z
    y, deep = cy - h / 6.0, z1 - z0
    params = {"exit": (cx, y, z0), "mouth_m": [w, h], "depth_m": round(deep, 3), "craft": CRAFT, "capacity": STARFURIES, "recovers": True,
              "elevator": (cx, DECK_Y, LIFT_Z), "elevator_travel_m": LIFT_TRAVEL_M}  # fmt: skip
    light = {"role": "bay", "colour": [round(float(c), 4) for c in glow], "range_m": round(2.0 * (w + h), 2)}
    return [cp.Hardpoint("bay_fore", cp.BAY, (cx, y, z0 + 0.5 * deep), AHEAD, UP, params), cp.Hardpoint("bay_fore_light", cp.LIGHT, (cx, cy, z0 + 0.5 * deep), AHEAD, UP, light)]


def engine_point(name: str) -> cp.Hardpoint:
    side, up = (1.0 if name.endswith("_r") else -1.0), (1.0 if "_top_" in name else -1.0)
    return cp.Hardpoint(name, cp.ENGINE, (side * ENGINE_XY, up * ENGINE_XY, ENGINE_MOUTH_Z), AHEAD, UP, {"share": 0.25, "radius_m": ENGINE_MOUTH_R})


# --- the modules -------------------------------------------------------------------------------------------------------------------
SKIN_OF = {"core": cp.SKIN_HULL, "housing": cp.SKIN_HULL, "armour": cp.SKIN_HULL, "wing": cp.SKIN_HULL, "rail": cp.SKIN_HULL, "stub": cp.SKIN_HULL, "block": cp.SKIN_HULL, "strake": cp.SKIN_HULL}


def modules(s: Style, marks: Callable[[str], Sequence[cp.Hardpoint]]) -> list[cp.Module]:
    """Every module of the model in its place and section; ``marks`` gives the painted marks a module carries."""
    out = []
    for key, (section, parts) in regions().items():
        soups, roles = [soup for _, soup in parts], [roles_of(name, soup) for name, soup in parts]
        points = [*marks(key)]
        if key == "hall":
            for role, plate in hall_plates():
                soups.append(plate)
                roles.append(np.full(len(plate), "bay_metal" if role == "back" else "hull_dark", dtype=object))
            points += bay_points(s.material("bay_light").emissive)
        elif key in ENGINES:
            points.append(engine_point(key))
        mesh = _mesh(np.concatenate(soups), np.concatenate(roles), s)
        shapes = _shapes(key, parts)
        mass = round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1)
        skin = SKIN_OF.get(parts[0][0], cp.SKIN_FITTING)
        out.append(cp.Module(Part(key, mesh, {}, [], mass, ""), shapes, tuple(points), None, cp.LONE, 1.0, section, skin, bool(shapes)))
    return out


__all__ = ["ENGINES", "ENGINE_MOUTH_Z", "HALL_AT", "HALL_CLEAR", "HALL_SIZE", "HALL_Z", "LENGTH_M", "PAINT", "STARFURIES", "engine_core", "engine_halo", "markings", "modules", "regions", "roles_of"]
