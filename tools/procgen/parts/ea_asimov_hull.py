"""The Asimov liner's hull as capital modules: its source model's own faces (``parts/ea_asimov_source.py``) sorted into damage sections,
with their paint, their collision and the engines' hardpoints. The sphere's skin, the bowl, the collars and the shuttle bay, which the
turning band, the liveries and the traffic need in another shape than the model's, are ``parts/ea_asimov.py``'s.

Authored frame: x to starboard, y up from the sphere's axis, z aft from the saucer's nose; meters. The spine's two sides differ, so it is
drawn as the model has it; the engines and the pipes on their flanks are the starboard pair's, mirrored to port.
"""

from __future__ import annotations

import dataclasses
import functools
from collections.abc import Sequence

import numpy as np

from ..core import collision as col
from ..core.curved_refine import skinned
from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..styles import Style
from . import Part
from . import capital as cp
from . import capital_solids as cs
from . import ea_asimov_source as source
from .capital_hull import HullRoles
from .ea_nova_source import clipped

HULL_POINTS = 32  # a collision hull keeps at most this many corners
CREASE_DEG = 30.0  # faces that meet at less shade as one curve
BARRELS = ("saucer", "engine", "reactor", "tank")  # big faces count for more in these shells' shading, so their long sides stay straight

# The module, its section, its skin and whether it has collision of its own, for each part. The small parts are drawn only.
PARTS: dict[str, tuple[str, str, str, bool]] = {
    "saucer": ("saucer", "bridge", cp.SKIN_HULL, True), "neck": ("saucer_neck", "bridge", cp.SKIN_HULL, True),
    "keel": ("keel", "spine", cp.SKIN_HULL, True), "skirt": ("skirt", "spine", cp.SKIN_HULL, True), "column": ("column", "spine", cp.SKIN_HULL, True),
    "bulkhead": ("bulkhead", "spine", cp.SKIN_HULL, True), "fin": ("fins", "spine", cp.SKIN_FITTING, True), "pod": ("pods", "spine", cp.SKIN_FITTING, True),
    "thruster": ("thrusters", "spine", cp.SKIN_FITTING, True), "seat": ("thruster_seats", "spine", cp.SKIN_FITTING, True), "tank": ("tanks", "spine", cp.SKIN_FITTING, True),
    "pipe": ("spine_pipes", "spine", cp.SKIN_FITTING, False), "fitting": ("spine_fittings", "spine", cp.SKIN_FITTING, False), "pad": ("spine_fittings", "spine", cp.SKIN_FITTING, False),
    "mast": ("spine_fittings", "spine", cp.SKIN_FITTING, False),
    "tooth": ("collar_teeth", "face", cp.SKIN_FITTING, True), "clamp_fore": ("clamps_fore", "habitat", cp.SKIN_FITTING, True), "clamp_aft": ("clamps_aft", "sphere_aft", cp.SKIN_FITTING, True),
    "tooth_aft": ("aft_teeth", "sphere_aft", cp.SKIN_FITTING, True),
    "arm": ("frame_arms", "reactor", cp.SKIN_FITTING, True), "hub": ("frame_hub", "reactor", cp.SKIN_HULL, True), "hatch": ("frame_pipes", "reactor", cp.SKIN_FITTING, False),
    "frame_pipe": ("frame_pipes", "reactor", cp.SKIN_FITTING, False), "reactor": ("reactors", "reactor", cp.SKIN_HULL, True),
    "engine": ("engine", "engine_r", cp.SKIN_HULL, True), "engine_pipe": ("engine_pipes", "engine_r", cp.SKIN_FITTING, False),
}  # fmt: skip
# Each part's paint: the pale plating, the grey of the working parts, the dark of what lies behind them.
PAINT = {
    "saucer": "hull_panel", "neck": "hull_dark", "keel": "hull_dark", "skirt": "hull_panel", "column": "hull_dark", "bulkhead": "hull_panel", "fin": "hull_dark", "pod": "hull_dark",
    "thruster": "hull_panel", "seat": "hull_dark", "tank": "hull_panel", "pipe": "hull_panel", "fitting": "hull_panel", "pad": "hull_dark", "mast": "hull_dark", "tooth": "hull_panel",
    "clamp_fore": "hull", "clamp_aft": "hull", "tooth_aft": "hull_panel", "arm": "hull_dark", "hub": "hull_dark", "hatch": "hull_panel", "frame_pipe": "hull_panel", "reactor": "hull_panel",
    "engine": "hull_panel", "engine_pipe": "hull_dark",
}  # fmt: skip
DARK = HullRoles(side="hull_dark", deck="hull_dark", keel="hull_dark", cap="hull_dark")

