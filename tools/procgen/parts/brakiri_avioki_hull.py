"""The Brakiri Avioki's hull as capital modules: its source model's own faces (``parts/brakiri_avioki_source.py``) cut into damage
sections, with the collision, the guns' seats and the engines laid out on the measured lines (``parts/brakiri_avioki_data``;
docs/assets-capital/ships/brakiri_avioki.md).

Authored frame: x to starboard, y up, z aft from the bow; meters. The hull is one shell, cut where the sections part
(:func:`regions`); each corner keeps the whole hull's smooth normal, so no cut shows in the light. The paint's courses, bands, emblem
and windows are ``parts/brakiri_avioki_paint.py``'s.
"""

from __future__ import annotations

import functools
from collections.abc import Sequence

import numpy as np

from ..core import collision as col
from ..core import crossing, stl_clean
from ..core.geometry import Mesh
from ..core.markings import Marking, Vec3
from ..core.portable_math import hypot
from ..core.seams import EMPTY
from ..styles import Style
from . import Part
from . import brakiri_avioki_paint as paint
from . import brakiri_avioki_source as source
from . import capital as cp

LENGTH_M = 1000.0
# Where the shell is cut: behind the bow's blunt block, where the spine goes into the ring hull, the ring hull's front, the wing's root,
# the pod's inner flank, and the two fins' roots.
BOW_END_M, REACTOR_M, RING_M, WING_ROOT_M, POD_M, FIN_TOP_M, FIN_KEEL_M = 262.0, 640.0, 600.0, 105.0, 300.0, 300.0, -40.0

# The engine in each pod's back end: an oval mouth (half its width and height, m), this deep, its middle (x, y).
ENGINE_HALF, ENGINE_DEEP_M, ENGINE_AT, ENGINE_SIDES = (9.5, 17.0), 8.0, (328.0, -54.5), 44
BOW_POINTS, BOW_WAYS = 32, 96  # the bow's hulls are the widest and take all the corners a hull may have
HULL_POINTS, HULL_WAYS = 28, 60  # a collision hull is made from the corners farthest out in HULL_WAYS directions, at most HULL_POINTS
ENGINE_CORE, ENGINE_FUNNEL_M = 0.66, 4.5  # the share of the engine's oval that is the hot core, and how high the rim round it rises
BORE_SHARE = 0.75  # a heavy barrel's faces this near its middle (a share of the bore) are the lit floor

HEAVY = ("heavy_upper_r", "heavy_lower_r")
LIGHT = ("light_upper_r", "light_lower_r")
HEAVY_WEAPON, LIGHT_WEAPON = "brakiri_pulse_laser_heavy", "brakiri_pulse_laser"
# A light gun swings this far each way round an axis that leans out of the way of the heavy barrels beside it: out to the flank, and up for
# the upper gun or down for the lower one (the lean, and its turn from the flank). So it reaches 31 degrees on its free side and just short
# of straight ahead on the other, and no shot crosses a heavy barrel.
SWING_DEG, LEAN_DEG, LEAN_TURN_DEG = 15.0, 16.0, 60.0
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)

# The collision: a part's faces cut at these planes (axis, places), a convex hull round what lies in each cell.
CELLS: dict[str, tuple[tuple[int, tuple[float, ...]], ...]] = {
    "spine": ((2, (350.0, 500.0)),),
    "reactor": ((2, (760.0, 900.0, 950.0)),),
    "rail_r": ((2, (330.0, 410.0, 500.0, 560.0)),),
    "strut_r": ((2, (300.0, 350.0, 400.0, 450.0, 500.0, 550.0, 585.0)),),
    "wing_r": ((0, (125.0, 160.0, 200.0, 250.0)),),
    "pod_r": ((2, (590.0, 640.0, 690.0)),),
    "fin_top": ((1, (345.0, 420.0, 500.0, 590.0)),),
    "fin_keel": ((1, (-590.0, -480.0, -360.0, -240.0, -130.0)),),
}  # fmt: skip


