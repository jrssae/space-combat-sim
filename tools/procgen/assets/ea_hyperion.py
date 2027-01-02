"""``ea_hyperion``: the Earth Alliance Hyperion-class heavy cruiser on the capital framework (``core/capital.py``;
docs/assets-capital/ships/ea_hyperion.md), ``ea_hyperion_cannon``, its roof cannon's tilting part, and ``ea_hyperion_dome_small``,
``_deck`` and ``_flank``, what turns on its dome turrets. 1 188 m from the antenna rods' tips to the bells. A different class from the Omega: its own parts and its
own style (``styles/ea_hyperion.py``), with the fleet's shared features (red-lit bays, the renegades' red X, the loadout check).

The structure is ``parts/ea_hyperion.py``; this file stands the guns on it and names the damage sections. The guns:

* 2 heavy plasma cannons on the bow's roof, two stacked barrels each, hinged up and down; the ship turns to aim them. What tilts is a
  model of its own, which the mount's ``rig`` names, and its ``arc`` says how far it goes;
* 2 beams in the fronts of the stubby side wings, crossing on the target;
* 2 medium plasma dome turrets, one on each flank; on every dome the hood turns and the barrels tilt, models of their own by the dome's size;
* 4 light pulse turrets: the crown's, the deck's and the engine block's domes and the aft drum under the tower;
* 2 interceptors: the module's dome and the fore drum under the tower;
* 4 vertical torpedo tubes under round covers on the module's roof;
* three single-Starfury bays in each flank of the hangar bump, and a docking port for one shuttle on the tower's aft face.

Sections: bow, magazine (the forward hull's aft part and the side wings), bridge (the tower), the hangar bays either side, the truss, the reactor
(the module), the aft spine, the fuel tanks either side and the engines.

Options: ``look`` (``styles/ea_hyperion.LOOKS``), ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import functools
from collections.abc import Callable

from ..core import capital as cap
from ..core import coplanar
from ..core.bleed import split_hard_corners
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_gun_rigs as rigs
from ..parts import ea_hyperion as hy
from ..parts import ea_hyperion_guns as guns
from ..parts.capital_flush import set_back_flush_parts
from ..parts.ea_hyperion_dims import BLOCK_Y, DECK_TOP, MODULE_Y
from ..parts.ea_hyperion_tower import CROWN_DRUM_TOP, CROWN_Z, DRUM_FOOT, DRUM_ZS
from ..styles import Style
from ..styles.ea_hyperion import COAT, DEFAULT_LOOK, ea_hyperion, gun_style

ASSET_ID = "ea_hyperion"
GENERATOR_VERSION = 4  # 4: what turns on the domes is a model of its own
SHIP_CLASS = "capital"
LENGTH_M = hy.LENGTH_M
ATLAS_PX = 4096

# Blast energies (docs/assets-capital.md, "Sections, mounts and blasts": 5e6 J a point of D0; a capital's rows).
BLAST_J = {"magazine": 5.0e6 * 1000.0, "fuel": 5.0e6 * 700.0, "reactor": 5.0e6 * 2600.0}
SECTIONS = (
    cap.Section("bow", "structure", 0.12),
    cap.Section("magazine", "magazine", 0.12, BLAST_J["magazine"]),
    cap.Section("bridge", "bridge", 0.07),
    cap.Section("hangar_r", "hangar", 0.05),  # and its port twin, hangar_l
    cap.Section("truss", "structure", 0.09),
    cap.Section("reactor", "reactor", 0.15, BLAST_J["reactor"]),
    cap.Section("spine_aft", "structure", 0.08),
    cap.Section("fuel_r", "fuel", 0.04, BLAST_J["fuel"]),  # and its port twin, fuel_l
    cap.Section("engines", "engine", 0.19),
)
# The hull's render sections, so the far end of a long hull draws coarse: cut clear of the bays, the marks and the turrets. Each cut
# crosses closed shells only: the walls that hide a joint hang 6 m into the hull (core/sections.skirts), and cut from a thin bar they
# would stand in the open beside it, many in one plane, and flash.
HULL_SLICES = ("fore", "midship", "stern")
HULL_SLICE_Z = (411.0, 812.0)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, high_quality_color=True),)

COVER_TOLERANCE_M, COVER_REACH_M = 1.5, 4.0  # the reach: half the width of the painted lines and plates that lie on the skin

PULSE, PLASMA_MEDIUM, PLASMA_HEAVY = "ea_pulse_light", "ea_plasma_medium", "ea_plasma_heavy"
PARTICLE, TORPEDO, INTERCEPTOR = "ea_particle_cannon", "ea_torpedo", "ea_interceptor"
Vec3 = tuple[float, float, float]
UP, DOWN, RIGHT, FORE, AFT = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, -1.0), (0.0, 0.0, 1.0)


def weapon_modules(s: Style) -> list[cp.Module]:
    """Every weapon mount in its place and section (centre mounts and the starboard one of each pair)."""

    def dome(section: str, weapon: str, name: str, radius: float, at: Vec3, up: Vec3, forward: Vec3 = FORE) -> list[tuple[str, cp.Module, str]]:
        m = guns.dome_turret(name, radius, s, cp.INTERCEPTOR if weapon == INTERCEPTOR else cp.TURRET).mounted(at, up, forward)
        rest = 180.0 if forward == AFT else 0.0  # bearings count from dead ahead
        points = tuple(dataclasses.replace(h, params={**h.params, "rig_up": list(up), "arc": {**h.params["arc"], "rest_deg": rest}}) for h in m.hardpoints)
        return [(section, dataclasses.replace(m, hardpoints=points), weapon)]

    centre = [
        *dome("bridge", PULSE, "pulse_tower", 15.6, (0.0, CROWN_DRUM_TOP - 0.2, CROWN_Z), UP),
        *dome("magazine", PULSE, "pulse_deck", 21.3, (0.0, DECK_TOP[-1][1] - 0.2, 346.3), UP),
        *dome("reactor", INTERCEPTOR, "interceptor_module", 21.3, (0.0, MODULE_Y[1] - 0.2, 853.0), UP),
        *dome("engines", PULSE, "pulse_engines", 21.3, (0.0, BLOCK_Y[1] - 0.2, 1118.0), UP),
        *dome("bridge", INTERCEPTOR, "interceptor_keel", 15.0, (0.0, DRUM_FOOT + 0.2, DRUM_ZS[0]), DOWN),
        *dome("bridge", PULSE, "pulse_keel", 15.0, (0.0, DRUM_FOOT + 0.2, DRUM_ZS[1]), DOWN, AFT),
    ]
    right = [
        *dome("magazine", PLASMA_MEDIUM, "plasma_flank_r", 23.0, (77.0, -4.8, 349.5), RIGHT),
        ("bow", guns.roof_cannon("plasma_heavy_r", s), PLASMA_HEAVY),
        ("magazine", guns.beam_emitter("particle_r", s), PARTICLE),
        *(("reactor", guns.torpedo_cover(f"torpedo_{k + 1}_r", place, s), TORPEDO) for k, place in enumerate(guns.COVER_AT)),
    ]
    return [m.with_params(weapon=w).in_section(sec).on_side(side) for rows, side in ((centre, cp.CENTRE), (right, cp.RIGHT)) for sec, m, w in rows]


def _no_flicker(modules: list[cp.Module]) -> list[cp.Module]:
    """``modules`` with no two pieces left to z-fight, within a part or across parts; the margin is for the files' single precision."""
    meshes = coplanar.separate_meshes([m.part.mesh for m in modules], gap_m=coplanar.FLICKER_GAP_M + 0.005)
    return [m if mesh is m.part.mesh else dataclasses.replace(m, part=dataclasses.replace(m.part, mesh=mesh)) for m, mesh in zip(modules, meshes, strict=True)]


