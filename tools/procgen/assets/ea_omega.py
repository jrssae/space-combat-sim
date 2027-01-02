"""``ea_omega``: the Earth Alliance Omega-class destroyer (M10-T21), the first real hull on the capital framework
(``core/capital.py``; docs/assets-capital.md, "Capital framework"). 1 714.3 m long, a capital by its budget class.

The structure is built region by region from the M10-T68 build spec (``parts/ea_omega.py`` lists the region files; the
measured tables are ``parts/ea_omega_data``); this file stands the weapons and lights on it, turns the rotating section and
names the damage sections. The loadout is ``data/capitals/loadouts.json``, ``ea_omega`` (M10-T03, Q53): each mount's
``weapon`` names the weapon that stands on it and each bay's ``craft`` and ``capacity`` what it launches.

* 4 heavy plasma mounts in the forward gun houses, two above and two below;
* 12 pulse turrets on the spines' corners: one ring of four forward, two rings aft, the forward four the heavy plasma's too. What turns on
  a house's ring is a model of its own, ``ea_omega_turret_r`` or ``_l``, by the side its heavy barrel is on;
* 6 sweeping beams: one on each shield's pod covering the fore hemisphere, four on the skirt's corners covering the aft;
* 2 missile batteries on the aft spine, above and below, over the magazine;
* 8 interceptors along the flanks;
* 1 launch bay facing the bow from the command block's fore face, above the retro thrusters (the maintainer, 2026-11-21),
  in the bow section: all 32 Starfuries.

Sections: bow, bridge, fuel (the tankage under the command block), the fore spine, the rotating section's hub and its two
arms (the hangars), the magazine (the aft spine's forward half), the aft spine (the jump engine's place), the reactor (the
engine housing) and an engine pair each side.

Options: ``look`` (``styles/ea_capital.LOOKS``), ``drum_deg`` (the rotating section turned from its rest, for the compare
against the reference, which has it at -45 degrees), and ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import math
from collections.abc import Callable

import numpy as np

from ..core import bleed
from ..core import capital as cap
from ..core import collision as col
from ..core import coplanar
from ..core import crossing
from ..core import far_levels
from ..core import floating
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import rotation_z
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import capital_solids as cs
from ..parts import capital_weapons as weapons
from ..core.geometry import Mesh
from ..parts import ea_omega as om
from ..parts import ea_omega_arms as arms
from ..parts import ea_omega_bow as bow
from ..parts import ea_omega_collars as collars
from ..parts import ea_omega_command as command
from ..parts import ea_omega_engines as engines
from ..parts import capital_gun_rigs as rigs
from ..parts import ea_omega_guns as guns
from ..parts import ea_omega_turret as turret
from ..parts import ea_omega_housing as housing
from ..parts import ea_omega_hub as hub
from ..parts import ea_omega_marks as marks
from ..parts import ea_omega_pods as pods
from ..parts import ea_omega_hull_relief as hull_relief
from ..parts import ea_omega_relief as relief
from ..parts import ea_omega_spine as spine
from ..parts.capital_flush import set_back_flush_parts
from ..styles import Style
from ..styles.ea_capital import DEFAULT_LOOK
from ..styles.ea_omega import ea_omega as ea_omega_style
from ..styles.ea_omega import gun_style

ASSET_ID = "ea_omega"
GENERATOR_VERSION = 6
SHIP_CLASS = "capital"
LENGTH_M = om.LENGTH_M
DRUM_SPIN_RAD_S = 0.1  # about a third of a g at the arms' bodies, a turn a minute as the show's
REST_DRUM_DEG = 90.0  # the rotating section at rest: its arms up and down, the kit's pose (M10-T68)
ATLAS_PX = 4096
# It draws 85 k triangles in two dozen parts, so a nearer level stands in for it from 7 km on, about 190 pixels long: cut on a grid twice as
# fine as the far mesh's, or its outline would show. It keeps what is bright on the bow: the bevel down each shield's front edge, 3 m wide,
# which flashes in the star's light, and the name board and the emblem. Both paint the forward thrusters' slots
# dark where their skin closes them: half a pixel wide where the far mesh takes over.
SHIELD_BEVELS = tuple(((min(side * 63.5, side * 66.4), -63.0, 185.0), (max(side * 63.5, side * 66.4), 57.0, 192.0)) for side in (1, -1))
FAR_LEVELS = (far_levels.FarLevel(lengths=4.1, triangles=24_000, cells=768, suffix="mid", kept=SHIELD_BEVELS, marks=True,
                                  openings=om.THRUSTER_MOUTHS), far_levels.FarLevel(openings=om.THRUSTER_MOUTHS))

# Blast energies (docs/assets-capital.md, "Sections, mounts and blasts": 5e6 J a point of D0; a capital's rows).
BLAST_J = {"magazine": 5.0e6 * 1800.0, "fuel": 5.0e6 * 1200.0, "reactor": 5.0e6 * 4500.0}
SECTIONS = (
    cap.Section("bow", "structure", 0.07),
    cap.Section("bridge", "bridge", 0.05),
    cap.Section("fuel", "fuel", 0.08, BLAST_J["fuel"]),
    cap.Section("spine_fore", "structure", 0.09),
    cap.Section("drum_hub", "habitat", 0.04, piece="drum"),
    cap.Section("hangar_r", "hangar", 0.10, piece="drum"),  # and its port twin, hangar_l
    cap.Section("magazine", "magazine", 0.10, BLAST_J["magazine"]),
    cap.Section("spine_aft", "structure", 0.08),
    cap.Section("reactor", "reactor", 0.14, BLAST_J["reactor"]),
    cap.Section("engine_r", "engine", 0.075),  # and its port twin, engine_l
)
# The hull's render sections (M10-T68's cut plan, 2026-12-03), so the far end of a 1.7 km hull draws coarse and what is out of view
# is culled. The cuts sit on joints, never through a bay or a mark: just aft of the command block, in the drum's span (where the
# fixed hull has nothing) and just aft of the housing's front. The drum turns and is short enough to stay whole.
HULL_SLICES = ("bow", "spine_fore", "midship", "stern")
HULL_SLICE_Z = (om.COMMAND_Z[1] + 1.0, 846.0, om.HOUSING_Z[0] + 5.0)
# The drum's crease band map at half size: its finer texels (0.77 m) keep the band's line there, and the class budget is saved 8 MB
# (the maintainer, Q121).
# Both pieces' color maps take the better compression: the usual one broke the even grey into faint pink, green and yellow patches.
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, walls_inside=True, high_quality_color=True),
          cap.PieceSpec("drum", ATLAS_PX, om.DRUM_PIVOT, (0.0, 0.0, 1.0), DRUM_SPIN_RAD_S, band_shrink=2, high_quality_color=True))
MAGAZINE_Z = (om.AFT_SPINE_Z[0], om.MAGAZINE_END_Z)
DRUM_SECTIONS = ("drum_hub", "hangar_r", "hangar_l")

TURRET_ARC = (-10.0, 90.0)  # T: a 200 degree cone round the mount's up
HEMISPHERE_DEG = 90.0
PULSE, PLASMA, BEAM, MISSILE, INTERCEPTOR = "ea_pulse_medium", "ea_plasma_heavy", "ea_sweep_beam", "ea_missile", "ea_interceptor"
UP, DOWN, RIGHT = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (1.0, 0.0, 0.0)
RUNNING_RED = (1.0, 0.22, 0.05)  # the show's red-orange
KEEL_LAMP_AT = (0.6, -200.1, 240.0)  # on the keel probe's underside (at y -200.2 there), set a little into it


# The pulse turrets' mounts (the Agamemnon's, Q103): a foot on the spine's deck and a platform standing out over its corner, the
# gun house on the platform. Across the spine (x, y; the top ones, the low ones mirrored): the foot's outline and the platform's
# corners; then the mount's half length. The houses themselves, and so the turrets' pivots, are the measured ones (guns.seats).
PULSE_FOOT = ((20.0, 54.0), (46.0, 54.0), (59.0, 63.5), (26.0, 63.5))
PULSE_PLATFORM, PULSE_MOUNT_HALF = ((36.0, 63.0), (77.0, 67.6)), 17.0
PLATFORM_CUT = 7.0  # its outer corners cut, as the model's
SEAT_SECTIONS = {"fore": "spine_fore", "mid": "magazine", "aft": "spine_aft"}


def _pulse_turret(seat: guns.Seat, s: Style) -> cp.Module:
    """A gun house the Agamemnon shows, as the pulse turret it is (no second turret drawn over it, the maintainer, 2026-12-03):
    the measured house, its mount's foot and platform a shape each, the turret's pivot and its seat on the house's middle."""
    sign, z, half, name = seat.up[1], float(seat.pivot[2]), PULSE_MOUNT_HALF, f"{seat.name}_r"
    foot = cs.convex("mount_foot", [(x, sign * y, zz) for x, y in PULSE_FOOT for zz in (z - half, z + half)], s, om.DARK, skin=cp.SKIN_FITTING)
    (x0, y0), (x1, y1) = PULSE_PLATFORM
    ya, yb = sorted((sign * y0, sign * y1))
    plan = ((x0, -half), (x1 - PLATFORM_CUT, -half), (x1, PLATFORM_CUT - half), (x1, half - PLATFORM_CUT), (x1 - PLATFORM_CUT, half), (x0, half))
    platform = cs.convex("mount_platform", [(x, y, z + dz) for x, dz in plan for y in (ya, yb)], s, om.DARK, skin=cp.SKIN_FITTING)
    house = guns.seat_module(seat, s)
    stand = cs.compound(name, [house, platform, foot])
    own = () if seat.name in PLASMA_HOUSES else (_gun_in_house(name, seat, PULSE, 20.0, s),)
    return dataclasses.replace(stand, hardpoints=(*own, _seat_point(seat)))


