"""The mining transport's bow, engines and gears as capital modules: its source model's own faces (``parts/ea_mining_transport_source.py``)
sorted into damage sections, with their paint, their collision and the engines' hardpoints. The sphere, its hold and the pins are
``parts/ea_mining_transport.py``'s.

Authored frame: x to starboard, y up from the sphere's axis, z aft from the saucer's nose; meters.
"""

from __future__ import annotations

import functools
import math
from collections.abc import Sequence

import numpy as np

from ..core import collision as col
from ..core.curved_refine import skinned
from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..core.stl_clean import welded
from ..styles import Style
from . import Part
from . import capital as cp
from . import ea_mining_transport as ship
from . import ea_mining_transport_source as source
from .ea_asimov_hull import _beyond, _hull, _mesh, _on_skin, _steps, _unit
from .ea_nova_source import clipped

CREASE_DEG = 32.0  # faces that meet at less shade as one curve
STEP_LAP = 0.6
# --- the bow ---
DOME_Z = 56.4  # the saucer's upright axis
SAUCER_HALF, SAUCER_LOW_Y = (44.5, 57.6), 33.0  # the saucer, an oval round it (its half width and half length), above this
SAUCER_END_Z = 100.0  # and ahead of this, where the machinery stands against it
COLLAR_FROM_Z, COLLAR_R, COLLAR_INSIDE_R = 163.0, 47.0, 66.0  # the ring of teeth round the face, and the slope inside its ridge
COLUMN = (22.5, 26.0)  # the machinery block on the spine: its half width, and the deck it stands on
WALL_PATCH_M2 = 40.0  # a flat patch of the machinery this big is the block's own wall; what is smaller stands on it
# --- the engines: each bore's axis (to starboard, up or down), where its middle leaves the slanted mouth, its floor and its mouth's half size ---
ENGINE_X, ENGINE_Y = 40.9, {"top": 39.6, "low": -41.7}
ENGINE_MOUTH_Z, ENGINE_FLOOR_Z, ENGINE_BORE = 620.5, 589.6, (14.0, 11.2)
NACELLE_R, NACELLE_FROM_Z, FLANK_FROM = 23.2, 468.0, (24.0, 495.0)
CUT_AT = {"engines": (NACELLE_FROM_Z, FLANK_FROM[1]), "bow": (COLLAR_FROM_Z,)}
ENGINE_CUTS = (468.0, 512.0, 540.0, 588.0)  # the nacelle's solid steps; the walls round the bore stand aft of them
BORE_SECTORS = 12
MIDDLE_CUTS = (470.0, 588.0, 632.4)
# --- the saucer's lit front window and the ports round its dome ---
WINDOW_Y, WINDOWS_DEG, WINDOW_HALF_M = 52.6, tuple(range(-48, 49, 8)), (2.2, 0.55)
PORT_Y, PORTS_DEG, PORT_HALF_M = 61.0, (15.0, 45.0, 75.0, 105.0, 135.0, 165.0), (0.9, 0.12)
PROUD_M = 0.12
MAST_Y = 64.5  # the thin mast behind the saucer stands above this


def _in_saucer(p: np.ndarray) -> np.ndarray:
    """Which points stand within the saucer's oval, seen from above."""
    x, z = p[..., 0], p[..., 2]
    return (hypot(x / SAUCER_HALF[0], (z - DOME_Z) / SAUCER_HALF[1]) < 1.0) & (z < SAUCER_END_Z) & ((np.abs(x) < 24.0) | (z < 85.0))


