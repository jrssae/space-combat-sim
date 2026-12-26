"""The Centauri Vorchan's hull as capital modules: its source model's own faces (``parts/centauri_vorchan_source.py``) sorted into
damage sections, with the collision, the guns' seats and the engines laid out on the measured shells
(``parts/centauri_vorchan_data``; docs/assets-capital/ships/centauri_vorchan.md).

Everything here is in the Vorchan's own size, 304 m, authored frame: x to starboard, y up, z aft from the beak's tip; meters. The
Vorchan II is the same layout twice as big (:func:`scaled`).

The model draws the wing, the pods and the core as single shells from side to side: they are cut where the sections part (:data:`CUTS`).
Paint is by shell name (:data:`PAINT`), and by which way a face looks where one shell wears several paints (:func:`roles_of`). The
planks, the gold trim and the emblem are drawn by ``parts/centauri_vorchan_paint.py``.
"""

from __future__ import annotations

import dataclasses
import functools
import math
from collections.abc import Sequence

import numpy as np

from ..core import bleed
from ..core import collision as col
from ..core import coplanar
from ..core.civilian import scaled_part
from ..core.geometry import Mesh
from ..styles import Style
from . import Part
from . import capital as cp
from . import centauri_vorchan_paint as paint
from . import centauri_vorchan_source as source

LENGTH_M = 304.0
SPLIT_DEG = (20.0, 12.0, 6.0, 2.0)  # the angles a corner that still shades round is split at, in turn, until it shades clean

# Where the shells drawn from side to side are cut: the wing and its frame outboard of the engines' slots, the pods off the core,
# the core between the neck and the reactor.
WING_ROOT_M, POD_ROOT_M, NECK_END_M = 53.5, 42.0, 123.4
CUTS = {"wing": (0, WING_ROOT_M), "wing_frame": (0, WING_ROOT_M), "wing_floor": (0, WING_ROOT_M), "pod": (0, POD_ROOT_M), "core": (2, NECK_END_M)}

# Each shell name's damage section; the cut shells' and the fins' are found in :func:`_pieces`.
SECTION_OF = {
    "beak": "beak", "beak_plate": "beak", "beak_pipe": "beak", "beak_hood": "beak", "lip_rib": "beak",
    "collar": "neck", "neck_bar": "neck", "neck_plate": "neck", "neck_arm": "neck", "neck_pipe": "neck", "neck_block": "neck", "rail_foot": "neck",
    "core_plate": "reactor", "core_fitting": "reactor", "rail": "reactor", "turret_house": "reactor", "turret_barrel": "reactor", "turret_detail": "reactor",
    "pontoon": "pontoon_r", "pontoon_plate": "pontoon_r", "pontoon_pipe": "pontoon_r", "pontoon_clamp": "pontoon_r",
    "pod_pipe": "pod_r", "pod_plate": "pod_r", "pod_front": "pod_r",
    "strap": "wing_r", "strap_cap": "wing_r", "bay": "wing_r", "gun_house": "wing_r", "gun_barrel": "wing_r", "gun_pipe": "wing_r", "gun_foot": "wing_r",
    "tail": "engine", "hump": "engine", "hump_slat": "engine", "slot": "engine", "slot_rib": "engine",
}  # fmt: skip
# A shell's paint role by its name; None: painted by face (:func:`roles_of`).
PAINT = {
    "wing": "hull", "wing_frame": "frame", "wing_floor": "hull_dark", "bay": "hazard_dark", "fin": "hull", "fin_rim": "trim", "fin_rib": "bronze", "beak": None, "hump": None,
    "tail": "hull", "core": "hull_dark", "collar": "hull_dark", "pod": None, "neck_bar": "bronze", "neck_plate": "bright", "neck_arm": "bright",
    "neck_pipe": "bronze", "neck_block": "hull_panel", "core_plate": "steel", "core_fitting": "steel", "beak_plate": "steel", "beak_hood": "hull_dark",
    "beak_pipe": "bronze", "lip_rib": "bronze", "rail": "bronze", "rail_foot": "bright", "turret_house": "house", "turret_barrel": "barrel", "turret_ring": "steel",
    "turret_detail": "bright", "pontoon": "hull_panel", "pontoon_plate": "steel", "pontoon_pipe": "bronze", "pontoon_clamp": "trim", "pod_pipe": "bronze",
    "pod_plate": "steel", "pod_front": "steel", "strip": "hazard", "throat": "nozzle_throat", "strap": "bronze", "strap_cap": "steel", "gun_house": "steel", "gun_barrel": "bronze",
    "gun_pipe": "bronze", "gun_foot": "steel", "hump_slat": "steel", "slot": "nozzle", "slot_rib": "steel",
}  # fmt: skip
# What stands in a paint of its own among its name's, by name and faces: the core's toothed hubs, its ribbed blocks and the pipes behind
# its turrets in the pale gray the core glints with; the plates beside the pontoons' pipes in the steel of those under the keel.
PAINT_OF = {("core_fitting", 744): "bright", ("core_fitting", 1430): "bright", ("core_fitting", 1453): "bright", ("core_fitting", 480): "bright",
            ("core_fitting", 502): "bright", ("core_plate", 48): "bright", ("core_plate", 70): "bright", ("core_plate", 166): "bright",
            ("pontoon_pipe", 360): "steel"}  # fmt: skip
