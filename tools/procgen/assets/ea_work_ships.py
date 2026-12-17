"""``ea_panama`` and ``ea_construction_tender``: the Earth Alliance's two working ships (M10-T51 and M10-T55;
docs/assets-civilian.md and docs/design-references.md, "EA Panama-class transport" and "EA construction tender").

Composition only: the pieces of ``parts/ea_panama.py`` (121.6 m long, Q66; measured off its reference in M10-T97, a lopsided
wedge-section cargo hull) and ``parts/ea_construction_tender.py`` (modelled at 50 m and built at 8 m, Q65; a hexagonal work body
with claws, a boom and two thruster pods), each in a look from ``styles/ea_work_ships.py``, through the shuttles' shared build
(``assets/ea_shuttles.py``, ``build_craft``) on the civilian pipeline (``core/civilian.py``). Neither carries a weapon.

Classes by the budgets (M10 Q38; docs/assets-capital.md, "Class budgets"): the Panama is a **cruiser** (one 4 096 px atlas:
it flies into Babylon 5's bay, so it is seen from a few metres), the tender a **small craft** (one
2 048 px atlas). Both write the low texture set a mip level down.
"""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core import civilian as cv
from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.seams import Cut, Feature, Hatch, Plates, SeamLayout
from ..core.textures import Marking
from ..parts import Part
from ..parts import ea_construction_tender as tp
from ..parts import ea_panama as pp
from ..styles.ea_civilian import WINDOW_STRENGTH
from ..styles.ea_work_ships import (CHECKER_M, KEEL_CHECKER, PANAMA_LOOK, PANAMA_PATTERN, ROOF_CHECKER, TENDER_LOOK, WorkLook,
                                    panama_band_tint)
from .ea_shuttles import CLOSED, NAV_CLEARANCE_M, Craft, Port, build_craft

PANAMA_ID = "ea_panama"
TENDER_ID = "ea_construction_tender"
TENDER_LENGTH_M = 8.0  # the maintainer's length (M10 Q65): the parts are modelled at 50 m, then shrunk
INF = float("inf")
X_AXIS, Y_AXIS, Z_AXIS = (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)
Marks = dict[str, tuple[Marking, ...]]


# --- surfaces ------------------------------------------------------------------------------------------------------------------
def plating(look: WorkLook, cell: tuple[float, float], seed: int, scale: float) -> list[Feature]:
    """The show's patchwork at the hull's scale: plates of mixed size, each with its own tone, and a scatter of small proud
    hatches over them. ``scale`` sizes the smallest plate and the grime for the hull (1 for a shuttle)."""
    return [
        Plates(level=3, wrap="sides", long_axis=2, cell=cell, splits=3, min_m=0.22 * scale, keep=0.25, tone=look.plate_tone, sheen=0.07,
               grime=look.plate_grime, grime_m=0.12 * scale, depth=0.5, dark=0.5, width=0.8, seed=seed),
        Plates(level=3, wrap="sides", long_axis=2, cell=(0.5 * cell[0], 0.6 * cell[1]), splits=1, min_m=0.15 * scale, scatter=0.08,
               inset_m=0.05 * scale, tone=look.plate_tone, dark=0.7, depth=0.7, seed=seed + 6),
    ]  # fmt: skip


def _dressed(pieces: list[cv.Piece], layout: SeamLayout) -> list[cv.Piece]:
    return [cv.Piece(p.part.with_seams(layout), p.solid, p.side, p.fine) for p in pieces]


PANAMA_SPACING_M = 1.0  # the surface samples' spacing (m)
HOLD_PIECES = ("hold_fore", "hold_aft")
BAND_M = 0.8  # the accent stripe's width along the hold's starboard edge
TUBE_END = (8.0, 30.05)  # the tube's collar where it enters the hold: starboard of this x, its front face at this z
RING_PITCH_M, RING_PAIR_M, RING_M = 7.5, 0.9, 0.35  # the edge tubes' rings: a pair every so far along, so far apart, each so wide
WINDOW_ROWS_Y = (4.9, -4.9)  # the lit rows along the port face, about the thrust line
WINDOWS_Z = (39.2, 87.1)
SPINE_WINDOWS = (-10.08, 2.67, 9.8)  # the bow spine's rows each side: its axis (x), half its width, the rows' middle (z)