# The spine's collision, cell by cell along z: the skirt's steps, and the saucer's round the upright axis it is turned on.
SKIRT_Z = (71.0, 84.0, 106.0, 118.0, 134.0, 150.0, 166.0, 182.0)
SAUCER_Y = (33.0, 38.0, 45.0, 52.0, 56.2, 64.0)
FIN_Z, FIN_TIP_Z = 181.8, 188.0  # the keel fins end open here, and are drawn to a point there

# The engines: the bore's axis, where its middle leaves the slanted mouth, its floor, and its mouth's half width and height.
ENGINE_XY, ENGINE_MOUTH_Z, ENGINE_FLOOR_Z, ENGINE_BORE = 38.2, 593.5, 573.9, (13.6, 11.3)
STEP_LAP = 0.6  # how far one collision step or half reaches into the next
ENGINE_CUTS = (469.0, 504.3, 530.4, 574.6)  # the nacelle's solid steps; the walls round the bore stand aft of them
BORE_SECTORS = 12
# The saucer's front window: the panes of the slot the model leaves open there, bottom and top edge by its distance from the middle.
PANES = (((0.0, 56.9, 29.2), (0.0, 58.8, 33.1)), ((3.3, 56.8, 29.4), (2.3, 59.1, 33.8)), ((6.9, 56.3, 29.5), (4.4, 59.2, 34.7)), ((10.0, 56.4, 31.1), (6.4, 59.3, 35.8)),
         ((12.3, 56.7, 33.3), (8.4, 59.2, 37.0)), ((13.7, 57.3, 36.6), (10.6, 58.8, 38.4)), ((13.5, 57.5, 37.4), (13.0, 58.0, 38.9)))
PROUD_M = 0.12  # how far a pane or a port stands out of the skin it lies on
# The small dark ports round the saucer's dome: the dome's upright axis, their height, their bearings from the bow and their half size.
DOME_Z, PORT_Y, PORTS_DEG, PORT_HALF_M = 56.4, 61.5, (15.0, 45.0, 75.0, 105.0, 135.0, 165.0), (0.9, 0.12)


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.sqrt((v * v).sum(axis=-1, keepdims=True)), 1e-12)


def _rounded(soup: np.ndarray) -> np.ndarray:
    """A shell's faces (n, 3, 6) split in four, each edge's middle moved out onto the curve its ends' normals tell of, so the wide saucer's
    outline shows no corners. Both faces at an edge get the same middle; the edges of an opening stay straight."""
    ends = np.stack([soup, np.roll(soup, -1, axis=1)], axis=2)  # (n, 3 edges, 2 ends, 6)
    place, normal = ends[..., :3], ends[..., 3:]
    middle = place.mean(axis=2)
    out = 0.5 * (normal * ((place - middle[:, :, None]) * normal).sum(axis=-1, keepdims=True)).mean(axis=2)
    keys = np.sort(np.round(place / 1e-3).astype(np.int64).view([("", np.int64)] * 3)[..., 0], axis=2).reshape(-1, 2)
    _, edge, faces = np.unique(keys, axis=0, return_inverse=True, return_counts=True)
    edge = edge.reshape(-1)
    shared = np.zeros((len(faces), 3))
    np.add.at(shared, edge, out.reshape(-1, 3))
    shared *= (faces > 1)[:, None] / faces[:, None]
    middles = np.concatenate([middle + shared[edge].reshape(middle.shape), _unit(normal.sum(axis=2))], axis=2)
    a, b, c = soup[:, 0], soup[:, 1], soup[:, 2]
    ab, bc, ca = middles[:, 0], middles[:, 1], middles[:, 2]
    return np.concatenate([np.stack(f, axis=1) for f in ((a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca))])