PLANKED = ("wing", "fin", "beak", "hump", "tail", "pontoon", "neck_block")  # shells plated in planks, modules of their own
HUMP_MOUTH_M = 9.0  # the humps' dark mouths reach this far aft of their lips
# The lit panels, each a module of its own so its light can be painted: the strip in each pod's front and the back wall of each engine's
# slot. A panel is its box's far corners across and up (m), the plane it lies on and the way it looks along z.
STRIP = ((44.24, -2.63), (62.66, 2.64), 151.69, -1.0)
THROAT = (*paint.THROAT_M, 286.0, 1.0)
ON_PANEL_M = 0.06  # the model's faces this near a panel's plane, within its box, are the ones it replaces

# The model leaves its turrets a hand's breadth off the hull: each stands on a ring drawn here (its z, radius and inner height, and how far
# it reaches into the house), ``RING_SIDES`` round.
RING_Z, RING_R, RING_Y, RING_TOP, RING_SIDES = 161.8, 6.6, 11.6, 14.0, 24
# Shells the model leaves loose, set against what carries them (by shell; m).
SEATED: dict[int, tuple[float, float, float]] = {
    **dict.fromkeys((193095, 193403, 193663), (-0.52, 0.0, 0.0)), **dict.fromkeys((194879, 195074, 195241), (-0.45, 0.0, 0.15)),
    **dict.fromkeys((199782, 200726, 202980, 203847, 196267, 197631), (0.0, -0.21, 0.0)),
    130118: (0.0, 0.15, 0.0), 130190: (0.0, -0.15, 0.0),
    **dict.fromkeys((130188, 130194), (0.0, -0.19, 0.0)), **dict.fromkeys((130114, 130120), (0.0, 0.17, 0.0)),
    **dict.fromkeys((85734, 85736, 85738, 85740, 85742, 85744), (0.0, -0.18, 0.0)), **dict.fromkeys((85712, 85714, 85716, 85718, 85720), (0.0, 0.14, 0.0)),
    **dict.fromkeys((179073, 179074, 179075, 179076), (-0.16, 0.2, 0.0)), **dict.fromkeys((166188, 166208), (0.12, 0.0, 0.0)), 159633: (-0.05, 0.05, 0.1), 171605: (0.0, -0.06, 0.0),
    **dict.fromkeys((181245, 181246, 181247, 181248, 181457, 181458, 181459, 181460, 182639, 182640, 182641, 182642,
                     182815, 182816, 182817, 182818), (-0.16, 0.0, 0.0)),
}  # fmt: skip

