"""Parts of the Minbari Flyer, 40 m long and 18.5 m across (M10-T58, rebuilt in T97; docs/design-references.md, "Minbari Flyer";
docs/assets-civilian.md, "Minbari Flyer: the rebuild").

Every part is a loft measured off the reference's own shells (``tools/refview/minbari_flyer_measure.py`` writes
``minbari_flyer_data.json``), as the Sky Serpent's are: the round fuselage with its nose cap, the cockpit's tinted glass, inside twelve petals; each side an inner
hull running from the gun's mouth to the tail fork and an outer hull sweeping in from the bow blade, a thin web between them; the
tall bow blade with a thruster pod above and below its middle; a waist pod above and below the middle plane and an inner fin; the crossbar and the spindle at each
of its tips, two bulb-tipped rods running forward from it. The small fittings are boxes and bars over their measured extents.

The table samples every shell evenly, so the mesh is built from a lean subset of it (T94, ``sky_serpent.lean``), while the burial
volumes, the collision boxes and the masses keep the full table.

The game's own additions (Q91, Q97) are cut into the measured fronts: a gun's bore in each inner hull, a thruster's hole in each
thruster pod, and a larger rounded rectangle in each outer hull, where the vectoring thruster sits. A docking lock stands on the fuselage's back.

Frame (authored, metres): x to starboard, y up, z aft from the nose tip (z = 0), x and y centred on the reference
model's box. Right pieces are mirrored by the pipeline.
"""

from __future__ import annotations

import json
from collections.abc import Callable, Sequence
from functools import cache
from pathlib import Path

import numpy as np

from ..core.civilian import RIGHT, Piece
from ..core.geometry import Material, Mesh
from ..core.portable_math import hypot
from ..styles import Style
from . import Anchor, Collision, dock_lock
from .ea_shuttle import Z_AXIS, loft_solid, piece
from .frazi import fitted_box, outward
from .narn import LoftSolid
from .solids import Solid
from .sky_serpent import Hidden, fittings, gun_mouth, lean, loft_rings, ring_boxes
from .starfury import section_loft

LENGTH_M = 40.0
DATA = Path(__file__).with_name("minbari_flyer_data.json")
HULL_MASS_KG = 72_900.0  # shared out by each shell's measured skin
PETALS = 12
LOCK = "lock"  # the docking lock's piece
CANOPY = "canopy"  # the nose cap's piece: the cockpit window
GLOW_FROM_Z = 37.0  # the spindles' tails glow: the Flyer's drive
EYE = (0.0, 0.0, 3.38)  # in the cabin, the round window ahead of it just behind the glass cap
LEAN_TOL_M = 0.01
RODS = ("rod_up", "rod_down", "bulb_up", "bulb_down")  # each spindle's two forward rods and the bulbs at their tips
# Looser on the petals, which repeat twelve times; tighter where a section is small against the pixel it is scored at.
LEAN_TOLS = {"petal": 0.015, "fin": 0.006, "web": 0.012, "spindle": 0.008, "crossbar": 0.005, **dict.fromkeys(RODS, 0.004)}
LEAN_BURIED_M = 0.03  # the lean mesh may leave the table only this deep inside another shell, so no seam opens at a junction
# The game's holes (Q91, Q97): the mouth's z, its half width and half height, how deep.
GUN_MOUTH = (3.8, 0.45, 0.6, 0.9)
VECTOR_MOUTH = (2.0, 0.27, 0.75, 0.5)
VECTOR_POWER = 0.4  # below one squares an ellipse's corners off: a rectangle with rounded corners
THRUSTER_HOLE_R, THRUSTER_HOLE_DEPTH = 0.34, 0.9
HOLE_SIDES = 16
# The shells that bury each other; the ones off the centre line answer for their port twins too.
SHELLS = ("fuselage", "cap", "outer", "inner", "web", "blade", "thruster", "waist", "fin", "spindle", "crossbar")
WEB_BOX_RUN = 10  # stations of the web to a hit volume
ON_CENTRE = ("fuselage", "cap", "petal")  # the shells measured astride the centre plane
PAIRED_Y = ("thruster", "waist")  # measured above the middle plane, with a twin below it
# Where each long shell's collision boxes are cut (z): a curving hull needs several to stay close.
BOX_CUTS = {"fuselage": (7.0, 15.0, 24.0), "inner": (12.0, 21.0, 30.0), "outer": (8.0, 15.0, 22.0), "blade": (4.5, 8.0), "spindle": (35.0,),
            "fin": (27.0,), "waist": (), "thruster": ()}  # fmt: skip


