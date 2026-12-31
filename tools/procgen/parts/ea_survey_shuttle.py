"""Parts of the survey shuttle, 47.5 m long, after the show's Skydancer: a crew shuttle's hull between two orange drums, over a long equipment
box in a frame of rails.

The hull and the box are the faces of a licensed fan model (``parts/ea_survey_shuttle_source.py``, credited in docs/third-party.md). The
rest stands where that model has it, built anew with few faces, and where the model and the show differ it follows the show: shorter and
flatter drums with bigger end stars, solid spools for their mounts, front dishes that face down, and what the model leaves out, four poles
and seven wires with lamps, the lamps at the rails' ends and the green canister. Poles and wires pull in for a bay
(``data/ships/wing_folds.json``); each is in two sections that slide up into the mounts and the box.

Frame (authored, in the model's units; the builder scales it by :data:`SCALE`): x to starboard, y up from the frame's lowest foot, z aft from
the middle of the length.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import replace

import numpy as np

from ..core.civilian import LONE, RIGHT, Piece
from ..core.geometry import Material, Mesh, basis_from_z, box, lathe
from ..styles import Style
from . import Anchor, Collision
from . import ea_survey_shuttle_source as source
from .braking_nozzles import BrakingNozzle
from .ea_nova_source import clipped
from .ea_shuttle import block, box_of, face_slabs, faceted, loft_solid, piece, reach
from .ea_shuttle_cabin import EYE as CREW_EYE
from .ea_shuttle_cabin import HOOD_MOUTH_Z, HOOD_PANE
from .narn_frazi_hull import mesh_of
from .round_shapes import at_z, bar, ellipsoid

LENGTH_M, LENGTH = 47.5, 51.4796
SCALE = LENGTH_M / LENGTH  # meters in a unit of the model: the hull inside comes out as long as the crew shuttle, 38 m
X_AXIS, Y_AXIS, Z_AXIS = (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)

CUTS = (-9.0, 4.0)  # between the bow, middle and stern chunks
# The hull's outline for its hit volumes: z, the waist's half width, the roof's and the keel's height.
FLAT, WAIST_Y = 4.2, (10.8, 13.7)  # the half width of roof and keel, and the waist's lower and upper edge
RINGS = (
    (-25.7, 4.4, 13.75, 11.2), (-22.0, 5.4, 14.5, 10.2), (-14.0, 7.95, 16.2, 8.45), (-12.4, 5.8, 16.56, 8.12), (CUTS[0], 5.8, 16.56, 8.12),
    (CUTS[1], 5.8, 16.56, 8.12), (7.9, 5.9, 16.6, 8.12), (8.3, 8.5, 17.65, 8.12), (12.8, 8.5, 17.65, 8.12), (15.2, 6.4, 16.8, 8.6),
)  # fmt: skip
# What stands off that outline, a box each: the drums' brackets, the roof's pipes and the lugs over the box, by chunk.
FITTINGS = {
    "bow": (("brackets", (-9.3, 10.1, -11.9), (9.6, 14.6, -10.6)), ("lugs", (-5.4, 6.8, -10.9), (5.4, 8.2, -9.0)), ("roof", (-3.0, 16.5, -13.0), (3.0, 17.3, -9.0))),
    "middle": (("roof", (-2.7, 16.5, -9.0), (2.7, 17.9, 4.0)),),
    "stern": (("brackets", (-9.3, 10.1, 5.9), (9.6, 14.6, 7.1)), ("lugs", (-5.4, 6.8, 5.9), (5.4, 8.2, 8.4)), ("roof", (-2.6, 16.5, 4.0), (2.6, 18.6, 15.2))),
}
WALL = ((5.0, 8.65), (5.0, 16.1), (4.25, 16.56), (-4.25, 16.56), (-5.0, 16.1), (-5.0, 8.65), (-4.25, 8.12), (4.25, 8.12))  # the body at a cut

# The window is the crew shuttle's to a few centimeters: the pilot sits behind its port half as there.
PANE_Y, MOUTH_Z = 15.30, -19.04
EYE_BACK_M = 0.03  # the eye sits this much farther aft than there, so the window's frame stays outside the cabin's front wall
EYE = (CREW_EYE[0] / SCALE, PANE_Y + (CREW_EYE[1] - HOOD_PANE[1][0]) / SCALE, MOUTH_Z + (CREW_EYE[2] - HOOD_MOUTH_Z + EYE_BACK_M) / SCALE)
CABIN = (2.3, (-0.82, 0.51), (-0.63, 1.2))  # the space the cockpit interior stands in round the eye, m: half width, height, length

THRUST_Y = 12.4
ENGINE_X, ENGINE_Y, ENGINE_Z, ENGINE_R = (2.4, 4.7), (11.95, 12.85), (13.5, 14.08), 0.7  # the lit slot either side of the stern plate
# The slot as the plumes' mouth (``ea_shuttles.Craft.mouths``).
ENGINE_SLOT = ("r_slot", (0.5 * sum(ENGINE_X), 0.5 * sum(ENGINE_Y), ENGINE_Z[1]), (0.5 * (ENGINE_X[1] - ENGINE_X[0]), 0.5 * (ENGINE_Y[1] - ENGINE_Y[0])), ("r",), {"corner_m": 0.1})
# The braking nozzles beside the nose's middle block, on the wall behind the rail; their necks pass the rings of the round lamps.
BRAKE = BrakingNozzle((2.05, 12.35, -25.72), 0.22, 1.0, foot=0.63, neck_m=0.3, sides=8, housing="hull_panel")

DRUM_X, DRUM_Y, DRUM_R, DRUM_Z = 11.555, 12.43, 2.554, (-11.95, 7.77)
DRUM_CAP = ((0.0, 0.0), (0.02, 0.8), (0.2, 1.45), (0.6, 2.0), (1.15, 2.36), (1.7, DRUM_R))  # in from the drum's end, and the radius there
DRUM_RINGS, DRUM_GRAY = ((-7.85, -7.2), (3.2, 3.85)), (-4.1, 0.0)  # the two sunk rings and the gray middle, along z
STRIPES = ((-11.3, -9.64), (5.5, 7.17))  # the striped bands at the ends
MOUNT_Z = (-9.4, 4.6)  # the spools over and under each drum
RAIL_X, RAIL_Z, RAIL_Y = (6.28, 9.05), (-13.7, 24.8), (5.83, 4.2)  # the rails: a pair a side, their ends, the upper and the lower bar
FRAME_Z = (-11.5, -8.7, 3.8, 6.7)  # the frames that carry the drums' lower spools
POD_X, POD_Z, POD_Y = 7.66, (-10.08, 5.28), (4.1, 6.4)  # the domed mounts between the rails, each with a pole under it
POLE_Y = (4.3, 1.8, -1.2)  # a pole from its mount to the joint of its sections to its lamp
# The wires: x, z, how low they hang and whether a lamp ends them. All leave the instrument block at WIRE_TOP and part at WIRE_JOINT.
WIRE_TOP, WIRE_JOINT = 1.4, -2.0
WIRES = ((0.1, -1.6, -4.6, True), (-0.6, -3.6, -2.7, True), (0.6, -4.9, -5.2, True), (-1.0, -2.6, -2.6, False), (1.2, -2.7, -2.2, False),
         (-0.2, -5.6, -4.2, False), (0.9, -6.9, -5.6, False))  # fmt: skip
POLE_R, WIRE_R = 0.15, 0.08  # both as thick as 15 cm across, or they shimmer
RAIL_LAMP = (POD_X, 3.3, 25.05)


# --- shapes ------------------------------------------------------------------------------------------------------------------------------
def beam(a: Sequence[float], b: Sequence[float], size: Sequence[float], material: Material) -> Mesh:
    """A square bar between two points, ``size`` across: along the ship's width, then the other way."""
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    way = (b - a) / np.linalg.norm(b - a)
    side = np.array(X_AXIS) if abs(way[0]) < 0.9 else np.array(Z_AXIS)
    side = side - way * float(side @ way)
    side /= np.linalg.norm(side)
    return box((size[0], size[1], float(np.linalg.norm(b - a))), material).transformed(np.column_stack([side, np.cross(way, side), way]), 0.5 * (a + b))