ACCELERATORS = ("accelerator_top", "accelerator_keel")
WING_GUNS = ("wing_gun_1_r", "wing_gun_2_r", "wing_gun_3_r")
ACCELERATOR_WEAPON, WING_GUN_WEAPON, MINE_WEAPON = "centauri_plasma_accelerator", "centauri_light_particle", "centauri_guided_mine"
MINE_MOUTH_M = (8.0, 8.0)  # the blunt tail's face, across and up
SWING_DEG = 30.0  # a wing gun swings this far each way from straight ahead
# The barrels' profiles, measured off the model: how far behind the muzzle, and the radius there (m), from the bore's floor out over the
# lip and back into the house.
GUN_PROFILE = ((1.6, 0.8), (-0.22, 0.8), (-0.22, 1.28), (1.4, 1.28), (1.5, 1.06), (4.6, 1.06), (4.6, 1.27), (5.9, 1.27), (5.9, 1.13), (8.6, 1.13), (9.2, 1.65),
               (12.0, 1.65))
TURRET_PROFILE = ((4.0, 1.22), (-0.55, 1.22), (-0.55, 1.91), (1.6, 1.91), (1.7, 1.59), (6.8, 1.59), (7.1, 1.88), (8.3, 1.88), (8.4, 1.69), (13.1, 1.69),
                  (13.6, 2.22), (17.0, 2.22))
GUN_SIDES, TURRET_SIDES = 16, 18
COLLAR_TEETH, COLLAR = 24, (13.7, 15.4, 2.2, 2.47)  # the turrets' barrels' toothed collar: from and to behind the muzzle, root and tips (m)
# The ring round a wing gun's barrel on its house's slanted front: how far behind the muzzle the front meets the barrel's axis, the ring's
# inner and outer radius, how far it stands proud and how deep it is let in (m).
BEZEL_AT, BEZEL = 9.91, (1.72, 2.15, 0.16, 0.2)
# The collision: the part's box cut into this many cells across, up and along, a convex hull round what lies in each. The wings are
# halved into their top and their keel, since they stand open ahead between the two.
CELLS = {"wing_r": (10, 2, 1), "wing_root": (5, 2, 1), "pod_r": (4, 1, 4), "fin_top": (1, 7, 1), "fin_keel": (1, 7, 1), "beak": (1, 1, 5), "neck_core": (1, 1, 4)}


def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def clipped(tris: np.ndarray, axis: int, at: float, above: bool) -> np.ndarray:
    """The part of the triangles on one side of the plane ``axis = at``. Both sides of a cut get the same corners on it."""
    side = (tris[..., axis] - at) * (1.0 if above else -1.0)
    out = [tris[(side >= 0.0).all(axis=1)]]
    for tri, d in zip(tris[(side.max(axis=1) > 0.0) & (side.min(axis=1) < 0.0)], side[(side.max(axis=1) > 0.0) & (side.min(axis=1) < 0.0)], strict=True):
        ring = []
        for k in range(3):
            a, b, da, db = tri[k], tri[(k + 1) % 3], d[k], d[(k + 1) % 3]
            if da >= 0.0:
                ring.append(a)
            if da * db < 0.0:
                low, high, dl, dh = (a, b, da, db) if tuple(a) < tuple(b) else (b, a, db, da)  # the same sum from either side
                ring.append(low + (high - low) * (dl / (dl - dh)))
        out.append(np.array([[ring[0], ring[k], ring[k + 1]] for k in range(1, len(ring) - 1)]))
    return np.concatenate(out)


@dataclasses.dataclass(frozen=True)
class Piece:
    """One shell, or a cut shell's part, as drawn: the starboard one of a pair, or a center one whole."""

    name: str
    section: str
    starboard: bool
    tris: np.ndarray
    key: str  # the module it is drawn in
    faces: int = 0  # how many the model draws it with: with the name, its kind (:data:`PAINT_OF`)


def _ring(up: float) -> np.ndarray:
    """The ring a turret stands on (``up``: 1 on the top, -1 on the keel): its wall, open where the hull and the house close it."""
    turn = np.linspace(0.0, 2.0 * np.pi, RING_SIDES, endpoint=False)
    rim = np.column_stack([RING_R * np.cos(turn), np.zeros(RING_SIDES), RING_Z + RING_R * np.sin(turn)])
    low, high = rim + (0.0, up * RING_Y, 0.0), rim + (0.0, up * RING_TOP, 0.0)
    a, b, c, d = low, np.roll(low, -1, axis=0), np.roll(high, -1, axis=0), high
    wall = np.concatenate([np.stack([a, c, b], axis=1), np.stack([a, d, c], axis=1)])
    return wall if up > 0.0 else wall[:, ::-1]