# The forward houses' two weapons: the heavy plasma's mounts there, starboard and port. Each house is the plasma's, the pulse guns go with it.
PLASMA_HOUSES = {"pulse_fore_top": ("plasma_top_1", "plasma_top_2"), "pulse_fore_low": ("plasma_low_1", "plasma_low_2")}


def _gun_in_house(name: str, seat: guns.Seat, weapon: str, length_m: float, s: Style, side: float = 1.0, **more: str) -> cp.Hardpoint:
    """A weapon's mount in the turret on a seat (``side`` -1: on its port twin)."""
    gun = weapons.turret_mount(name, length_m, s, elevation_deg=TURRET_ARC).hardpoints[0]
    params = {**gun.params, "weapon": weapon, **guns.turning(seat, side), **more}
    return dataclasses.replace(gun, position=guns.mount_at(seat) * (side, 1.0, 1.0), forward=np.array(seat.forward), up=np.array(seat.up), params=params)


def _seat_point(seat: guns.Seat) -> cp.Hardpoint:
    """Where a gun the model shows stands, for the mounts that ride on it (written to ``hardpoints.json``'s ``seats``)."""
    return cp.Hardpoint(f"seat_{seat.name}_r", cp.SEAT, guns.mount_at(seat), seat.forward, seat.up)


