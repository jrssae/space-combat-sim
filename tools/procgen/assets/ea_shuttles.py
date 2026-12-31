"""``ea_shuttle`` and ``ea_atmo_shuttle``: the Earth Alliance's two small shuttles (M10-T57; docs/assets-civilian.md and
docs/design-references.md, "EA shuttle" and "EA atmospheric shuttle").

Both are small craft by the class budgets (M10 Q38): one 2 048 px atlas, the low texture set a mip level down.

Composition only: the pieces of ``parts/ea_shuttle.py`` (rebuilt from its reference's measured shells at 38 m, M10-T97) and
``parts/ea_atmo_shuttle.py`` (the Kestrel, rebuilt from its reference's measured shells at the maintainer's 29 m, M10 Q65,
T97), each in its look from
``styles/ea_shuttle.py``, through the shared civilian pipeline (``core/civilian.py``): one textured mesh with a full and
a low texture set, the fallback mesh, the break-up chunks as cuts of the hull, ``hardpoints.json`` and the manifest,
every output derived from the placed pieces so they agree by construction. Neither craft carries a turret.
``hardpoints.json`` adds ``docking_ports[]`` to the civilians' contract: where another hull's lock meets this one (the
shuttle's stern hatch; the atmospheric shuttle has none). A craft built through ``build_craft`` may name gun muzzles (the
Minbari Flyer, M10-T58); the shuttles have none.
"""

from __future__ import annotations

import json
import dataclasses
import math
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

from ..core import civilian as cv
from ..core import far_mesh
from ..core.budgets import LOW_SHRINK, low_set_mb, texture_mb
from ..core import livery as lv
from ..core.color import capture_albedo, linear_to_srgb
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.manifest import build_manifest, write_manifest
from ..core.portable_math import hypot
from ..core.seams import Cut, Feature, Hatch, Plates, SeamLayout
from ..core.textured_mesh import seamless_lods_sidecar
from ..core.textures import Marking
from ..parts import Part, mass_centroid, total_mass
from ..parts import ea_atmo_cockpit, ea_shuttle_cockpit
from ..parts import ea_atmo_shuttle as ap
from ..parts import ea_shuttle as sp
from ..parts.braking_nozzles import BrakingNozzle
from ..parts.mouths import mouth
from ..parts.propulsion import pilot_tags
from ..styles.ea_shuttle import ATMO_LOOK, SHUTTLE_HOMES, SHUTTLE_LOOK, SHUTTLE_OTHER_HOMES, Look

SHUTTLE_ID = "ea_shuttle"
ATMO_ID = "ea_atmo_shuttle"
GENERATOR_VERSION = 2
SHUTTLE_LENGTH_M = 38.0  # the maintainer's lengths (M10 Q65)
ATMO_LENGTH_M = 29.0
SHIP_CLASS = "small_craft"  # the class budget both are held to (docs/assets-capital.md, "Class budgets")
HARDPOINTS_NAME = "hardpoints.json"
BURIED_MARGIN_M = 0.02
CHASE_ANCHOR_SHARE = (0.3, 1.2)  # above and behind the centroid, in lengths
NAV_CLEARANCE_M = 0.1
NAV_LAMP_RANGE_SHARE = 0.3
NAV_CABIN_RANGE_SHARE = 0.05
GLASS_SRGB = 0x10161C
INF = float("inf")
FLIP = np.array([-1.0, 1.0, 1.0])
# An RCS port: name, position, exhaust, and for the few that need it a dict of ``radius`` (m, a port larger than the usual),
# ``retro`` (it draws its pod's braking thrust) and ``vector`` (how far its plume swings: up_deg, down_deg, in_deg, out_deg).
Port = tuple[Any, ...]
ROOT_PORT = {"radius": 0.2}  # a winged shuttle's wing-root thrusters: larger than the nose's, they move the whole craft
SWING_TAGS = ["sway_left", "sway_right", "heave_up", "heave_down"]  # a vectored port serves every side thrust
Muzzle = tuple[str, Sequence[float]]  # a fixed gun firing forward: name, position


def no_muzzles(by_name: dict[str, Part]) -> list[Muzzle]:
    return []