def dish(at: Sequence[float], facing: Sequence[float], style: Style, radius: float = 2.05, depth: float = 0.8) -> Mesh:
    """A round dish open toward ``facing``, its hub at ``at``: a shell with an inside, and three struts to a small feed."""
    face, dark, pale = style.material("dish"), style.material("strut"), style.material("pale")
    bowl = [(depth * r * r, radius * r) for r in (0.0, 0.3, 0.6, 0.85, 1.0)]
    inner = [(z + 0.12 * (1.0 - r / radius), r) for z, r in bowl[:-1]]
    shell = lathe([(z - 0.04, r) for z, r in bowl] + inner[::-1], 24, face, creases=(4,))
    feed = lathe([(1.35, 0.0), (1.35, 0.16), (1.75, 0.2), (1.75, 0.0)], 8, pale, creases=(1, 2))
    struts = [bar((1.0 * np.cos(t), 1.0 * np.sin(t), 0.24), (0.1 * np.cos(t), 0.1 * np.sin(t), 1.45), 0.045, dark, 4) for t in np.pi * np.array([0.5, 7 / 6, 11 / 6])]
    return Mesh.concatenate([shell, feed, *struts]).transformed(basis_from_z(np.asarray(facing, dtype=float)), at)


def lamp(at: Sequence[float], material: Material, radius: float = 0.38) -> Mesh:
    return ellipsoid(at, (radius, radius, radius), material, segments=8, rings=5)