def _panel(of: tuple) -> np.ndarray:
    """A lit panel's two faces."""
    (x0, y0), (x1, y1), z, way = of
    a, b, c, d = np.array([[x0, y0, z], [x1, y0, z], [x1, y1, z], [x0, y1, z]])
    faces = np.array([[a, b, c], [a, c, d]])
    return faces if way > 0.0 else faces[:, ::-1]


def _without_panel(tris: np.ndarray, of: tuple) -> np.ndarray:
    """A shell without the faces a lit panel takes the place of."""
    low, high, z, _ = of
    on = (np.abs(tris[..., 2] - z) < ON_PANEL_M) & (tris[..., :2] > np.asarray(low) - ON_PANEL_M).all(axis=-1) & (tris[..., :2] < np.asarray(high) + ON_PANEL_M).all(axis=-1)
    return tris[~on.all(axis=1)]


def _cut(name: str, tris: np.ndarray) -> list[tuple[str, str, bool, np.ndarray]]:
    """A shell drawn from side to side as its (module, section, starboard, faces) parts."""
    axis, at = CUTS[name]
    if name == "core":
        return [("neck_core", "neck", False, clipped(tris, axis, at, False)), ("core", "reactor", False, clipped(tris, axis, at, True))]
    middle = clipped(clipped(tris, axis, at, False), axis, -at, True)
    home = {"pod": ("pod_root", "reactor"), "wing": ("wing_root", "engine"), "wing_frame": ("frame_root", "engine"), "wing_floor": ("floor_root", "engine")}[name]
    return [(*home, False, middle), (f"{name}_r", f"{name.split('_')[0]}_r", True, clipped(tris, axis, at, True))]


@functools.lru_cache(maxsize=1)
def _pieces() -> list[Piece]:
    """Every shell as drawn, no two faces left flush to flicker, the side to side ones cut into their sections."""
    entries = source.entries()
    drawn = [t + np.asarray(SEATED.get(e["id"], (0.0, 0.0, 0.0))) for e, t in zip(entries, source.drawn(), strict=True)]
    port = [source.mirrored(t) for e, t in zip(entries, drawn, strict=True) if e["side"] == "r"]
    apart = coplanar.separate_pieces([*drawn, *port])[: len(entries)]
    out = []
    for e, tris in zip(entries, apart, strict=True):
        name, starboard = e["name"], e["side"] == "r"
        if name in CUTS:
            out += [Piece(name, section, side, part, key) for key, section, side, part in _cut(name, tris) if len(part)]
            continue
        if name.startswith("fin"):
            section = "fin_top" if float(tris[..., 1].mean()) > 0.0 else "fin_keel"
        else:
            section = SECTION_OF[name]
        where = tris if len(tris) else np.asarray(e["box"], dtype=float).reshape(1, 2, 3)  # a turned barrel's shell: its place alone
        for panel, carrier, of in (("strip", "pod_front", STRIP), ("throat", "slot", THROAT)):
            if name == carrier and len(tris):
                tris = _without_panel(tris, of)
                out.append(Piece(panel, section, starboard, _panel(of), f"{panel}_r"))
        out.append(Piece(name, section, starboard, tris, _key(name, section, starboard, where), e["faces"]))
    return [*out, *(Piece("turret_ring", "reactor", False, _ring(up), key) for up, key in ((1.0, "turret_top"), (-1.0, "turret_keel")))]


def _key(name: str, section: str, starboard: bool, tris: np.ndarray) -> str:
    """The module a whole shell is drawn in: the planked ones, the turrets and each gun's barrel on their own, the rest with the
    section's other fittings."""
    top = "top" if float(tris[..., 1].mean()) > 0.0 else "keel"
    if name == "fin":
        return section
    if name in ("turret_house", "turret_barrel", "turret_detail"):
        return f"turret_{top}" + ("_gun_r" if name == "turret_barrel" else "_details_r" if name == "turret_detail" else "")
    if name == "gun_barrel":
        return f"{_gun_of(tris)[:-2]}_barrel_r"
    base = section[:-2] if section.endswith("_r") else section
    plain = {"beak": "beak", "hump": "hump", "tail": "tail", "pontoon": "pontoon", "neck_block": "neck_blocks"}.get(name, f"{base}_fittings")
    return plain + ("_r" if starboard else "")