def _keep(soup: np.ndarray, *cuts: tuple[int, float, bool]) -> np.ndarray:
    for axis, at, above in cuts:
        soup = source.clipped(soup, axis, at, above)
    return soup


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, np.ndarray]:
    """The hull's shell cut into its modules: the center ones whole, the starboard one of each pair."""
    whole = source.hull()
    bow, rest = source.clipped(whole, 2, BOW_END_M, False), source.clipped(whole, 2, BOW_END_M, True)
    _, faces = stl_clean.welded(rest[..., :3])
    labels = stl_clean.shell_labels(faces, int(faces.max()) + 1)
    middle = rest[..., :3].mean(axis=1)
    inside = np.unique(labels[(np.abs(middle[:, 0]) < 45.0) & (middle[:, 1] > 100.0) & (middle[:, 1] < 180.0) & (middle[:, 2] < 500.0)])
    spine, rest = rest[np.isin(labels, inside)], rest[~np.isin(labels, inside)]
    side = source.clipped(rest, 0, 0.0, True)
    pod, inner = source.clipped(side, 0, POD_M, True), source.clipped(side, 0, POD_M, False)
    ahead, aft = source.clipped(inner, 2, RING_M, False), source.clipped(inner, 2, RING_M, True)
    high = ahead[..., 1].mean(axis=1) > 150.0
    out_aft = source.clipped(aft, 0, WING_ROOT_M, True)
    strut_end = (out_aft[..., 2].mean(axis=1) < 668.0) & (out_aft[..., 0].mean(axis=1) > 200.0)  # the last bend, ahead of the wing
    ring = _keep(rest, (2, RING_M, True), (0, WING_ROOT_M, False), (0, -WING_ROOT_M, True))
    top, below = source.clipped(ring, 1, FIN_TOP_M, True), source.clipped(ring, 1, FIN_TOP_M, False)
    return {
        "bow": bow,
        "spine": source.clipped(spine, 2, REACTOR_M, False), "reactor": source.clipped(spine, 2, REACTOR_M, True),
        "rail_r": ahead[high], "strut_r": np.concatenate([ahead[~high], out_aft[strut_end]]),
        "ring": source.clipped(below, 1, FIN_KEEL_M, True), "fin_keel": source.clipped(below, 1, FIN_KEEL_M, False), "fin_top": top,
        "wing_r": out_aft[~strut_end], "pod_r": pod,
    }  # fmt: skip


def _cut_side(soup: np.ndarray, angle: float, share: float) -> tuple[np.ndarray, np.ndarray]:
    """The faces past and within one flat side of the engine's oval, ``share`` of its size."""
    far = (soup[..., 0] - ENGINE_AT[0]) * np.cos(angle) / ENGINE_HALF[0] + (soup[..., 1] - ENGINE_AT[1]) * np.sin(angle) / ENGINE_HALF[1]
    tagged = np.concatenate([far[..., None], soup], axis=2)
    return source.clipped(tagged, 0, share, True)[..., 1:], source.clipped(tagged, 0, share, False)[..., 1:]


def _funnel(bottom: float) -> tuple[np.ndarray, list[str]]:
    """The engine's throat: a flat floor at ``bottom`` and a rim sloping up from it to the mouth's walls (``engine_glow`` lights both)."""
    half = np.pi / ENGINE_SIDES
    turn = np.linspace(0.0, 2.0 * np.pi, ENGINE_SIDES, endpoint=False) + half
    way = np.column_stack([np.cos(turn), np.sin(turn)]) / np.cos(half)  # the flat-sided oval's corners

    def ring(share: float, flat: bool) -> np.ndarray:
        at = np.column_stack([np.asarray(ENGINE_AT) + share * way * np.asarray(ENGINE_HALF), np.full(ENGINE_SIDES, bottom + (0.0 if flat else ENGINE_FUNNEL_M))])
        return np.column_stack([at, np.tile((0.0, 0.0, 1.0), (ENGINE_SIDES, 1))])  # shaded flat: a cone's shading draws a bright line down it

    inner, outer = ring(ENGINE_CORE, True), ring(1.0, False)
    middle = np.tile(np.array([*ENGINE_AT, bottom, 0.0, 0.0, 1.0]), (ENGINE_SIDES, 1))
    after = lambda r: np.roll(r, -1, axis=0)  # noqa: E731
    disc = np.stack([middle, inner, after(inner)], axis=1)
    rim = np.concatenate([np.stack([inner, outer, after(outer)], axis=1), np.stack([inner, after(outer), after(inner)], axis=1)])
    return np.concatenate([disc, rim]), ["nozzle_throat"] * len(disc) + ["nozzle_rim"] * len(rim)