def _drawn(shell: source.Shell) -> np.ndarray:
    """A shell's faces as drawn, (n, 3, 6): each corner's place and its normal."""
    soup = np.concatenate(skinned(shell.tris, CREASE_DEG, by_area=shell.name in BARRELS).corners(), axis=2)
    return _rounded(soup) if shell.name == "saucer" else soup


def roles_of(name: str, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell: its part's, and the engines' bores apart."""
    role = np.full(len(soup), PAINT[name], dtype=object)
    p = soup[..., :3]
    n, c = _unit(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])), p.mean(axis=1)
    if name == "engine":
        u, v = np.abs(c[:, 0]) - ENGINE_XY, np.abs(c[:, 1]) - ENGINE_XY
        inward = (u * np.sign(c[:, 0]) * n[:, 0] + v * np.sign(c[:, 1]) * n[:, 1]) < -0.2 * hypot(u, v)
        inside = hypot(u / ENGINE_BORE[0], v / ENGINE_BORE[1]) < 1.12
        role[(c[:, 2] > ENGINE_FLOOR_Z - 3.0) & inside & inward] = "nozzle"
        role[(c[:, 2] > ENGINE_FLOOR_Z - 3.0) & (c[:, 2] < ENGINE_FLOOR_Z + 3.0) & inside & (n[:, 2] > 0.7)] = "nozzle_throat"
        role[(c[:, 2] > 585.0) & (n[:, 2] > 0.5)] = "bell_lip"
        role[(np.abs(n[:, 2]) > 0.7) & (c[:, 2] < 535.0)] = "hull_dark"  # the shoulders between the nacelle's steps
    elif name == "reactor":
        role[(n[:, 2] > 0.7) & (c[:, 2] > 570.0)] = "hull_dark"
    elif name == "skirt":
        role[n[:, 1] > 0.35] = "hull_dark"  # the deck the machinery stands on
    return role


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


# --- the collision -----------------------------------------------------------------------------------------------------------------
def _hull(name: str, points: np.ndarray) -> col.Shape | None:
    """A hull round points, or None where they lie in a plane."""
    points = np.unique(np.round(points.reshape(-1, points.shape[-1])[:, :3], 3), axis=0)
    if len(points) < 4 or np.ptp(points, axis=0).min() < 0.3:
        return None
    return col.hull(name, points, HULL_POINTS, strict=False)


def _steps(name: str, tris: np.ndarray, axis: int, cuts: Sequence[float], core: Sequence[float] | None = None) -> list[col.Shape | None]:
    """A hull round what the shell has between each two cuts across ``axis``, each ``STEP_LAP`` into the next so no gap opens between them;
    ``core``: a point of the line along ``axis`` that every hull reaches in to, for the slices of a round shell."""
    out = []
    for k, (a, b) in enumerate(zip(cuts, [*(b + STEP_LAP for b in cuts[1:-1]), cuts[-1]], strict=False)):
        points = clipped(clipped(tris, axis, a, True), axis, b, False).reshape(-1, 3)
        if core is not None and len(points):
            ends = np.array([core, core], dtype=float)
            ends[:, axis] = points[:, axis].min(), points[:, axis].max()
            points = np.concatenate([points, ends])
        out.append(_hull(f"{name}_{k}", points))
    return out


def _bore_walls(name: str, tris: np.ndarray) -> list[col.Shape | None]:
    """The nacelle round its open bore, a hull a sector, so shots and craft pass into the nozzle."""
    p = tris.reshape(-1, 3)
    p = p[p[:, 2] > ENGINE_CUTS[-1] - 0.5]
    mid = np.array([np.sign(p[:, 0].mean()) * ENGINE_XY, np.sign(p[:, 1].mean()) * ENGINE_XY])
    out = []
    rays = [(k + 0.5) * 2.0 * np.pi / BORE_SECTORS for k in range(BORE_SECTORS)]
    for k, a in enumerate(rays):
        b = a + 2.0 * np.pi / BORE_SECTORS
        part = tris
        for angle, sign in ((a, 1.0), (b, -1.0)):  # the wedge between the two rays
            across = np.array([-np.sin(angle), np.cos(angle)]) * sign
            part = _beyond(part, mid, across)
        part = clipped(part, 2, ENGINE_CUTS[-1], True)
        q = part.reshape(-1, 3)
        out.append(_hull(f"{name}_wall_{k}", q[hypot((q[:, 0] - mid[0]) / ENGINE_BORE[0], (q[:, 1] - mid[1]) / ENGINE_BORE[1]) > 0.8]))
    return out


def _beyond(tris: np.ndarray, at: np.ndarray, across: np.ndarray) -> np.ndarray:
    """The part of the triangles on the side of the upright plane through ``at`` that ``across`` (x, y) points to."""
    turn = np.array([[across[0], across[1], 0.0], [-across[1], across[0], 0.0], [0.0, 0.0, 1.0]])
    off = np.array([at[0], at[1], 0.0])
    return clipped((tris - off) @ turn.T, 0, 0.0, True) @ turn + off


def _shapes(name: str, tris: np.ndarray, tag: str) -> list[col.Shape | None]:
    """One shell's collision."""
    if name in ("saucer", "reactor", "keel"):  # rounder than one hull's corners can follow: a half to each side
        axis, cuts = {"saucer": (1, SAUCER_Y), "reactor": (2, (469.0, 505.0, 577.0, 601.0)), "keel": (2, (26.0, 46.0, 114.0))}[name]
        parts = [clipped(tris, 0, -STEP_LAP if side else STEP_LAP, side) for side in (True, False)]
        if name == "saucer":  # wide enough for a fore and an aft half too
            parts = [clipped(part, 2, DOME_Z + (-STEP_LAP if side else STEP_LAP), side) for part in parts for side in (True, False)]
            return [q for k, part in enumerate(parts) for q in _steps(f"{tag}_{k}", part, axis, cuts, (0.0, 0.0, DOME_Z))]
        return [q for k, part in enumerate(parts) for q in _steps(f"{tag}_{k}", part, axis, cuts)]
    if name == "skirt":
        return _steps(tag, tris, 2, SKIRT_Z)
    if name == "engine":
        middle = float(np.sign(tris[:, :, 0].mean())) * ENGINE_XY
        halves = (clipped(tris, 0, middle + (-STEP_LAP if side else STEP_LAP), side) for side in (True, False))
        return [*(q for k, half in enumerate(halves) for q in _steps(f"{tag}_{k}", half, 2, ENGINE_CUTS)), *_bore_walls(tag, tris)]
    if name == "tank":
        return _steps(tag, tris, 0, (-20.0, -1.4, 1.4, 20.0))
    if name == "hub":
        lo, hi = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
        if hi[0] > 60.0:  # the cross: a bar either way
            return [_hull(f"{tag}_{k}", clipped(clipped(tris, axis, -13.2, True), axis, 13.2, False)) for k, axis in enumerate((0, 1))]
        return [_hull(f"{tag}_{k}", clipped(clipped(tris, 0, a, True), 0, b, False)) for k, (a, b) in enumerate(((lo[0], -17.0), (-17.0, 17.0), (17.0, hi[0])))]
    return [_hull(tag, tris)]


# --- what the model leaves open ------------------------------------------------------------------------------------------------------
def front_window(s: Style) -> Mesh:
    """The saucer's lit front window, its panes in the slot the model leaves for them."""
    glow = s.material("window_front")
    quads = []
    for (a0, a1), (b0, b1) in zip(PANES, PANES[1:], strict=False):
        for side in (1.0, -1.0):
            p = np.array([a0, b0, b1, a1]) * (side, 1.0, 1.0)
            p = p if side > 0.0 else p[::-1]
            n = _unit(np.cross(p[2] - p[0], p[3] - p[1]))
            if n[1] < 0.0:
                p, n = p[::-1], -n
            quads.append(Mesh(p + PROUD_M * n, np.array([[0, 1, 2], [0, 2, 3]]), np.zeros(2, dtype=int), (glow,)))
    return Mesh.concatenate(quads)


def saucer_ports(s: Style, tris: np.ndarray) -> Mesh:
    """The small dark ports round the saucer's dome, each laid on the skin where a level ray from outside meets it."""
    quads = []
    (w, h) = PORT_HALF_M
    for deg in PORTS_DEG:
        for side in (1.0, -1.0):
            a = np.radians(deg)
            away = np.array([side * np.sin(a), 0.0, -np.cos(a)])
            along = np.array([np.cos(a) * side, 0.0, np.sin(a)])
            corners = [_on_skin(tris, np.array([0.0, PORT_Y + dy, DOME_Z]) + dx * along, away) for dx, dy in ((-w, -h), (w, -h), (w, h), (-w, h))]
            p = np.array(corners)
            n = _unit(np.cross(p[2] - p[0], p[3] - p[1]))
            if n @ away < 0.0:
                p, n = p[::-1], -n
            quads.append(Mesh(p + PROUD_M * n, np.array([[0, 1, 2], [0, 2, 3]]), np.zeros(2, dtype=int), (s.material("nozzle"),)))
    return Mesh.concatenate(quads)


def _on_skin(tris: np.ndarray, start: np.ndarray, way: np.ndarray) -> np.ndarray:
    """The farthest point out along a ray where it leaves the shell."""
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    h = np.cross(way, e2)
    det = (e1 * h).sum(axis=1)
    ok = np.abs(det) > 1e-9
    f = 1.0 / np.where(ok, det, 1.0)
    d = start - a
    u = f * (d * h).sum(axis=1)
    q = np.cross(d, e1)
    v = f * (q * way).sum(axis=1)
    t = f * (e2 * q).sum(axis=1)
    hit = ok & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1.0 + 1e-6) & (t > 0.0)
    if not hit.any():
        raise ValueError(f"no skin along {way} from {start}")
    return start + way * float(t[hit].max())