def _gun_of(tris: np.ndarray) -> str:
    """The wing gun whose pivot lies nearest a barrel's faces."""
    middle = tris.reshape(-1, 3).mean(axis=0)
    return min(WING_GUNS, key=lambda g: float(np.linalg.norm(np.asarray(source.table()["guns"][g]["pivot"]) - middle)))


def _guns() -> dict[str, dict]:
    return source.table()["guns"]


def roles_of(name: str, tris: np.ndarray, faces: int = 0) -> np.ndarray:
    """The paint role of each face of a shell (``faces``: how many the model draws it with)."""
    n, c = _normals(tris), tris.mean(axis=1)
    plain = PAINT_OF.get((name, faces), PAINT[name])
    role = np.full(len(tris), plain or "hull", dtype=object)
    if name == "hump":  # plum outside, its mouth and everything inside it dark
        lip = float(tris[..., 2].min())
        mid = np.array([0.5 * float(tris[..., 0].min() + tris[..., 0].max()), 0.5 * float(tris[..., 1].min() + tris[..., 1].max())])
        inward = ((c[:, :2] - mid) * n[:, :2]).sum(axis=1) < 0.0
        role[((inward & (n[:, 2] < 0.3)) | (n[:, 2] < -0.9)) & (c[:, 2] > lip + 0.5)] = "hazard_dark"
    elif name == "pod":
        role[:] = "hull_dark"
    return role


def _barrels(name: str) -> tuple[np.ndarray, np.ndarray]:
    """A gun's barrel turned from its measured profile, along the way the model points it: the starboard one of a pair of barrels."""
    gun = _guns()[name]
    profile, sides = (TURRET_PROFILE, TURRET_SIDES) if name in ACCELERATORS else (GUN_PROFILE, GUN_SIDES)
    forward, muzzle = np.asarray(gun["forward"], dtype=float), np.asarray(gun["muzzles"][0], dtype=float)
    across = np.cross(forward, (0.0, 1.0, 0.0))
    across /= np.linalg.norm(across)
    up = np.cross(across, forward)
    turn = np.linspace(0.0, 2.0 * np.pi, sides, endpoint=False)
    round_ = np.outer(np.cos(turn), across) + np.outer(np.sin(turn), up)
    rings = [muzzle - back * forward + radius * round_ for back, radius in profile]
    floor = np.broadcast_to(muzzle - profile[0][0] * forward, rings[0].shape)
    out, role = [np.stack([floor, rings[0], np.roll(rings[0], -1, axis=0)], axis=1)], [np.full(sides, "bore", dtype=object)]
    for k, (inner, outer) in enumerate(zip(rings[:-1], rings[1:], strict=True)):
        a, b, c, d = inner, np.roll(inner, -1, axis=0), np.roll(outer, -1, axis=0), outer
        out += [np.stack([a, d, c], axis=1), np.stack([a, c, b], axis=1)]
        role.append(np.full(2 * sides, "bore" if k == 0 else "barrel" if name in ACCELERATORS else "bronze", dtype=object))
    parts, roles = [np.concatenate(out)[:, ::-1]], [np.concatenate(role)]
    if name in ACCELERATORS:
        parts.append(_teeth(muzzle, forward, across, up))
        roles.append(np.full(len(parts[-1]), "barrel", dtype=object))
    else:
        parts.append(_bezel(name, muzzle, forward))
        roles.append(np.full(len(parts[-1]), "steel", dtype=object))
    return np.concatenate(parts), np.concatenate(roles)