def _faces(soup: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Each face's middle, normal and area."""
    p = soup[..., :3]
    cross = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    return p.mean(axis=1), _unit(cross), 0.5 * np.sqrt((cross * cross).sum(axis=1))


def _patches(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The flat patch each face is part of: its area, and its middle and normal, so that all its faces are painted alike."""
    points, faces = welded(tris)
    middle, normal, area = _faces(tris)
    edges = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    owner = np.tile(np.arange(len(faces)), 3)
    order = np.lexsort((edges[:, 1], edges[:, 0]))
    edges, owner = edges[order], owner[order]
    same = (edges[1:] == edges[:-1]).all(axis=1) & ((normal[owner[1:]] * normal[owner[:-1]]).sum(axis=1) > 0.995)
    a, b = owner[1:][same], owner[:-1][same]
    label = np.arange(len(faces))
    while True:
        low = np.minimum(label[a], label[b])
        after = label.copy()
        np.minimum.at(after, a, low)
        np.minimum.at(after, b, low)
        after = after[after]
        if np.array_equal(after, label):
            break
        label = after
    whole = np.bincount(label, area, len(faces))
    mean = np.stack([np.bincount(label, area * middle[:, k], len(faces)) for k in range(3)], axis=1) / np.maximum(whole, 1e-9)[:, None]
    facing = _unit(np.stack([np.bincount(label, area * normal[:, k], len(faces)) for k in range(3)], axis=1))
    return whole[label], mean[label], facing[label]


# --- which section and which paint -------------------------------------------------------------------------------------------------
def bow_sections(c: np.ndarray) -> np.ndarray:
    """The section each of the bow's faces belongs to, by its middle."""
    out = np.full(len(c), "spine", dtype=object)
    out[(c[:, 2] > COLLAR_FROM_Z) & (hypot(c[:, 0], c[:, 1]) > COLLAR_R) & ~((np.abs(c[:, 0]) < 44.0) & (c[:, 1] > 0.0) & (c[:, 2] < 170.0) & (hypot(c[:, 0], c[:, 1]) < 62.0))] = "face"
    out[_in_saucer(c)] = "bridge"
    return out


def bow_paint(tris: np.ndarray, section: np.ndarray) -> np.ndarray:
    """The paint of each of the bow's faces: pale plating on the saucer, the spine's flanks, the collar and the fittings, and the
    dark of the neck, the decks and the machinery's block behind them."""
    c, n, _ = _faces(tris)
    area, mid, facing = _patches(tris)
    role = np.full(len(c), "hull_panel", dtype=object)
    role[(section == "bridge") & (c[:, 1] < SAUCER_LOW_Y)] = "hull_dark"
    spine = section == "spine"
    wide = spine & (area > WALL_PATCH_M2)
    role[wide & (facing[:, 1] > 0.75) & (mid[:, 1] < 45.0)] = "hull_dark"
    role[wide & (np.abs(mid[:, 0]) < COLUMN[0]) & (mid[:, 1] > COLUMN[1])] = "hull_dark"
    role[wide & (facing[:, 1] < -0.7) & (mid[:, 1] < 10.0)] = "hull_dark"  # the belly
    r = hypot(c[:, 0], c[:, 1])
    role[(section == "face") & (r < COLLAR_INSIDE_R) & (n[:, 2] < -0.3)] = "hull_dark"
    return role


def _nacelle(c: np.ndarray) -> np.ndarray:
    """Which engine each face of the engines' shell belongs to: ``engine_top_r`` and so on, or ``""`` for their frame."""
    out = np.full(len(c), "", dtype=object)
    for row, y in ENGINE_Y.items():
        near = hypot(np.abs(c[:, 0]) - ENGINE_X, c[:, 1] - y) < NACELLE_R
        own = (near & (c[:, 2] > NACELLE_FROM_Z)) | ((np.abs(c[:, 0]) > FLANK_FROM[0]) & (c[:, 2] > FLANK_FROM[1]) & (c[:, 1] * y > 0.0))
        for side, sign in (("r", 1.0), ("l", -1.0)):
            out[own & (c[:, 0] * sign > 0.0)] = f"engine_{row}_{side}"
    return out


def engine_paint(tris: np.ndarray, engine: np.ndarray) -> np.ndarray:
    """The paint of each of the engines' faces: the nacelles pale with dark shoulders, black bores, the frame and its arms dark."""
    c, n, _ = _faces(tris)
    role = np.full(len(c), "hull_dark", dtype=object)
    held = engine != ""
    role[held] = "hull_panel"
    x = np.abs(c[:, 0]) - ENGINE_X
    y = c[:, 1] - np.where(c[:, 1] > 0.0, ENGINE_Y["top"], ENGINE_Y["low"])
    inward = (x * np.sign(c[:, 0]) * n[:, 0] + y * n[:, 1]) < -0.2 * hypot(x, y)
    inside = hypot(x / ENGINE_BORE[0], y / ENGINE_BORE[1]) < 1.13
    aft = held & (c[:, 2] > ENGINE_FLOOR_Z - 2.0)
    role[aft & inside & inward] = "nozzle"
    role[aft & inside & (n[:, 2] > 0.7) & (c[:, 2] < ENGINE_FLOOR_Z + 3.0)] = "nozzle_throat"
    role[aft & (n[:, 2] > 0.35) & (c[:, 2] > ENGINE_MOUTH_Z - 16.0)] = "bell_lip"
    role[held & (np.abs(n[:, 2]) > 0.6) & (c[:, 2] < 560.0) & (c[:, 2] > 500.0)] = "hull_dark"
    middle = ~held & (np.abs(c[:, 0]) < FLANK_FROM[0]) & (c[:, 2] > 496.0)
    role[middle & (n[:, 2] < 0.7)] = "hull_panel"
    return role


# --- the collision -----------------------------------------------------------------------------------------------------------------
def _box(tris: np.ndarray, lo: Sequence[float | None], hi: Sequence[float | None]) -> np.ndarray:
    """The part of a soup between two corners, None where a side is open."""
    for axis in range(3):
        if lo[axis] is not None:
            tris = clipped(tris, axis, lo[axis], True)
        if hi[axis] is not None:
            tris = clipped(tris, axis, hi[axis], False)
    return tris


def _kept(shapes: Sequence[col.Shape | None]) -> tuple[col.Shape, ...]:
    return tuple(q for q in shapes if q is not None)


def _collar_shapes(count: int = 16) -> list[col.Shape]:
    """The collar round the face, in sectors: its ridge and what lies behind it down to the face."""
    step, out = 2.0 * math.pi / count, []
    reach = 1.0 / math.cos(0.25 * step)
    rim = ((169.0, 65.0, 68.0), (173.0, 60.0, 72.0), (ship.FACE_Z, 46.0, 85.5))
    for i, ends in enumerate(zip(rim, rim[1:], strict=False)):
        for k in range(count):
            a = k * step
            pts = [(r * math.cos(b), r * math.sin(b), z) for z, inner, outer in ends
                   for r, b in ((inner, a), (inner, a + step), (outer * reach, a), (outer * reach, a + 0.5 * step), (outer * reach, a + step))]
            out.append(col.hull(f"collar_{i}_{k:02d}", np.array(pts)))
    return out


def bow_shapes(tris: np.ndarray) -> dict[str, list[col.Shape | None]]:
    """The bow's collision by section."""
    saucer = tris[_in_saucer(tris).all(axis=1)]
    disc = _box(saucer, (None, SAUCER_LOW_Y, None), (None, 64.0, None))
    quarters = [clipped(clipped(disc, 0, -STEP_LAP if a else STEP_LAP, a), 2, DOME_Z + (-STEP_LAP if b else STEP_LAP), b) for a in (True, False) for b in (True, False)]
    bridge = [q for k, part in enumerate(quarters) for q in _steps(f"saucer_{k}", part, 1, (33.0, 39.0, 45.5, 52.0, 56.5, 64.0), (0.0, 0.0, DOME_Z))]
    lower = _box(tris, (-26.0, None, None), (26.0, SAUCER_LOW_Y, None))
    bridge += _steps("neck", lower, 2, (26.0, 40.0, 58.0, 84.0))
    cuts = (84.0, 104.0, 120.0, 135.0, 158.0, ship.FACE_Z)
    base = _box(tris, (-45.0, 0.0, 84.0), (45.0, 27.0, None))
    block = _box(tris, (-COLUMN[0], 26.0, 84.0), (COLUMN[0], 68.0, None))
    block = block[(np.abs(block[..., 0]).max(axis=1) < COLUMN[0]) | (block[..., 2].max(axis=1) > 150.0)]
    seat = [(x, COLUMN[1], z) for x, z in ((-16.0, 84.0), (16.0, 84.0), (16.0, ship.FACE_Z), (-16.0, ship.FACE_Z))]  # the deck, so its hulls stand flat on the spine
    block = np.concatenate([block, np.array([[seat[0], seat[1], seat[2]], [seat[0], seat[2], seat[3]]])])
    crest = _box(tris, (-COLUMN[0], 66.0, 118.0), (COLUMN[0], None, 180.0))
    spine = [*_steps("spine", base, 2, cuts), *_steps("block", block, 2, (84.0, 104.0, 122.5, 135.0, 158.0, ship.FACE_Z)), *_steps("crest", crest, 2, (118.0, 135.0, 150.0, 165.0, 180.0))]
    for side, sign in (("r", 1.0), ("l", -1.0)):
        pod = tris[(tris[..., 0] * sign).min(axis=1) > 24.0]
        flank = _box(tris, (22.0, 26.4, None), (None, None, None)) if sign > 0.0 else _box(tris, (None, 26.4, None), (-22.0, None, None))
        spine += _steps(f"flank_{side}", flank, 2, (98.0, 120.0, 135.0, 150.0, 169.0))
        spine += [_hull(f"thruster_{side}", _box(pod, (None, 46.0, 66.0), (None, None, 118.0))), _hull(f"thruster_seat_{side}", _box(pod, (None, 17.0, 80.0), (None, 46.6, 98.0)))]
    return {"bridge": bridge, "spine": spine, "face": _collar_shapes()}


def _bore_walls(name: str, tris: np.ndarray, middle: tuple[float, float]) -> list[col.Shape | None]:
    """A nacelle round its open bore, a hull a sector, so shots and craft pass into the nozzle."""
    out = []
    at = np.array(middle)
    aft = clipped(tris, 2, ENGINE_CUTS[-1], True)
    for k in range(BORE_SECTORS):
        a = (k + 0.5) * 2.0 * math.pi / BORE_SECTORS
        b = a + 2.0 * math.pi / BORE_SECTORS
        part = aft
        for angle, sign in ((a, 1.0), (b, -1.0)):
            part = _beyond(part, at, np.array([-math.sin(angle), math.cos(angle)]) * sign)
        q = part.reshape(-1, 3)
        out.append(_hull(f"{name}_wall_{k}", q[hypot((q[:, 0] - at[0]) / ENGINE_BORE[0], (q[:, 1] - at[1]) / ENGINE_BORE[1]) > 0.8]))
    return out


def engine_shapes(name: str, tris: np.ndarray) -> list[col.Shape | None]:
    """An engine's collision: its nacelle in solid halves and steps, and the walls round its bore."""
    sign = 1.0 if name.endswith("_r") else -1.0
    middle = (sign * ENGINE_X, ENGINE_Y["top" if "_top_" in name else "low"])
    c, _, _ = _faces(tris)
    near = hypot(c[:, 0] - middle[0], c[:, 1] - middle[1]) < NACELLE_R
    barrel = tris[near]
    halves = (clipped(barrel, 0, middle[0] + (-STEP_LAP if side else STEP_LAP), side) for side in (True, False))
    solid = [q for k, half in enumerate(halves) for q in _steps(f"{name}_{k}", half, 2, ENGINE_CUTS, (*middle, 0.0))]
    return [*solid, *_steps(f"{name}_flank", tris[~near], 2, (FLANK_FROM[1], 520.0, 550.0, 592.0)), *_bore_walls(name, barrel, middle)]


def frame_shapes(tris: np.ndarray) -> list[col.Shape | None]:
    """The engines' frame: its root in the recess, the four arms and the two middle nacelles."""
    out: list[col.Shape | None] = [_hull(f"root_{k}", _box(tris, (-r, -r, a), (r, r, b))) for k, (r, a, b) in enumerate(((76.0, 449.0, 470.0), (74.0, 469.4, 486.0)))]
    out.append(_hull("hub", _box(tris, (-20.0, -15.0, 485.4), (20.0, 15.0, None))))
    for name, axis, sign in (("arm_r", 0, 1.0), ("arm_l", 0, -1.0), ("arm_top", 1, 1.0), ("arm_low", 1, -1.0)):
        for k, (a, b) in enumerate(((44.0, 69.0), (68.4, None))):
            lo: list[float | None] = [-20.5, -20.5, None]
            hi: list[float | None] = [20.5, 20.5, 497.0]
            lo[axis], hi[axis] = (a, b) if sign > 0.0 else (None if b is None else -b, -a)
            out.append(_hull(f"{name}_{k}", _box(tris, lo, hi)))
    for row, y in ENGINE_Y.items():
        out += _steps(f"middle_{row}", _box(tris, (-24.0, y - 28.0, None), (24.0, y + 28.0, None)), 2, MIDDLE_CUTS)
    return out


# --- what the model leaves plain ----------------------------------------------------------------------------------------------------
def _panes(s: Style, tris: np.ndarray, y: float, bearings: Sequence[float], half: tuple[float, float], role: str) -> Mesh:
    """Panes round the saucer at height ``y``, each laid on the skin where a level ray from its axis leaves it."""
    quads = []
    (w, h) = half
    for deg in bearings:
        a = np.radians(deg)
        away, along = np.array([np.sin(a), 0.0, -np.cos(a)]), np.array([np.cos(a), 0.0, np.sin(a)])
        p = np.array([_on_skin(tris, np.array([0.0, y + dy, DOME_Z]) + dx * along, away) for dx, dy in ((-w, -h), (w, -h), (w, h), (-w, h))])
        n = _unit(np.cross(p[2] - p[0], p[3] - p[1]))
        p, n = (p, n) if n @ away > 0.0 else (p[::-1], -n)
        quads.append(Mesh(p + PROUD_M * n, np.array([[0, 1, 2], [0, 2, 3]]), np.zeros(2, dtype=int), (s.material(role),)))
    return Mesh.concatenate(quads)


# --- the modules -------------------------------------------------------------------------------------------------------------------
def engine_point(name: str) -> cp.Hardpoint:
    """An engine's hardpoint: the middle of its slanted mouth, and the bore the game lights while it burns."""
    at = (ENGINE_X * (1.0 if name.endswith("_r") else -1.0), ENGINE_Y["top" if "_top_" in name else "low"], ENGINE_MOUTH_Z)
    return cp.Hardpoint(name, cp.ENGINE, at, (0.0, 0.0, -1.0), (0.0, 1.0, 0.0),
                        {"share": 0.25, "radius_m": 12.5, "throat": cp.throat(*ENGINE_BORE, 0.96, round(ENGINE_MOUTH_Z - ENGINE_FLOOR_Z, 2))})


def _module(name: str, section: str, mesh: Mesh, shapes: Sequence[col.Shape | None], points: tuple[cp.Hardpoint, ...] = (), skin: str = cp.SKIN_HULL, covered: bool = True) -> cp.Module:
    part = Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return cp.Module(part, _kept(shapes), points, None, cp.LONE, 1.0, section, skin, covered=covered)


@functools.lru_cache(maxsize=None)
def _soup(name: str) -> tuple[np.ndarray, np.ndarray]:
    """A drawn part's faces as the model has them, and with the normals they are shaded with, (n, 3, 6)."""
    tris = np.concatenate([q.tris for q in source.drawn() if q.name == name])
    for z in CUT_AT.get(name, ()):  # no face reaches across the line two sections meet at
        tris = np.concatenate([clipped(tris, 2, z, True), clipped(tris, 2, z, False)])
    return tris, np.concatenate(skinned(tris, CREASE_DEG, by_area=True).corners(), axis=2)


def bow(s: Style) -> list[cp.Module]:
    """The bow: the saucer on its neck with its windows (the bridge), the spine, and the collar round the face."""
    tris, soup = _soup("bow")
    pipes, pipes_soup = _soup("spine_pipe")
    section = bow_sections(tris.mean(axis=1))
    role, shapes = bow_paint(tris, section), bow_shapes(tris)
    out = []
    for name in ("bridge", "spine", "face"):
        own = section == name
        mesh = _mesh(soup[own], role[own], s)
        if name == "bridge":
            mast = own & (tris[..., 1].max(axis=1) > MAST_Y) & (tris[..., 2].min(axis=1) > SAUCER_END_Z - 20.0)
            own = own & ~mast
            out.append(_module("mast", name, _mesh(soup[mast], role[mast], s), (), covered=False))
            mesh = _mesh(soup[own], role[own], s)
            skin = tris[own]
            ports = [sign * deg for deg in PORTS_DEG for sign in (1.0, -1.0)]
            mesh = Mesh.concatenate([mesh, _panes(s, skin, WINDOW_Y, WINDOWS_DEG, WINDOW_HALF_M, "window_front"), _panes(s, skin, PORT_Y, ports, PORT_HALF_M, "nozzle")])
        elif name == "spine":
            mesh = Mesh.concatenate([mesh, _mesh(pipes_soup, np.full(len(pipes), "hull_panel", dtype=object), s)])
        out.append(_module({"bridge": "saucer", "spine": "spine", "face": "collar"}[name], name, mesh, shapes[name]))
    return out


def engines(s: Style) -> list[cp.Module]:
    """The four engines, and between them the frame with the two middle nacelles and the arms (the reactor)."""
    tris, soup = _soup("engines")
    engine = _nacelle(tris.mean(axis=1))
    role = engine_paint(tris, engine)
    out = [_module("engine_frame", "reactor", _mesh(soup[engine == ""], role[engine == ""], s), frame_shapes(tris[engine == ""]))]
    for name in sorted(set(engine) - {""}):
        own = engine == name
        out.append(_module(name, f"engine_{name[-1]}", _mesh(soup[own], role[own], s), engine_shapes(name, tris[own]), (engine_point(name),)))
    return out


def gears(s: Style) -> list[cp.Module]:
    """The crusher's gears, a module and a section each: the sun, the ring round them, and the planets with the small gears inside them."""
    z0, z1 = ship.GEARS_Z
    out = []
    for name, at in (("gear_sun", (0.0, 0.0)), ("gear_ring", (0.0, 0.0)), *((f"gear_{k + 1}", at) for k, at in enumerate(ship.planets()))):
        own = [q for q in source.drawn() if (q.name == name if name in ("gear_sun", "gear_ring") else q.name in ("gear_planet", "gear_hub", "gear_small") and _near(q, at))]
        soup = np.concatenate([np.concatenate(skinned(q.tris, CREASE_DEG, by_area=True).corners(), axis=2) for q in own])
        n = _faces(soup)[1]
        role = np.where(np.abs(n[:, 2]) > 0.9, "gear", "gear_teeth").astype(object)
        reach = max(float(hypot(q.tris[..., 0] - at[0], q.tris[..., 1] - at[1]).max()) for q in own)
        if name == "gear_ring":
            shapes: list[col.Shape | None] = list(col.ring_sectors(name, (0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 142.0, reach * 0.985, z0, z1, 16))
        else:
            shapes = [col.hull(name, col.prism_points((*at, 0.0), (0.0, 0.0, 1.0), [(z0, reach * 0.97), (z1, reach * 0.97)], 16))]
        out.append(_module(name, name, _mesh(soup, role, s), shapes, skin=cp.SKIN_FITTING))
    return out


def _near(shell: source.Shell, at: tuple[float, float]) -> bool:
    lo, hi = shell.box()
    return math.hypot(0.5 * (lo[0] + hi[0]) - at[0], 0.5 * (lo[1] + hi[1]) - at[1]) < 45.0


def modules(s: Style) -> list[cp.Module]:
    """Every module drawn from the source model, in its section."""
    return [*bow(s), *engines(s), *gears(s)]


__all__ = ["DOME_Z", "ENGINE_BORE", "ENGINE_FLOOR_Z", "ENGINE_MOUTH_Z", "ENGINE_X", "ENGINE_Y", "bow", "engine_point", "engines", "gears", "modules"]