# --- the hull, from the model ---------------------------------------------------------------------------------------------------------------
def in_cabin(tris: np.ndarray) -> np.ndarray:
    """Which triangles run through the space the cockpit interior stands in."""
    a, b = (g.reshape(-1) for g in np.meshgrid(np.linspace(0.0, 1.0, 24), np.linspace(0.0, 1.0, 24)))
    a, b = a[a + b <= 1.0], b[a + b <= 1.0]
    points = (np.einsum("kc,tcx->tkx", np.column_stack([1.0 - a - b, a, b]), tris) - EYE) * SCALE
    wide, *spans = CABIN
    inside = np.abs(points[..., 0] + EYE[0] * SCALE) < wide
    for axis, (lo, hi) in zip((1, 2), spans, strict=True):
        inside &= (points[..., axis] > lo) & (points[..., axis] < hi)
    return inside.any(axis=1)


def roles_of(part: str, soup: np.ndarray) -> np.ndarray:
    """The paint of each face of a shell from the model."""
    tris = soup[..., :3]
    x, y, z = tris.mean(axis=1).T
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    base = {"body": "hull", "hood": "hull", "flank": "hull", "flap": "hull_panel", "cheek": "hull_panel", "nose": "hull_panel", "box": "box"}
    role = np.full(len(soup), base.get(part, "hull_patch"), dtype="<U16")
    if part == "body":
        role[(y > 16.3) & (z > -12.7) & (n[:, 1] > 0.7)] = "hull_patch"
    if part == "hood":
        pane = (z > MOUTH_Z + 0.02) & (z < -18.6) & (np.abs(x) < 2.1) & (y > 15.2) & (y < 15.84)
        role[pane] = "canopy_frame"
        role[pane & (n[:, 2] < -0.9)] = "canopy_glass"
    if part == "nose":
        role[(z > -25.2) & (n[:, 2] < -0.5)] = "hull_dark"
    if part == "fitting":
        role[(z < -12.0) & (y < 15.0)] = "hull_dark"
    if part == "stern":
        role[(np.abs(x) > 2.35) & (z > 10.7)] = "hull_dark"  # the arms either side of the plate
        role[(z > 14.6) & (z < 15.0) & (np.abs(n[:, 2]) > 0.8)] = "hull_dark"
    elif part != "flap":
        role[(z > 10.7) & (z < 14.6) & (n[:, 2] > 0.5)] = "deep"  # the dark round the engines
    for own in ("hull", "hull_panel", "hull_patch", "hull_dark"):
        role[(role == own) & in_cabin(tris)] = f"canopy_{own}"
    return role


def octagon(w: float, top: float, bottom: float, z: float) -> np.ndarray:
    """A section of the hull's outline: waist, roof, waist, keel."""
    lo, hi = max(WAIST_Y[0], bottom + 0.2), min(WAIST_Y[1], top - 0.2)
    return at_z(np.array([[w, lo], [w, hi], [FLAT, top], [-FLAT, top], [-w, hi], [-w, lo], [-FLAT, bottom], [FLAT, bottom]]), z)


def hull_boxes(z0: float, z1: float) -> list[Collision]:
    """A stretch of the hull as hit volumes: per pair of rings the core, the waist and a slab under each slanted side."""
    out = []
    rings = [r for r in RINGS if z0 <= r[0] <= z1]
    for k, ((za, wa, ta, ba), (zb, wb, tb, bb)) in enumerate(zip(rings[:-1], rings[1:], strict=True)):
        if zb - za < 1.0:
            continue  # a step, which the volumes either side cover
        w, top, bottom = 0.5 * (wa + wb), 0.5 * (ta + tb), 0.5 * (ba + bb)
        out.append(box_of(np.array([[-FLAT, bottom, za], [FLAT, top, zb]]), f"core{k}"))
        out.append(box_of(np.array([[-w, WAIST_Y[0], za], [w, min(WAIST_Y[1], top), zb]]), f"waist{k}"))
        for slab in face_slabs([octagon(wa, ta, ba, za), octagon(wb, tb, bb, zb)], (None, "up_r", None, "up_l", None, "down_l", None, "down_r"), 1.2):
            out.append(Collision(slab.kind, slab.center, slab.basis, slab.size, name=f"{slab.name}{k}"))
    return out


def wall(z: float, material: Material, aft: bool) -> Mesh:
    """The closing wall of the body where it is cut."""
    ring = at_z(np.array(WALL), z)
    mesh = Mesh(ring, np.array([[0, k, k + 1] for k in range(1, len(ring) - 1)]), np.zeros(len(ring) - 2, dtype=int), (material,))
    return mesh if aft else mesh.flipped()