def _teeth(muzzle: np.ndarray, forward: np.ndarray, across: np.ndarray, up: np.ndarray) -> np.ndarray:
    """The teeth round a turret barrel's collar, each a block open where it stands on the collar and where the house hides it."""
    front, back, root, tip = COLLAR
    out = []
    for turn in np.linspace(0.0, 2.0 * np.pi, COLLAR_TEETH, endpoint=False):
        way = np.cos(turn) * across + np.sin(turn) * up
        side = np.cross(forward, way) * (0.25 * 2.0 * np.pi * root / COLLAR_TEETH)
        ahead, behind = muzzle - front * forward, muzzle - back * forward
        a, b = ahead + (root - 0.06) * way, ahead + tip * way
        c, d = behind + (root - 0.06) * way, behind + tip * way
        for ring in ((a - side, a + side, b + side, b - side), (b - side, b + side, d + side, d - side), (a + side, c + side, d + side, b + side),
                     (c - side, a - side, b - side, d - side), (c + side, c - side, d - side, d + side)):
            out += _quad(*ring, 0.5 * (a + d))
    return np.array(out)


def _quad(a: np.ndarray, b: np.ndarray, c: np.ndarray, d: np.ndarray, inside: np.ndarray) -> list[np.ndarray]:
    """A four-cornered face as two triangles that look away from ``inside``."""
    if float(np.cross(b - a, c - a) @ (a - inside)) < 0.0:
        b, d = d, b
    return [np.array([a, b, c]), np.array([a, c, d])]


def _bezel(name: str, muzzle: np.ndarray, forward: np.ndarray) -> np.ndarray:
    """The ring round a wing gun's barrel, flat on the slanted front of its house."""
    inner, outer, proud, let_in = BEZEL
    house = next(t for e, t in zip(source.entries(), source.drawn(), strict=True) if e["name"] == "gun_house" and len(t) and _gun_of(t) == name)
    normals = np.cross(house[:, 1] - house[:, 0], house[:, 2] - house[:, 0])
    at = muzzle - BEZEL_AT * forward
    unit = normals / np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    front = (unit @ forward > 0.9) & (np.abs(((house[:, 0] - at) * unit).sum(axis=1)) < 0.15)
    way = normals[front].sum(axis=0)
    way /= np.linalg.norm(way)
    across = np.cross(way, (0.0, 1.0, 0.0))
    across /= np.linalg.norm(across)
    up = np.cross(across, way)
    turn = np.linspace(0.0, 2.0 * np.pi, GUN_SIDES, endpoint=False)
    round_ = np.outer(np.cos(turn), across) + np.outer(np.sin(turn), up)
    rings = [at + lift * way + radius * round_ for radius, lift in ((outer, -let_in), (outer, proud), (inner, proud), (inner, -let_in))]
    middle = 0.5 * (inner + outer) * round_ + at
    return np.array([tri for p, q in zip(rings[:-1], rings[1:], strict=True) for k in range(GUN_SIDES)
                     for tri in _quad(p[k], p[(k + 1) % GUN_SIDES], q[(k + 1) % GUN_SIDES], q[k], 0.5 * (middle[k] + middle[(k + 1) % GUN_SIDES]))])


def _mesh(tris: np.ndarray, role: np.ndarray, s: Style) -> Mesh:
    """A triangle soup as a mesh in its faces' paints: corners shared between faces are one vertex (so neighbors unwrap into one
    chart), split again across hard corners so a box shades flat and a curve smooth."""
    names = sorted(set(role))
    index = {r: k for k, r in enumerate(names)}
    vertices, faces = np.unique(np.round(tris.reshape(-1, 3), 4), axis=0, return_inverse=True)
    faces = faces.reshape(-1, 3)
    corners = vertices[faces]
    keep = np.linalg.norm(np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0]), axis=1) > 1e-7  # no face without area
    mesh = Mesh(vertices, faces[keep], np.array([index[r] for r in role])[keep], tuple(s.material(r) for r in names))
    mesh = bleed.split_hard_corners(mesh)
    for angle in SPLIT_DEG:  # a curve that bends two ways at once can still shade round a corner: split those corners alone further
        bad = bleed.smoothed_corners(mesh)
        if not bad.any():
            break
        mesh = _split_at(mesh, bad, angle)
    return mesh