def spine_roots(s: Style, shells: Sequence[source.Shell], floor_z: float) -> list[cp.Module]:
    """The spine's skirt and column carried on from the model's open ends down into the bowl's floor, drawn in toward the axis as the
    show's are, and the keel fins' ends closed to a point."""
    out = []
    for name, narrow, toward, squash, past in (("skirt", 0.6, 30.0, 0.55, 1.0), ("column", 0.65, 40.0, 0.8, 1.5)):
        (shell,) = (q for q in shells if q.name == name)
        end = shell.tris.reshape(-1, 3)
        end = end[end[:, 2] > end[:, 2].max() - 0.3][:, :2]
        near = [(x, y, float(shell.tris[..., 2].max())) for x, y in end]
        far = [(x * narrow, toward + (y - toward) * squash, floor_z + past) for x, y in end]
        out.append(cs.convex(f"{name}_root", np.unique(np.round([*near, *far], 3), axis=0), s, DARK))
    for k, shell in enumerate(q for q in shells if q.name == "fin"):
        p = shell.tris.reshape(-1, 3)
        end = np.unique(np.round(p[p[:, 2] > FIN_Z - 0.1], 3), axis=0)
        mid = 0.5 * (end[:, 0].min() + end[:, 0].max())
        tip = [(mid + 0.5 * (x - mid), 20.5 + 0.2 * (y - 20.5), FIN_TIP_Z) for x, y, _ in end]
        out.append(cs.convex(f"fin_root_{k}", [*end.tolist(), *tip], s, DARK, skin=cp.SKIN_FITTING))
    return out


