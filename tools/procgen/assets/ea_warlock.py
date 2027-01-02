"""``ea_warlock`` (1 992 m): the Earth Alliance Warlock-class destroyer, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/ea_warlock.md), and the three turrets that turn on it, ``ea_warlock_big_turret`` and
``ea_warlock_small_turret_r`` and ``_l``.

The hull's big shapes are ``parts/ea_warlock_hull.py``: a fan model's own faces (under Git LFS in ``assets/source/ea_warlock``), thinned,
without its turrets and without the fittings it draws thick enough to print. What stands there instead, at a ship's size, is
``parts/ea_warlock_fittings.py``. The guns are ``parts/ea_warlock_guns.py``'s, on the model's own seats:

* 2 heavy particle cannons fixed ahead: the two big drums side by side over the launch bay. The long barrel over the bow and the boom under it fire
  nothing;
* 12 big twin turrets (6 railguns, 6 medium plasma) and 24 small ones (12 interceptors, 12 light particle cannons), each a model of
  its own: the mount's ``rig`` names it and its ``arc`` says how far it goes;
* 12 torpedo tubes, six in each side pod's face; the torpedo that shows in a loaded one is ``ea_warlock_torpedo``;
* 3 bays (``parts/ea_warlock_bays.py``): the launch bay in the bow, which the 12 Starfuries leave by, and a recovery bay in each flank,
  which they come home to and shuttles and visitors use.

The drive is a mix: six ordinary engines astern push it, and it turns and slides by its gravity drive, which shows nothing.

Sections: cannons (the long barrel and the boom), bridge (the upper bow), hangar (the lower fore hull), fore and core (the hull's middle), a
magazine in each torpedo pod, aft (with the fins), neck (fuel), reactor (the engine block) and engines (the bells).

Options: ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``) and the turrets' ``model_atlas_px``.
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.mesh import Mesh
from ..core.textured_mesh import import_sidecar
from ..parts import capital as cp
from ..parts import capital_gun_rigs as rigs
from ..parts import ea_warlock_bays as bays
from ..parts import ea_warlock_fittings as fittings
from ..parts import ea_warlock_guns as guns
from ..parts import ea_warlock_hull as hull
from ..parts import ea_warlock_paint as paint
from ..parts import ea_warlock_source as source
from ..styles.ea_warlock import COAT, LAMP_GREEN, LAMP_RED, WINDOW_AMBER, WINDOW_WHITE, ea_warlock, trim_paints, turret_style

ASSET_ID = "ea_warlock"
GENERATOR_VERSION = 3
SHIP_CLASS = "dreadnought"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096
FINE_MAPS = ("albedo", "emissive")  # the maps imported with the better compression, twice the size
# Blast energies (docs/assets-capital/shared.md, "Sections, mounts and blasts": 5e6 J a point of D0; a dreadnought's rows, the
# magazine's shared by the two pods).
BLAST_J = {"magazine": 5.0e6 * 1200.0, "fuel": 5.0e6 * 1800.0, "reactor": 5.0e6 * 7500.0}
SECTIONS = (
    cap.Section("cannons", "structure", 0.05),
    cap.Section("bridge", "bridge", 0.08),
    cap.Section("hangar", "hangar", 0.14),
    cap.Section("fore", "habitat", 0.12),
    cap.Section("core", "structure", 0.16),
    cap.Section("magazine_r", "magazine", 0.04, BLAST_J["magazine"]),  # and its port twin, magazine_l
    cap.Section("aft", "structure", 0.13),
    cap.Section("neck", "fuel", 0.05, BLAST_J["fuel"]),
    cap.Section("reactor", "reactor", 0.12, BLAST_J["reactor"]),
    cap.Section("engines", "engine", 0.07),
)
# Its own jump point opens this far ahead of the boom's tip.
JUMP_POINT = cap.JumpPoint(ahead_m=2400.0)
BRIDGE = (0.0, 100.0, 420.0)  # behind the upper bow's armor; no view is drawn from it

# The hull's render sections, so the far end of a 2 km hull draws coarse and what is out of view is culled: cut in the gaps
# between the armor plates and just behind the engine block's face; the walls hung in a cut stay inside what it cuts.
HULL_SLICES = ("bow", "midship", "aft", "stern")
HULL_SLICE_Z = (535.0, 1172.0, 1625.0)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, walls_inside=True),)
COLLISION = col.Budget(max_shapes=64, max_excess_m=2.5)
COVER_TOLERANCE_M, COVER_REACH_M = 1.5, 15.0  # within the reach: the gaps between the flank's braces and under the armor's overhang, which one hull spans


def points() -> list[cp.Hardpoint]:
    """Every hardpoint the hull carries but its engines and its bays: the turrets on their seats, the fixed guns, the marks and the lamps."""
    return [*guns.turret_points(), *guns.fixed_points(), *paint.points(LAMP_RED, LAMP_GREEN, fittings.kit()[1])]


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    s = ea_warlock().style
    return (*hull.modules(s, points(), paint.armor()), *fittings.modules(s), *paint.lamps(s), *bays.launch_bay(s), *bays.recovery_bays(s))


def modules() -> list[cp.Module]:
    """Every module in its place and section."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=ea_warlock(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        jump_point=JUMP_POINT,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("the turrets are the models their mounts' `rig` names; the hull holds only the seats they stand on",),
        markings=paint.markings(trim_paints(), WINDOW_WHITE, WINDOW_AMBER),
    )


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Warlock into ``ctx.out_dir``. Its color and glow maps take the better compression: the usual one turns dark grays
    pink and green block by block."""
    out = cap.build(spec(), ctx)
    fine = {f"{ASSET_ID}_{key}{low}.png.import": key for key in FINE_MAPS for low in ("", "_low")} | {f"{ASSET_ID}_detail_albedo.png.import": "albedo"}
    for path in out.files:
        if path.name in fine:
            path.write_text(import_sidecar(fine[path.name], high_quality=True), encoding="utf-8", newline="\n")
    return out


def _build_turret(ctx: BuildContext, kind: str, hand: int = 1) -> AssetOutputs:
    style = turret_style()
    return rigs.write_rig(ctx, guns.rig(kind, style, hand), style, COAT, guns.shapes(kind, hand))


def build_big_turret(ctx: BuildContext) -> AssetOutputs:
    """Generate the big twin turret into ``ctx.out_dir``."""
    return _build_turret(ctx, guns.BIG)


def build_small_turret_r(ctx: BuildContext) -> AssetOutputs:
    """Generate the small turret with its barrel on its right into ``ctx.out_dir``."""
    return _build_turret(ctx, guns.SMALL, 1)


def build_small_turret_l(ctx: BuildContext) -> AssetOutputs:
    """Generate the small turret with its barrel on its left into ``ctx.out_dir``."""
    return _build_turret(ctx, guns.SMALL, -1)


def build_torpedo(ctx: BuildContext) -> AssetOutputs:
    """Generate the torpedo in a tube into ``ctx.out_dir``."""
    style = turret_style()
    rig = guns.round_rig(style)
    around = col.box_around("head", Mesh.concatenate([m for n in rig.nodes for _, m in n.meshes]).vertices)
    return rigs.write_rig(ctx, rig, style, COAT, {rigs.TURNING: (around,)})


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "build_big_turret", "build_small_turret_l",
           "build_small_turret_r", "build_torpedo", "missing", "modules", "points", "spec"]