@dataclass(frozen=True)
class Craft:
    """What tells one craft from another for the shared build: its pieces, chunks, paint and hardpoints. The Panama and the
    construction tender (``assets/ea_work_ships.py``) are built through it too."""

    asset_id: str
    spacing_m: float  # the surface samples' spacing at the authored size: the body origin and the chunks' offsets
    chunk_order: tuple[str, ...]
    look: Look
    assemble: Callable[[Any], list[cv.Piece]]
    dress: Callable[[list[cv.Piece], Look], tuple[list[cv.Piece], dict[str, tuple[Marking, ...]]]]
    thrust_y: float
    engines: tuple[tuple[str, str, str, float], ...]  # pod name, side, the piece whose anchors it reads, main radius
    engine_split_m: float  # a centre engine is two pods this far either side of its axis
    retros: tuple[float, float, float, float]  # x (mirrored), y, z, radius of the braking ports at the bow
    ports: Callable[[dict[str, Part]], list[Port]]
    lights: Callable[[dict[str, Part]], dict[str, np.ndarray]]
    joints: Callable[[dict[str, Part]], dict[str, np.ndarray]]
    docks: Callable[[dict[str, Part]], list[tuple[str, np.ndarray, np.ndarray]]]  # name, position, the way out of the hull
    ship_class: str = SHIP_CLASS  # the class budget it is held to
    atlas_px: int = cv.HULL_ATLAS_PX
    scale: float = 1.0  # built this many times the authored size (M10-T69, Q65); every authored number above is at 1
    muzzles: Callable[[dict[str, Part]], list[Muzzle]] = no_muzzles  # fixed forward guns (``r_`` names are mirrored)
    # The table the game paints each ship from, given the body's offset: its scheme, each piece's zone and the materials it paints.
    livery: Callable[[np.ndarray, Look], tuple[lv.Scheme, dict[str, int], tuple[str, ...]]] | None = None
    drawn: Callable[[Mesh], Mesh] | None = None  # a piece's mesh as drawn, its hidden faces left out (the crew shuttle's, Q125)
    surface: Callable[[], dict[str, Any]] | None = None  # keys added to every opaque surface entry (the Panama's band liveries, Q130)
    # The hull's levels of detail made by shape alone (``seamless_lods_sidecar``): the crew shuttle's many small charts stop
    # Godot 4.8's own chain at 9 822 triangles, over the 8 000 a ship a few pixels across may cost.
    seamless_lods: bool = False
    cabin_lamp: tuple[float, float, float] | None = None  # the color of the cabin's lamp, where it is not the game's own
    # A far mesh for the hull (``far_mesh.py``), where the importer's levels start late: the crew shuttle's first (11.8 k of 23.9 k
    # triangles) starts at 5.2 km, when it is under 6 px long; its far mesh takes over from 300 m with 1.3 k.
    far_mesh: bool = False
    brake: BrakingNozzle | None = None  # the nozzles its braking ports leave, where the model has none there
    backs: bool = False  # faces an eye outside sees from behind are drawn from both sides, near and far: for a source model with parts that stand open
    add_ons: tuple[str, ...] = ()  # small pieces the body origin does not count, so adding one moves nothing else on the craft
    # The cabin the cockpit view shows, for the pilot's eye (body frame): its mesh, the light on it and its dash's screens.
    # The openings the exhaust leaves by, where they are not a round nozzle an engine (``parts/mouths.py``): name, place, half its width and
    # height, the pods that feed it and ``mouth``'s own options; ``r_`` names are mirrored.
    mouths: tuple[tuple[str, tuple[float, float, float], tuple[float, float], tuple[str, ...], dict[str, float]], ...] = ()
    cabin: Callable[[np.ndarray], tuple[Mesh, np.ndarray, dict[str, dict]]] | None = None


# --- surfaces ------------------------------------------------------------------------------------------------------------------
def plating(look: Look, cell: tuple[float, float], seed: int, long_axis: int = 2) -> list[Feature]:
    """The show's patchwork: plates of mixed size, each with its own tone, and a scatter of small proud hatches over them."""
    return [
        Plates(level=3, wrap="sides", long_axis=long_axis, cell=cell, splits=3, min_m=0.22, keep=0.25, tone=look.plate_tone, sheen=0.07,
               grime=look.plate_grime, grime_m=0.12, depth=0.5, dark=0.5, width=0.8, seed=seed),
        Plates(level=3, wrap="sides", long_axis=long_axis, cell=(0.5 * cell[0], 0.6 * cell[1]), splits=1, min_m=0.15, scatter=0.08, inset_m=0.05,
               tone=look.plate_tone, dark=0.7, depth=0.7, seed=seed + 6),
    ]  # fmt: skip


def _bands(part: str, look: Look) -> tuple[Marking, ...]:
    return tuple(Marking.band(part, (0.0, 0.0, 0.0), sp.Z_AXIS, z + 0.5 * width, width, capture_albedo(colour)) for z, width, colour in look.bands)


SHUTTLE_BAND_PIECES = ("hull_bow", "nose_pipes_r", "nose_pipes_l")  # the pieces the nose band crosses


def _ground(part: str, look: Look) -> tuple[Marking, ...]:
    """The band's ground: the hull's paint, clean, under the livery the game paints (``shuttle_livery``)."""
    hull = tuple(look.style.material("hull").albedo)
    return tuple(dataclasses.replace(m, colour=hull, params={**m.params, "ground": True}) for m in _bands(part, look))


# The shuttle's approved paint (M10-T57) was laid out on the hull as first modelled, 18.64 m long: its numbers are kept and
# grown with the hull, so the rebuilt shuttle (M10-T97) wears the same seams, band, number and slots.
PAINT_K = SHUTTLE_LENGTH_M / 18.64
PAINT_ROOF = ((0.55, 0.39), (1.17, 0.55), (2.00, 0.76), (5.45, 1.65))  # z, the roof's y along the nose
PAINT_CABIN_Z = (5.45, 12.8)
PAINT_ROOF_Y, PAINT_KEEL_Y, PAINT_FLANK_Y = 1.65, -2.27, (0.35, -0.97)
PAINT_CHINE = np.array([1.30, 1.98]) / float(hypot(1.30, 1.98))  # out of the upper starboard chine face, in x and y
PAINT_SLOT_AT, PAINT_SLOT_Z = (2.97, 1.035), (6.96, 7.90, 8.84, 9.775, 10.715)


def _paint_roof(z: float) -> float:
    return float(np.interp(z, [s[0] for s in PAINT_ROOF], [s[1] for s in PAINT_ROOF]))