# --- the modules -------------------------------------------------------------------------------------------------------------------
def engine_point(name: str) -> cp.Hardpoint:
    """An engine's hardpoint: the middle of its slanted mouth, and the bore the game lights while it burns."""
    up = 1.0 if "_top_" in name else -1.0
    half_w, half_h = ENGINE_BORE
    return cp.Hardpoint(name, cp.ENGINE, (ENGINE_XY, up * ENGINE_XY, ENGINE_MOUTH_Z), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0),
                        {"share": 0.25, "radius_m": 12.0, "throat": cp.throat(half_w, half_h, 0.97, round(ENGINE_MOUTH_Z - ENGINE_FLOOR_Z, 2))})


def _key(shell: source.Shell) -> str | None:
    """The module a shell is drawn in; None for the port twins of what is mirrored."""
    key = PARTS[shell.name][0]
    if shell.name in ("engine", "engine_pipe"):
        lo, hi = shell.box()
        if lo[0] + hi[0] < 0.0:
            return None
        return f"{key}_{'top' if lo[1] + hi[1] > 0.0 else 'low'}_r"
    return key


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, tuple[source.Shell, ...]]:
    """Every module's shells."""
    out: dict[str, list[source.Shell]] = {}
    for shell in source.drawn():
        key = _key(shell)
        if key is not None:
            out.setdefault(key, []).append(shell)
    return {k: tuple(v) for k, v in out.items()}