def weapon_modules(s: Style) -> list[cp.Module]:
    """Every weapon mount in its place and section (centre mounts and the starboard one of each pair)."""
    out: list[cp.Module] = []

    def add(section: str, m: cp.Module, side: str = cp.CENTRE) -> None:
        out.append(m.in_section(section).on_side(side))

    # Every loadout weapon sits on a gun the Agamemnon shows (the maintainer, round 6; docs/assets-capital.md, "Weapons on visible
    # guns"): the twelve gun houses fire the pulse bolts, the forward four also the heavy plasma; the bow housings' two barrels a
    # pulse cannon and a fore beam each, all locked ahead; the red pods the other interceptors and the missiles; the stern's barrels the aft beams and
    # the stern's interceptors. No mount stands where the model shows no gun.
    seats = {seat.name: seat for seat in guns.seats()}
    for name, seat in sorted(seats.items(), key=lambda item: item[0] not in PLASMA_HOUSES):  # the forward ring's first
        add(SEAT_SECTIONS[name.split("_")[1]], _pulse_turret(seat, s), cp.RIGHT)
    shared = []  # the forward houses' two weapons: the heavy plasma, whose houses they are, and the pulse guns
    for house, names in PLASMA_HOUSES.items():
        for name, side in zip(names, ("r", "l"), strict=True):
            sx = 1.0 if side == "r" else -1.0
            shared.append(_gun_in_house(name, seats[house], PLASMA, 24.0, s, sx))
            shared.append(_gun_in_house(f"{house}_{side}", seats[house], PULSE, 20.0, s, sx, housing_of=name))
    add("spine_fore", _carrier("plasma_on_gun_houses", sorted(shared, key=lambda h: h.params["weapon"] != PULSE), s))
    z_mid = guns.POD_GRIDS[1][2] + guns.POD_PITCH
    missiles = [weapons.missile_launcher(name, (3, 4), 5.0, s).mounted((sx * guns.POD_OUT, sy * guns.POD_ROW_Y, z_mid), (sx, 0.0, 0.0))
                .with_params(weapon=MISSILE).hardpoints[0] for name, sx, sy in (("missile_top", 1.0, 1.0), ("missile_low", -1.0, -1.0))]
    add("magazine", _carrier("missiles_on_pods", missiles, s))
    lens = _beam_at("beam_fore_r", 34.0, pods.BEAM_MUZZLE, RIGHT, (0.0, 0.0, -1.0), s)
    muzzle = np.array(pods.PULSE_MUZZLE)
    cannon = cp.Hardpoint("pulse_bow_r", cp.TURRET, muzzle, lens.forward, lens.up, {"weapon": PULSE, "barrel_m": 0.0, "barrels": 1})
    bow_points = [crossing.locked_ahead(lens), crossing.locked_ahead(cannon), cp.Hardpoint("seat_pulse_bow_r", cp.SEAT, muzzle, lens.forward, lens.up)]
    add("bow", _carrier("guns_on_bow_housing_r", bow_points, s), cp.RIGHT)
    grids = guns.POD_GRIDS
    add("spine_fore", _carrier("interceptor_on_pods_fore_r", [_interceptor("interceptor_fore_r", (guns.POD_OUT, guns.POD_ROW_Y, grids[0][2]), RIGHT, s)], s),
        cp.RIGHT)
    last = grids[2][2] + guns.POD_PITCH * (guns.POD_COUNT - 1)
    add("spine_aft", _carrier("interceptor_on_pods_aft_r", [_interceptor("interceptor_aft_r", (guns.POD_OUT, -guns.POD_ROW_Y, last), RIGHT, s)], s),
        cp.RIGHT)
    add("engine_r", stern_guns(s), cp.RIGHT)
    return out