def model_mesh(chunk: str, style: Style) -> Mesh:
    """The model's shells in one chunk, the body cut at its ends."""
    soups, roles = [], []
    for entry, soup in source.drawn():
        if entry["part"] == "body" and chunk != "rack":
            lo, hi = {"bow": (None, CUTS[0]), "middle": CUTS, "stern": (CUTS[1], None)}[chunk]
            soup = soup if lo is None else clipped(soup, 2, lo, True)
            soup = soup if hi is None else clipped(soup, 2, hi, False)
        elif entry["chunk"] != chunk:
            continue
        soups.append(soup)
        roles.append(roles_of(entry["part"], soup))
    return mesh_of(np.concatenate(soups), np.concatenate(roles), style)


def hull_soup() -> np.ndarray:
    """The hull's faces as drawn, (n, 3, 3): what a thruster or a light stands on."""
    return np.concatenate([soup[..., :3] for entry, soup in source.drawn() if entry["part"] != "box"])


def on_skin(at: Sequence[float], way: Sequence[float]) -> np.ndarray:
    """Where the hull ends from ``at`` along ``way``."""
    return np.asarray(at, dtype=float) + reach(hull_soup(), at, way) * np.asarray(way, dtype=float)


def hull_pieces(style: Style) -> list[Piece]:
    inside = style.material("interior")
    ends = {"bow": (RINGS[0][0], CUTS[0], 75_000.0), "middle": (*CUTS, 113_500.0), "stern": (CUTS[1], RINGS[-1][0], 95_000.0)}
    out = []
    for chunk, (z0, z1, mass) in ends.items():
        walls = [wall(z, inside, aft) for z, aft in ((z0, False), (z1, True)) if z in CUTS]
        rings = [octagon(w - 0.4, top - 0.3, bottom + 0.3, z) for z, w, top, bottom in RINGS if z0 <= z <= z1]
        anchors = {"bow": {"eye": Anchor(EYE, (0.0, 0.0, -1.0))}, "stern": {"top": Anchor(on_skin((0.0, 14.0, 9.0), Y_AXIS), Y_AXIS)}}.get(chunk, {})
        out.append(piece(f"hull_{chunk}", chunk, [model_mesh(chunk, style), *walls], mass, LONE, solid=loft_solid(2, rings),
                         collision=[*hull_boxes(z0, z1), *(box_of(np.array([lo, hi]), name) for name, lo, hi in FITTINGS[chunk])],
                         anchors=anchors))
    slot = block((ENGINE_X[0], ENGINE_Y[0], ENGINE_Z[0]), (ENGINE_X[1], ENGINE_Y[1], ENGINE_Z[1]), style.material("nozzle"))
    lit = block((ENGINE_X[0] + 0.12, ENGINE_Y[0] + 0.1, ENGINE_Z[1] - 0.1), (ENGINE_X[1] - 0.12, ENGINE_Y[1] - 0.1, ENGINE_Z[1] + 0.02), style.material("nozzle_throat"))
    mid = (0.5 * sum(ENGINE_X), 0.5 * sum(ENGINE_Y))
    out.append(piece("engine_r", "stern", [slot, lit], 4_000.0, RIGHT, fine=0.6, collision=[box_of(np.array([[ENGINE_X[0], 11.7, 12.9], [ENGINE_X[1], 13.1, 14.08]]), "slot")],
                     anchors={"main": Anchor((*mid, ENGINE_Z[1]), Z_AXIS), "centre": Anchor((*mid, ENGINE_Z[0]))}))
    return out


# --- the drums --------------------------------------------------------------------------------------------------------------------------------
def spool(z: float, up: bool, style: Style) -> list[Mesh]:
    """A drum's mount: a tan column between two pale plates, with a roller either side of the outer plate."""
    tan, pale = style.material("mount"), style.material("mount_plate")
    sign = 1.0 if up else -1.0
    y0, y1 = DRUM_Y + sign * (DRUM_R - 0.15), 16.75 if up else 8.05
    lo, hi = min(y0, y1), max(y0, y1)
    x, inner, outer = DRUM_X, y0 + sign * 0.3, y1 - sign * 0.2
    out = [block((x - 0.45, lo, z - 0.5), (x + 0.45, hi, z + 0.5), tan)]
    out += [block((x - 0.75, y - 0.17, z - half), (x + 0.75, y + 0.17, z + half), pale) for y, half in ((inner, 0.85), (outer, 1.2))]
    return [*out, *(bar((x + side * 0.72, outer, z - 1.25), (x + side * 0.72, outer, z + 1.25), 0.27, pale, 8) for side in (1.0, -1.0))]