@functools.lru_cache(maxsize=2)
def _drawn(look: str) -> tuple[cp.Module, ...]:
    s = ea_hyperion(look).style
    parts = _no_flicker(set_back_flush_parts([*hy.structure(s), *weapon_modules(s)]))
    return tuple(dataclasses.replace(m, part=dataclasses.replace(m.part, mesh=split_hard_corners(m.part.mesh))) for m in parts)


def modules(look: str = DEFAULT_LOOK) -> list[cp.Module]:
    """Every module in its place and section (centre modules and the starboard one of each pair)."""
    return list(_drawn(look))


def spec(look: str = DEFAULT_LOOK) -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=tuple(modules(look)),
        sections=SECTIONS,
        style=ea_hyperion(look),
        bridge=cap.Pose((0.0, 110.0, 474.0)),
        pieces=PIECES,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        jump_point=cap.JumpPoint(ahead_m=1000.0),
        notes=("the roof cannons' tilting parts and the domes' hoods and barrels are the models their mounts' `rig` names; the hull holds the cheeks and the domes",
               "the renegades' red X marks (M10-T02) are `mark` hardpoints with `only_faction`: the game draws them on a renegade ship",
               "the floods' pools of light are baked into the hull's maps; the Earth Alliance emblem on the tower's flanks is a picture mark the "
               "game draws as a sharp decal, lit as the pools are"),
        markings=tuple(hy.flood_pools()),
    )


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Hyperion into ``ctx.out_dir``."""
    return cap.build(spec(str(ctx.option("look", DEFAULT_LOOK))), ctx)


def build_cannon(ctx: BuildContext) -> AssetOutputs:
    """Generate the roof cannon's tilting part into ``ctx.out_dir``."""
    style = gun_style()
    return rigs.write_rig(ctx, guns.cannon_rig(style), style, COAT, {rigs.TILTING: guns.cannon_shapes()})


def _build_dome(radius: float) -> Callable[[BuildContext], AssetOutputs]:
    def made(ctx: BuildContext) -> AssetOutputs:
        style = gun_style()
        return rigs.write_rig(ctx, guns.dome_rig(radius, style), style, COAT, guns.dome_shapes(radius))

    return made


build_dome_small, build_dome_deck, build_dome_flank = (_build_dome(r) for r in guns.DOME_RIGS)  # what turns on a dome turret
BUILDERS = dict(zip(guns.DOME_RIGS.values(), (build_dome_small, build_dome_deck, build_dome_flank), strict=True))


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "build_cannon", "build_dome_deck", "build_dome_flank", "build_dome_small", "modules", "spec", "weapon_modules"]