# The stern's guns (the Agamemnon's): two 6 m barrels a side between the block and the cowl, firing aft: x, the barrels' y, their z.
STERN_GUN_X, STERN_GUN_Y, STERN_GUN_Z = 71.0, (4.5, -4.5), (1560.0, 1594.0)


def stern_guns(s: Style) -> cp.Module:
    """The two stern barrels (starboard; the port pair follows) between the block and the cowl: the aft beams and the stern's
    interceptors."""
    z0, z1 = STERN_GUN_Z
    parts, points = [], []
    for tag, y in zip(("top", "low"), STERN_GUN_Y, strict=True):
        parts.append(cs.round_body(f"stern_barrel_{tag}", (STERN_GUN_X, y, z0), (STERN_GUN_X, y, z1), [(0.0, 0.0), (0.0, 3.0), (z1 - z0, 3.0), (z1 - z0, 0.0)], s,
                                   s.material("barrel"), sides=12, skin=cp.SKIN_FITTING))
        points.append(_beam_at(f"beam_aft_{tag}_r", 30.0, (STERN_GUN_X, y, z1), RIGHT, (0.0, 0.0, 1.0), s))
    lift = float(_interceptor("probe", (0.0, 0.0, 0.0), RIGHT, s).position[0])  # how far out of its seat the mount's point stands
    points.append(_interceptor("interceptor_stern_r", (STERN_GUN_X + 3.0 - lift, STERN_GUN_Y[0], 0.5 * (z0 + z1)), RIGHT, s))  # on the upper barrel's face
    guns = cs.compound("stern_guns_r", parts)
    shapes = tuple(col.capsule_between(f"stern_guns_r_{k}", (STERN_GUN_X, y, z0 + 3.0), (STERN_GUN_X, y, z1 - 3.0), 3.0) for k, y in enumerate(STERN_GUN_Y))
    return dataclasses.replace(guns, shapes=shapes, hardpoints=tuple(points))


def _beam_at(name: str, length_m: float, lens: tuple[float, float, float], up: tuple[float, float, float], forward: tuple[float, float, float],
             s: Style) -> cp.Hardpoint:
    """A beam's mount with its lens on a visible gun's muzzle at ``lens``."""
    probe = weapons.beam_emitter(name, length_m, s, arc_deg=HEMISPHERE_DEG).mounted((0.0, 0.0, 0.0), up, forward).hardpoints[0]
    at = tuple(float(v) for v in np.asarray(lens) - np.asarray(probe.position))
    return weapons.beam_emitter(name, length_m, s, arc_deg=HEMISPHERE_DEG).mounted(at, up, forward).with_params(weapon=BEAM).hardpoints[0]