def star(style: Style) -> list[Mesh]:
    """The six thick blades behind a drum's after cap, leaning aft from a stubby hub."""
    dark = style.material("hull_dark")
    z = DRUM_Z[1]
    out = [lathe([(z - 0.2, 0.0), (z - 0.2, 0.55), (z + 0.75, 0.4), (z + 0.75, 0.0)], 8, dark, creases=(1, 2)).translated((DRUM_X, DRUM_Y, 0.0))]
    for t in np.pi * (np.arange(6) / 3.0 + 0.5):
        way, side = np.array([np.cos(t), np.sin(t), 0.0]), np.array([-np.sin(t), np.cos(t), 0.0])
        rings = [np.array([(DRUM_X, DRUM_Y, at)] * 4) + r * way + np.outer([-half, half, half, -half], side) + np.outer([-deep, -deep, deep, deep], Z_AXIS)
                 for at, r, half, deep in ((z + 0.45, 0.15, 0.2, 0.34), (z + 1.15, 1.8, 0.2, 0.34), (z + 1.4, 2.2, 0.12, 0.2))]
        out.append(faceted(rings, dark, cap_start=dark, cap_end=dark))
    return out


def drum_pieces(style: Style) -> list[Piece]:
    cap, orange, gray, ring = (style.material(r) for r in ("cap", "stripe", "band_light", "ring"))
    z0, z1 = DRUM_Z
    (r0, r1), (r2, r3) = DRUM_RINGS
    low = 0.95 * DRUM_R
    profile = [*((z0 + d, r) for d, r in DRUM_CAP), (r0, DRUM_R), (r0, low), (r1, low), (r1, DRUM_R), (DRUM_GRAY[0], DRUM_R), (DRUM_GRAY[1], DRUM_R),
               (r2, DRUM_R), (r2, low), (r3, low), (r3, DRUM_R), *((z1 - d, r) for d, r in DRUM_CAP[::-1])]
    n = len(DRUM_CAP) - 1
    paints = [cap] * n + [orange, ring, ring, ring, orange, gray, orange, ring, ring, ring, orange] + [cap] * n
    body = lathe(profile, 28, paints, creases=range(n + 1, n + 11)).translated((DRUM_X, DRUM_Y, 0.0))
    spools = [m for z in MOUNT_Z for up in (True, False) for m in spool(z, up, style)]
    turn = 2.0 * np.pi * np.arange(12) / 12
    circle = np.column_stack([np.cos(turn), np.sin(turn)])
    solid = loft_solid(2, [at_z([DRUM_X, DRUM_Y] + (r - 0.1) * circle, z) for z, r in ((z0 + 0.3, 1.45), (z0 + 1.7, DRUM_R), (z1 - 1.7, DRUM_R), (z1 - 0.3, 1.45))])
    half = DRUM_R * np.sqrt(0.5)
    volumes = [box_of(np.array([[DRUM_X - a, DRUM_Y - b, z0 + 0.6], [DRUM_X + a, DRUM_Y + b, z1 - 0.6]]), name)
               for name, a, b in (("tall", 0.45 * DRUM_R, 0.97 * DRUM_R), ("wide", 0.97 * DRUM_R, 0.45 * DRUM_R), ("core", half, half))]
    volumes.append(box_of(np.array([[DRUM_X - 1.6, DRUM_Y - 1.6, z1 - 0.6], [DRUM_X + 1.6, DRUM_Y + 1.6, z1 + 1.6]]), "star"))
    volumes += [box_of(np.array([[DRUM_X - 0.9, lo, z - 1.25], [DRUM_X + 0.9, hi, z + 1.25]]), f"mount{k}{way}")
                for k, z in enumerate(MOUNT_Z) for way, lo, hi in (("up", 14.8, 16.9), ("down", 8.0, 10.0))]
    return [
        piece("drum_r", "drum_r", [body, *spools, *star(style)], 28_000.0, RIGHT, solid=solid, collision=volumes, anchors={"joint": Anchor((9.2, DRUM_Y, -2.1))}),
        antennas(style), port_dish(style),
    ]  # fmt: skip


def antennas(style: Style) -> Piece:
    """What the starboard drum has at its nose: a block with four arms and three long rods."""
    pale, dark = style.material("mount_plate"), style.material("strut")
    x, y, z = DRUM_X + 0.05, DRUM_Y + 0.07, DRUM_Z[0] - 0.4
    parts = [block((x - 1.2, y - 0.55, z - 0.4), (x + 1.2, y + 0.55, z + 0.7), pale)]
    parts += [block((x + sx * 1.25 - 0.5, y + sy * 0.7 - 0.15, z - 1.3), (x + sx * 1.25 + 0.5, y + sy * 0.7 + 0.15, z + 0.6), dark) for sx in (1.0, -1.0) for sy in (1.0, -1.0)]
    rods = ((-0.35, 0.0, 6.2), (0.05, 0.25, 5.0), (0.3, -0.2, 3.8))
    parts += [bar((x + dx, y + dy, z), (x + dx, y + dy, z - long), 0.08, pale, 6) for dx, dy, long in rods]
    volumes = [box_of(np.array([[x - 1.75, y - 0.85, z - 1.3], [x + 1.75, y + 0.85, z + 0.6]]), "block"),
               box_of(np.array([[x - 0.45, y - 0.3, z - 6.2], [x + 0.4, y + 0.35, z - 1.3]]), "rods")]
    return piece("antennas", "drum_r", parts, 600.0, LONE, fine=0.5, collision=volumes)


