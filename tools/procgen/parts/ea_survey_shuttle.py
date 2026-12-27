"""Parts of the survey shuttle, 47.5 m long: an original design of this project, built in code with no reference model.

A low six-sided hull with a glazed brow, a sensor keel under its fore body and two engine nacelles beside its stern. Its survey gear is
three chunks that fold for a bay (``data/ships/wing_folds.json``): a boom on each flank ending in a flat antenna panel, swung aft along
the hull, and a ladder mast on the roof, laid down aft.

Frame (authored, metres): x to starboard, y up, z aft from the nose's tip (z = 0).
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.civilian import RIGHT, Piece
from ..core.geometry import Mesh, lathe
from ..styles import Style
from . import Anchor, Collision
from .ea_shuttle import block, box_of, face_slabs, faceted, loft_solid, piece
from .round_shapes import at_z, bar, ellipsoid

LENGTH_M = 47.5
X_AXIS, Y_AXIS, Z_AXIS = (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)

# The hull's hexagons: z, then the waist's half width and height, the flats' half width, the roof and the keel.
RINGS = (
    (0.0, (1.7, -0.5, 1.0, 0.3, -1.2)), (3.2, (3.7, -0.3, 2.1, 1.3, -1.9)), (8.6, (5.8, 0.0, 3.1, 3.3, -2.5)), (14.0, (7.0, 0.2, 4.0, 3.7, -2.8)),
    (30.0, (7.0, 0.2, 4.0, 3.7, -2.8)), (38.0, (5.4, 0.3, 3.3, 3.3, -2.3)), (43.0, (4.4, 0.4, 2.7, 2.7, -1.7)),
)  # fmt: skip
CUTS = (14.0, 30.0)  # between the bow, middle and stern chunks, each on a ring
GLASS = (3.2, 8.6)  # the glazed brow: the roof and the two upper sides between these rings
EYE = (0.0, 1.75, 7.6)
AXIS_Y = 0.3  # the thrust line
NACELLE_X, NACELLE_R, NACELLE_Z, BELL_R = 6.3, 1.75, (31.5, 47.5), 1.35
RETRO = (2.4, -0.4, 1.3, 0.35)  # x (mirrored), y, z and radius of the braking ports beside the nose

BOOM_ROOT = (8.8, 0.2, 16.5)  # the starboard boom's hinge, outboard of the hull on its sponson
BOOM_M, PANEL_M = 14.0, 4.6  # the boom from its hinge, and the antenna panel at its end
PANEL_HALF, PANEL_THICK = 1.35, 0.3
MAST_ROOT = (0.0, 4.55, 19.5)  # the mast's hinge on the roof
MAST_M = 9.0
MAST_RUNGS = ((3.2, 1.5), (5.4, 1.1), (7.6, 0.7))  # the crossbars: how far up, half their length


def hexagon(shape: Sequence[float], z: float) -> np.ndarray:
    """A ring of the hull: starboard waist, roof, port waist, keel."""
    w, mid, flat, top, bottom = shape
    return at_z(np.array([[w, mid], [flat, top], [-flat, top], [-w, mid], [-flat, bottom], [flat, bottom]]), z)


def shape_at(z: float) -> np.ndarray:
    """The hull's hexagon numbers at any ``z``."""
    at = [ring[0] for ring in RINGS]
    return np.array([np.interp(z, at, [ring[1][k] for ring in RINGS]) for k in range(5)])


def rings_between(z0: float, z1: float) -> list[np.ndarray]:
    return [hexagon(shape, z) for z, shape in RINGS if z0 <= z <= z1]


def on_skin(z: float, way: Sequence[float], x: float = 0.0) -> np.ndarray:
    """The hull's skin at ``z``: its waist for a sideways ``way``, else its roof or keel at ``x``."""
    w, mid, _, top, bottom = shape_at(z)
    if way[0]:
        return np.array([np.sign(way[0]) * w, mid, z])
    return np.array([x, top if way[1] > 0.0 else bottom, z])


def hull_boxes(z0: float, z1: float) -> list[Collision]:
    """A stretch of the hull as hit volumes: per pair of rings a core and a slab under each slanted side."""
    out = []
    rings = [r for r in RINGS if z0 <= r[0] <= z1]
    for k, ((za, a), (zb, b)) in enumerate(zip(rings[:-1], rings[1:], strict=True)):
        flat, top, bottom = 0.5 * (a[2] + b[2]), 0.5 * (a[3] + b[3]), 0.5 * (a[4] + b[4])
        out.append(box_of(np.array([[-flat, bottom, za], [flat, top, zb]]), f"core{k}"))
        for slab in face_slabs([hexagon(a, za), hexagon(b, zb)], ("up_r", None, "up_l", "down_l", None, "down_r"), 1.2):
            out.append(Collision(slab.kind, slab.center, slab.basis, slab.size, name=f"{slab.name}{k}"))
    return out