def _interceptor(name: str, at: tuple[float, float, float], facing: tuple[float, float, float], s: Style) -> cp.Hardpoint:
    """An interceptor's mount on a visible gun (its dome left out: the gun is the Agamemnon's)."""
    forward = (0.0, 1.0, 0.0) if abs(facing[2]) > 0.9 else (0.0, 0.0, -1.0)
    return weapons.interceptor_dome(name, 4.5, s).mounted(at, facing, forward).with_params(weapon=INTERCEPTOR).hardpoints[0]


CARRIER_M = 0.05  # a carrier block's half size: too small to see where the gun it hides in is a fitting now (M10-T68 rebuild)


CARRIERS = ("plasma_on_gun_houses", "missiles_on_pods", "guns_on_bow_housing", "interceptor_on_pods")  # the carriers' names begin so
CARRIER_REACH_M = 12.0  # a carrier block is seated on the hull's nearest corner within this


def _carrier(name: str, points: list[cp.Hardpoint], s: Style, seats: list | None = None) -> cp.Module:
    """Weapon mounts that share a visible gun built elsewhere: their hardpoints on small blocks, which shots pass through, each
    seated on the hull (``seats``; at the mount itself until :func:`_seat_carriers` finds them) so none floats."""
    places = {tuple(np.asarray(at, dtype=float)): None for at in seats or [h.position for h in points]}  # mounts at one place share a block
    blocks = [cs.box(f"{name}_{k}", tuple(np.asarray(at) - CARRIER_M), tuple(np.asarray(at) + CARRIER_M), s, om.DARK).part.mesh
              for k, at in enumerate(places)]
    return dataclasses.replace(guns.greeble(name, blocks, ""), hardpoints=tuple(points))


def _seat_carriers(modules: list[cp.Module], s: Style) -> list[cp.Module]:
    """Every carrier's blocks moved onto the nearest corner of the rest of the hull (the mounts stay where they are)."""
    rest = [m for m in modules if not m.name.startswith(CARRIERS)]
    corners = np.unique(np.concatenate([m.part.mesh.vertices for m in cp.with_twins(rest)]).round(4), axis=0)
    out = []
    for m in modules:
        if m.name.startswith(CARRIERS):
            seats = []
            for h in m.hardpoints:
                d = np.linalg.norm(corners - np.asarray(h.position), axis=1)
                k = int(np.argmin(d))
                seats.append(corners[k] if d[k] <= CARRIER_REACH_M else np.asarray(h.position))
            m = dataclasses.replace(_carrier(m.name, list(m.hardpoints), s, seats), section=m.section, side=m.side)
        out.append(m)
    return out


def light_modules() -> list[cp.Module]:
    """The running lights: red to port and green to starboard on the shields, white on the roof, the show's red-orange
    beacons at the keel and the stern."""
    lamp = fittings.lamp
    return [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), 400.0, 4.0).mounted((66.0, 47.0, 330.0), RIGHT).in_section("bow").on_side(cp.LONE),
        lamp("light_port", "port", (1.0, 0.05, 0.03), 400.0, 4.0).mounted((-66.0, 47.0, 330.0), (-1.0, 0.0, 0.0)).in_section("bow").on_side(cp.LONE),
        lamp("light_top", "top", (1.0, 1.0, 1.0), 400.0, 4.0).mounted((0.0, 83.0, 262.0), UP).in_section("bridge"),
        lamp("light_keel", "beacon", RUNNING_RED, 600.0, 4.0).mounted(KEEL_LAMP_AT, DOWN).in_section("bow").on_side(cp.LONE),
        lamp("light_stern", "beacon", RUNNING_RED, 600.0, 4.0).mounted((0.0, 71.0, 1640.0), UP).in_section("reactor"),
    ]