def dress_shuttle(pieces: list[cv.Piece], look: Look) -> tuple[list[cv.Piece], dict[str, tuple[Marking, ...]]]:
    """The shuttle's seams and paint: frames along the hull, hatches on roof and keel, the patchwork and the dark slots along
    each upper chine."""
    roof, keel = PAINT_ROOF_Y, PAINT_KEEL_Y
    up, down = {"facing": sp.Y_AXIS, "min_dot": 0.8}, {"facing": (0.0, -1.0, 0.0), "min_dot": 0.8}
    major: list[Feature] = [Cut(axis=2, at=z, level=1, width=1.4) for z in (2.0, *PAINT_CABIN_Z)]
    major += [Cut(axis=0, at=0.0, level=1, lo=(-INF, 0.0, 5.6), **up)]
    full: list[Feature] = [Cut(axis=2, at=z, level=2) for z in (1.17, 3.6, 7.3, 9.15, 11.0, 14.6, 16.4)]
    full += [Cut(axis=1, at=y, level=2, lo=(-INF, -INF, PAINT_CABIN_Z[0])) for y in PAINT_FLANK_Y]
    full += [
        Hatch(centre=(0.0, roof, 6.9), right=sp.X_AXIS, up=sp.Z_AXIS, size=(1.3, 0.9), corner_m=0.06, sunk=0.6, tone=0.9, level=2, **up),
        Hatch(centre=(0.0, keel, 10.5), right=sp.X_AXIS, up=sp.Z_AXIS, size=(2.2, 3.0), corner_m=0.1, sunk=0.6, tone=0.92, level=2, **down),
        Hatch(centre=(0.0, keel, 15.6), right=sp.X_AXIS, up=sp.Z_AXIS, size=(1.6, 1.4), corner_m=0.08, sunk=0.6, tone=0.88, level=2, slats=5, **down),
        Hatch(centre=(1.1, _paint_roof(3.4), 3.4), right=sp.X_AXIS, up=sp.Z_AXIS, size=(0.7, 0.5), corner_m=0.04, sunk=0.6, tone=0.9, level=2, **up),
    ]
    layout = SeamLayout.of(major + full + plating(look, (1.6, 1.0), 571)).mirrored_too().transformed(PAINT_K * np.eye(3))
    dressed = [cv.Piece(p.part.with_seams(layout), p.solid, p.side, p.fine) for p in pieces]

    # The nose band and the number are the ship's livery, painted by the game from its home (``shuttle_livery``, Q125); here the
    # band is only a clean coat of the hull's paint, so the livery's colour shows as flat as the baked band did.
    marks: dict[str, list[Marking]] = {name: list(_ground(name, look)) for name in SHUTTLE_BAND_PIECES}
    # Five dark slots on each upper chine, as the reference's cabin has them.
    glass = capture_albedo(GLASS_SRGB)
    nx, ny = PAINT_CHINE
    for side in (1.0, -1.0):
        for z in PAINT_SLOT_Z:
            marks.setdefault("hull_cabin", []).append(Marking.rect("hull_cabin", (side * PAINT_SLOT_AT[0], PAINT_SLOT_AT[1], z), sp.Z_AXIS,
                                                                    (-side * ny, nx, 0.0), (side * nx, ny, 0.0), (0.62, 1.1), glass))
    return dressed, cv.scaled_markings({name: tuple(m) for name, m in marks.items()}, PAINT_K)


# The Kestrel's approved paint (M10-T57) was laid out on the craft as first modelled, 25.59 m long: its numbers are kept and grown
# with it, so the rebuilt Kestrel (M10-T97) wears the same seams, hatches and bands.
ATMO_PAINT_K = ATMO_LENGTH_M / 25.59
ATMO_PAINT_WING_X = (9.5, 13.2)  # the wing's root spar and its step
ATMO_FRONT_PLATE_M = 0.5  # the windshield's front: its plates no smaller than this (paint units)


def dress_atmo(pieces: list[cv.Piece], look: Look) -> tuple[list[cv.Piece], dict[str, tuple[Marking, ...]]]:
    """The atmospheric shuttle's seams and paint: frames across the body, spars along the wings, the patchwork, then the
    look's bands across the body's back."""
    major: list[Feature] = [Cut(axis=2, at=z, level=1, width=1.4) for z in (2.0, 9.2, 14.6)]
    major += [Cut(axis=0, at=x, level=1, lo=(-INF, -INF, 14.0)) for x in ATMO_PAINT_WING_X]
    full: list[Feature] = [Cut(axis=2, at=z, level=2) for z in (4.0, 6.5, 11.8, 16.6, 19.5, 22.0)]
    full += [Cut(axis=0, at=x, level=2) for x in (2.2, 4.0, 6.2, 8.3, 15.4, 17.7, 20.2)]
    full += [
        Hatch(centre=(2.9, 1.0, 6.4), right=sp.X_AXIS, up=sp.Z_AXIS, size=(1.2, 1.6), corner_m=0.08, sunk=0.6, tone=0.92, level=2, facing=sp.Y_AXIS, min_dot=0.6),
        Hatch(centre=(0.0, -1.9, 12.5), right=sp.X_AXIS, up=sp.Z_AXIS, size=(3.0, 4.0), corner_m=0.12, sunk=0.6, tone=0.9, level=2, facing=(0.0, -1.0, 0.0), min_dot=0.6),
        Hatch(centre=(5.2, -1.4, 9.0), right=sp.X_AXIS, up=sp.Z_AXIS, size=(1.6, 2.6), corner_m=0.1, sunk=0.6, tone=0.88, level=2, facing=(0.0, -1.0, 0.0), min_dot=0.6),
    ]
    plates = plating(look, (2.4, 1.5), 613)
    layout = SeamLayout.of(major + full + plates).mirrored_too().transformed(ATMO_PAINT_K * np.eye(3))
    # The windshield's solid front leans 45 degrees, its facets either side of it: plates laid by each facet's facing would change
    # their field from facet to facet, and plates a few texels across, seen square on, blur into dots. So the front wears one field
    # laid on its slope, of the hull's plates left whole down to ATMO_FRONT_PLATE_M, without the scattered hatches.
    front = ap.WINDSHIELD_Z / ATMO_PAINT_K
    spine = [dataclasses.replace(f, lo=(-INF, -INF, front)) for f in plates]
    spine.append(dataclasses.replace(plates[0], wrap="planar", right=sp.X_AXIS, up=ap.WINDSHIELD_UP, min_m=ATMO_FRONT_PLATE_M, hi=(INF, INF, front)))
    spine_layout = SeamLayout.of(major + full + spine).mirrored_too().transformed(ATMO_PAINT_K * np.eye(3))
    dressed = [cv.Piece(p.part.with_seams(spine_layout if p.part.name == "spine" else layout), p.solid, p.side, p.fine) for p in pieces]

    marks = {name: _bands(name, look) for name in ("body", "spine", "intake_r", "intake_l")}
    return dressed, cv.scaled_markings(marks, ATMO_PAINT_K)