@cache
def measured() -> dict:
    """The measured lofts and fittings."""
    return json.loads(DATA.read_text(encoding="utf-8"))


def _mirror_x(ring: np.ndarray) -> np.ndarray:
    return ring * np.array([-1.0, 1.0, 1.0])


def _twins(name: str, n: int) -> np.ndarray:
    """Each ring point's mirror twin on a shell that straddles the centre plane: a round shell's angles run from starboard, a
    half-breadth one's up the right edge and down the left."""
    return (n // 2 - np.arange(n)) % n if measured()["lofts"][name]["kind"] == "polar" else n - 1 - np.arange(n)


@cache
def _table(name: str) -> tuple[int, tuple[np.ndarray, ...]]:
    loft = measured()["lofts"][name]
    axis, rings = loft_rings(loft)
    for ring, end in ((rings[0], loft["span"][0]), (rings[-1], loft["span"][1])):  # the end stations, read a hair inside, back at the ends
        ring[:, axis] = end
    if name in ON_CENTRE:  # the two sides averaged, so the hull is exactly symmetric
        rings = [0.5 * (r + _mirror_x(r[_twins(name, len(r))])) for r in rings]
    elif name == "crossbar":  # the starboard half and its mirror
        half = [r for r in rings if r[0, 0] > 0.0]
        rings = [*(_mirror_x(r) for r in half[::-1]), *half]
    return axis, tuple(rings)


def rings_of(name: str) -> list[np.ndarray]:
    """A measured shell's full rings in the authored frame, one a station."""
    return list(_table(name)[1])


def flipped_y(rings: Sequence[np.ndarray]) -> list[np.ndarray]:
    """The same shell below the middle plane (the lower thruster pod)."""
    return [r * np.array([1.0, -1.0, 1.0]) for r in rings]


def turned(rings: Sequence[np.ndarray], deg: float) -> list[np.ndarray]:
    """The same shell turned about the fuselage's axis (one petal of the twelve)."""
    a = np.radians(deg)
    rot = np.array([[np.cos(a), -np.sin(a), 0.0], [np.sin(a), np.cos(a), 0.0], [0.0, 0.0, 1.0]])
    return [r @ rot.T for r in rings]


def _centre(ring: np.ndarray) -> tuple[float, float]:
    """The middle of a ring's box, across the loft."""
    return float(0.5 * (ring[:, 0].min() + ring[:, 0].max())), float(0.5 * (ring[:, 1].min() + ring[:, 1].max()))


def ring_at(rings: Sequence[np.ndarray], z: float) -> np.ndarray:
    """A z loft's ring at ``z``, between its stations."""
    zs = np.array([float(r[0, 2]) for r in rings])
    k = int(np.clip(np.searchsorted(zs, z), 1, len(zs) - 1))
    f = float(np.clip((z - zs[k - 1]) / (zs[k] - zs[k - 1]), 0.0, 1.0))
    return (1.0 - f) * rings[k - 1] + f * rings[k]


# Where the game's fittings sit, read off the table once.
GUN_AT = _centre(ring_at(rings_of("inner"), GUN_MOUTH[0]))  # each gun's axis (x, y)
VECTOR_AT = _centre(ring_at(rings_of("outer"), VECTOR_MOUTH[0]))  # each vectoring thruster's axis
THRUSTER_Z = float(rings_of("thruster")[0][0, 2])  # the thruster pods' blunt fronts
THRUSTER_AT = _centre(rings_of("thruster")[0])  # the upper pod's axis; the lower one mirrors it
BLADE_NOSE = (*_centre(rings_of("blade")[0]), float(rings_of("blade")[0][0, 2]))  # x, y, z of a blade's leading point
CROSSBAR_Y = (float(rings_of("crossbar")[0][:, 1].min()), float(rings_of("crossbar")[0][:, 1].max()))  # its under and upper face
_MID_BAR = rings_of("crossbar")[len(rings_of("crossbar")) // 2]
CROSSBAR_Z = (float(_MID_BAR[:, 2].min()), float(_MID_BAR[:, 2].max()))  # its edges at the fuselage, where its chord is shortest
WAIST_AT = _centre(ring_at(rings_of("waist"), 26.5))  # the upper waist pod's axis; the lower one mirrors it
CROWN_Y = max(float(r[:, 1].max()) for r in rings_of("fuselage"))
LOCK_AT = (0.0, CROWN_Y + 0.06, 9.2)  # the middle of the docking lock's face, on the widest, level part of the fuselage's back
LOCK_HATCH_M, LOCK_SUNK_M = 0.035, 0.5  # how far inside the ring its hatch lies, and how far down the ring's foot goes
SPINDLE_X = _centre(ring_at(rings_of("spindle"), 33.0))[0]


def mouth_reach(half_w: float, half_h: float, power: float = 1.0) -> Callable[[np.ndarray], np.ndarray]:
    """A mouth's radius at each angle: an ellipse, or with ``power`` below one a rectangle with rounded corners."""
    n = 2.0 / power
    return lambda psi: (np.abs(np.cos(psi) / half_w) ** n + np.abs(np.sin(psi) / half_h) ** n) ** (-1.0 / n)


def in_holes(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """One inside a forward hole (the guns', the thruster pods', the vectoring thrusters'), zero elsewhere: what stays dark."""
    p = np.asarray(points, dtype=float)
    x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]
    edge = 0.02

    def within(at: tuple[float, float], dy: np.ndarray, mouth_z: float, depth: float, reach: Callable[[np.ndarray], np.ndarray]) -> np.ndarray:
        dx = x - at[0]
        return (hypot(dx, dy) <= reach(np.arctan2(dy, dx)) + edge) & (z >= mouth_z - edge) & (z <= mouth_z + depth + edge)

    gun = within(GUN_AT, y - GUN_AT[1], GUN_MOUTH[0], GUN_MOUTH[3], mouth_reach(*GUN_MOUTH[1:3]))
    vector = within(VECTOR_AT, y - VECTOR_AT[1], VECTOR_MOUTH[0], VECTOR_MOUTH[3], mouth_reach(*VECTOR_MOUTH[1:3], VECTOR_POWER))
    thruster = within(THRUSTER_AT, np.abs(y) - THRUSTER_AT[1], THRUSTER_Z, THRUSTER_HOLE_DEPTH, lambda psi: np.full(len(psi), THRUSTER_HOLE_R))
    return (gun | vector | thruster).astype(float)


# --- what buries what ----------------------------------------------------------------------------------------------------------
@cache
def _solids() -> dict[str, tuple[LoftSolid, np.ndarray, np.ndarray]]:
    """Each shell's burial test from its full table, with its box for a quick reject. It takes the sections as convex, so in a
    hollow (a blade's flank) it calls a point outside: it errs towards keeping what shows."""
    out = {}
    for name in SHELLS:
        axis, rings = _table(name)
        others = [i for i in range(3) if i != axis]
        solid = LoftSolid(axis, tuple(float(r[0, axis]) for r in rings), tuple(r[:, others] for r in rings))
        flat = np.concatenate(rings)
        out[name] = (solid, flat.min(axis=0), flat.max(axis=0))
    return out


def buried(skip: str, margin: float) -> Hidden:
    """What the shells other than ``skip`` bury deeper than ``margin`` (either side of the craft, above or below for a thruster pod)."""

    def hidden(points: np.ndarray) -> np.ndarray:
        p = np.array(points, dtype=float).reshape(-1, 3)
        p[:, 0] = np.abs(p[:, 0])
        out = np.zeros(len(p), dtype=bool)
        for name, (solid, lo, hi) in _solids().items():
            if name == skip:
                continue
            q = np.abs(p) * np.array([1.0, 1.0, 0.0]) + p * np.array([0.0, 0.0, 1.0]) if name in PAIRED_Y else p
            near = np.all((q > lo) & (q < hi), axis=1)
            if near.any():
                out[near] |= solid.contains(q[near], margin)
        return out

    return hidden


def lean_rings(name: str, full: bool = False) -> list[np.ndarray]:
    """A shell's rings thinned to what the rest cannot stand in for (T94); ``full``: the whole table."""
    axis, rings = _table(name)
    if full:
        return list(rings)
    if name == "crossbar":  # one half thinned and mirrored, so the two sides keep the same stations
        half = lean([r for r in rings if r[0, 0] > 0.0], axis, buried(name, LEAN_BURIED_M), LEAN_TOLS.get(name, LEAN_TOL_M))
        return [*(_mirror_x(r) for r in half[::-1]), *half]
    thin = lean(rings, axis, buried(name, LEAN_BURIED_M), LEAN_TOLS.get(name, LEAN_TOL_M))
    if name not in ON_CENTRE:
        return thin
    # A shell on the centre plane keeps each kept point's mirror twin too, so thinning never leaves it lopsided.
    kept = {float(r[0, axis]) for r in thin}
    stations = [r for r in rings if float(r[0, axis]) in kept]
    twin = _twins(name, len(rings[0]))
    cols = {j for j in range(len(rings[0])) if (stations[0][j] == thin[0]).all(axis=1).any()}
    cols = sorted(cols | {int(twin[j]) for j in cols})
    return [r[cols] for r in stations]


# --- lofts ---------------------------------------------------------------------------------------------------------------------
def closed_loft(rings: Sequence[np.ndarray], material: Material, front: bool = True, back: bool = True) -> Mesh:
    """A smooth loft through the rings, faces outward; ``front`` or ``back`` false leaves that end open, for a mouth or the
    glowing tail to close."""
    n = len(rings[0])
    mesh = outward(section_loft(list(rings), [material] * n, material, creases=[]))
    tube = 2 * n * (len(rings) - 1)  # section_loft's faces: the tube's, then the front cap's n, then the back cap's
    index = np.arange(mesh.face_count)
    keep = index < tube
    if front:
        keep |= (index >= tube) & (index < tube + n)
    if back:
        keep |= index >= tube + n
    return mesh if keep.all() else mesh.face_subset(keep)


def mouthed(rings: Sequence[np.ndarray], mouth_z: float, at: tuple[float, float], reach: Callable[[np.ndarray], np.ndarray], depth: float,
            hull: Material, dark: Material) -> Mesh:
    """A z loft from ``mouth_z`` aft, its front a face round a dark hole ``depth`` deep on the axis ``at``."""
    zs = np.array([float(r[0, 2]) for r in rings])
    start = ring_at(rings, mouth_z) if mouth_z > zs[0] else rings[0]
    rest = [r for r, z in zip(rings, zs, strict=True) if z > mouth_z + 1e-6]
    return Mesh.concatenate([closed_loft([start, *rest], hull, front=False), gun_mouth(start, at, 0.0, depth, hull, dark, dark, HOLE_SIDES, reach)])


def skin_area(rings: Sequence[np.ndarray], axis: int) -> float:
    """A lofted shell's skin (m2), from its full rings: what its share of the mass goes by."""
    girth = np.array([np.linalg.norm(np.roll(r, -1, axis=0) - r, axis=1).sum() for r in rings])
    t = np.array([float(r[0, axis]) for r in rings])
    return float((0.5 * (girth[1:] + girth[:-1]) * np.diff(t)).sum())


@cache
def masses() -> dict[str, float]:
    """Each piece's mass (kg; a side piece's is one side's), the hull's shared out by measured skin."""
    area = {name: skin_area(_table(name)[1], _table(name)[0]) for name in measured()["lofts"]}
    share = {"body": area["fuselage"] + PETALS * area["petal"], "canopy": area["cap"], "pod_r": area["inner"], "lobe_r": area["outer"], "web_r": area["web"],
             "blade_r": area["blade"] + 2.0 * area["thruster"], "waist_r": 2.0 * area["waist"], "fin_r": area["fin"], "crossbar": area["crossbar"],
             "spindle_r": area["spindle"] + sum(area[name] for name in RODS)}  # fmt: skip
    total = sum(a * (2.0 if name.endswith("_r") else 1.0) for name, a in share.items())
    return {name: round(HULL_MASS_KG * a / total, 1) for name, a in share.items()}


def _boxes(name: str, label: str, rings: Sequence[np.ndarray] | None = None) -> list[Collision]:
    """A z shell's hit volumes round runs of its full table."""
    return ring_boxes(rings_of(name) if rings is None else rings, BOX_CUTS.get(name, ()), label)


def _pieces_near(x_lo: float, x_hi: float) -> list[list[float]]:
    """The measured small fittings whose middle lies between two x."""
    return [b for b in measured()["pieces"] if x_lo <= 0.5 * (b[0] + b[3]) < x_hi]


# --- the pieces ----------------------------------------------------------------------------------------------------------------
def lock_pieces(style: Style) -> list[Piece]:
    """The docking lock on the fuselage's crown: a low lobed ring round a shut hatch with a dark groove at its edge, its foot sunk in the skin. A piece of its own, so
    the hull's pattern stops at it."""
    r = dock_lock.RADIUS_M
    ring = ((0.88, -LOCK_HATCH_M), (0.93, 0.0), (r - 0.05, 0.0), (r, -0.04), (r + 0.04, -LOCK_SUNK_M))
    meshes = [dock_lock.ring_mesh(ring, LOCK_AT, style.material("hull_panel")),
              dock_lock.ring_mesh(((0.8, -LOCK_HATCH_M), (0.88, -LOCK_HATCH_M)), LOCK_AT, style.material("hull_dark")),
              dock_lock.ring_mesh(((0.0, -LOCK_HATCH_M), (0.8, -LOCK_HATCH_M)), LOCK_AT, style.material("stripe"))]
    return [piece(LOCK, "body", meshes, 0.0, fine=0.6, anchors={"lock": Anchor(LOCK_AT, (0.0, 1.0, 0.0))})]


def body_pieces(style: Style, full: bool = False) -> list[Piece]:
    """The fuselage, its nose a cap inside a ring of twelve petals. The cap is the cockpit's window: a part of its own, so the
    body's paint stops at the glass."""
    hull, glass = style.material("hull"), style.material("canopy_glass")
    fuselage = rings_of("fuselage")
    petal = lean_rings("petal", full)
    # The measured petal stands on top; the ring is its turns down the starboard side, their mirrors, and the one underneath.
    side = [turned(petal, -360.0 * k / PETALS) for k in range(1, PETALS // 2)]
    ring = [petal, flipped_y(petal), *side, *([_mirror_x(r) for r in rings] for rings in side)]
    meshes = [closed_loft(lean_rings("fuselage", full), hull), *(closed_loft(rings, hull) for rings in ring)]
    widest = max(fuselage, key=lambda r: float(r[:, 1].max()))
    nose_z = float(rings_of("cap")[0][0, 2])
    reach = max(float(np.abs(r[:, :2]).max()) for r in rings_of("petal"))
    boxes = [*_boxes("fuselage", "body"),
             fitted_box(np.array([[-reach, -reach, rings_of("petal")[0][0, 2]], [reach, reach, rings_of("petal")[-1][0, 2]]]), "petals")]
    return [piece("body", "body", meshes, masses()["body"], solid=loft_solid(2, fuselage), collision=boxes,
                  anchors={"nose": Anchor((0.0, 0.0, nose_z), (0.0, 0.0, -1.0)), "eye": Anchor(EYE, (0.0, 0.0, -1.0)),
                           "top": Anchor((0.0, float(widest[:, 1].max()), float(widest[0, 2])), (0.0, 1.0, 0.0))}),
            piece(CANOPY, "body", closed_loft(lean_rings("cap", full), glass), masses()[CANOPY], solid=loft_solid(2, rings_of("cap")),
                  collision=[fitted_box(np.concatenate(rings_of("cap")), "cap")])]


def hull_pieces(style: Style, full: bool = False) -> list[Piece]:
    """Each side's two long hulls and the web between them: the inner one opens forward in the gun's bore, the outer one in the
    vectoring thruster's rounded rectangle."""
    hull, panel, dark = style.material("hull"), style.material("hull_panel"), style.material("interior")
    gz, gw, gh, gd = GUN_MOUTH
    vz, vw, vh, vd = VECTOR_MOUTH
    inner = mouthed(lean_rings("inner", full), gz, GUN_AT, mouth_reach(gw, gh), gd, hull, dark)
    outer = mouthed(lean_rings("outer", full), vz, VECTOR_AT, mouth_reach(vw, vh, VECTOR_POWER), vd, hull, dark)
    web = [closed_loft(lean_rings("web", full), panel), fittings(panel, _pieces_near(0.0, 7.0), "web_fittings").mesh]
    sheet = rings_of("web")  # lofted across, so its hit volumes are runs of x
    web_boxes = [fitted_box(np.concatenate(sheet[a : a + WEB_BOX_RUN + 1]), f"web_{k}") for k, a in enumerate(range(0, len(sheet) - 1, WEB_BOX_RUN))]
    return [
        piece("pod_r", "body", inner, masses()["pod_r"], RIGHT, solid=loft_solid(2, rings_of("inner")), fine=0.7, collision=_boxes("inner", "pod"),
              anchors={"gun": Anchor((*GUN_AT, gz), (0.0, 0.0, -1.0))}),
        piece("lobe_r", "bow", outer, masses()["lobe_r"], RIGHT, solid=loft_solid(2, rings_of("outer")), fine=0.7, collision=_boxes("outer", "lobe"),
              anchors={"inner": Anchor((*VECTOR_AT, vz - 0.3), (0.0, 0.0, -1.0))}),  # ahead of the mouth: a swung plume clears its rim
        piece("web_r", "bow", web, masses()["web_r"], RIGHT, solid=loft_solid(0, sheet), fine=0.6, collision=web_boxes),
    ]  # fmt: skip


def bow_pieces(style: Style, full: bool = False) -> list[Piece]:
    """Each bow blade with its two thruster pods, each open forward in a dark hole."""
    hull, dark = style.material("hull"), style.material("interior")
    pod = lean_rings("thruster", full)
    hole = lambda psi: np.full(len(psi), THRUSTER_HOLE_R)  # noqa: E731
    x, y = THRUSTER_AT
    pods = [mouthed(rings, THRUSTER_Z, (x, sy * y), hole, THRUSTER_HOLE_DEPTH, hull, dark) for rings, sy in ((pod, 1.0), (flipped_y(pod), -1.0))]
    boxes = [*_boxes("blade", "blade"), *_boxes("thruster", "thruster_up"), *_boxes("thruster", "thruster_down", flipped_y(rings_of("thruster")))]
    return [piece("blade_r", "bow", [closed_loft(lean_rings("blade", full), hull), *pods], masses()["blade_r"], RIGHT,
                  solid=loft_solid(2, rings_of("blade")), fine=0.6, collision=boxes)]


def waist_pieces(style: Style, full: bool = False) -> list[Piece]:
    """Each flank aft: the two waist pods, one above and one below the middle plane, and the inner fin outboard of them."""
    hull = style.material("hull")
    pod, table = lean_rings("waist", full), rings_of("waist")
    upper = LoftSolid(2, tuple(float(r[0, 2]) for r in table), tuple(r[:, :2] for r in table))
    flat = np.concatenate(table)
    either = Solid(lambda p, margin: upper.contains(np.abs(p) * np.array([0.0, 1.0, 0.0]) + p * np.array([1.0, 0.0, 1.0]), margin),
                   (flat.min(axis=0) * np.array([1.0, 0.0, 1.0]) - np.array([0.0, float(flat[:, 1].max()), 0.0]), flat.max(axis=0)))
    return [
        piece("waist_r", "tail", [closed_loft(pod, hull), closed_loft(flipped_y(pod), hull)], masses()["waist_r"], RIGHT, solid=either, fine=0.7,
              collision=[*_boxes("waist", "waist_up"), *_boxes("waist", "waist_down", flipped_y(table))]),
        piece("fin_r", "tail", closed_loft(lean_rings("fin", full), hull), masses()["fin_r"], RIGHT, solid=loft_solid(2, rings_of("fin")), fine=0.6,
              collision=_boxes("fin", "fin")),
    ]  # fmt: skip


def crossbar_pieces(style: Style, full: bool = False) -> list[Piece]:
    """The crossbar across the stern and the spindle at each of its tips, its tail glowing, its two rods running forward to
    their bulbs."""
    hull, panel, throat = (style.material(r) for r in ("hull", "hull_panel", "nozzle_throat"))
    bar = rings_of("crossbar")
    spindle = lean_rings("spindle", full)
    split = ring_at(spindle, GLOW_FROM_Z)
    # The fore loft ends open at the glowing tail's first ring, which closes it.
    fore = closed_loft([*(r for r in spindle if r[0, 2] < GLOW_FROM_Z - 1e-6), split], hull, back=False)
    tail = closed_loft([split, *(r for r in spindle if r[0, 2] > GLOW_FROM_Z + 1e-6)], throat, front=False)
    strut = _pieces_near(7.0, 99.0)
    rods = [closed_loft(lean_rings(name, full), hull) for name in RODS]
    widest = max(rings_of("spindle"), key=lambda r: float(r[:, 0].max()))
    tip = widest[int(np.argmax(widest[:, 0]))]
    anchors = {"main": Anchor((SPINDLE_X, 0.0, LENGTH_M), Z_AXIS), "centre": Anchor((SPINDLE_X, 0.0, 33.0)),
               "tip": Anchor((float(tip[0]), 0.0, float(tip[2])), (1.0, 0.0, 0.0))}
    rod_box = fitted_box(np.concatenate([r for name in RODS for r in rings_of(name)]), "rods")
    return [
        piece("crossbar", "crossbar", closed_loft(lean_rings("crossbar", full), panel), masses()["crossbar"], solid=loft_solid(0, bar), fine=0.6,
              collision=[fitted_box(np.concatenate(bar), "crossbar")]),
        piece("spindle_r", "spindle_r", [fore, tail, fittings(hull, strut, "strut").mesh, *rods], masses()["spindle_r"], RIGHT,
              solid=loft_solid(2, rings_of("spindle")), fine=0.6, anchors=anchors, collision=[*_boxes("spindle", "spindle"), rod_box]),
    ]  # fmt: skip


def assemble(style: Style, full: bool = False) -> list[Piece]:
    """Every piece of the Flyer in the authored frame (centre pieces and the starboard of each pair); ``full``: lofted through
    the whole table, the skin the thinned build is checked against."""
    return [*body_pieces(style, full), *lock_pieces(style), *hull_pieces(style, full), *bow_pieces(style, full), *waist_pieces(style, full), *crossbar_pieces(style, full)]
