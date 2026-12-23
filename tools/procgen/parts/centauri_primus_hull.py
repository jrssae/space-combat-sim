"""The Centauri Primus's hull as capital modules: its source model's own faces (``parts/centauri_primus_source.py``) sorted into damage
sections and painted by part. The turrets, models of their own, are ``parts/centauri_primus_guns.py``'s; the emblems, windows and lights are
``parts/centauri_primus_marks.py``'s.

Authored frame: x to starboard, y up from the middle plane, z aft from the prongs' tips; meters. The ship is mirrored side to side and,
but for the hatch on its bow, top to bottom.
"""

from __future__ import annotations

import functools
import itertools
import json
from collections.abc import Callable, Sequence
from pathlib import Path
from typing import NamedTuple

import numpy as np

from ..core import collision as col
from ..core.geometry import Mesh
from ..styles import Style
from . import Part
from . import capital as cp
from . import centauri_primus_source as source

LENGTH_M = 1670.0
CELLS_FILE = Path(__file__).with_name("centauri_primus_data") / "collision.json"  # written by tools/refview/centauri_primus_collision.py
HULL_POINTS = 32  # a collision hull keeps at most this many corners
HULL_GAP_M, HULL_THIN_M = 0.8, 0.5  # what it may leave out of its piece, and the least it is thick

# The docking bay between the prongs: its mouth and back wall, and how far its floor and roof stand off the middle plane.
BAY_MOUTH_Z, BAY_WALL_Z, BAY_HALF_W, BAY_HALF_H = 506.9, 679.4, 78.0, 17.9
# The sealed hollow behind the bay's back wall, which nothing drawn fills: one box of collision does, so the ship is solid there.
BEHIND_BAY = ((-97.0, -10.5, 688.0), (97.0, 10.5, 838.0))
# Each engine: its middle's x at the mouth, the throat floor's and the mouth's z, and the throat's half width and height there.
ENGINES = {"engine_inner": (137.9, 1232.0, 1258.0, 12.8, 7.3), "engine_outer": (189.2, 1180.0, 1194.0, 9.7, 6.5)}
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)

PAINT = {
    "body": "hull", "arm": "hull", "bay": "hull_panel", "prong": "flank_red", "prong_rod": "flank_red", "groove": "groove", "strip": "red", "pipe": "red", "dome": "red", "dome_knob": "hull_dark",
    "rack": "hull_dark", "slat": "hull_dark", "nose_tube": "steel", "bay_lamp": "steel", "bay_clamp": "steel", "hatch": "hull_panel", "hatch_fitting": "hull_dark", "wing_inner": "hull",
    "wing_outer": "red", "edge_tube": "red", "wing_rod": "steel", "tip_fin": "tip_fin", "tip_rod": "steel", "small_pad": "hull_dark", "big_pad": "hull", "crown": "hull_panel", "crown_lamp": "steel",
    "spine_house": "hull_panel", "roof_house": "hull_panel", "battery": "hull_dark", "tower": "steel", "crate": "hull_dark", "cradle": "hull_dark", "launch_tube": "tube", "stern": "flank_red",
    "stern_dome": "hull_panel", "rib": "tube", "fin": "flank_red", "fin_rod": "steel", "spike": "flank_red", "engine_inner": "hull_panel", "engine_outer": "hull_panel", "fitting": "hull_dark",
}  # fmt: skip


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.sqrt((v * v).sum(axis=-1, keepdims=True)), 1e-12)


def _flat(soup: np.ndarray) -> np.ndarray:
    """Each face's own normal."""
    return _unit(np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3]))