# --- the crew shuttle's livery (M10-T97, Q125) -----------------------------------------------------------------------------
# Its nose band and number come from its home, as a Starfury's come from its wing: the game repaints each ship (``HomeLivery``).
SHUTTLE_ZONES = {"hull": 1, "cheeks": 2}
SHUTTLE_ZONE_OF = {"hull_bow": 1, "hull_cabin": 1, "hull_stern": 1, "nose_pipes_r": 2, "nose_pipes_l": 2}
SHUTTLE_PAINTABLE_ROLES = ("hull", "canopy_hull", "hull_dark")  # the band crosses the hull's grey, also round the cabin, and the cheek pods' dark
NUMBER_WEIGHT = 0.84  # the stroke as the baked number had it, in glyph units (0.14 of its height)
BAND_PATTERN, NUMBER_FIELD = "band", "roof"


def _captured(hex_rgb: int) -> tuple[float, float, float]:
    """A livery colour (sRGB 0..255) that paints the capture's albedo, as the baked band and number did."""
    shown = linear_to_srgb(np.asarray(capture_albedo(hex_rgb)))
    return tuple(float(c) for c in np.clip(shown, 0.0, 1.0) * 255.0)


def _home_livery(name: str, band: int, number: int, look: Look) -> lv.Livery:
    colour = _captured(band)
    return lv.Livery(name, colour, colour, BAND_PATTERN, _captured(number), (NUMBER_FIELD,),
                     int(look.number) if name == lv.PLAIN_PATTERN else 0)



def shuttle_livery(offset: np.ndarray, look: Look) -> tuple[lv.Scheme, dict[str, int], tuple[str, ...]]:
    """The shuttle's livery table in the body frame: the band where the approved paint had it, the number on the roof in it, a
    livery per home (``SHUTTLE_HOMES``), today's green and 03 for a shuttle with none, and a colour by name for any other home."""
    band_z, band_w, band = look.bands[0]
    lo, hi = PAINT_K * band_z - offset[2], PAINT_K * (band_z + band_w) - offset[2]
    stripe = lv.Stripe(tuple(SHUTTLE_ZONES.values()), (0.0, 0.0, 1.0), float(lo), float(hi), 1, mirror=False)
    at = band_z + 0.5 * band_w
    centre = np.array([0.0, _paint_roof(at), at]) * PAINT_K - offset
    field = lv.NumberField((SHUTTLE_ZONES["hull"],), tuple(float(v) for v in centre), (-1.0, 0.0, 0.0), (0.0, 0.0, 1.0), lv.UP,
                               float(0.6 * band_w * PAINT_K), NUMBER_WEIGHT)
    plain = _home_livery(lv.PLAIN_PATTERN, band, look.number_colour, look)
    scheme = lv.Scheme(
        SHUTTLE_ZONES, {lv.PLAIN_PATTERN: (), BAND_PATTERN: (stripe,)}, {NUMBER_FIELD: field}, {},
        {home: _home_livery(home, colour, number, look) for home, (colour, number) in SHUTTLE_HOMES.items()}, plain,
        tuple((_captured(c), _captured(c), _captured(n)) for c, n in SHUTTLE_OTHER_HOMES), (BAND_PATTERN,), (NUMBER_FIELD,),
        {"by_home": True, "player": {"wing": "", "number": 0}},
    )  # fmt: skip
    paintable = tuple(look.style.material(role).name for role in SHUTTLE_PAINTABLE_ROLES)
    return scheme, SHUTTLE_ZONE_OF, paintable


# --- hardpoints ----------------------------------------------------------------------------------------------------------------
SHUTTLE_PORTS_Z = (6.5, 31.6, 3.7, 29.6)  # the bow's and the stern's side ports, then the bow's and the stern's up and down
SHUTTLE_PORTS_X = (2.85, 3.1)  # the up and down ports off the centre line, bow and stern
SHUTTLE_LAMP_Z = 20.45  # the side lamps, on a flank block amidships


def shuttle_ports(by_name: dict[str, Part]) -> list[Port]:
    """Cosmetic RCS (``r_`` names are mirrored): on the bow's and the stern's flank, the roof and the keel, each on the skin
    as measured."""
    side_bow, side_stern, lift_bow, lift_stern = SHUTTLE_PORTS_Z
    down = (0.0, -1.0, 0.0)
    return [
        ("r_bow", sp.on_skin((0.0, sp.AXIS_Y, side_bow), sp.X_AXIS), sp.X_AXIS),
        ("r_stern", sp.on_skin((0.0, sp.AXIS_Y, side_stern), sp.X_AXIS), sp.X_AXIS),
        ("r_bow_up", sp.on_skin((SHUTTLE_PORTS_X[0], sp.AXIS_Y, lift_bow), sp.Y_AXIS), sp.Y_AXIS),
        ("r_bow_down", sp.on_skin((SHUTTLE_PORTS_X[0], sp.AXIS_Y, lift_bow), down), down),
        ("r_stern_up", sp.on_skin((SHUTTLE_PORTS_X[1], sp.AXIS_Y, lift_stern), sp.Y_AXIS), sp.Y_AXIS),
        ("r_stern_down", sp.on_skin((SHUTTLE_PORTS_X[1], sp.AXIS_Y, lift_stern), down), down),
    ]