def hull_pieces(style: Style) -> list[Piece]:
    hull, panel, dark, glass, frame, inside = (style.material(r) for r in ("hull", "hull_panel", "hull_dark", "canopy_glass", "canopy_frame", "interior"))
    end = RINGS[-1][0]
    bow, mid, stern = rings_between(0.0, CUTS[0]), rings_between(*CUTS), rings_between(CUTS[1], end)
    sides = [hull, hull, hull, panel, panel, panel]
    brow = [glass, glass, glass, panel, panel, panel]
    bow_paint = [brow if (za, zb) == GLASS else sides for (za, _), (zb, _) in zip(RINGS[:3], RINGS[1:4], strict=True)]
    a, b = (hexagon(shape, z) for z, shape in RINGS[1:3])
    ribs = [bar(a[k], b[k], 0.11, frame, 6) for k in range(4)]
    ribs += [bar(ring[k], ring[k + 1], 0.11, frame, 6) for ring in (a, b) for k in range(3)]
    keel_rings = [at_z(np.array([[w, -2.3], [w, -3.4], [0.45 * w, y], [-0.45 * w, y], [-w, -3.4], [-w, -2.3]]), z)
                  for z, w, y in ((8.8, 0.5, -3.5), (11.5, 1.7, -4.7), (22.0, 1.7, -4.7), (26.0, 0.6, -3.5))]  # fmt: skip
    vents = [block((-1.6, 3.2, z), (1.6, 3.95, z + 1.1), dark) for z in (32.4, 34.4)]
    return [
        piece("hull_bow", "bow", [faceted(bow, bow_paint, cap_start=dark, cap_end=inside), *ribs], 30_000.0, solid=loft_solid(2, bow),
              collision=hull_boxes(0.0, CUTS[0]), anchors={"eye": Anchor(EYE, (0.0, 0.0, -1.0))}),
        piece("hull_mid", "middle", faceted(mid, sides, cap_start=inside, cap_end=inside), 90_000.0, solid=loft_solid(2, mid), collision=hull_boxes(*CUTS)),
        piece("hull_stern", "stern", [faceted(stern, sides, cap_start=inside, cap_end=dark), *vents], 55_000.0, solid=loft_solid(2, stern),
              collision=hull_boxes(CUTS[1], end), anchors={"top": Anchor((0.0, 3.95, 34.95), Y_AXIS)}),
        piece("sensor_keel", "middle", faceted(keel_rings, [dark, panel, dark, panel, dark, dark], cap_start=dark, cap_end=dark), 9_000.0, fine=0.7,
              collision=[box_of(np.array([[-1.7, -4.7, 10.6], [1.7, -2.6, 23.4]]), "pod")]),
    ]  # fmt: skip