def in_bay(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Whether points lie on the docking bay's inside: its floor, roof, sides and back wall."""
    inward = (p[:, 1] * n[:, 1] < 0.0) & (np.abs(n[:, 1]) > 0.3)
    side = (p[:, 0] * n[:, 0] < 0.0) & (np.abs(n[:, 0]) > 0.5)
    back = (n[:, 2] < -0.7) & (np.abs(p[:, 2] - BAY_WALL_Z) < 1.0)
    return (p[:, 2] > BAY_MOUTH_Z) & (p[:, 2] < BAY_WALL_Z + 1.0) & (np.abs(p[:, 0]) < 104.0) & (np.abs(p[:, 1]) < BAY_HALF_H + 1.0) & (inward | side | back)


class Berth(NamedTuple):
    """One craft's place in the docking bay: how far to starboard of the middle line its own middle stands, and its box (across, up,
    along the ship). It comes and goes along the ship, its middle on the middle plane."""

    craft: str
    x: float
    size: tuple[float, float, float]


# Side by side with 8 m between them, each as far off the bay's back wall.
BAY_BERTHS = (Berth("centauri_brezebel", -24.0, (39.1, 25.3, 60.0)), Berth("centauri_shuttle", 30.0, (52.0, 13.5, 36.0)))
BERTH_GAP_M = 8.0


def bay_points(glow: tuple[float, float, float]) -> list[cp.Hardpoint]:
    """The docking bay's hardpoint, with its two berths for visitors, and the light in it. No craft of the ship's own lives here."""
    w, h, deep = 2.0 * BAY_HALF_W, 2.0 * BAY_HALF_H, BAY_WALL_Z - BAY_MOUTH_Z
    runs = [deep - BERTH_GAP_M - 0.5 * b.size[2] for b in BAY_BERTHS]
    params = {"exit": (0.0, -h / 6.0, BAY_MOUTH_Z), "mouth_m": [round(w, 3), round(h, 3)], "depth_m": round(deep, 3), "craft": BAY_BERTHS[0].craft, "capacity": len(BAY_BERTHS),
              "berths": len(BAY_BERTHS), "berth_craft": [b.craft for b in BAY_BERTHS], "berth_across_m": [b.x for b in BAY_BERTHS], "berth_run_m": [round(r, 3) for r in runs],
              "berth_height_m": [0.0 for _ in BAY_BERTHS], "visitors": True, "visitors_only": True}  # fmt: skip
    light = {"role": "bay", "colour": [round(float(c), 4) for c in glow], "range_m": round(2.0 * (w + h), 2)}
    middle = 0.5 * (BAY_MOUTH_Z + BAY_WALL_Z)
    return [cp.Hardpoint("bay_dock", cp.BAY, (0.0, -h / 6.0, middle), AHEAD, UP, params), cp.Hardpoint("bay_dock_light", cp.LIGHT, (0.0, 0.0, middle), AHEAD, UP, light)]


# --- the paint by part -------------------------------------------------------------------------------------------------------------
def roles_of(name: str, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell: its part's, and the inner wings' red panels in their gray edges, the bow deck's red,
    the bay's inside and the engines' throats apart."""
    n, c = _flat(soup), soup[..., :3].mean(axis=1)
    role = np.full(len(soup), PAINT.get(name, "hull_panel"), dtype=object)
    if name == "wing_inner":
        role[np.abs(n[:, 1]) > 0.9995] = "red"
    elif name == "bay":
        role[:] = "red"
        role[(n[:, 2] < -0.5) | (c[:, 2] < 507.0) | ((c[:, 2] < 526.0) & (np.abs(c[:, 0]) > 46.0))] = "hull_dark"  # the lips of the mouth and the lamps' housings
        role[in_bay(c, n)] = "bay_hall"
    elif name == "hatch":
        role[(n[:, 1] > 0.6) & (c[:, 1] > 30.0)] = "red"
    elif name in ENGINES:
        _, floor, mouth, _, _ = ENGINES[name]
        role[(n[:, 2] > 0.9) & (np.abs(c[:, 2] - mouth) < 1.0)] = "steel"
        off = np.abs(c[:, 0]) - ENGINES[name][0]
        inward = (off * n[:, 0] * np.sign(c[:, 0]) + c[:, 1] * n[:, 1]) < 0.0
        role[((c[:, 2] > floor - 1.0) & inward) | ((n[:, 2] > 0.9) & (np.abs(c[:, 2] - floor) < 1.0))] = "nozzle_throat"
    return role


# --- the meshes --------------------------------------------------------------------------------------------------------------------
def mesh_of(soup: np.ndarray, role: np.ndarray, s: Style) -> Mesh:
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


ALONE = ("body", "bay", "prong", "strip", "wing_inner", "wing_outer", "edge_tube", "tip_fin", "engine_inner", "engine_outer", "spike", "stern", "crown", "roof_house", "spine_house")
QUARTERS = ("arm", "fin", "stern_dome")  # drawn above and below the middle plane
SOLID = ("tower", "battery", "crate", "rib", "fin_rod", "wing_rod", "tip_rod")  # small parts that stop shots; they pass through the others
HULLED = (*ALONE, *QUARTERS, *SOLID, "prong_rod", "hatch")


def key_of(entry: dict) -> str:
    """The module a shell is drawn in: the big parts on their own, the rest with their section's other small parts."""
    name, section, box = entry["name"], entry["section"], entry["box"]
    x, y = box[0] + box[3], box[1] + box[4]
    side = "" if abs(x) < 20.0 else "_r" if x > 0.0 else "_l"
    if name in ALONE:
        return f"{name}{side}"
    if name in QUARTERS:
        return f"{name}_{'top' if y > 0.0 else 'low'}{side}"
    if name in ("prong_rod", "groove", "slat"):
        return f"{name}s{side}"
    if name in ("launch_tube", "cradle"):
        return f"launchers_{'top' if y > 0.0 else 'low'}{side}"
    if name == "hatch":
        return "hatch"
    return f"{'solids' if name in (*SOLID, 'big_pad') else 'fittings'}_{section}"  # the big pads are in the body's own hulls


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, tuple[str, list[tuple[str, np.ndarray]]]]:
    """Every module's section and its shells, each with its part's name."""
    out: dict[str, tuple[str, list[tuple[str, np.ndarray]]]] = {}
    for entry, soup in source.drawn():
        out.setdefault(key_of(entry), (entry["section"], []))[1].append((entry["name"], soup))
    return out


def _hull(name: str, points: np.ndarray) -> col.Shape | None:
    """A hull round points. A flat piece is given a little thickness, and a hull that has to drop corners is drawn out until what is left
    outside it is no more than :data:`HULL_GAP_M`."""
    points = np.unique(np.round(points.reshape(-1, points.shape[-1])[:, :3], 3), axis=0)
    if len(points) < 3:
        return None
    size = np.ptp(points, axis=0)
    if size.min() < HULL_THIN_M:
        off = np.where(size == size.min(), 0.5 * HULL_THIN_M, 0.0)
        points = np.concatenate([points - off, points + off])
    shape = col.hull(name, points, HULL_POINTS, strict=False)
    for _ in range(3):
        left_out = float((points @ np.asarray(shape.faces.normals).T - np.asarray(shape.faces.offsets)).max())
        if left_out <= HULL_GAP_M:
            break
        way = _unit((shape.points - shape.points.mean(axis=0)) / np.maximum(0.5 * size, 1.0))
        shape = col.hull(name, shape.points + (left_out - 0.5 * HULL_GAP_M) * way, HULL_POINTS, strict=False)
    return shape


@functools.lru_cache(maxsize=1)
def _cells() -> dict[str, list[list[float]]]:
    return json.loads(CELLS_FILE.read_text(encoding="utf-8"))


def _tris_of(parts: list[tuple[str, np.ndarray]], name: str) -> np.ndarray:
    return np.concatenate([p for n, p in parts if n == name])[..., :3]


def whole_parts() -> list[tuple[str, np.ndarray]]:
    """The big parts' names and triangles, the shells one part is drawn as in a module put together."""
    return [(name, _tris_of(parts, name)) for _, parts in regions().values() for name in sorted({n for n, _ in parts} & set(HULLED))]


INSIDE_WAYS = ((0.1637, 0.9731, 0.1622), (0.9127, -0.2113, 0.3497))  # odd directions, so a ray meets no edge
CAP_STEPS = 6


def _inside(tris: np.ndarray, points: np.ndarray) -> np.ndarray:
    """Whether points lie inside a closed shell: a ray from each, both ways it is tried, leaves through an odd number of faces."""
    out = np.ones(len(points), dtype=bool)
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    for way in np.array(INSIDE_WAYS):
        h = np.cross(way, e2)
        det = (e1 * h).sum(axis=1)
        det = np.where(np.abs(det) < 1e-12, np.inf, det)
        s = points[:, None] - a
        u = (s * h).sum(axis=2) / det
        q = np.cross(s, e1)
        v, t = (q @ way) / det, (q * e2).sum(axis=2) / det
        out &= ((u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 0.0)).sum(axis=1) % 2 == 1
    return out


def piece(tris: np.ndarray, box: Sequence[float]) -> np.ndarray:
    """The corners of what a cell (x0, y0, z0, x1, y1, z1) holds of a closed shell: its faces cut to the cell, and points on the cell's own
    sides that lie inside the shell, so a hull round them fills the solid and not only its skin."""
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    cut = tris
    for axis in range(3):
        if len(cut) and (box[axis] > -9000.0 or box[axis + 3] < 9000.0):
            cut = clip_slab(cut, axis, box[axis], box[axis + 3])
    lo, hi = np.maximum(tris.min(axis=(0, 1)), box[:3]), np.minimum(tris.max(axis=(0, 1)), box[3:])
    if (hi <= lo).any():
        return cut.reshape(-1, 3)
    caps = []
    for axis in range(3):
        u, v = (k for k in range(3) if k != axis)
        a, b = (g.ravel() for g in np.meshgrid(np.linspace(lo[u], hi[u], CAP_STEPS), np.linspace(lo[v], hi[v], CAP_STEPS)))
        for at in (box[axis], box[axis + 3]):
            if lo[axis] <= at <= hi[axis]:
                side = np.empty((len(a), 3))
                side[:, axis], side[:, u], side[:, v] = at, a, b
                caps.append(side)
    if not caps:
        return cut.reshape(-1, 3)
    points = np.unique(np.concatenate(caps), axis=0)
    return np.concatenate([cut.reshape(-1, 3), points[_inside(tris, points)]])


def pieces(name: str, parts: list[tuple[str, np.ndarray]]) -> list[np.ndarray]:
    """The corners a part's collision hulls go round: its pieces by the table's cells, turned to the part's side, or each of its shells whole."""
    boxes = _cells().get(name)
    if name == "crate":
        return [_tris_of(parts, name)]  # three plates in one stack
    if boxes is None:
        return [p[..., :3] for n, p in parts if n == name]
    tris = _tris_of(parts, name)
    lo, hi = tris.min(axis=(0, 1)), tris.max(axis=(0, 1))
    turn = np.array([-1.0 if hi[0] < 1.0 else 1.0, -1.0 if hi[1] < 1.0 else 1.0, 1.0])
    return [p * turn for box in boxes if len(p := piece(tris * turn, box))]


def _with_pads(piece_points: np.ndarray) -> np.ndarray:
    """A piece of the body with the big pads that lie on it, so one hull goes round both."""
    lo, hi = piece_points.min(axis=0), piece_points.max(axis=0)
    pads = [soup[..., :3].reshape(-1, 3) for entry, soup in source.drawn() if entry["name"] == "big_pad"]
    middle = [0.5 * (p.min(axis=0) + p.max(axis=0)) for p in pads]
    on = [p for p, m in zip(pads, middle, strict=True) if ((m > lo) & (m < hi))[[0, 2]].all()]
    return np.concatenate([piece_points, *on])


def module_of(key: str, section: str, soup: np.ndarray, roles: np.ndarray, s: Style, points: Sequence[cp.Hardpoint] = (), skin: str = cp.SKIN_HULL,
              hulls: Sequence[np.ndarray] | None = None) -> cp.Module:
    """One module from its faces, with a collision hull round each of ``hulls`` (the whole of it when left out)."""
    mesh = mesh_of(soup, roles, s)
    shapes = tuple(h for k, p in enumerate([soup] if hulls is None else hulls) if (h := _hull(f"{key}_{k}", p)) is not None)
    return cp.Module(Part(key, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), ""), shapes, tuple(points), None, cp.LONE, 1.0, section, skin, bool(shapes))