def shuttle_lights(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Running lights: red and green on the flank blocks amidships, white on the stern's crown, the cabin glow behind the hood."""
    top = by_name["fittings_stern"].anchor("top").position
    flank = sp.on_skin((0.0, sp.AXIS_Y, SHUTTLE_LAMP_Z), sp.X_AXIS)
    return {"starboard": flank + np.array([NAV_CLEARANCE_M, 0.0, 0.0]), "top": top + np.array([0.0, NAV_CLEARANCE_M, 0.0]),
            "top_lamp": top + np.array([0.0, 3.0, 0.0]), "cabin": np.array(sp.EYE)}


def shuttle_joints(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Where each chunk breaks away: on the hull's axis at the two cuts, the cabin between them."""
    bow, stern = np.array([0.0, sp.AXIS_Y, sp.CHUNK_CUTS[0]]), np.array([0.0, sp.AXIS_Y, sp.CHUNK_CUTS[1]])
    return {"bow": bow, "cabin": 0.5 * (bow + stern), "stern": stern}


def shuttle_docks(by_name: dict[str, Part]) -> list[tuple[str, np.ndarray, np.ndarray]]:
    """The stern hatch: the one way in."""
    hatch = by_name["stern_plate"].anchor("hatch")
    return [("stern_hatch", hatch.position, hatch.direction)]


def atmo_ports(by_name: dict[str, Part]) -> list[Port]:
    """Cosmetic RCS (``r_`` names are mirrored): on the nose and, for the side thrust, on the outer face of each wing's root, with
    a port up and a port down beside it for the lift and the roll (Q97); none at the wing tips (M10 Q93). Each on the skin as measured."""
    z, down, rim = ap.NOSE_PORTS_Z, (0.0, -1.0, 0.0), ap.EDGE_Y
    return [
        ("r_nose", ap.on_skin((0.0, rim, z), sp.X_AXIS), sp.X_AXIS),
        ("r_root", ap.wing_root_port(), sp.X_AXIS, ROOT_PORT),
        *((f"r_root_{way}", ap.wing_root_lift_port(sign), (0.0, sign, 0.0), ROOT_PORT) for way, sign in (("up", 1.0), ("down", -1.0))),
        ("nose_up", ap.on_skin((0.0, rim, z), sp.Y_AXIS), sp.Y_AXIS),
        ("nose_down", ap.on_skin((0.0, rim, z), down), down),
    ]


def atmo_lights(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Running lights: red and green at the wing tips, white on the tailplane's crest, the cabin glow behind the windshield."""
    top = by_name["tailplane"].anchor("top").position
    return {"starboard": by_name["wing_r"].anchor("tip").position + np.array([NAV_CLEARANCE_M, 0.0, 0.0]),
            "top": top + np.array([0.0, NAV_CLEARANCE_M, 0.0]), "top_lamp": top + np.array([0.0, 2.0, 0.0]), "cabin": np.array(ap.EYE)}


def atmo_joints(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Where each chunk breaks away: a wing at its root, the tail at the fin's foot, the engines at the stern face."""
    wing = by_name["wing_r"].anchor("joint").position
    engines = np.array([0.0, ap.ENGINE_Y, ap.BODY_END_Z])
    return {"wing_r": wing, "wing_l": wing * FLIP, "tail": by_name["fin"].anchor("joint").position, "engines": engines,
            "body": np.array([0.0, ap.EDGE_Y, ap.BODY_JOINT_Z])}


def no_docks(by_name: dict[str, Part]) -> list[tuple[str, np.ndarray, np.ndarray]]:
    return []


SHUTTLE = Craft(SHUTTLE_ID, 0.41, sp.CHUNKS, SHUTTLE_LOOK, sp.assemble, dress_shuttle, sp.AXIS_Y,
                (("l", "left", "engine_l", sp.ENGINE_R), ("r", "right", "engine_r", sp.ENGINE_R)), 0.0, sp.BRAKE.port,
                shuttle_ports, shuttle_lights, shuttle_joints, shuttle_docks, livery=shuttle_livery, drawn=sp.drawn,
                seamless_lods=True, far_mesh=True, cabin=ea_shuttle_cockpit.cabin, cabin_lamp=ea_shuttle_cockpit.CABIN_LAMP,
                mouths=(sp.ENGINE_SLOT,), brake=sp.BRAKE)  # fmt: skip
ATMO = Craft(ATMO_ID, 0.28, ("body", "wing_l", "wing_r", "tail", "engines"), ATMO_LOOK, ap.assemble, dress_atmo, ap.ENGINE_Y,
             (("l", "left", "engine_l", ap.ENGINE_EXIT_R), ("cl", "left", "engine_c", 0.5 * ap.ENGINE_EXIT_R),
              ("cr", "right", "engine_c", 0.5 * ap.ENGINE_EXIT_R), ("r", "right", "engine_r", ap.ENGINE_EXIT_R)), ap.ENGINE_SPLIT_M,
             ap.BRAKE.port, atmo_ports, atmo_lights, atmo_joints, no_docks, drawn=ap.drawn,
             cabin=ea_atmo_cockpit.cabin, cabin_lamp=ea_atmo_cockpit.CABIN_LAMP, mouths=ap.MOUTHS, brake=ap.BRAKE)  # fmt: skip


# --- the crew shuttle against its reference (M10-T97) ------------------------------------------------------------------------
SHUTTLE_REFERENCE = "EA Shuttle.stl"  # under references/ (gitignored)
SHUTTLE_REFERENCE_MAPPING = ("-x", "+z", "+y")  # the file's axes for the ship's right, up and aft
# How a cut is read. The reference is 298 shells, many left open where they stand against another, and a cut through an open
# shell does not close: the scan then fills whole rows. CLOSED reads the cut against the reference with each shell's gaps
# filled (``tools/refview/ea_shuttle_measure.py``, ``closed``); OUTLINE reads each row from its first solid pixel to its last.
CLOSED, OUTLINE = "closed", "outline"
_WHOLE, _PLAN, _PROFILE = (-10.0, 10.0, -6.0, 6.0), (-10.0, 10.0, -0.5, 38.5), (-0.5, 38.5, -6.0, 6.0)
_HATCH, _NOZZLE, _KIT = (-2.0, 2.0, -4.0, 3.0), (1.5, 8.0, -2.6, 1.4), (-5.0, 5.0, 3.0, 5.6)
# The cuts the shape is held to (the 90 % rule's per-part sections): part, axis, where, window (u0, u1, v0, v1), pixel, flags.
SHUTTLE_SECTION_PLANES: tuple[tuple[str, int, float, tuple[float, float, float, float], float, tuple[str, ...]], ...] = (
    ("bow_block", 2, 0.7, (-5.0, 5.0, -3.0, 2.0), 0.02, ()),
    *(("nose", 2, z, (-6.5, 6.5, -4.0, 3.0), 0.02, ()) for z in (0.6, 1.5, 3.0)),
    *(("cheek_pods", 2, z, (3.5, 9.5, -2.5, 1.5), 0.02, ()) for z in (5.0, 7.0, 9.0, 10.5)),
    *(("hood", 2, z, (-4.0, 4.0, 1.5, 3.8), 0.02, ()) for z in (6.0, 9.0)),
    *(("cabin", 2, z, _WHOLE, 0.05, ()) for z in (12.4, 14.2, 16.8, 20.4, 24.2, 27.9)),
    ("dorsal_antenna", 2, 20.5, (-2.5, 2.5, 3.0, 5.6), 0.02, ()),
    ("dorsal_rails", 2, 20.3, (-5.0, 5.0, 3.0, 4.6), 0.02, ()),
    ("ventral_tubes", 2, 14.2, (-5.0, 5.0, -5.6, -4.2), 0.02, ()),
    ("dorsal_stern_kit", 2, 32.1, _KIT, 0.02, (CLOSED,)),
    ("dorsal_stern_kit", 2, 34.9, _KIT, 0.02, ()),
    *(("stern", 2, z, _WHOLE, 0.05, ()) for z in (29.6, 31.0)),
    *(("engine_block", 2, z, _WHOLE, 0.05, ()) for z in (32.1, 33.5, 35.0, 36.1)),
    ("engine_block", 2, 35.8, _WHOLE, 0.05, (OUTLINE,)),
    *(("engine_nozzle", 2, z, _NOZZLE, 0.02, ()) for z in (36.0, 36.1)),
    *(("engine_nozzle", 2, z, _NOZZLE, 0.02, (OUTLINE,)) for z in (35.8, 36.3)),
    ("stern_hatch", 2, 36.0, _HATCH, 0.02, ()),
    ("stern_hatch", 2, 36.3, _HATCH, 0.02, (CLOSED,)),
    *(("stern_hatch", 2, z, _HATCH, 0.02, (CLOSED, OUTLINE)) for z in (36.9, 37.1)),
    ("stern_side_rails", 2, 35.0, (7.8, 9.6, -1.8, 1.8), 0.02, ()),
    ("roof_plan", 1, 3.7, _PLAN, 0.05, ()),
    ("keel_plan", 1, -4.8, _PLAN, 0.05, ()),
    ("plan", 1, -0.6, _PLAN, 0.05, ()),
    ("flank_panels", 0, 8.6, _PROFILE, 0.05, ()),
    ("cheek_engine_profile", 0, 6.3, _PROFILE, 0.05, ()),
    ("rails_profile", 0, 3.0, _PROFILE, 0.05, ()),
    ("spine_profile", 0, 0.02, _PROFILE, 0.05, ()),
)


# --- the Kestrel against its reference (M10-T97) -----------------------------------------------------------------------------
ATMO_REFERENCE = "EA_Atmospheric_Shuttle.stl"  # under references/ (gitignored)
ATMO_REFERENCE_MAPPING = ("-x", "+z", "+y")
_A_WHOLE, _A_WING, _A_INTAKE, _A_CANOPY = (-13.0, 13.0, -2.8, 2.4), (15.0, 29.5, -1.2, 4.2), (4.0, 10.0, -0.5, 2.0), (-2.5, 2.5, 0.0, 2.2)
_A_FIN, _A_TAIL, _A_POD = (-0.6, 0.6, 1.4, 4.1), (-9.0, 9.0, 3.5, 5.2), (19.5, 25.0, -2.8, 1.8)
_A_UP_VANES, _A_DOWN_VANES = (-7.0, 7.0, 0.5, 4.6), (-7.0, 7.0, -5.1, -1.8)
_A_PODS = (("l", -5.02), ("c", 0.0), ("r", 5.02))  # each engine's axis (x)
# The cuts the Kestrel's shape is held to, as SHUTTLE_SECTION_PLANES (every plane read as it is).
ATMO_SECTION_PLANES: tuple[tuple[str, int, float, tuple[float, float, float, float], float, tuple[str, ...]], ...] = (
    ("bow_retros", 2, 0.6, (-4.0, 4.0, -1.5, 1.0), 0.01, ()),
    *(("nose", 2, z, (-6.0, 6.0, -2.0, 1.5), 0.02, ()) for z in (1.2, 2.5)),
    *(("canopy", 2, z, _A_CANOPY, 0.01, ()) for z in (2.3, 3.0, 4.5, 6.5, 12.0, 18.0)),
    *(("body", 2, z, _A_WHOLE, 0.03, ()) for z in (4.0, 6.0, 8.0, 10.0, 12.0, 14.0, 16.0, 18.0, 20.0, 21.5)),
    *(("intake_r", 2, z, _A_INTAKE, 0.01, ()) for z in (10.7, 11.0, 13.0, 16.0, 19.0)),
    ("intake_l", 2, 13.0, (-10.0, -4.0, -0.5, 2.0), 0.01, ()),
    ("intake_profile", 0, 6.9, (10.0, 20.5, -0.5, 2.0), 0.01, ()),
    *(("spine_profile", 0, x, (1.5, 21.0, -2.8, 2.2), 0.02, ()) for x in (0.0, 1.2)),
    ("plan", 1, -0.25, (-12.5, 12.5, -0.5, 22.5), 0.05, ()),
    *(("wing", 0, x, _A_WING, 0.01, ()) for x in (11.5, -11.5, 14.0, 18.0, -18.0, 22.0, 25.0, -25.0)),
    ("wing_plan", 1, 1.5, (8.0, 26.5, 15.0, 29.5), 0.03, ()),
    *(("fin", 2, z, _A_FIN, 0.005, ()) for z in (17.0, 21.0, 23.5)),
    ("fin_profile", 0, 0.0, (14.0, 25.5, 1.4, 5.0), 0.02, ()),
    *(("tailplane", 2, z, _A_TAIL, 0.01, ()) for z in (23.0, 25.0, 27.0)),
    ("tailplane", 0, 4.0, (20.0, 28.5, 3.5, 5.2), 0.01, ()),
    *((f"pod_{side}", 2, z, (x - 2.2, x + 2.2, -2.8, 1.8), 0.01, ()) for side, x in _A_PODS for z in (20.6, 22.0, 23.5, 24.3)),
    *((f"pod_{side}_profile", 0, x, _A_POD, 0.01, ()) for side, x in _A_PODS),
    *(("upper_vanes", 2, z, _A_UP_VANES, 0.01, ()) for z in (23.0, 25.0, 27.0)),
    *(("lower_vanes", 2, z, _A_DOWN_VANES, 0.01, ()) for z in (21.5, 23.0, 24.5)),
    ("vane_struts_low", 2, 21.2, (-6.0, 6.0, -3.2, -1.4), 0.01, ()),
    ("vane_struts_up", 2, 21.8, (-6.0, 6.0, 0.2, 2.2), 0.01, ()),
)


def hardpoints(craft: Craft, pieces: list[cv.Piece], chunks: list[dict[str, Any]], offset: np.ndarray) -> dict[str, Any]:
    """The hardpoints document in the body frame (authored positions at the craft's scale, minus ``offset``); ``pieces`` are
    the authored ones, ``chunks`` the ``write_chunks`` entries. No turrets; muzzles only where the craft names them (the
    shuttles are unarmed)."""
    k = craft.scale
    authored = [p.part for p in cv.with_twins(pieces)]
    by_name = {p.name: p for p in authored}  # the craft's hardpoint helpers read authored numbers
    parts = [cv.scaled_part(p, k) for p in authored] if k != 1.0 else authored
    lo, hi = Mesh.concatenate(p.mesh for p in parts).bounds()
    length = float(hi[2] - lo[2])
    com = k * np.array([0.0, craft.thrust_y, float(mass_centroid(authored)[2])])  # on the thrust line, so main thrust makes no pitch torque

    def at(v: Any) -> list[float]:
        return cv.r(k * np.asarray(v, dtype=float) - offset)

    retro_x, retro_y, retro_z, retro_r = craft.retros
    pods = []
    for name, side, piece_name, radius in craft.engines:
        engine = by_name[piece_name]
        sign = -1.0 if side == "left" else 1.0
        shift = np.array([sign * craft.engine_split_m, 0.0, 0.0]) if piece_name.endswith("_c") else np.zeros(3)
        main = engine.anchor("main")
        retro = np.array([sign * retro_x, retro_y, retro_z])
        pods.append({
            "name": name,
            "side": side,
            "center": at(engine.anchor("centre").position + shift),
            "main": {"position": at(main.position + shift), "exhaust": cv.r(main.direction), "radius": round(k * radius, 3)},
            "retro": {"position": at(retro), "exhaust": [0.0, 0.0, -1.0], "radius": round(k * retro_r, 3)},
        })  # fmt: skip

    rcs = []
    for name, position, exhaust, *more in craft.ports(by_name):
        p, e = np.asarray(position, dtype=float), np.asarray(exhaust, dtype=float)
        extra = more[0] if more else {}
        twins = [(name, p, e)] + ([("l_" + name[2:], p * FLIP, e * FLIP)] if name.startswith("r_") else [])
        for n, spot, out in twins:
            left = spot[0] < -1e-6
            port = {"name": n, "pod": "l" if left else "r", "position": at(spot), "exhaust": cv.r(out), "tags": pilot_tags(k * spot, out, com)}
            if "radius" in extra:
                port["radius"] = round(k * extra["radius"], 3)
            if extra.get("retro"):
                port["tags"].append("retro")
            if "vector" in extra:
                swing = extra["vector"]
                # In the hull's frame: a port on the left swings inboard to the right.
                port["vector"] = {"up_deg": swing["up_deg"], "down_deg": swing["down_deg"],
                                  "left_deg": swing["out_deg" if left else "in_deg"], "right_deg": swing["in_deg" if left else "out_deg"]}
                port["tags"] = list(SWING_TAGS)
            rcs.append(port)

    muzzles = []
    for name, position in craft.muzzles(by_name):
        p = np.asarray(position, dtype=float)
        for n, spot in [(name, p)] + ([("l_" + name[2:], p * FLIP)] if name.startswith("r_") else []):
            muzzles.append({"name": n, "position": at(spot), "direction": [0.0, 0.0, -1.0]})

    mouths = []
    for name, position, half, fed_by, options in craft.mouths:
        shape = {**options, **({"corner_m": k * options["corner_m"]} if "corner_m" in options else {})}
        mouths.append(mouth(name, at(position), k * np.array(half), fed_by, **shape))
        if name.startswith("r_"):  # its twin is the same shape turned half round, so both are one outline
            mouths.append(mouth("l_" + name[2:], at(np.array(position) * FLIP), k * np.array(half), ("l",), up=(0.0, -1.0, 0.0), **shape))

    lights = craft.lights(by_name)
    joints = craft.joints(by_name)
    eye = lights["cabin"]
    return {
        "asset_id": craft.asset_id,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(length, 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": round(total_mass(parts), 1),
        "inertia_estimate_kg_m2": cv.r(cv.inertia_estimate(parts, com)),
        "center_of_mass": cv.r(com - offset),
        "cockpit_camera": {"position": at(eye), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": cv.r((0.0, CHASE_ANCHOR_SHARE[0] * length, CHASE_ANCHOR_SHARE[1] * length))},
        "muzzles": muzzles,
        "pods": pods,
        "rcs": rcs,
        **({"mouths": mouths} if mouths else {}),
        "collision": cv.collision_json(parts, offset),
        "nav_lights": {
            "port": at(lights.get("port", lights["starboard"] * FLIP)),
            "starboard": at(lights["starboard"]),
            "top": at(lights["top"]),
            "top_lamp": at(lights["top_lamp"]),
            "top_lamp_range_m": round(NAV_LAMP_RANGE_SHARE * length, 2),
            "cabin": at(eye),
            "cabin_range_m": round(max(NAV_CABIN_RANGE_SHARE * length, 1.0), 2),
            **({"cabin_color": list(craft.cabin_lamp)} if craft.cabin_lamp else {}),
            **({"corners": [at(p) for p in lights["corners"]]} if "corners" in lights else {}),
        },
        "turrets": [],
        "docking_ports": [{"name": name, "position": at(spot), "out": cv.r(out), "up": [0.0, 1.0, 0.0] if abs(out[1]) < 0.9 else [0.0, 0.0, -1.0]}
                          for name, spot, out in craft.docks(by_name)],
        "chunks": [{**c, "joint": at(joints[c["name"]])} for c in chunks],
    }


# --- build -------------------------------------------------------------------------------------------------------------------
def origin_of(craft: Craft, sampled: list[cv.Sampled]) -> np.ndarray:
    """The authored position of the body origin: the centroid of the craft's visible surface, its add-ons left out."""
    return cv.centroid([s for s in sampled if s.piece.name not in craft.add_ons])


def build_craft(craft: Craft, ctx: BuildContext) -> AssetOutputs:
    """Generate one craft into ``ctx.out_dir``.

    Options: ``spacing`` (m at the built size, the surface samples' spacing), ``atlas_px`` (the hull's atlas, default 2 048), ``occlusion``
    (default off).
    """
    spacing = float(ctx.option("spacing", craft.spacing_m * craft.scale))
    if spacing <= 0.0 or not math.isfinite(spacing):
        raise ValueError("spacing must be positive")
    ctx = BuildContext(ctx.out_dir, ctx.seed, {"atlas_px": craft.atlas_px, **ctx.options})
    look = craft.look
    out_dir = ctx.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    comments = (f"{craft.asset_id} generator v{GENERATOR_VERSION} seed {ctx.seed}",)

    pieces, markings = craft.dress(craft.assemble(look.style), look)
    built, markings = cv.scaled_pieces(pieces, craft.scale), cv.scaled_markings(markings, craft.scale)
    sampled = cv.sample_pieces(built, ctx, spacing, buried_margin=BURIED_MARGIN_M * craft.scale)
    offset = origin_of(craft, sampled)
    parts = cv.hull_parts(sampled, offset, markings)
    if craft.drawn is not None:
        parts = [dataclasses.replace(p, mesh=craft.drawn(p.mesh)) for p in parts]
    if craft.brake is not None:
        parts += craft.brake.hull_parts(look.style, craft.chunk_order[0], offset, craft.scale)
    hull = cv.write_hull(out_dir, craft.asset_id, parts, craft.chunk_order, look.style, ctx, comments,
                         low_shrink=LOW_SHRINK, livery=craft.livery(offset, look) if craft.livery else None, backs=craft.backs)
    if craft.surface is not None:
        for surface in hull.mesh_section["surfaces"]:
            if not surface["blend"]:
                surface.update(craft.surface())
    atlas = [int(hull.mesh_section["atlas_px"])]
    files: list[Path] = list(hull.files)
    if craft.seamless_lods:
        sidecar = out_dir / (hull.mesh_section["file"] + ".import")
        sidecar.write_text(seamless_lods_sidecar(), encoding="utf-8", newline="\n")
        files.append(sidecar)

    hp = hardpoints(craft, pieces, hull.chunks, offset)
    if craft.cabin is not None:
        files += cv.write_cabin(out_dir, hp, *craft.cabin(np.array(hp["cockpit_camera"]["position"])), comments)
    hp_path = out_dir / HARDPOINTS_NAME
    hp_path.write_text(json.dumps(hp, indent=2) + "\n", encoding="utf-8", newline="\n")
    files.append(hp_path)

    manifest = build_manifest(
        asset_id=craft.asset_id,
        generator_version=GENERATOR_VERSION,
        seed=ctx.seed,
        aabb_min=hull.aabb_min,
        aabb_max=hull.aabb_max,
        centroid_offset=offset,
        files={"obj": f"{craft.asset_id}.obj", "mesh": hull.mesh_section["file"], "hardpoints": HARDPOINTS_NAME},
        extra={
            "mesh": hull.mesh_section,
            "chunks": [c["name"] for c in hull.chunks],
            "surface_spacing_m": spacing,
            "dimensions_m": {"length": hp["length_m"], "span": hp["span_m"], "height": hp["height_m"]},
            "budget": {"class": craft.ship_class, "triangles": hull.mesh_section["triangles"], "texture_mb": round(texture_mb(atlas), 2),
                       "texture_mb_low": round(low_set_mb(atlas), 2)},
        },
    )
    if craft.far_mesh:
        files += cv.add_far_mesh(ctx, manifest, craft.ship_class, care=far_mesh.FarCare(backs=craft.backs))
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(craft.asset_id, out_dir, manifest, tuple(files), ())


def build_shuttle(ctx: BuildContext) -> AssetOutputs:
    return build_craft(SHUTTLE, ctx)


def build_atmo(ctx: BuildContext) -> AssetOutputs:
    return build_craft(ATMO, ctx)