@functools.lru_cache(maxsize=None)
def collision(key: str) -> tuple[col.Shape, ...]:
    """A module's collision; none for the small parts drawn only."""
    shells = regions()[key]
    shapes = [q for k, shell in enumerate(shells) for q in _shapes(shell.name, _drawn(shell)[..., :3] if key == "saucer" else shell.tris, f"{key}_{k}")] if PARTS[shells[0].name][3] else []
    return tuple(q for q in shapes if q is not None)


def modules(s: Style, floor_z: float) -> list[cp.Module]:
    """Every module of the model in its place and section; ``floor_z`` is the bowl's floor, which the spine runs down to."""
    out = []
    for key, shells in regions().items():
        _, section, skin, solid = PARTS[shells[0].name]
        soups = [_drawn(q) for q in shells]
        mesh = _mesh(np.concatenate(soups), np.concatenate([roles_of(q.name, soup) for q, soup in zip(shells, soups, strict=True)]), s)
        if key == "saucer":
            mesh = Mesh.concatenate([mesh, front_window(s), saucer_ports(s, _drawn(shells[0])[..., :3])])
        points = (engine_point(key),) if shells[0].name == "engine" else ()
        side = cp.RIGHT if section == "engine_r" else cp.LONE
        mass = round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1)
        out.append(cp.Module(Part(key, mesh, {}, [], mass, ""), collision(key), points, None, side, 1.0, section, skin, solid))
    out += [dataclasses.replace(m.in_section("spine"), side=cp.LONE) for m in spine_roots(s, source.drawn(), floor_z)]
    return out


__all__ = ["ENGINE_BORE", "ENGINE_FLOOR_Z", "ENGINE_MOUTH_Z", "ENGINE_XY", "PAINT", "PANES", "PARTS", "collision", "engine_point", "front_window", "modules", "regions", "roles_of", "saucer_ports", "spine_roots"]