def port_dish(style: Style) -> Piece:
    """The port drum's: a dish on two arms, facing ahead."""
    dark = style.material("strut")
    x, y, z = -DRUM_X, DRUM_Y, DRUM_Z[0]
    hub = np.array([x - 1.3, y, z - 2.6])
    parts = [dish(hub, (-0.2, 0.0, -1.0), style)]
    parts += [beam((x - 0.2, y + dy, z + 0.4), (hub[0] + 0.05, y + 0.35 * dy, hub[2] + 0.1), (0.3, 0.3), dark) for dy in (0.7, -0.7)]
    parts.append(beam((x - 0.75, y - 1.0, z - 1.0), (x - 0.75, y + 1.0, z - 1.0), (0.35, 0.35), dark))
    volumes = [box_of(np.array([[hub[0] - 2.1, y - 2.05, hub[2] - 1.3], [hub[0] + 2.1, y + 2.05, hub[2] + 0.2]]), "bowl"),
               box_of(np.array([[hub[0], y - 1.0, hub[2]], [x + 0.2, y + 1.0, z + 0.4]]), "arms")]
    return piece("port_dish", "drum_l", parts, 600.0, LONE, fine=0.5, collision=volumes)


# --- under the hull ------------------------------------------------------------------------------------------------------------------------------
def frame_meshes(style: Style) -> list[Mesh]:
    """The starboard half of the four frames: two bars out from the box, and the leaning end the drum's lower spools stand on."""
    strut = style.material("strut")
    size = (0.33, 0.33)
    out: list[Mesh] = []
    for z in FRAME_Z:
        path = [((5.5, 4.55), (13.65, 4.55)), ((5.5, 6.15), (12.75, 6.15)), ((13.6, 4.5), (14.45, 7.7)), ((12.45, 4.6), (12.75, 6.2)), ((12.7, 6.1), (12.2, 8.05)),
                ((12.1, 8.05), (14.1, 8.05)), ((14.45, 7.6), (14.05, 8.15))]
        out += [beam((*a, z), (*b, z), size, strut) for a, b in path]
    # The spools stand between two frames each.
    return out + [block((DRUM_X - 0.6, 7.9, z0 - 0.16), (DRUM_X + 0.9, 8.2, z1 + 0.16), strut) for z0, z1 in (FRAME_Z[:2], FRAME_Z[2:])]


def rail_meshes(style: Style) -> list[Mesh]:
    """A pair of rails with their end frames, the bars between them, the three light strips and the two paddles."""
    rail, strut, pale, strip, paddle = (style.material(r) for r in ("rail", "strut", "pale", "light_strip", "paddle"))
    size = (0.33, 0.33)
    top, low = RAIL_Y
    fore, aft = RAIL_Z
    out: list[Mesh] = []
    for x in RAIL_X:
        bars = [((top, fore), (top, aft)), ((low, fore + 0.5), (low, aft - 0.4)), ((top, aft), (2.3, aft + 0.78)), ((low, aft - 0.55), (2.3, aft + 0.1)),
                ((2.3, aft + 0.1), (2.3, aft + 0.78)), ((3.25, aft - 0.2), (3.25, aft + 0.55)),
                ((top, fore), (2.5, fore - 0.75)), ((low, fore + 0.7), (2.5, fore + 0.05)), ((2.5, fore + 0.05), (2.5, fore - 0.75)), ((3.4, fore + 0.3), (3.4, fore - 0.5))]
        out += [beam((x, *a), (x, *b), size, rail) for a, b in bars]
    across = [(low, z) for z in (-12.0, -7.6, -1.0, 8.6, 13.12, 17.5, 18.75, 23.2)] + [(3.25, aft + 0.2), (2.5, fore - 0.35)]
    out += [beam((RAIL_X[0], *at), (RAIL_X[1], *at), (0.26, 0.26), strut) for at in across]
    for z0, z1 in ((8.8, 12.95), (13.3, 17.3), (18.9, 23.0)):
        mid, half = 0.5 * (z0 + z1), 1.4
        out += [bar((POD_X, low + 0.03, a), (POD_X, low + 0.03, b), 0.2, pale, 8) for a, b in ((z0, mid - half), (mid + half, z1))]
        out.append(bar((POD_X, low + 0.03, mid - half), (POD_X, low + 0.03, mid + half), 0.28, strip, 8))
    for side in (1.0, -1.0):
        rings = [np.array([[x + dx, y, 18.1 + dz] for dx, dz in ((-0.09, -half), (0.09, -half), (0.09, half), (-0.09, half))])
                 for x, y, half in ((POD_X + side * 0.7, 3.95, 0.45), (POD_X + side * 1.0, 3.3, 0.8), (POD_X + side * 2.6, 0.95, 0.35))]
        out.append(faceted(rings, paddle, cap_start=paddle, cap_end=paddle))
    return out