def _stitched(soup: np.ndarray, points: np.ndarray, near_m: float = 2e-3) -> np.ndarray:
    """The faces with every one of ``points`` that lies on one of their edges as a corner of their own (such a face becomes a fan round
    its middle), so no hairline crack opens beside it."""
    out = []
    for face in soup:
        cross = np.cross(face[1, :3] - face[0, :3], face[2, :3] - face[0, :3])
        if float((cross * cross).sum()) < 1e-9:
            continue  # a sliver without an area
        outline = []
        for k in range(3):
            a, b = face[k], face[(k + 1) % 3]
            outline.append(a)
            way = b[:3] - a[:3]
            size = float(np.sqrt((way * way).sum()))
            at = (points - a[:3]) @ way / size
            off = points - a[:3] - at[:, None] * way / size
            on = np.flatnonzero((at > 2.0 * near_m) & (at < size - 2.0 * near_m) & ((off * off).sum(axis=1) < near_m * near_m))
            outline += [np.concatenate([points[i], a[3:] + (b[3:] - a[3:]) * at[i] / size]) for i in on[np.argsort(at[on], kind="stable")]]
        if len(outline) == 3:
            out.append(face)
            continue
        middle = face.mean(axis=0)
        out += [np.stack([middle, outline[i], outline[(i + 1) % len(outline)]]) for i in range(len(outline))]
    return np.stack(out)


