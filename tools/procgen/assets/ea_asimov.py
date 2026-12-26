"""``ea_asimov``: the Earth Alliance Asimov-class liner (M10-T53, Q84) on the capital framework (``core/capital.py``). 600 m long,
a capital by its budget class; unarmed.

The hull is the source model's own faces (``parts/ea_asimov_hull.py``), but for the sphere's skin, the bowl, the collars and the shuttle
bay (``parts/ea_asimov.py``); this file adds the lights and names the damage sections. The loadout (``data/capitals/loadouts.json``, ``ea_asimov``) has no weapons or interceptors, and its two shuttles.
Four docking collars stand ahead of the rim's lower teeth (``docking_ports`` in its hardpoints, stage 2): a crew shuttle backs onto
one and mates by its stern hatch (``ShipDock`` in the game). The shuttle bay behind the hexagonal mouth (Q84, Q96) is a hall
inside the fixed core the band turns round, with a berth for a crew shuttle, one for a Kestrel and between them one for any visitor that
fits the mouth (``parts/ea_asimov.shuttle_bay``).

Sections: the bridge (the saucer), the spine, the forward face, the habitat band (its own piece, turning slowly about the axis),
the aft cap, the reactor (the engine frame and the middle nacelles) and an engine pair each side.

Options: ``variant`` (only ``liner``; T56 adds the luxury variant, whose sphere parts at the band's equator), and ``spacing``,
``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

from ..core import capital as cap
from ..core import collision as col
from ..core import far_backing, far_mesh
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import ea_asimov as asi
from ..parts import ea_asimov_hull as hull
from ..styles.ea_asimov import PATTERN, band_bars, ea_asimov

ASSET_ID = "ea_asimov"
GENERATOR_VERSION = 6  # 6: the hull drawn from the source model, the windows in a sunken band, a bigger bay with a berth for visitors; 5: dark nozzles and light bell rims; 4: far meshes with a back to the band and the bowl, which are drawn on their outer side alone
SHIP_CLASS = "capital"
LENGTH_M = asi.LENGTH_M
VARIANTS = ("liner",)
BAND_SPIN_RAD_S = 0.05  # a turn in about two minutes: slow, as the show's
ATLAS_PX = 4096

BLAST_J = {"reactor": 5.0e6 * 1500.0}
SECTIONS = (
    cap.Section("bridge", "bridge", 0.04),
    cap.Section("spine", "structure", 0.08),
    cap.Section("face", "structure", 0.14),
    cap.Section("habitat", "habitat", 0.40, piece="band"),
    cap.Section("sphere_aft", "structure", 0.14),
    cap.Section("reactor", "reactor", 0.08, BLAST_J["reactor"]),
    cap.Section("engine_r", "engine", 0.06),  # and its port twin, engine_l
)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, backs=True), cap.PieceSpec("band", ATLAS_PX, asi.BAND_PIVOT, (0.0, 0.0, 1.0), BAND_SPIN_RAD_S))
COLLISION = col.Budget(max_shapes=100, max_excess_m=2.5)  # the bowl's sectored terraces, the collar's teeth, the shapes round the open mouth and the bay's hall
BRIDGE = (0.0, 58.0, 36.0)  # behind the saucer's lit front window
UP, RIGHT = (0.0, 1.0, 0.0), (1.0, 0.0, 0.0)
RUNNING_RED = (1.0, 0.22, 0.05)


def light_modules() -> list[cp.Module]:
    """The running lights: red to port and green to starboard on the ring's flanks, white on the saucer's dome, a
    red-orange beacon at the keel of the face and on the engine frame's upper arm."""
    lamp = fittings.lamp
    side_z = PATTERN.ring_end_z - 3.0  # on the ring: the skin behind it turns
    side_x = asi.sphere_r(side_z) + 0.3
    return [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), 300.0, 3.0).mounted((side_x, 0.0, side_z), RIGHT).in_section("face").on_side(cp.LONE),
        lamp("light_port", "port", (1.0, 0.05, 0.03), 300.0, 3.0).mounted((-side_x, 0.0, side_z), (-1.0, 0.0, 0.0)).in_section("face").on_side(cp.LONE),
        lamp("light_top", "top", (1.0, 1.0, 1.0), 300.0, 2.0).mounted((0.0, 63.2, hull.DOME_Z), UP).in_section("bridge"),
        lamp("light_keel", "beacon", RUNNING_RED, 400.0, 3.0).mounted((0.0, -asi.sphere_r(side_z) - 0.3, side_z), (0.0, -1.0, 0.0)).in_section("face"),
        lamp("light_stern", "beacon", RUNNING_RED, 400.0, 3.0).mounted((0.0, 100.6, 492.0), UP).in_section("reactor"),
    ]


def modules(variant: str = "liner") -> list[cp.Module]:
    """Every module in its place and section (centre modules and the starboard one of each pair)."""
    if variant not in VARIANTS:
        raise ValueError(f"ea_asimov has no variant {variant!r}; it has {list(VARIANTS)}")
    s = ea_asimov().style
    return [*hull.modules(s, asi.BOWL_FLOOR_Z), *asi.forward_face(s, PATTERN), asi.shuttle_bay(s), *asi.docking_collars(s), *asi.band(s, PATTERN), *asi.aft_cap(s), *light_modules()]


def spec(variant: str = "liner") -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=tuple(modules(variant)),
        sections=SECTIONS,
        style=ea_asimov(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=COLLISION,
        far_care=far_mesh.FarCare(prepare=far_backing.with_backs, backs=True),
        piece_surface={"band": {"band_bars": band_bars()}},
        notes=("unarmed; no jump engine (it travels by the gates)",
               "four docking collars ahead of the rim's lower teeth (docking_ports); the shuttle bay behind the hexagonal mouth holds a crew shuttle, a Kestrel and a visitor"),
    )


def missing() -> str:
    """Why the source model cannot be read here, or an empty string."""
    return hull.source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the liner into ``ctx.out_dir``."""
    return cap.build(spec(str(ctx.option("variant", "liner"))), ctx)


__all__ = ["ASSET_ID", "BAND_SPIN_RAD_S", "GENERATOR_VERSION", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "VARIANTS", "build", "missing", "modules", "spec"]