def pod_meshes(style: Style) -> list[Mesh]:
    """The two domed mounts of a rail pair, the lamp in its after end and the dish that hangs from its front."""
    gray, dark, red = (style.material(r) for r in ("dish", "strut", "lamp_red"))
    y0, y1 = POD_Y
    profile = [(y0, 0.0), (y0, 0.78), (y0 + 0.2, 0.86), (y1 - 0.9, 0.86), (y1 - 0.35, 0.68), (y1 - 0.08, 0.35), (y1, 0.0)]
    upright = np.array([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, -1.0, 0.0]])  # the turned shape's axis stood up
    dome = lathe(profile, 14, gray, creases=(1, 2, 3)).transformed(upright)
    out = [dome.translated((POD_X, 0.0, z)) for z in POD_Z]
    out += [beam((RAIL_X[0], 4.9, z), (RAIL_X[1], 4.9, z), (0.3, 0.3), dark) for z in POD_Z]
    x, y, z = RAIL_LAMP
    out += [lamp((x, y, z), red, 0.4), bar((x, y, z - 0.35), (x, y, z - 0.1), 0.2, dark, 8)]
    hub = np.array([POD_X, 1.95, -15.55])
    out += [dish(hub, (0.0, -1.0, -0.12), style), beam((POD_X, 2.5, RAIL_Z[0] - 0.4), (POD_X, 2.05, hub[2] + 0.1), (0.3, 0.3), dark)]
    return out


def under_box(style: Style) -> list[Mesh]:
    """The pale instrument block under the box, with its plates."""
    pale, plate, dark = (style.material(r) for r in ("dish", "mount_plate", "strut"))
    return [block((-1.25, 0.75, -7.3), (1.45, 2.3, -1.2), pale), block((-0.75, 0.3, -6.9), (0.45, 0.8, -4.4), plate), block((-0.95, 0.35, -3.9), (1.2, 0.8, -2.2), plate),
            block((-1.7, 1.35, -5.6), (1.9, 1.65, -3.2), dark), *(block((x - 0.12, 0.2, z - 0.5), (x + 0.12, 1.2, z + 0.5), dark) for x in (-1.3, 1.5) for z in (-6.2, -2.2))]


def canister(style: Style) -> list[Mesh]:
    """The green canister with its white cap that hangs from the starboard rails by the after frames."""
    green, white, dark = (style.material(r) for r in ("canister", "pale", "strut"))
    foot, top = np.array([7.85, 1.2, 3.2]), np.array([7.85, 2.7, 1.9])
    way = (top - foot) / np.linalg.norm(top - foot)
    can = lathe([(0.0, 0.0), (0.0, 0.52), (0.12, 0.62), (1.98, 0.62), (1.98, 0.5), (2.35, 0.42), (2.5, 0.2), (2.5, 0.0)], 14,
                [green, green, green, white, white, white, white], creases=(2, 3, 4)).transformed(basis_from_z(way), foot)  # fmt: skip
    return [can, beam(tuple(top + 0.2 * way), (POD_X, RAIL_Y[1], 1.3), (0.2, 0.2), dark), beam((RAIL_X[0], RAIL_Y[1], 1.3), (RAIL_X[1], RAIL_Y[1], 1.3), (0.26, 0.26), dark)]


def rack_pieces(style: Style) -> list[Piece]:
    aft = np.array([[-5.7, 3.3, 11.0], [5.7, 6.0, 18.1]])
    x0, x1 = RAIL_X
    sides = [box_of(np.array([[x0 - 0.17, lo, z0], [x1 + 0.17, hi, z1]]), name) for name, lo, hi, z0, z1 in
             (("bars", 4.0, 6.0, -13.7, 24.6), ("fore", 2.3, 6.0, -14.6, -13.0), ("aft", 2.1, 6.0, 24.0, 25.74))]
    sides += [box_of(np.array([[POD_X - 0.86, POD_Y[0], z - 0.86], [POD_X + 0.86, POD_Y[1], z + 0.86]]), f"pod{k}") for k, z in enumerate(POD_Z)]
    sides += [box_of(np.array([[POD_X - 2.05, 1.0, -17.6], [POD_X + 2.05, 2.1, -13.5]]), "dish"),
              box_of(np.array([[POD_X - 2.6, 0.95, 17.3], [POD_X + 2.6, 4.0, 18.9]]), "paddles")]
    ends = [box_of(np.array([[5.6, 4.35, z0 - 0.17], [13.0, 6.35, z1 + 0.17]]), f"arms{k}") for k, (z0, z1) in enumerate((FRAME_Z[:2], FRAME_Z[2:]))]
    ends += [box_of(np.array([[12.0, 4.35, z0 - 0.17], [14.6, 8.25, z1 + 0.17]]), f"end{k}") for k, (z0, z1) in enumerate((FRAME_Z[:2], FRAME_Z[2:]))]
    return [
        piece("box", "rack", [model_mesh("rack", style), *under_box(style)], 38_000.0, LONE,
              solid=loft_solid(2, [at_z(np.array([[5.5, y], [5.5, 5.8], [-5.5, 5.8], [-5.5, y]]), z) for z, y in ((-12.2, 2.3), (10.5, 2.3), (17.9, 3.6))]),
              collision=[box_of(np.array([[-5.73, 2.06, -12.46], [5.73, 6.03, 11.0]]), "case"), box_of(aft, "after"),
                         box_of(np.array([[-1.75, 0.25, -7.3], [1.95, 2.1, -1.2]]), "instruments")]),
        piece("frames_r", "rack", frame_meshes(style), 2_500.0, RIGHT, fine=0.5, collision=ends),
        piece("rails_r", "rack", [*rail_meshes(style), *pod_meshes(style)], 3_500.0, RIGHT, fine=0.5, collision=sides),
        piece("can_starboard", "rack", canister(style), 400.0, LONE, fine=0.5, collision=[box_of(np.array([[7.2, 0.9, 1.4], [8.5, 3.4, 3.7]]), "can"), box_of(np.array([[6.3, 3.4, 1.1], [9.0, 4.4, 1.6]]), "hanger")]),
    ]  # fmt: skip