def _engine(pod: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The pod with its back end opened into an oval engine mouth: the faces and each one's paint role."""
    turn = np.linspace(0.0, 2.0 * np.pi, ENGINE_SIDES, endpoint=False)
    back = (pod[..., 3:].mean(axis=1)[:, 2] > 0.5) & (pod[..., 2].mean(axis=1) > 800.0)
    inside, outside = pod[back], [pod[~back]]
    for a in turn:  # one flat cut a side of the oval; what lies past it is hull
        beyond, inside = _cut_side(inside, a, 1.0)
        outside.append(beyond)
    rim_points = np.concatenate([*outside[1:], inside])[..., :3].reshape(-1, 3)
    rim_points = rim_points[np.unique(np.round(rim_points, 2), axis=0, return_index=True)[1]]
    hull = np.concatenate([outside[0], _stitched(np.concatenate(outside[1:]), rim_points)])
    floor, floor_role = _funnel(float(inside[..., 2].min()) - ENGINE_DEEP_M)
    # The walls from the mouth's rim down to the floor, facing in.
    points, faces = stl_clean.welded(inside[..., :3], 1e-3)
    ways = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    rim = ways[~np.isin(ways[:, 0] * len(points) + ways[:, 1], ways[:, 1] * len(points) + ways[:, 0])]
    a, b = points[rim[:, 0]], points[rim[:, 1]]
    a1, b1 = a.copy(), b.copy()
    a1[:, 2] = b1[:, 2] = floor[..., 2].max() - 0.1  # a little past the rim, so nothing shows between them

    def wall(p: np.ndarray) -> np.ndarray:
        n = np.column_stack([ENGINE_AT[0] - p[:, 0], (ENGINE_AT[1] - p[:, 1]) * (ENGINE_HALF[0] / ENGINE_HALF[1]) ** 2, np.zeros(len(p))])
        return np.column_stack([p, n / np.linalg.norm(n, axis=1, keepdims=True)])

    walls = np.concatenate([np.stack([wall(a), wall(b), wall(b1)], axis=1), np.stack([wall(a), wall(b1), wall(a1)], axis=1)])
    out = np.concatenate([hull, walls, floor])
    role = np.array(["hull"] * len(hull) + ["nozzle"] * len(walls) + floor_role, dtype=object)
    return out, role


def _barrel_roles(soup: np.ndarray, gun: dict, heavy: bool) -> np.ndarray:
    """A barrel's paint: the tube and its bore (a heavy one's is lit, ``bore_glow``)."""
    middle, normal = soup[..., :3].mean(axis=1), soup[..., 3:].mean(axis=1)
    out = middle[:, :2] - np.asarray(gun["muzzle"][:2])
    reach = np.sqrt((out * out).sum(axis=1))
    inward = (out * normal[:, :2]).sum(axis=1) < -0.2 * reach
    floor = (reach < BORE_SHARE * float(gun["radius"])) & (normal[:, 2] < -0.5)
    role = np.full(len(soup), "barrel" if heavy else "steel", dtype=object)
    role[inward] = "gun_glow" if heavy else "bore"
    role[floor] = "gun_glow" if heavy else "bore"
    return role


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
    area = np.linalg.norm(np.cross(at[:, 1] - at[:, 0], at[:, 2] - at[:, 0]), axis=1)
    keep = area > 1e-4
    return Mesh(vertices, faces[keep], np.array([index[r] for r in role])[keep], tuple(s.material(r) for r in names), vertex_normal=normals)


# --- the collision ------------------------------------------------------------------------------------------------------------------
def _hull(name: str, soup: np.ndarray, most: int = HULL_POINTS, count: int = HULL_WAYS) -> col.Shape:
    """A convex hull round a cell's faces, from the corners farthest out some way round (the others change nothing a ship this size
    would feel, and a hull of thousands of points is slow)."""
    points = np.unique(np.round(soup[..., :3].reshape(-1, 3), 3), axis=0)
    k = np.arange(count) + 0.5
    height, turn = 1.0 - 2.0 * k / count, np.pi * (1.0 + 5.0**0.5) * k
    flat = np.sqrt(1.0 - height * height)
    ways = np.stack([np.cos(turn) * flat, np.sin(turn) * flat, height], axis=1)
    return col.hull(name, points[np.unique(np.argmax(points @ ways.T, axis=0))], most, strict=False)


def _bow_cells(soup: np.ndarray) -> list[np.ndarray]:
    """The bow: its blunt block, and behind it the rails', the spine's and the keel's roots apart, so the loop's gaps stay open."""
    block = source.clipped(soup, 2, 205.0, False)
    roots = source.clipped(soup, 2, 205.0, True)
    out = [_keep(block, (2, 90.0, False)), _keep(block, (2, 90.0, True))]
    for low, high in ((230.0, 400.0), (60.0, 230.0), (-100.0, 60.0)):
        own = _keep(roots, (1, low, True), (1, high, False))
        out += [_keep(own, (0, 0.0, True)), _keep(own, (0, 0.0, False))] if low > 200.0 else [own]
    return out


RING_WALL_CUTS = (60.0, 140.0, 215.0)  # the side walls bow outward: cut here, their hulls leave the way past the spine open


def _ring_cells(soup: np.ndarray) -> list[np.ndarray]:
    """The ring hull round the spine: its roof, its floor, its corners and its two sides, so its middle stays open."""
    out = []
    for z in ((RING_M, 780.0), (780.0, 960.0)):
        part = _keep(soup, (2, z[0], True), (2, z[1], False))
        for flank in (True, False):
            side = _keep(part, (0, 0.0, flank))
            edge = 62.0 if flank else -62.0
            mid, wall = source.clipped(side, 0, edge, not flank), source.clipped(side, 0, edge, flank)
            out += [_keep(mid, (1, 140.0, True)), _keep(mid, (1, 140.0, False)), *_sliced(wall, 1, RING_WALL_CUTS)]
    return [c for c in out if len(c) > 3]


def _shapes(key: str, soup: np.ndarray) -> list[col.Shape]:
    if key == "bow":
        cells = _bow_cells(soup)
    elif key == "ring":
        cells = _ring_cells(soup)
    else:
        cells = [soup]
        for axis, places in CELLS.get(key, ()):
            cells = [c for part in cells for c in _sliced(part, axis, places)]
    size = (BOW_POINTS, BOW_WAYS) if key == "bow" else (HULL_POINTS, HULL_WAYS)
    return [_hull(f"{key}_{k}", c, *size) for k, c in enumerate(cells) if len(c) > 3]


def _sliced(soup: np.ndarray, axis: int, places: Sequence[float]) -> list[np.ndarray]:
    out = []
    for at in places:
        out.append(source.clipped(soup, axis, at, False))
        soup = source.clipped(soup, axis, at, True)
    return [*out, soup]


# --- the guns and the engines --------------------------------------------------------------------------------------------------------
def _gun(key: str) -> dict:
    """The table's entry of a gun's barrel."""
    kind, place, _ = key.split("_")
    return source.table()["guns"][f"{kind}_barrel_{place}_r"]


def light_axis(key: str) -> tuple[Vec3, Vec3]:
    """The axis a light gun swings round, and its up."""
    lean, turn = np.radians(LEAN_DEG), np.radians(LEAN_TURN_DEG if "upper" in key else -LEAN_TURN_DEG)
    way = np.array([np.sin(lean) * np.cos(turn), np.sin(lean) * np.sin(turn), -np.cos(lean)])
    up = np.array(UP) - way[1] * way
    up /= np.sqrt((up * up).sum())
    return tuple(round(float(c), 6) for c in way), tuple(round(float(c), 6) for c in up)


def gun_points(key: str) -> list[cp.Hardpoint]:
    """A barrel's hardpoints: its seat where the model shows it, and the weapon on it. The heavy ones are
    locked straight ahead, their shots crossing at the target's range."""
    way, up = light_axis(key) if key in LIGHT else (AHEAD, UP)
    gun = _gun(key)
    swing = SWING_DEG if key in LIGHT else 0.0
    length = round(gun["pivot"][2] - gun["muzzle"][2], 3)
    params = {"weapon": LIGHT_WEAPON if key in LIGHT else HEAVY_WEAPON, "traverse_deg": swing, "elevation_deg": [-swing, swing], "barrel_m": length, "barrels": 1}
    name = key.removesuffix("_r")
    mount = cp.Hardpoint(f"pulse_{name}_r", cp.TURRET, gun["pivot"], way, up, params)
    return [cp.Hardpoint(f"{name}_seat_r", cp.SEAT, gun["pivot"], AHEAD, UP, {}), mount if key in LIGHT else crossing.locked_ahead(mount)]


def engine_point() -> cp.Hardpoint:
    """The main engine in the starboard pod's back end, its exhaust straight aft."""
    floor = float(regions()["pod_r"][..., 2].max())
    return cp.Hardpoint("engine_r", cp.ENGINE, (*ENGINE_AT, round(floor, 3)), AHEAD, UP, {"share": 0.5, "radius_m": ENGINE_HALF[0]})


HOT_SPOTS = (-0.54, -0.18, 0.18, 0.54)  # the engine's hot slit, as heights in its oval: four soft spots in a row
# The lamp in a heavy barrel's mouth: a plate across the bore this deep with a dome on it (its radius and height, m). So near the mouth it
# still shows 45 degrees off the axis.
LAMP_DEEP_M, LAMP_R_M, LAMP_HIGH_M = 2.8, 1.45, 1.3
LAMP_SIDES, LAMP_RINGS = 24, 4
LIP_M, BORE_DARK_M = 0.35, 1.4  # how much of the bore's wall shows as a lip, and how deep it is dark


def _fade(x: np.ndarray) -> np.ndarray:
    """e to the power ``x``, the same bits on every machine (``core/portable_math``)."""
    return np.expm1(x) + 1.0


def _engine_at(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Where points lie in their side's engine: across and up its oval (1 at its edge), how far above its floor, and whether inside it."""
    u, v = (np.abs(p[:, 0]) - ENGINE_AT[0]) / ENGINE_HALF[0], (p[:, 1] - ENGINE_AT[1]) / ENGINE_HALF[1]
    return u, v, np.maximum(p[:, 2] - _engine_floor(), 0.0), (u * u + v * v < 1.02) & (p[:, 2] > _engine_floor() - 1.0)


@functools.lru_cache(maxsize=1)
def _engine_floor() -> float:
    soup, role = _engine(regions()["pod_r"])
    return float(soup[role == "nozzle_throat"][..., 2].min())


def engine_throat(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """1 inside the engines: their floor and walls wear no plating."""
    u, v, _, inside = _engine_at(p)
    return (inside & (np.sign(p[:, 0]) * n[:, 0] * u + n[:, 1] * v < 0.2)).astype(float)


def engine_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The engine's red light: round the hot slit, a dark red over the rest of the throat and gone up its walls."""
    u, v, rise, inside = _engine_at(p)
    return inside * _fade(-rise / 3.5) * (0.11 * _fade(-((u / 0.45) ** 2) - (v / 0.85) ** 2 * (v / 0.85) ** 2) + 0.006)


def engine_core(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The engine's yellow core: a tall slit of soft spots."""
    u, v, rise, inside = _engine_at(p)
    spots = np.minimum(np.sum([_fade(-((u / 0.19) ** 2) - ((v - at) / 0.18) ** 2) for at in HOT_SPOTS], axis=0), 1.0)
    return inside * _fade(-rise / 1.5) * spots


def _lamp(key: str) -> np.ndarray:
    """The plate and the dome across a heavy barrel's bore, facing the mouth; the plate's rim lies in the barrel's wall."""
    x, y, mouth = _gun(key)["muzzle"]
    turn = np.linspace(0.0, 2.0 * np.pi, LAMP_SIDES, endpoint=False)
    way = np.column_stack([np.cos(turn), np.sin(turn)])
    lean = np.linspace(0.0, 0.5 * np.pi, LAMP_RINGS + 1)

    def ring(reach: float, rise: float, normal: tuple[float, float]) -> np.ndarray:
        at = np.column_stack([np.array([x, y]) + reach * way, np.full(LAMP_SIDES, mouth + LAMP_DEEP_M - rise)])
        return np.column_stack([at, normal[0] * way, np.full(LAMP_SIDES, -normal[1])])

    rings = [ring(1.03 * float(_gun(key)["radius"]), 0.0, (0.0, 1.0)), ring(LAMP_R_M, 0.0, (0.0, 1.0))]
    domes = [ring(LAMP_R_M * float(np.cos(a)), LAMP_HIGH_M * float(np.sin(a)), (float(np.cos(a)), float(np.sin(a)))) for a in lean]
    out = []
    for outer, inner in [(rings[0], rings[1]), *zip(domes[:-1], domes[1:], strict=True)]:
        o1, i1 = np.roll(outer, -1, axis=0), np.roll(inner, -1, axis=0)
        out += [np.stack([outer, inner, i1], axis=1), np.stack([outer, i1, o1], axis=1)]
    faces = np.concatenate(out)
    cross = np.cross(faces[:, 1, :3] - faces[:, 0, :3], faces[:, 2, :3] - faces[:, 0, :3])
    return faces[np.sqrt((cross * cross).sum(axis=1)) > 1e-6]


def _with_lamp(key: str, soup: np.ndarray, role: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A heavy barrel with its lamp; the bore behind the lamp, which nobody sees, is left out."""
    bore = role == "gun_glow"
    front = source.clipped(soup[bore], 2, _gun(key)["muzzle"][2] + LAMP_DEEP_M + 0.4, False)
    lamp = _lamp(key)
    out = np.concatenate([soup[~bore], front, lamp])
    return out, np.concatenate([role[~bore], np.full(len(front) + len(lamp), "gun_glow", dtype=object)])


def _in_bore(key: str, p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """For points on a heavy barrel: how far they lie from its axis (m), how deep behind its mouth, and whether they are in the bore."""
    gun = _gun(key)
    u, v = np.abs(p[:, 0]) - gun["muzzle"][0], p[:, 1] - gun["muzzle"][1]
    reach, depth = hypot(u, v), p[:, 2] - gun["muzzle"][2]
    return reach, depth, (reach < 1.04 * float(gun["radius"])) & (depth < LAMP_DEEP_M + 1.0)


def bore_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The light in the heavy barrels' mouths: the lamp's dome, hot in the middle, and a faint shine round its foot."""
    out = np.zeros(len(p))
    for key in HEAVY:
        reach, _, inside = _in_bore(key, p)
        dome = 0.12 + 0.88 * _fade(-((reach / (0.7 * LAMP_R_M)) ** 2))
        out = np.maximum(out, inside * np.where(reach < LAMP_R_M, dome, 0.12 * _fade(-np.maximum(reach - LAMP_R_M, 0.0) / 0.3)))
    return out


def bore_shade(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark in the heavy barrels' bores: all but a thin lip."""
    out = np.zeros(len(p))
    for key in HEAVY:
        _, depth, inside = _in_bore(key, p)
        out = np.maximum(out, inside * np.clip((depth - LIP_M) / (BORE_DARK_M - LIP_M), 0.0, 1.0))
    return out


def shades(dark: Vec3) -> tuple[tuple[str, Marking], ...]:
    """The dark paint in the heavy barrels."""
    names = [key[:-1] + side for side in "rl" for key in HEAVY]
    return tuple((name, Marking.paint(name, dark, bore_shade, placed=True)) for name in names)


def glows(red: Vec3, yellow: Vec3, engine_strength: float, bore: Vec3, bore_strength: float) -> tuple[tuple[str, Marking], ...]:
    """The lights in the engines and the heavy barrels."""
    out = []
    for side in "rl":
        pod = f"pod_{side}"
        out += [(pod, Marking.glow(pod, red, engine_strength, engine_glow)), (pod, Marking.glow(pod, yellow, engine_strength, engine_core))]
        for key in HEAVY:
            name = key[:-1] + side
            out.append((name, Marking.glow(name, bore, bore_strength, bore_glow)))
    return tuple(out)


SECTION_OF = {"spine": "spine", "reactor": "reactor", "bow": "bow", "ring": "ring", "fin_top": "fin_top", "fin_keel": "fin_keel", "rail_r": "rail_r",
              "strut_r": "strut_r", "wing_r": "wing_r", "pod_r": "pod_r"}


def _module(key: str, soup: np.ndarray, role: np.ndarray, s: Style, section: str, points: Sequence[cp.Hardpoint], skin: str, covered: bool, layout) -> cp.Module:  # noqa: ANN001
    mesh = _mesh(soup, role, s)
    mass = round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1)
    part = Part(key, mesh, {}, [], mass, "") if layout is None else Part(key, mesh, {}, [], mass, "", layout)
    return cp.Module(part, tuple(_shapes(key, soup)) if covered else (), tuple(points), None, cp.RIGHT if key.endswith("_r") else cp.LONE, 1.0, section, skin, covered)


def modules(s: Style, courses: paint.Courses) -> list[cp.Module]:
    """Every module in its place and section: the center line's and the starboard one of each pair."""
    out = []
    for key, soup in regions().items():
        role = np.full(len(soup), "hull", dtype=object)
        if key == "pod_r":
            soup, role = _engine(soup)
        out.append(_module(key, soup, role, s, SECTION_OF[key], [engine_point()] if key == "pod_r" else [], cp.SKIN_NONE, True, paint.layout(key, courses)))
    fittings: list[np.ndarray] = []
    roles: list[np.ndarray] = []
    for e, soup in source.details():
        if e["name"] in ("heavy_barrel", "light_barrel"):
            key = f"{e['name'].split('_')[0]}_{'upper' if 0.5 * (e['box'][1] + e['box'][4]) > -56.0 else 'lower'}_r"
            heavy = key in HEAVY
            role = _barrel_roles(soup, _gun(key), heavy)
            if heavy:
                soup, role = _with_lamp(key, soup, role)
            out.append(_module(key, soup, role, s, "pod_r", gun_points(key), cp.SKIN_NONE, heavy, EMPTY))
            continue
        fittings.append(soup)
        roles.append(np.full(len(soup), "hull_dark" if e["name"] == "mount_plate" else "steel", dtype=object))
    out.append(_module("gun_fittings_r", np.concatenate(fittings), np.concatenate(roles), s, "pod_r", [], cp.SKIN_NONE, False, EMPTY))
    return out


__all__ = ["CELLS", "ENGINE_AT", "ENGINE_HALF", "HEAVY", "LENGTH_M", "LIGHT", "SECTION_OF", "SWING_DEG", "engine_point", "engine_throat", "glows", "gun_points", "modules", "regions", "shades"]