def _drum(s: Style, deg: float) -> list[cp.Module]:
    """The rotating section's modules: the hub, both arms and their lattice on the fore face, built at rest (arms up and down, the
    spec's pose) and turned ``deg - REST_DRUM_DEG`` about the spin axis."""
    parts = [*hub.modules(s), *arms.modules(s), *collars.drum_modules(s)]
    if deg == REST_DRUM_DEG:
        return parts
    turn = rotation_z(math.radians(deg - REST_DRUM_DEG))
    return [m.transformed(turn) for m in parts]


def style(look: str = DEFAULT_LOOK) -> cap.CapitalStyle:
    """The fleet's look in the Agamemnon pattern (Q98, ``styles/ea_omega.py``), the bay lined in grey metal."""
    return ea_omega_style(look)


def modules(look: str = DEFAULT_LOOK, drum_deg: float = REST_DRUM_DEG) -> list[cp.Module]:
    """Every module in its place and section (centre modules and the starboard one of each pair), bow to stern."""
    s = style(look).style
    hull = [*bow.modules(s), *pods.modules(s), *command.modules(s), *spine.modules(s), *collars.modules(s), *_drum(s, drum_deg),
            *housing.modules(s), *engines.modules(s), *guns.modules(s)]
    built = _seat_carriers(_on_parts([*hull, *weapon_modules(s), *light_modules(), *marks.lamps(s)]), s)
    return _marks_on_faces(_flat_corners(_no_buried(_no_flicker(set_back_flush_parts([_with_marks(m) for m in built])))))


FLOAT_GAP_M = 0.05  # no drawn piece further than this from the rest (the hull stays one piece)
BURIED_DROP = 0.85  # a piece this far inside another part's closed surface only shows what pokes through it: left out


def _no_buried(modules: list[cp.Module]) -> list[cp.Module]:
    """``modules`` without the pieces mostly buried in another part, whose bits poke through its faces (M10-T68's bleed-through
    pass, ``core/bleed.buried_pieces``); a piece buried whole is hidden and kept, a fitting seated in its plate is meant."""
    pieces, solids, labels = [], [], []
    for m in cp.with_twins(modules):
        tris = m.part.mesh.vertices[m.part.mesh.faces]
        lab = floating.parts(tris) if len(tris) else np.zeros(0, dtype=int)
        for k in range(int(lab.max()) + 1 if len(lab) else 0):
            piece = tris[lab == k]
            if len(piece) >= 4 and bleed.closed(piece):
                solids.append((m.name, piece))
        labels.append((m.name, lab))
    names = {m.name for m in modules if not m.shapes}  # a part with collision keeps its pieces, or its shapes would stand off it
    for name, lab in labels:
        if name not in names:
            continue
        tris = next(m for m in modules if m.name == name).part.mesh
        tris = tris.vertices[tris.faces]
        pieces += [(f"{name}#{k}", name, tris[lab == k]) for k in range(int(lab.max()) + 1 if len(lab) else 0)]
    drop: dict[str, set[int]] = {}
    for f in bleed.buried_pieces(pieces, solids, share=(BURIED_DROP, 1.0), poke_m2=0.0):
        name, k = f.piece.rsplit("#", 1)
        drop.setdefault(name, set()).add(int(k))
    lab_of = dict(labels)

    def without(dropped: dict[str, set[int]]) -> list[cp.Module]:
        out = []
        for m in modules:
            if not dropped.get(m.name):
                out.append(m)
                continue
            keep = ~np.isin(lab_of[m.name], sorted(dropped[m.name]))
            mesh = m.part.mesh
            mesh = dataclasses.replace(mesh, faces=mesh.faces[keep], face_material=mesh.face_material[keep],
                                       face_chart=None if mesh.face_chart is None else mesh.face_chart[keep],
                                       face_uv=None if mesh.face_uv is None else mesh.face_uv[keep])
            out.append(dataclasses.replace(m, part=dataclasses.replace(m.part, mesh=mesh)))
        return out

    # A piece another hangs from stays, or what hung from it would float (the hull stays one piece): put back only the dropped
    # pieces that touch a group come loose, and look again.
    tris_of = {(p[1], int(p[0].rsplit("#", 1)[1])): p[2] for p in pieces}
    flips = (np.array([1.0, 1.0, 1.0]), np.array([-1.0, 1.0, 1.0]), np.array([-1.0, -1.0, 1.0]))  # the piece, its port twin mirrored or turned
    while True:
        out = without(drop)
        tris = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in cp.with_twins(out)])
        group = floating.groups(tris, FLOAT_GAP_M)[floating.parts(tris)]
        back = set()
        for g in range(1, int(group.max()) + 1):
            mine = tris[group == g]
            lo, hi = mine.reshape(-1, 3).min(0) - FLOAT_GAP_M, mine.reshape(-1, 3).max(0) + FLOAT_GAP_M
            for name, ks in drop.items():
                for k in ks:
                    for flip in flips:
                        piece = tris_of[(name, k)] * flip
                        if np.any(piece.reshape(-1, 3).max(0) < lo) or np.any(piece.reshape(-1, 3).min(0) > hi):
                            continue
                        if floating.touching(mine, piece, FLOAT_GAP_M):
                            back.add((name, k))
                            break
        if not back:
            return out
        for name, k in back:
            drop[name].discard(k)