def _split_at(mesh: Mesh, which: np.ndarray, angle_deg: float) -> Mesh:
    """``mesh`` with the marked corners split into runs of faces that meet within ``angle_deg``; the others stay shared, so the plating
    unwraps in big charts."""
    normals, cos = mesh.face_normals(), math.cos(math.radians(angle_deg))
    faces, vertices = mesh.faces.copy(), list(mesh.vertices)
    around: dict[int, list[tuple[int, int]]] = {}
    for f, k in np.argwhere(which[mesh.faces]).tolist():
        around.setdefault(int(mesh.faces[f, k]), []).append((f, k))
    for v, corners in around.items():
        groups: list[list[tuple[int, int]]] = []
        for f, k in corners:
            home = next((g for g in groups if all(float(normals[f] @ normals[o]) >= cos for o, _ in g)), None)
            if home is None:
                groups.append([(f, k)])
            else:
                home.append((f, k))
        for group in groups[1:]:
            vertices.append(mesh.vertices[v])
            for f, k in group:
                faces[f, k] = len(vertices) - 1
    return dataclasses.replace(mesh, vertices=np.asarray(vertices), faces=faces)


# --- the collision ------------------------------------------------------------------------------------------------------------------
def _hull(name: str, points: np.ndarray) -> col.Shape:
    """A convex hull round a part of the mesh: an approximation, so it may drop corners."""
    return col.hull(name, points, strict=False)


def _cells(tris: np.ndarray, counts: tuple[int, int, int]) -> list[np.ndarray]:
    """What lies of the triangles in each cell of their box, cut into ``counts`` along x, y and z; the empty cells left out."""
    cells = [tris]
    for axis, count in enumerate(counts):
        cut = []
        for part in cells:
            edges = np.linspace(float(part[..., axis].min()), float(part[..., axis].max()), count + 1)[1:-1]
            for at in edges:
                cut.append(clipped(part, axis, float(at), False))
                part = clipped(part, axis, float(at), True)
            cut.append(part)
        cells = [c for c in cut if len(c)]
    return cells


def _shapes(key: str, tris: np.ndarray, parts: Sequence[np.ndarray]) -> list[col.Shape]:
    """A covered module's collision."""
    if key in CELLS:
        cells = _cells(tris, CELLS[key])
        if key == "beak":
            low = clipped(cells[0], 1, TIP_SLOT_Y, False)
            cells = [clipped(cells[0], 1, TIP_SLOT_Y, True), clipped(low, 0, TIP_SLOT_M, True), clipped(low, 0, -TIP_SLOT_M, False), *cells[1:]]
        return [_hull(f"{key}_{k}", cell.reshape(-1, 3)) for k, cell in enumerate(cells)]
    if key == "neck_blocks_r":  # the blocks stand apart along the neck's flank: one hull over each row
        rows = [np.concatenate([p for p in parts if (float(p[..., 1].mean()) > 0.0) == up]) for up in (True, False)]
        return [_hull(f"{key}_{k}", row.reshape(-1, 3)) for k, row in enumerate(rows)]
    return [_hull(key, tris.reshape(-1, 3))]


# The keel accelerator fires straight ahead along the center line, and the beak's drooping tip reaches down into its way. A gun holds its
# fire while its line enters its own ship's collision, so under this height the tip's collision leaves a slot this far to each side.
TIP_SLOT_Y, TIP_SLOT_M = -15.9, 0.5


COVERED = ("beak", "neck_core", "neck_blocks_r", "core", "pod_root", "pod_r", "pontoon_r", "wing_r", "wing_root", "hump_r", "tail", "fin_top", "fin_keel",
           "turret_top", "turret_keel", "turret_top_gun_r", "turret_keel_gun_r")


# --- the guns, the mines and the engines -------------------------------------------------------------------------------------------
def gun_points(key: str) -> list[cp.Hardpoint]:
    """The hardpoints a module carries: the accelerators' on their turrets, each wing gun's on its barrel. Each gun the model shows is a
    seat, and the weapon stands on it."""
    if key in ("turret_top", "turret_keel"):
        name, weapon, swing = f"accelerator_{key.split('_')[1]}", ACCELERATOR_WEAPON, 0.0
    elif key.startswith("wing_gun_"):
        name, weapon, swing = f"{key.removesuffix('_barrel_r')}_r", WING_GUN_WEAPON, SWING_DEG
    else:
        return []
    gun = _guns()[name]
    ahead = (0.0, 0.0, -1.0)
    reach = [round(float(np.linalg.norm(np.asarray(m) - np.asarray(gun["pivot"]))), 3) for m in gun["muzzles"]]
    params = {"weapon": weapon, "traverse_deg": swing, "elevation_deg": [-swing, swing], "barrel_m": max(reach), "barrels": len(gun["muzzles"])}
    return [cp.Hardpoint(f"{name.removesuffix('_r')}_seat" + ("_r" if name.endswith("_r") else ""), cp.SEAT, gun["pivot"], gun["forward"], gun["up"], {}),
            cp.Hardpoint(name, cp.TURRET, gun["pivot"], ahead, gun["up"], params)]