def _unit(n: np.ndarray) -> np.ndarray:
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def _cell_share(p: np.ndarray, seed: int) -> np.ndarray:
    """A number in [0, 1) per point, the same over each checker square (along the hull, across it)."""
    iu = np.floor(p[:, 2] / CHECKER_M[0]).astype(np.int64)
    iv = np.floor(p[:, 0] / CHECKER_M[1]).astype(np.int64)
    h = (iu * 73_856_093) ^ (iv * 19_349_663) ^ (seed * 83_492_791)
    h = (h ^ (h >> 13)) * 1_274_126_177
    return ((h ^ (h >> 16)) & 0xFFFF).astype(float) / 65536.0


def _large_face(p: np.ndarray, n: np.ndarray, up: float) -> np.ndarray:
    """The roof (``up`` 1) or the keel (-1) between the port edge tubes and the starboard band, off the fore body's tube."""
    tube = (p[:, 0] > 2.6) & (p[:, 2] < pp.HOLD_Z[0])
    return (up * _unit(n)[:, 1] > pp.ROOF_UP) & (p[:, 0] > pp.TUBE_X) & (p[:, 0] < pp.EDGE_X) & ~tube


def _checker(up: float, lo: float, hi: float, seed: int):
    """The cover of one colour of the checker: the squares whose number falls in [lo, hi)."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        r = _cell_share(p, seed)
        return (_large_face(p, n, up) & (r >= lo) & (r < hi)).astype(float)

    return cover


def _band(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The accent band (the Vancori and 11719 stills): a narrow stripe along the crest of the hold's rounded starboard edge, and
    the hold's front and aft rims, which frame the ends and wrap round the tube's end where it enters the hold."""
    u = _unit(n)
    crest = (p[:, 0] > pp.EDGE_X) & (u[:, 0] > 0.7) & (np.abs(p[:, 1] - pp.AXIS_Y) < 0.5 * BAND_M)
    front = (u[:, 2] < -0.9) & (p[:, 2] < pp.HOLD_Z[0] + 0.05)
    aft = (u[:, 2] > 0.9) & (p[:, 2] > pp.HOLD_Z[1] - 0.05)
    return (crest | front | aft).astype(float)