# --- what pulls in for a bay -------------------------------------------------------------------------------------------------------------------------
def pole_pieces(style: Style) -> list[Piece]:
    """The four poles under the domed mounts, each as an upper section and a thinner one with its lamp."""
    gray, dark, amber = (style.material(r) for r in ("dish", "strut", "lamp_amber"))
    top, joint, end = POLE_Y
    spots = [(side * POD_X, z) for z in POD_Z for side in (1.0, -1.0)]
    upper, tips, high, low = [], [], [], []
    for k, (x, z) in enumerate(spots):
        upper += [bar((x, top, z), (x, joint, z), POLE_R + 0.05, gray, 8)]
        tips += [bar((x, joint + 0.1, z), (x, end, z), POLE_R - 0.04, gray, 6), bar((x, end + 0.32, z), (x, end + 0.12, z), 0.2, dark, 8), lamp((x, end, z), amber)]
        high.append(box_of(np.array([[x - 0.2, joint, z - 0.2], [x + 0.2, top, z + 0.2]]), f"rod{k}"))
        low.append(box_of(np.array([[x - 0.24, end - 0.24, z - 0.24], [x + 0.24, joint, z + 0.24]]), f"rod{k}"))
    return [piece("poles", "poles", upper, 400.0, LONE, fine=0.4, collision=high, anchors={"joint": Anchor((0.0, top, 0.5 * sum(POD_Z)))}),
            piece("pole_tips", "pole_tips", tips, 300.0, LONE, fine=0.4, collision=low, anchors={"joint": Anchor((0.0, joint, 0.5 * sum(POD_Z)))})]


def wire_pieces(style: Style) -> list[Piece]:
    """The wires under the instrument block, three with lamps: the long ones in two lengths."""
    pale, dark, amber = (style.material(r) for r in ("pale", "strut", "lamp_amber"))
    upper, tips = [], []
    for x, z, end, lit in WIRES:
        long = end < WIRE_JOINT - 1.0
        upper.append(bar((x, WIRE_TOP, z), (x, WIRE_JOINT if long else end, z), WIRE_R, pale, 5))
        last = tips if long else upper
        if long:
            tips.append(bar((x, WIRE_JOINT + 0.1, z), (x, end, z), WIRE_R - 0.02, pale, 5))
        if lit:
            last += [lamp((x, end, z), amber, 0.32), bar((x, end + 0.3, z), (x, end + 0.12, z), 0.15, dark, 6)]
    return [piece("wires", "wires", upper, 60.0, LONE, fine=0.3, collision=[box_of(np.array([[-1.1, WIRE_JOINT, -7.0], [1.3, WIRE_TOP, -1.5]]), "bundle")],
                  anchors={"joint": Anchor((0.0, WIRE_TOP, -4.2))}),
            piece("wire_tips", "wire_tips", tips, 60.0, LONE, fine=0.3, collision=[box_of(np.array([[-0.4, -5.6, -7.0], [1.0, WIRE_JOINT, -1.4]]), "bundle")],
                  anchors={"joint": Anchor((0.0, WIRE_JOINT, -4.2))})]  # fmt: skip


def assemble(style: Style) -> list[Piece]:
    """Every piece in the authored frame, poles and wires out as in flight; what moves comes last, as the folded far mesh needs it. The
    masses above are the built craft's: they grow here by what the builder's scaling takes off."""
    pieces = [*hull_pieces(style), *drum_pieces(style), *rack_pieces(style), *pole_pieces(style), *wire_pieces(style)]
    return [replace(p, part=replace(p.part, mass_kg=p.part.mass_kg / SCALE**3)) for p in pieces]