def fitting_pieces(style: Style) -> list[Piece]:
    """What stands on the hull: raised plates and grab rails on the upper flanks, frames round the middle, the roof's duct with its clamps, tanks
    and pipes under the stern, and the keel's row of round sensor windows."""
    panel, dark, glass, light = (style.material(r) for r in ("hull_panel", "hull_dark", "canopy_glass", "band_light"))
    w, mid, flat, top, bottom = RINGS[3][1]
    foot, crest = np.array([w, mid]), np.array([flat, top])
    along = (crest - foot) / np.linalg.norm(crest - foot)
    out = np.array([along[1], -along[0]])
    turn = np.column_stack([[*along, 0.0], [*out, 0.0], np.cross([*along, 0.0], [*out, 0.0])])
    if np.linalg.det(turn) < 0.0:
        turn[:, 2] *= -1.0
    flank: list[Mesh] = []
    for k, (z, wide) in enumerate(((17.2, 1.5), (20.6, 2.6), (24.0, 2.0), (26.6, 1.0))):
        at = foot + (0.42 + 0.12 * (k % 2)) * (crest - foot)
        flank.append(block((-1.0, -0.15, -0.5 * wide), (1.0, 0.12, 0.5 * wide), light if k == 1 else panel).transformed(turn, (*at, z)))
        flank += [bar((*(at + 1.35 * along + 0.18 * out), z - 0.4 * wide), (*(at + 1.35 * along + 0.18 * out), z + 0.4 * wide), 0.05, dark, 6)]
    outline = lambda grow, z: hexagon((w + grow, mid, flat + 0.6 * grow, top + grow, bottom - grow), z)  # noqa: E731
    frames = [faceted([outline(0.02, z), outline(0.12, z + 0.08), outline(0.12, z + 0.32), outline(0.02, z + 0.4)], dark) for z in (14.1, 22.2, 29.5)]
    duct = [block((-0.45, top - 0.1, 22.8), (0.45, top + 0.35, 31.2), panel)]
    duct += [block((-0.6, top - 0.1, z), (0.6, top + 0.5, z + 0.3), dark) for z in (23.4, 25.4, 27.4, 30.4)]
    tanks = [lathe([(31.6, 0.0), (31.9, 0.55), (32.6, 0.8), (38.4, 0.8), (39.1, 0.55), (39.4, 0.0)], 16, light).translated((side * 1.6, -2.6, 0.0))
             for side in (1.0, -1.0)]
    straps = [lathe([(z, 0.0), (z, 0.9), (z + 0.3, 0.9), (z + 0.3, 0.0)], 16, dark, creases=(1, 2)).translated((side * 1.6, -2.6, 0.0))
              for side in (1.0, -1.0) for z in (33.4, 37.2)]
    pipes = [bar((side * 0.35, -2.75, 28.6), (side * 0.35, -2.3, 41.0), 0.12, dark, 8) for side in (1.0, -1.0)]
    eyes = [ellipsoid((side * 1.72, -3.2, z), (0.14, 0.34, 0.34), glass, segments=12, rings=6) for side in (1.0, -1.0) for z in (13.0, 14.6, 16.2, 17.8, 19.4, 21.0)]
    return [
        piece("flank_fittings_r", "middle", flank, 1_500.0, RIGHT, fine=0.6,
              collision=[box_of(np.array([[4.2, 1.6, 16.4], [6.0, 3.4, 27.2]]), "plates")]),
        piece("fittings_mid", "middle", [*frames, *duct, *eyes], 4_000.0, fine=0.7, collision=[box_of(np.array([[-0.6, top - 0.1, 22.8], [0.6, top + 0.5, 31.2]]), "duct")]),
        piece("fittings_stern", "stern", [*tanks, *straps, *pipes], 5_000.0, fine=0.7,
              collision=[box_of(np.array([[-2.5, -3.5, 31.6], [2.5, -1.7, 39.4]]), "tanks")]),
    ]  # fmt: skip


def nacelle_piece(style: Style) -> Piece:
    """The starboard engine: a bevelled nacelle on a stub from the stern, its bell flush with the craft's after end."""
    hull, dark, nozzle, throat = (style.material(r) for r in ("hull", "hull_dark", "nozzle", "nozzle_throat"))
    z0, z1 = NACELLE_Z
    r = NACELLE_R
    profile = [(z0, 0.0), (z0, 0.8), (z0 + 1.8, r), (z1 - 5.0, r), (z1 - 5.0, r - 0.25), (z1 - 3.0, r - 0.25), (z1 - 2.2, 1.0), (z1, BELL_R), (z1 - 1.5, 0.8),
               (z1 - 1.5, 0.0)]
    body = lathe(profile, 20, [dark, dark, hull, dark, dark, dark, nozzle, nozzle, throat], creases=range(1, 9)).translated((NACELLE_X, AXIS_Y, 0.0))
    stub = block((3.6, AXIS_Y - 0.45, 33.5), (5.4, AXIS_Y + 0.45, 41.0), style.material("hull_panel"))
    return piece("engine_r", "stern", [body, stub], 24_000.0, RIGHT, fine=0.7,
                 collision=[box_of(np.array([[NACELLE_X - 1.55, AXIS_Y - 1.55, z0], [NACELLE_X + 1.55, AXIS_Y + 1.55, z1]]), "case")],
                 anchors={"main": Anchor((NACELLE_X, AXIS_Y, z1 - 1.5), Z_AXIS), "centre": Anchor((NACELLE_X, AXIS_Y, 0.5 * (z0 + z1)))})


