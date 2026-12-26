"""``ea_mining_transport``: the Earth Alliance mining transport, the liner's sister ship that opens over the rock it mines, on the
capital framework (``core/capital.py``). 632 m long closed and 716 m open, a capital by its budget class; unarmed.

The bow, the engines and the gears are the source model's own faces (``parts/ea_mining_transport_hull.py``); the sphere's two halves,
the hold between them and the pins are built (``parts/ea_mining_transport.py``). This file adds the running lights, names the damage
sections and says what moves:

* the ship's body is the **aft half** with the engines; the ``bow`` piece, everything ahead of the parting, slides ``OPEN_M`` forward
  in :data:`MOVE_S` seconds, and the ``pins`` half as far;
* the gears are five pieces that turn only while the ship stands open (``runs_open``).

Four docking collars stand on the collar's lower teeth, as the liner's do (``docking_ports`` in its hardpoints); it has no bay.

Options: ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

from ..core import capital as cap
from ..core import collision as col
from ..core import far_backing, far_mesh
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import ea_mining_transport as ship
from ..parts import ea_mining_transport_hull as hull
from ..parts import ea_mining_transport_source as source
from ..parts import ea_mining_transport_wear as wear
from ..styles import Style
from ..styles.ea_mining_transport import LIFT, PAINT, ea_mining_transport

ASSET_ID = "ea_mining_transport"
GENERATOR_VERSION = 2
SHIP_CLASS = "capital"
LENGTH_M = ship.LENGTH_M
MOVE_S = 40.0  # from closed to open, or back
ATLAS_PX, RING_PX, GEAR_PX, PINS_PX = 4096, 1024, 512, 512
AXIS = (0.0, 0.0, 1.0)

BLAST_J = {"reactor": 5.0e6 * 1500.0}
GEARS = ("gear_sun", "gear_ring", "gear_1", "gear_2", "gear_3")
SECTIONS = (
    cap.Section("bridge", "bridge", 0.05, piece="bow"),
    cap.Section("spine", "structure", 0.08, piece="bow"),
    cap.Section("face", "structure", 0.07, piece="bow"),
    cap.Section("sphere_fore", "structure", 0.24, piece="bow"),
    cap.Section("sphere_aft", "structure", 0.24),
    cap.Section("reactor", "reactor", 0.08, BLAST_J["reactor"]),
    cap.Section("engine_r", "engine", 0.06),  # and its port twin, engine_l
    cap.Section("pins", "structure", 0.02, piece="pins"),
    *(cap.Section(name, "structure", 0.02, piece=name) for name in GEARS),
)


def _pieces() -> tuple[cap.PieceSpec, ...]:
    middle, spins = (0.0, 0.0, ship.PART_Z), ship.gear_spins()
    at = dict(zip(("gear_1", "gear_2", "gear_3"), ship.planets(), strict=True))
    gears = (cap.PieceSpec(name, RING_PX if name == "gear_ring" else GEAR_PX, (*at.get(name, (0.0, 0.0)), 0.5 * sum(ship.GEARS_Z)), AXIS, spins[name], runs_open=True) for name in GEARS)
    return (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX), cap.PieceSpec("bow", ATLAS_PX, middle, AXIS, open_m=-ship.OPEN_M, move_s=MOVE_S),
            cap.PieceSpec("pins", PINS_PX, middle, AXIS, open_m=-ship.PINS_OPEN_M, move_s=MOVE_S), *gears)


PIECES = _pieces()
COLLISION = col.Budget(max_shapes=100, max_excess_m=2.5)  # the hold stays hollow, for the rock
COVER_TOLERANCE_M, COVER_REACH_M = 4.5, 16.0  # the bow's machinery and the frame's fittings are finer than their shapes
BRIDGE = (0.0, 55.0, 36.0)  # behind the saucer's lit front window
UP, RIGHT = (0.0, 1.0, 0.0), (1.0, 0.0, 0.0)
RUNNING_RED = (1.0, 0.22, 0.05)
WEAR = wear.HEAVY


def light_modules() -> list[cp.Module]:
    """The running lights, the liner's: red to port and green to starboard on the ring's flanks, white on the saucer's dome, a
    red-orange beacon at the keel of the face and on the engine frame's upper arm."""
    lamp = fittings.lamp
    side_z = ship.RING_Z[1] - 3.0
    side_x = ship.sphere_r(side_z) + 0.3
    return [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), 300.0, 3.0).mounted((side_x, 0.0, side_z), RIGHT).in_section("sphere_fore").on_side(cp.LONE),
        lamp("light_port", "port", (1.0, 0.05, 0.03), 300.0, 3.0).mounted((-side_x, 0.0, side_z), (-1.0, 0.0, 0.0)).in_section("sphere_fore").on_side(cp.LONE),
        lamp("light_top", "top", (1.0, 1.0, 1.0), 300.0, 2.0).mounted((0.0, 63.2, hull.DOME_Z), UP).in_section("bridge"),
        lamp("light_keel", "beacon", RUNNING_RED, 400.0, 3.0).mounted((0.0, -side_x, side_z), (0.0, -1.0, 0.0)).in_section("sphere_fore"),
        lamp("light_stern", "beacon", RUNNING_RED, 400.0, 3.0).mounted((0.0, 105.2, 480.0), UP).in_section("reactor"),
    ]


def modules(style: Style) -> list[cp.Module]:
    """Every module in its place and section."""
    return [*hull.modules(style), *ship.face(style), *ship.forward_half(style), *ship.aft_half(style), ship.pins(style), *light_modules()]


def spec(worn: wear.Wear = WEAR) -> cap.CapitalSpec:
    """The ship as worn as ``worn`` says."""
    style = ea_mining_transport()
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=tuple(modules(style.style)),
        sections=SECTIONS,
        style=style,
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        indoors={cap.HULL_PIECE: ship.in_hold(True), "bow": ship.in_hold(False)},
        markings=wear.markings(worn, PAINT["hull"], LIFT),
        far_care=far_mesh.FarCare(prepare=far_backing.with_backs),
        notes=("unarmed; no jump engine (it travels by the gates)",
               "it opens over the rock it mines: modeled closed, the bow slides forward and the pins half as far; the gears turn while it stands open",
               "four docking collars ahead of the rim's lower teeth (docking_ports); no bay"),
    )


def missing() -> str:
    """Why the source model cannot be read here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the mining transport into ``ctx.out_dir``."""
    return cap.build(spec(), ctx)


__all__ = ["ASSET_ID", "GEARS", "GENERATOR_VERSION", "LENGTH_M", "MOVE_S", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]