def slot_points() -> list[cp.Hardpoint]:
    """What each slot in the wing's trailing edge holds: an engine (the starboard one; its twin is made with the port side)."""
    lo, hi = np.asarray(source.table()["notch"][:3]), np.asarray(source.table()["notch"][3:])
    middle = 0.5 * (lo + hi)
    size = [round(float(hi[0] - lo[0]), 3), round(float(hi[1] - lo[1]), 3)]
    return [cp.Hardpoint("engine_r", cp.ENGINE, (middle[0], middle[1], hi[2] - 4.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"share": 0.5, "radius_m": round(0.5 * size[1], 3)})]


def mine_points() -> list[cp.Hardpoint]:
    """Where the mines drop: straight aft from the blunt tail between the two slots."""
    return [cp.Hardpoint("mines", cp.MINE, (0.0, 0.0, LENGTH_M), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), {"weapon": MINE_WEAPON, "mouth_m": list(MINE_MOUTH_M)})]


def modules(s: Style, planks: paint.Planks) -> list[cp.Module]:
    """Every module in its place and section at 304 m: the center line's and the starboard one of each pair."""
    groups: dict[str, list[Piece]] = {}
    for p in _pieces():
        groups.setdefault(p.key, []).append(p)
    out = []
    for key, pieces in groups.items():
        tris = np.concatenate([p.tris for p in pieces])
        role = np.concatenate([roles_of(p.name, p.tris, p.faces) for p in pieces])
        if pieces[0].name in source.TURNED:
            tris, role = _barrels(f"{key.removesuffix('_barrel_r')}_r" if key.startswith("wing") else f"accelerator_{key.split('_')[1]}")
        mesh = _mesh(tris, role, s)
        planked = pieces[0].name in PLANKED
        points = gun_points(key) + (slot_points() if key == "engine_fittings_r" else mine_points() if key == "tail" else [])
        covered = key in COVERED
        mass = round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1)
        part = Part(key, mesh, {}, [], mass, "", paint.layout(key, planks)) if planked else Part(key, mesh, {}, [], mass, "")
        skin = cp.SKIN_NONE if planked or key in ("strip_r", "throat_r") else cp.SKIN_HULL if key in ("core", "neck_core", "pod_root", "pod_r") else cp.SKIN_FITTING
        out.append(cp.Module(part, tuple(_shapes(key, tris, [p.tris for p in pieces])) if covered else (), tuple(points), None,
                             cp.RIGHT if pieces[0].starboard else cp.LONE, 1.0, pieces[0].section, skin, covered))
    return out


def scaled(module: cp.Module, k: float) -> cp.Module:
    """A module ``k`` times as big about the beak's tip, with every length its hardpoints carry."""
    if k == 1.0:
        return module
    grown = lambda v: [round(k * float(c), 3) for c in v] if isinstance(v, list | tuple) else round(k * float(v), 3)  # noqa: E731
    points = tuple(dataclasses.replace(h, params={n: grown(v) if n.endswith("_m") else v for n, v in h.params.items()}) for h in (p.transformed(k * np.eye(3)) for p in module.hardpoints))
    return dataclasses.replace(module, part=scaled_part(module.part, k), shapes=tuple(q.transformed(k * np.eye(3)) for q in module.shapes), hardpoints=points)


__all__ = ["ACCELERATORS", "COVERED", "CUTS", "LENGTH_M", "PAINT", "PLANKED", "SECTION_OF", "SWING_DEG", "WING_GUNS", "Piece", "clipped", "gun_points", "mine_points", "modules",
           "roles_of", "scaled", "slot_points"]