def boom_pieces(style: Style) -> list[Piece]:
    """The starboard sponson, which stays, and the boom hinged on it: two spars with ties, and the antenna panel."""
    dark, panel, plate, trim = (style.material(r) for r in ("hull_dark", "hull_panel", "band_light", "stripe"))
    x, y, z = BOOM_ROOT
    tip, inner = x + BOOM_M, x + BOOM_M - PANEL_M
    sponson = [block((6.2, y - 0.7, z - 1.4), (x - 0.5, y + 0.7, z + 1.4), panel), block((x - 0.5, y - 0.9, z - 0.5), (x + 0.5, y - 0.35, z + 0.5), dark)]
    spars = [bar((x, y, z), (inner + 0.2, y, z + side * 0.6), 0.13, dark, 6) for side in (1.0, -1.0)]
    ties = [bar((x + d, y, z - 0.6 * d / 9.6), (x + d, y, z + 0.6 * d / 9.6), 0.08, dark, 6) for d in (3.0, 5.0, 7.0, 9.0)]
    face = block((inner, y - 0.5 * PANEL_THICK, z - PANEL_HALF), (tip, y + 0.5 * PANEL_THICK, z + PANEL_HALF), plate)
    rims = [block((at, y - 0.22, z - PANEL_HALF), (at + 0.25, y + 0.22, z + PANEL_HALF), trim) for at in (inner, tip - 0.25)]
    # The panel's cells, standing proud of both its faces.
    cell_x, cell_z = np.linspace(inner + 0.4, tip - 0.4, 7), np.linspace(z - PANEL_HALF + 0.1, z + PANEL_HALF - 0.1, 5)
    cells = [block((x0 + 0.05, y - 0.2, z0 + 0.05), (x1 - 0.05, y + 0.2, z1 - 0.05), dark) for x0, x1 in zip(cell_x[:-1], cell_x[1:], strict=True)
             for z0, z1 in zip(cell_z[:-1], cell_z[1:], strict=True)]
    return [
        piece("sponson_r", "middle", sponson, 3_000.0, RIGHT, collision=[box_of(np.array([[6.2, y - 0.9, z - 1.4], [x + 0.5, y + 0.7, z + 1.4]]), "mount")]),
        piece("boom_r", "boom_r", [*spars, *ties, face, *cells, *rims], 1_200.0, RIGHT, fine=0.4,
              collision=[box_of(np.array([[x, y - 0.2, z - 0.7], [inner, y + 0.2, z + 0.7]]), "spar"),
                         box_of(np.array([[inner, y - 0.22, z - PANEL_HALF], [tip, y + 0.22, z + PANEL_HALF]]), "panel")],
              anchors={"joint": Anchor(BOOM_ROOT), "tip": Anchor((tip, y, z), X_AXIS)}),
    ]  # fmt: skip


def mast_pieces(style: Style) -> list[Piece]:
    """The mast's foot, which stays, and the ladder mast hinged on it."""
    dark, light, trim = (style.material(r) for r in ("hull_dark", "band_light", "stripe"))
    x, y, z = MAST_ROOT
    foot = [block((side * 0.55 - 0.2, 3.6, z - 0.6), (side * 0.55 + 0.2, y + 0.3, z + 0.6), dark) for side in (1.0, -1.0)]
    parts: list[Mesh] = [bar((x, y, z), (x, y + 5.0, z), 0.2, light, 8), bar((x, y + 5.0, z), (x, y + MAST_M, z), 0.12, light, 8)]
    for up, half in MAST_RUNGS:
        parts.append(bar((-half, y + up, z), (half, y + up, z), 0.08, dark, 6))
        parts += [block((side * half - 0.12, y + up - 0.35, z - 0.12), (side * half + 0.12, y + up + 0.35, z + 0.12), trim) for side in (1.0, -1.0)]
    return [
        piece("mount_mast", "middle", foot, 800.0, collision=[box_of(np.array([[-0.75, 3.6, z - 0.6], [0.75, y + 0.3, z + 0.6]]), "foot")]),
        piece("mast", "mast", parts, 600.0, fine=0.4, collision=[box_of(np.array([[-1.6, y + 2.8, z - 0.2], [1.6, y + 8.0, z + 0.2]]), "rungs"),
                                                                 box_of(np.array([[-0.2, y, z - 0.2], [0.2, y + MAST_M, z + 0.2]]), "pole")],
              anchors={"joint": Anchor(MAST_ROOT), "tip": Anchor((x, y + MAST_M, z), Y_AXIS)}),
    ]  # fmt: skip


def assemble(style: Style) -> list[Piece]:
    """Every piece in the authored frame, the gear spread as in flight."""
    return [*hull_pieces(style), *fitting_pieces(style), nacelle_piece(style), *boom_pieces(style), *mast_pieces(style)]