SMALL = ("fittings", "solids", "launchers", "hatch", "groove", "slat", "prong_rod", "engine")


def modules(s: Style, points: Callable[[str], Sequence[cp.Hardpoint]], panes: dict[str, np.ndarray] | None = None) -> list[cp.Module]:
    """Every module of the model in its place and section; ``points`` gives the hardpoints a module carries, ``panes`` the lit windows' faces over some of them."""
    out = []
    for key, (section, parts) in regions().items():
        soup, roles = np.concatenate([p for _, p in parts]), np.concatenate([roles_of(name, p) for name, p in parts])
        if panes and key in panes:
            soup, roles = np.concatenate([soup, panes[key]]), np.concatenate([roles, np.full(len(panes[key]), "window", dtype=object)])
        skin = cp.SKIN_FITTING if key.startswith(SMALL) else cp.SKIN_HULL
        hulls = [q for name in dict.fromkeys(n for n, _ in parts if n in HULLED) for q in pieces(name, parts)]
        if key == "body":
            hulls = [_with_pads(q) for q in hulls]
        if key == "bay":
            hulls.append(np.array(list(itertools.product(*zip(*BEHIND_BAY, strict=True)))))
        out.append(module_of(key, section, soup, roles, s, points(key), skin, hulls))
    return out


__all__ = ["BAY_BERTHS", "BAY_HALF_H", "BAY_HALF_W", "BAY_MOUTH_Z", "BAY_WALL_Z", "ENGINES", "LENGTH_M", "PAINT", "bay_points", "in_bay", "mesh_of", "module_of", "modules", "regions", "roles_of"]