def _flat_corners(modules: list[cp.Module]) -> list[cp.Module]:
    """``modules`` shaded flat across their hard corners (``core/bleed.split_hard_corners``): a box welded for its chart no
    longer reads as a balloon, while a curve's shallow facets stay smooth."""
    out = []
    for m in modules:
        mesh = bleed.split_hard_corners(m.part.mesh)
        out.append(m if mesh is m.part.mesh else dataclasses.replace(m, part=dataclasses.replace(m.part, mesh=mesh)))
    return out


FLICKER_MARGIN_M = 0.005  # the game's meshes are single precision: a pair left just 2 cm apart at the drum's rim read as fighting


def _no_flicker(modules: list[cp.Module]) -> list[cp.Module]:
    """``modules`` with no two pieces left to z-fight, within a part or across parts (M10-T68's scan: fittings merged into one
    greeble part were never checked against each other; ``core/coplanar.separate_meshes``)."""
    meshes = coplanar.separate_meshes([m.part.mesh for m in modules], gap_m=coplanar.FLICKER_GAP_M + FLICKER_MARGIN_M)
    return [m if mesh is m.part.mesh else dataclasses.replace(m, part=dataclasses.replace(m.part, mesh=mesh)) for m, mesh in zip(modules, meshes, strict=True)]


MARK_REACH_M, MARK_PROUD_M = 8.0, 0.05


def _marks_on_faces(modules: list[cp.Module]) -> list[cp.Module]:
    """Every painted mark set on the outermost built face along its normal (within reach), so no fitting stands over it and it
    never floats in front of its panel: the name board, the letter, the stickers. A lit mark's lamp stays where it stands."""
    tris = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in cp.with_twins(modules)])
    lo, hi = tris.min(1), tris.max(1)
    out = []
    for m in modules:
        points = []
        for h in m.hardpoints:
            if h.kind == cp.MARK:
                at = _outermost(tris, lo, hi, h.position, h.forward)
                params = dict(h.params)
                if "glow" in params:  # its lamp is told from the mark's own place
                    side, up, off = params["glow"]["lamp"]
                    params["glow"] = {**params["glow"], "lamp": [side, up, round(off - float(np.dot(at - h.position, h.forward)), 3)]}
                h = dataclasses.replace(h, position=at, params=params)
            points.append(h)
        out.append(dataclasses.replace(m, hardpoints=tuple(points)))
    return out


def _outermost(tris: np.ndarray, lo: np.ndarray, hi: np.ndarray, at: np.ndarray, normal: np.ndarray) -> np.ndarray:
    """The last face a ray along ``normal`` through ``at`` leaves within reach either side, a little proud of it."""
    n = np.asarray(normal, dtype=float) / np.linalg.norm(normal)
    a, b = at - MARK_REACH_M * n, at + MARK_REACH_M * n
    box_lo, box_hi = np.minimum(a, b) - 0.01, np.maximum(a, b) + 0.01
    t = tris[np.all((hi >= box_lo) & (lo <= box_hi), axis=1)]
    if not len(t):
        return at
    e1, e2 = t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]
    d = b - a
    p = np.cross(d, e2)
    det = (e1 * p).sum(1)
    ok = np.abs(det) > 1e-12
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    s_ = a - t[:, 0]
    u = (s_ * p).sum(1) * inv
    q = np.cross(s_, e1)
    v = (q * d).sum(1) * inv
    w = (q * e2).sum(1) * inv
    hit = ok & (u >= 0) & (v >= 0) & (u + v <= 1) & (w >= 0) & (w <= 1)
    if not hit.any():
        return at
    return a + float(w[hit].max()) * d + MARK_PROUD_M * n