def _collar(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The accent's ring round the tube's end, just inside the hold's front rim."""
    return ((p[:, 0] > TUBE_END[0]) & (p[:, 2] < TUBE_END[1] + BAND_M)).astype(float)


def _rings(edge: str):
    """Pairs of rings round the edge tubes: the port tubes along the hold (``hold``), the lower tube under the fore body's end
    (``lower``), the starboard tube of the fore body (``fore``)."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        if edge == "hold":
            on = (p[:, 0] < pp.TUBE_X) & (np.abs(p[:, 1] - pp.AXIS_Y) > pp.TUBE_Y)
        elif edge == "fore":
            on = (p[:, 0] > 2.6) & (p[:, 2] < pp.HOLD_Z[0]) & (p[:, 2] > 15.0)
        else:
            on = np.ones(len(p), dtype=bool)
        at = np.mod(p[:, 2] - pp.HOLD_Z[0], RING_PITCH_M)
        ring = (np.abs(at - 1.5) < 0.5 * RING_M) | (np.abs(at - 1.5 - RING_PAIR_M) < 0.5 * RING_M)
        return (on & ring).astype(float)

    return cover


def dress_panama(pieces: list[cv.Piece], look: WorkLook) -> tuple[list[cv.Piece], Marks]:
    """The Panama's seams and paint (Q130): frames round the hull, a quilt of square plates on the roof and the keel painted in a
    checker of cream, grey and brown (darker under the keel), the accent band along the rounded starboard edge and rings on the
    edge tubes (both in the band colour the game repaints per ship), the patchwork's tone, the lit rows along the port face and on
    the bow spine."""
    major: list[Feature] = [Cut(axis=2, at=z, level=1, width=1.4) for z in (pp.HOLD_Z[0] + 0.2, 47.7, pp.HOLD_CUT_Z, 85.0)]
    full: list[Feature] = [Cut(axis=2, at=z, level=2) for z in (8.3, 20.3, 56.9, 75.6, 94.6)]
    quilt: list[Feature] = [Plates(level=2, wrap="sides", long_axis=2, cell=CHECKER_M, splits=0, keep=1.0, tone=0.06, sheen=0.05, depth=0.6,
                                   dark=0.55, width=0.9, symmetric=False, facing=(0.0, up, 0.0), min_dot=pp.ROOF_UP, seed=733 + k)
                            for k, up in enumerate((1.0, -1.0))]  # fmt: skip
    layout = SeamLayout.of(major + full + quilt + plating(look, PANAMA_PATTERN.plate_field_m, 733, PANAMA_PATTERN.plate_scale))
    dressed = _dressed(pieces, layout)

    def paint(colour: int, cover) -> Marking:
        return Marking.paint("", capture_albedo(colour), cover, placed=True)

    checker = []
    for up, colours, seed in ((1.0, ROOF_CHECKER, 11), (-1.0, KEEL_CHECKER, 29)):
        edge = 0.0
        for colour, share in colours:
            checker.append(paint(colour, _checker(up, edge, edge + share, seed)))
            edge += share
    stripe = PANAMA_LOOK.style.material("stripe").albedo
    marks: dict[str, list[Marking]] = {}
    for part in HOLD_PIECES:
        marks[part] = [*(dataclasses.replace(m, part=part) for m in checker), Marking.paint(part, stripe, _band, placed=True),
                       Marking.paint(part, stripe, _rings("hold"), placed=True)]  # fmt: skip
    marks["fore_body"] = [*(dataclasses.replace(m, part="fore_body") for m in checker),
                          Marking.paint("fore_body", stripe, _rings("fore"), placed=True),
                          Marking.paint("fore_body", stripe, _collar, placed=True)]
    marks["lower_tube"] = [Marking.paint("lower_tube", stripe, _rings("lower"), placed=True)]
    lit = capture_albedo(0xF2E6C8)
    for part, z0, z1 in (("hold_fore", WINDOWS_Z[0], pp.HOLD_CUT_Z), ("hold_aft", pp.HOLD_CUT_Z, WINDOWS_Z[1])):
        for y in WINDOW_ROWS_Y:
            marks[part].append(Marking.windows(part, (pp.PORT_X, pp.AXIS_Y + y, 0.5 * (z0 + z1)), Z_AXIS, Y_AXIS, (-1.0, 0.0, 0.0),
                                               (z1 - z0, 1.6), (1.76, 0.81), (0.74, 0.34), lit, WINDOW_STRENGTH, lit=0.6))  # fmt: skip
    x, half, z = SPINE_WINDOWS
    marks["bow_spine"] = [Marking.windows("bow_spine", (x + side * half, 0.3, z), Z_AXIS, Y_AXIS, (side, 0.0, 0.0), (6.1, 1.1), (1.0, 0.54),
                                          (0.54, 0.27), lit, WINDOW_STRENGTH, lit=0.7) for side in (1.0, -1.0)]  # fmt: skip
    return dressed, {name: tuple(m) for name, m in marks.items()}


def dress_tender(pieces: list[cv.Piece], look: WorkLook) -> tuple[list[cv.Piece], Marks]:
    """The tender's seams and paint: frames round the body, hatches on its flanks, the patchwork, then the look's hazard stripes
    across the claws' blades and round the pods."""
    major: list[Feature] = [Cut(axis=2, at=z, level=1, width=1.4) for z in (17.0, 26.9, tp.BODY_Z[1])]
    full: list[Feature] = [Cut(axis=2, at=z, level=2) for z in (20.5, 23.8, 30.0, 34.0, 39.5, 43.0)]
    full += [Cut(axis=2, at=z, level=2, lo=(24.0, -INF, -INF)) for z in (38.0, 41.0, 44.2)]  # the pods' rings
    full += [
        Hatch(centre=(4.6, 3.6, 22.0), right=Z_AXIS, up=Y_AXIS, size=(3.0, 2.2), corner_m=0.12, sunk=0.6, tone=0.92, level=2, facing=(0.9, 0.44, 0.0), min_dot=0.8),
        Hatch(centre=(4.6, -2.6, 23.5), right=Z_AXIS, up=Y_AXIS, size=(3.6, 2.4), corner_m=0.12, sunk=0.6, tone=0.9, level=2, facing=(0.9, -0.44, 0.0), min_dot=0.8,
              slats=5),
        Hatch(centre=(0.0, tp.STERN_HEX[4], 41.5), right=X_AXIS, up=Z_AXIS, size=(3.6, 4.4), corner_m=0.15, sunk=0.6, tone=0.9, level=2,
              facing=(0.0, -1.0, 0.0), min_dot=0.8),
    ]
    layout = SeamLayout.of(major + full + plating(look, (2.4, 1.5), 911, 1.6)).mirrored_too()
    dressed = _dressed(pieces, layout)

    marks: dict[str, list[Marking]] = {}
    if look.stripes is not None:
        stripe = capture_albedo(look.stripes)
        for name, _, hub, axis, _ in tp.CLAWS:
            marks[name] = [Marking.band(name, hub, axis, at, 0.75, stripe) for at in (5.4, 7.4, 9.4, 11.4, 13.4, 15.4)]
        for part in ("pod_r", "pod_l"):
            x = tp.POD_AT[0] if part.endswith("_r") else -tp.POD_AT[0]
            marks[part] = [Marking.band(part, (x, tp.POD_AT[1], 0.0), Z_AXIS, at, 0.5, stripe) for at in (37.2, 38.2, 44.0, 45.0)]
    return dressed, {name: tuple(m) for name, m in marks.items()}


# --- hardpoints ----------------------------------------------------------------------------------------------------------------
def panama_ports(by_name: dict[str, Part]) -> list[Port]:
    """Cosmetic RCS on the skin (the hull is lopsided, so each port is named for where it stands): four round the fore body and
    four round the hold's after end."""
    fore, aft = 17.56, 85.8
    out = []
    for name, at, way in (("bow_up", (-4.05, pp.AXIS_Y, fore), Y_AXIS), ("bow_down", (-4.05, pp.AXIS_Y, fore), (0.0, -1.0, 0.0)),
                          ("bow_port", (-6.0, pp.AXIS_Y, fore), (-1.0, 0.0, 0.0)), ("bow_starboard", (0.0, pp.AXIS_Y, fore), X_AXIS),
                          ("stern_up", (2.7, pp.AXIS_Y, aft), Y_AXIS), ("stern_down", (2.7, pp.AXIS_Y, aft), (0.0, -1.0, 0.0)),
                          ("stern_port", (0.0, pp.AXIS_Y + 5.4, aft), (-1.0, 0.0, 0.0)), ("stern_starboard", (0.0, pp.AXIS_Y, aft), X_AXIS)):  # fmt: skip
        out.append((name, tuple(pp.on_skin(at, way)), way))
    return out


def panama_lights(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Running lights: red on the port face and green on the starboard edge amidships, white on the upper edge tube's crown, the
    cabin glow in the bow spine, and red lamps on the posts at the hold's corners (Q130, the show's)."""
    mid = pp.HOLD_CUT_Z
    top = np.array([pp.TUBE_TOP[0], pp.TUBE_TOP[1], mid])
    corners = [tip + NAV_CLEARANCE_M * way for tip, way in pp.post_tips()]
    return {"port": pp.on_skin((0.0, pp.AXIS_Y, mid), (-1.0, 0.0, 0.0)) - np.array([NAV_CLEARANCE_M, 0.0, 0.0]),
            "starboard": np.array([pp.STARBOARD_X + NAV_CLEARANCE_M, pp.AXIS_Y, mid]),
            "top": top + np.array([0.0, NAV_CLEARANCE_M, 0.0]), "top_lamp": top + np.array([0.0, 4.0, 0.0]), "cabin": np.array(pp.EYE),
            "corners": corners}  # fmt: skip


def panama_joints(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Where each chunk breaks away: on the thrust line at the hold's ends and its cut, the fore hold in its middle."""
    at = lambda z: np.array([0.0, pp.AXIS_Y, z])  # noqa: E731
    z0, z1 = pp.HOLD_Z
    return {"bow": at(z0), "hold_fore": at(0.5 * (z0 + pp.HOLD_CUT_Z)), "hold_aft": at(pp.HOLD_CUT_Z), "stern": at(pp.STERN_WALL_Z)}


def panama_docks(by_name: dict[str, Part]) -> list[tuple[str, np.ndarray, np.ndarray]]:
    """The plate on the port side aft: the cargo lock another hull or a bay's arm meets."""
    lo, hi = (np.array(v) for v in (pp.entry_named("port_plate")[0]["box"][:3], pp.entry_named("port_plate")[0]["box"][3:]))
    return [("port_lock", np.array([float(lo[0]), pp.AXIS_Y, float(0.5 * (lo[2] + hi[2]))]), np.array([-1.0, 0.0, 0.0]))]


def tender_ports(by_name: dict[str, Part]) -> list[Port]:
    """Cosmetic RCS (authored frame; ``r_`` names are mirrored): the three small thrusters round each pod, and two on the bow
    housings."""
    pod = by_name["pod_r"]
    side, top = pod.anchor("side").position, pod.anchor("top").position
    bottom = np.array([top[0], 2.0 * tp.POD_AT[1] - top[1], top[2]])
    return [
        ("r_pod_out", side, X_AXIS),
        ("r_pod_up", top, Y_AXIS),
        ("r_pod_down", bottom, (0.0, -1.0, 0.0)),
        ("r_bow_up", (2.3, 8.8, 16.3), Y_AXIS),
        ("r_bow_down", (2.3, -7.5, 16.3), (0.0, -1.0, 0.0)),
    ]


def tender_lights(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Running lights: red and green on the pods' outboard thrusters, white on the stern's domes, the cabin glow behind the
    nose's glass."""
    top = by_name["hull_stern"].anchor("top").position
    return {"starboard": by_name["pod_r"].anchor("side").position + np.array([NAV_CLEARANCE_M, 0.0, 0.0]),
            "top": top + np.array([0.0, NAV_CLEARANCE_M, 0.0]), "top_lamp": top + np.array([0.0, 2.5, 0.0]), "cabin": np.array(tp.EYE)}


def tender_joints(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Where each chunk breaks away: the stern at its cut, each boom at its root, each side's claws at the upper one's joint."""
    boom = by_name["boom_r"].anchor("joint").position
    flip = np.array([-1.0, 1.0, 1.0])
    return {"body": np.array([0.0, tp.HEX[1], 26.0]), "stern": np.array([0.0, tp.HEX[1], tp.BODY_Z[1]]), "boom_r": boom, "boom_l": boom * flip,
            "claws_r": by_name["claw_up_r"].anchor("joint").position, "claws_l": by_name["claw_up_l"].anchor("joint").position}


def no_docks(by_name: dict[str, Part]) -> list[tuple[str, np.ndarray, np.ndarray]]:
    return []


PANAMA = Craft(PANAMA_ID, PANAMA_SPACING_M, ("bow", "hold_fore", "hold_aft", "stern"), PANAMA_LOOK, pp.assemble, dress_panama, pp.AXIS_Y,
               (("l", "left", "engine_l", pp.ENGINE_EXIT_R), ("r", "right", "engine_r", pp.ENGINE_EXIT_R)), 0.0,
               (2.7, pp.AXIS_Y, 14.32, 0.68), panama_ports, panama_lights, panama_joints, panama_docks,
               ship_class="cruiser", atlas_px=4096, drawn=pp.drawn, surface=lambda: {"band_tint": panama_band_tint()},
               far_mesh=True)  # fmt: skip
TENDER = Craft(TENDER_ID, 0.4, ("body", "stern", "boom_l", "boom_r", "claws_l", "claws_r"), TENDER_LOOK, tp.assemble, dress_tender, tp.POD_AT[1],
               (("l", "left", "pod_l", 1.4), ("r", "right", "pod_r", 1.4)), 0.0, (tp.POD_AT[0], tp.POD_AT[1], tp.POD_Z[0] + 1.3, 1.4),
               tender_ports, tender_lights, tender_joints, no_docks, scale=TENDER_LENGTH_M / tp.LENGTH_M)  # fmt: skip


# --- the Panama against its reference (M10-T97) ------------------------------------------------------------------------------
PANAMA_REFERENCE = "EA Panama class.STL"  # under references/ (gitignored)
PANAMA_REFERENCE_MAPPING = ("-x", "+z", "+y")
_P_WHOLE, _P_PROFILE, _P_PLAN = (-16.0, 16.0, -10.5, 10.5), (-1.0, 123.0, -10.5, 10.5), (-16.0, 16.0, -1.0, 123.0)
_P_SPINE, _P_FORE, _P_PANELS = (-14.0, -6.0, -4.0, 4.0), (-14.0, 9.0, -6.5, 6.5), (-15.0, -9.5, -4.5, 4.5)
_P_BELLS = (("engine_l", -7.84), ("engine_r", 7.68))
# The cuts the Panama's shape is held to, as the shuttles' (``ea_shuttles.SHUTTLE_SECTION_PLANES``). The reference's bells are open
# at their mouths and its fore body and sleeve are open shells, so the cuts through the mouths and the long profiles read it CLOSED.
PANAMA_SECTION_PLANES: tuple[tuple[str, int, float, tuple[float, float, float, float], float, tuple[str, ...]], ...] = (
    *(("bow_spine", 2, z, _P_SPINE, 0.02, ()) for z in (1.0, 4.0, 8.0, 14.0, 22.0, 27.0)),
    ("tube_nose", 2, 13.0, (2.5, 8.5, -3.0, 3.0), 0.02, ()),
    *(("fore_body", 2, z, _P_FORE, 0.04, ()) for z in (16.0, 20.0, 26.0, 33.0)),
    ("fore_box", 2, 33.0, (-14.0, -9.5, 3.0, 9.0), 0.02, ()),
    ("tube_collar", 2, 34.0, (7.5, 13.0, -3.0, 3.0), 0.02, ()),
    *(("lower_tube", 2, z, (-14.0, -9.5, -9.0, -5.0), 0.02, ()) for z in (35.0, 50.0, 63.0)),
    *(("hold", 2, z, _P_WHOLE, 0.05, ()) for z in (30.0, 40.0, 47.0, 56.0, 66.0, 76.0, 85.0, 95.0, 103.0)),
    ("port_band", 2, 62.0, (-15.0, -13.0, -2.5, 2.5), 0.01, ()),
    *(("port_panels", 2, z, _P_PANELS, 0.02, ()) for z in (44.0, 54.0, 65.0, 80.0)),
    ("port_plate", 2, 96.0, (-16.0, -12.0, -6.0, 6.0), 0.02, ()),
    ("roof_slab", 2, 97.0, (-8.5, 6.0, 2.0, 8.0), 0.02, ()),
    ("keel_slab", 2, 97.0, (-8.5, 6.0, -8.0, -2.0), 0.02, ()),
    ("roof_hatch", 2, 100.0, (5.0, 12.0, 1.0, 5.0), 0.02, ()),
    ("keel_hatch", 2, 100.0, (5.0, 12.0, -5.0, -1.0), 0.02, ()),
    *(("core", 2, z, (-3.5, 3.5, -3.5, 3.5), 0.02, ()) for z in (106.0, 112.0)),
    *((name, 2, z, (x - 3.7, x + 3.7, -3.5, 3.5), 0.02, ()) for name, x in _P_BELLS for z in (100.0, 110.0, 118.0)),
    *((name, 2, 121.0, (x - 3.7, x + 3.7, -3.5, 3.5), 0.02, (CLOSED,)) for name, x in _P_BELLS),
    *(("dome_up", 2, z, (-6.0, 4.5, 2.0, 7.0), 0.02, ()) for z in (107.0, 110.0, 113.0)),
    *(("dome_down", 2, z, (-6.0, 4.5, -7.0, -2.0), 0.02, ()) for z in (107.0, 110.0, 113.0)),
    *(("disc_tank", 2, z, (-15.0, -10.0, -5.5, 5.0), 0.02, ()) for z in (107.0, 110.0)),
    ("drum_up", 2, 107.5, (-12.0, -5.0, 3.0, 7.0), 0.02, ()),
    ("drum_down", 2, 107.5, (-12.0, -5.0, -7.0, -3.0), 0.02, ()),
    ("drum_posts", 2, 102.0, (-10.5, -7.0, -4.5, 4.0), 0.02, ()),
    *(("profile", 0, x, _P_PROFILE, 0.05, (CLOSED,)) for x in (-11.8, -8.0, 0.0, 7.6, 12.1)),
    *(("plan", 1, y, _P_PLAN, 0.05, ()) for y in (-6.0, 6.0)),
    ("plan", 1, 0.0, _P_PLAN, 0.05, (CLOSED,)),
)


def build_panama(ctx: BuildContext) -> AssetOutputs:
    return build_craft(PANAMA, ctx)


def build_tender(ctx: BuildContext) -> AssetOutputs:
    return build_craft(TENDER, ctx)