def _on_parts(modules: list[cp.Module]) -> list[cp.Module]:
    """The fittings that ride on a part rather than stand alone (no collision of their own, for the hull's shape budget): the bow
    lamp on the deck block's face above and beside the bay."""
    on: dict[str, list[cp.Module]] = {"command_fittings_bridge": [marks.bow_lamp()]}
    out = []
    for m in modules:
        for f in on.get(m.name, []):
            m = dataclasses.replace(m, part=dataclasses.replace(m.part, mesh=Mesh.concatenate([m.part.mesh, f.part.mesh])),
                                    hardpoints=(*m.hardpoints, *f.hardpoints))
        out.append(m)
    return out


def _with_marks(m: cp.Module) -> cp.Module:
    """The parts that wear paint marks or points of light: the starboard shield's vertical panel its name and emblem, the spine blocks
    their warning stickers, the bow's fittings the lamps on the bay's posts (``parts/ea_omega_marks.py``)."""
    (fore, fore_x, fore_z, _), (aft, aft_x, aft_z, _) = marks.STICKERS
    extra = {"shield_mid_r": (marks.name_mark(), marks.emblem_mark()), "spine_fore_core": marks.stickers(fore, fore_x, fore_z),
             "spine_aft_core": marks.stickers(aft, aft_x, aft_z), "bow_fittings_bow": marks.post_lamps()}
    if m.name not in extra:
        return m
    return dataclasses.replace(m, hardpoints=(*m.hardpoints, *extra[m.name]))


# The body origin's height and distance from the bow: the skin's own middle as it was before the drum's troughs were opened, kept through them.
MIDDLE = (-2.421261548206123, 780.9964659351278)


def markings(look: str = DEFAULT_LOOK, drum: tuple[str, ...] = (), hull: tuple[str, ...] = ()) -> tuple:
    """What the hull's maps bake beyond the plating: the floods' pools and, on the parts named ``drum``, the drum's
    lattices and machinery (the crease band is the style's, Q109)."""
    gray = ea_omega_style(look).style.material("hull").albedo
    return (*marks.flood_pools(), *relief.markings(drum, gray), *hull_relief.markings(hull, gray))


def spec(look: str = DEFAULT_LOOK, drum_deg: float = REST_DRUM_DEG) -> cap.CapitalSpec:
    built = tuple(modules(look, drum_deg))
    turning = {s.name for s in SECTIONS if s.piece == "drum"}
    drum = tuple(m.name for m in cp.with_twins(built) if m.section in turning) if drum_deg == REST_DRUM_DEG else ()  # drawn for the drum at rest
    hull = tuple(m.name for m in cp.with_twins(built) if m.section not in turning)
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=built,
        sections=SECTIONS,
        style=style(look),
        bridge=cap.Pose((0.0, 0.0, 180.0)),
        pieces=PIECES,
        jump_point=cap.JumpPoint(ahead_m=1500.0),
        notes=("the renegades' red X marks (M10-T02) are `mark` hardpoints with `only_faction`: the game draws them on a renegade ship",
               "the floods' pools of light and the big plates' darker edge band are baked into the hull's maps; the name, the Earth Alliance "
               "emblem and the warning stickers are marks the game draws sharp (M10-T68)"),
        markings=markings(look, drum, hull),
        origin=MIDDLE,
        far_levels=FAR_LEVELS,
    )


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Omega into ``ctx.out_dir``."""
    return cap.build(spec(str(ctx.option("look", DEFAULT_LOOK)), float(ctx.option("drum_deg", REST_DRUM_DEG))), ctx)


def _build_turret(hand: int) -> Callable[[BuildContext], AssetOutputs]:
    def made(ctx: BuildContext) -> AssetOutputs:
        paint = gun_style()
        return rigs.write_rig(ctx, turret.rig(hand, paint), paint, {}, turret.rig_shapes(hand))

    return made


build_turret_r, build_turret_l = _build_turret(1), _build_turret(-1)  # what turns on a gun house's ring, its heavy barrel right or left
BUILDERS = {turret.RIGS[1]: build_turret_r, turret.RIGS[-1]: build_turret_l}


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "REST_DRUM_DEG", "SECTIONS", "SHIP_CLASS", "build", "build_turret_l", "build_turret_r", "modules", "spec"]
