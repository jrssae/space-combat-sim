"""``ea_nova`` (1 455 m): the Earth Alliance Nova-class dreadnought, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/ea_nova.md), and the three gun pairs that turn on it, ``ea_nova_swivel_pair``, ``ea_nova_interceptor_pair``
and ``ea_nova_hangar_pair``.

The hull is ``parts/ea_nova_hull.py``: an older fan model's own faces (under Git LFS in ``assets/source/ea_nova``), its round parts with
more sides, with its sections, collision, launch bay and engines laid out on the measured shells. The model has no guns:
``parts/ea_nova_guns.py`` stands a pair of single-barrel guns on each of its eighteen empty gun places. The loadout is
``data/capitals/loadouts.json``, ``ea_nova``: each mount's ``weapon`` names what stands on it.

* 4 fixed pairs facing the bow (the armour, the flank wings), part of the hull;
* 2 hangar pairs, 4 fore and 4 aft pairs of swivelling pulse cannons and 4 mid pairs of interceptors, whose turning parts are models of their
  own: the mount's ``rig`` names the model and its ``arc`` says how far it turns;
* 1 launch bay facing the bow from the bridge tube's front, above the retro thrusters, for all 24 Starfuries.

The marks and lamps are ``parts/ea_nova_marks.py``'s. The Nova uses jump gates: it has no jump point of its own.

Sections: bow (the armour, boom and keel), bridge, fuel (the tankage and retro thrusters), the fore spine, the hangar block, the mid
spine, the aft spine, the reactor (the engine housing) and an engine pair each side.

Options: ``lightness`` (``styles/ea_nova.LIGHTNESS``), and ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import functools
from pathlib import Path

from ..core import capital as cap
from ..core import collision as col
from ..core.chunks import ChunkCut
from ..core.civilian import DETAIL_LEVELS, texel_of
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.manifest import build_manifest, write_manifest
from ..core.obj import write_obj
from ..core.textured_mesh import TexturedPart, import_sidecar, phase_steps, write_textured_mesh
from ..parts import capital as cp
from ..parts import ea_nova_guns as guns
from ..parts import ea_nova_hull as hull
from ..parts import ea_nova_marks as marks
from ..parts import ea_nova_source as source
from ..parts import grid_turret_kit as kit
from ..styles.ea_nova import COAT, DEFAULT_LIGHTNESS, ea_nova, pair_style, retro_lamp, trim_paints

ASSET_ID = "ea_nova"
GENERATOR_VERSION = 4
SHIP_CLASS = "capital"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096
PAIR_PIECE = "pair"  # the collision piece of a turning pair's model: what its mount's body is made of in the game
FINE_MAPS = ("albedo", "emissive")  # the maps imported with the better compression, twice the size

# Blast energies (docs/assets-capital.md, "Sections, mounts and blasts": 5e6 J a point of D0; a capital's rows).
BLAST_J = {"fuel": 5.0e6 * 1200.0, "reactor": 5.0e6 * 4500.0}
SECTIONS = (
    cap.Section("bow", "structure", 0.07),
    cap.Section("bridge", "bridge", 0.06),
    cap.Section("fuel", "fuel", 0.06, BLAST_J["fuel"]),
    cap.Section("spine_fore", "structure", 0.13),
    cap.Section("hangar", "hangar", 0.14),
    cap.Section("spine_mid", "structure", 0.08),
    cap.Section("spine_aft", "structure", 0.09),
    cap.Section("reactor", "reactor", 0.17, BLAST_J["reactor"]),
    cap.Section("engine_r", "engine", 0.10),  # and its port twin, engine_l
)
# The hull's render sections, so the far end of a 1.4 km hull draws coarse and what is out of view is culled: cut behind the armour and
# the flank wings, at the hangar block's back and where the spine meets the housing; never through the bay or a mark.
HULL_SLICES = ("bow", "fore", "midship", "stern")
HULL_SLICE_Z = (392.0, 717.6, 1067.2)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, walls_inside=True),)
COLLISION = col.Budget(max_shapes=64, max_excess_m=2.5)
COVER_TOLERANCE_M, COVER_REACH_M = 1.5, 9.0  # within the reach: the brackets' windows, the bridge decks' open fronts and the 12 m deep engine throats
# Where its body's origin lies (y, z): what it turns about and its fighters stand round. It stays put here because the surface's centroid
# counts the guns' fine samples: it would lie 29 m further aft since the fore brackets' guns are models of their own.
ORIGIN = (-1.919, 648.142)
BRIDGE = (0.5, 36.0, 188.0)  # on the deck over the launch bay, looking out of the bow


@functools.lru_cache(maxsize=4)
def _drawn(lightness: str) -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process for each lightness."""
    s = ea_nova(lightness).style
    return (*hull.modules(s, marks.marks_on), *guns.guns(s), *marks.lamps(), *marks.brackets(s), *marks.running_lights())


def modules(lightness: str = DEFAULT_LIGHTNESS) -> list[cp.Module]:
    """Every module in its place and section (the model's own a side each, the guns' starboard ones)."""
    return list(_drawn(lightness))


def spec(lightness: str = DEFAULT_LIGHTNESS) -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(lightness),
        sections=SECTIONS,
        style=ea_nova(lightness),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        origin=ORIGIN,
        notes=("the renegades' red X marks are `mark` hardpoints with `only_faction`: the game draws them on a renegade ship",
               "the swivel and hangar pairs' turning parts are the models their mounts' `rig` names; the hull holds only their bases and frames"),
        markings=(*marks.flood_pools(), *hull.markings(trim_paints(), retro_lamp())),
    )  # fmt: skip


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Nova into ``ctx.out_dir``. Its color and glow maps take the better compression: the usual one turns its dark greys
    pink and green block by block."""
    out = cap.build(spec(str(ctx.option("lightness", DEFAULT_LIGHTNESS))), ctx)
    fine = {f"{ASSET_ID}_{key}{low}.png.import": key for key in FINE_MAPS for low in ("", "_low")} | {f"{ASSET_ID}_detail_albedo.png.import": "albedo"}
    for path in out.files:
        if path.name in fine:
            path.write_text(import_sidecar(fine[path.name], high_quality=True), encoding="utf-8", newline="\n")
    return out


def _build_pair(ctx: BuildContext, rig: kit.Rig) -> AssetOutputs:
    """Write a turning pair into ``ctx.out_dir``: the textured mesh of the whole pair, one cut per node about its own origin, the
    fallback OBJ and the manifest with its ``turret`` entry. It wears the hull's paint and matte finish without its near tile."""
    out_dir = Path(ctx.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    named = [(name, mesh) for n in rig.nodes for name, mesh in n.meshes]
    whole = Mesh.concatenate([mesh for _, mesh in named])
    files = write_obj(out_dir / f"{rig.asset_id}.obj", whole, rig.asset_id, (f"{rig.asset_id} generator v{rig.version} seed {ctx.seed}",))
    parts = [TexturedPart(mesh, phase_steps(name, False), (), name) for name, mesh in named]
    atlas_px = int(ctx.option("model_atlas_px", rig.atlas_px))
    cuts = [ChunkCut(n.name, tuple(name for name, _ in n.meshes), tuple(float(v) for v in n.origin)) for n in rig.nodes]
    paths, section = write_textured_mesh(out_dir, rig.asset_id, parts, pair_style(), atlas_px=atlas_px, texel_m=texel_of(parts, atlas_px), seed=ctx.seed, occlusion=True,
                                         normal_scale=1, chunks=cuts, grid=False, detail_levels=DETAIL_LEVELS, high_quality_keys=("albedo",))  # fmt: skip
    for surface in section["surfaces"]:
        surface["coat"] = dict(COAT)
    lo, hi = whole.bounds()
    size = {"height": round(float(hi[1] - lo[1]), 3), "span": round(float(hi[0] - lo[0]), 3), "depth": round(float(hi[2] - lo[2]), 3)}
    manifest = build_manifest(asset_id=rig.asset_id, generator_version=rig.version, seed=ctx.seed, aabb_min=lo, aabb_max=hi, centroid_offset=(0.0, 0.0, 0.0),
                              files={"obj": f"{rig.asset_id}.obj", "mesh": section["file"]}, extra={"dimensions_m": size, "mesh": section, "turret": rig.entry(section),
                                     "collision": col.section({PAIR_PIECE: guns.pair_shapes(rig.asset_id)})})  # fmt: skip
    return AssetOutputs(rig.asset_id, out_dir, manifest, (*files, *paths, write_manifest(out_dir, manifest)), ())


def build_swivel_pair(ctx: BuildContext) -> AssetOutputs:
    """Generate the swivel pair's turning parts into ``ctx.out_dir``."""
    return _build_pair(ctx, guns.swivel_rig(pair_style()))


def build_interceptor_pair(ctx: BuildContext) -> AssetOutputs:
    """Generate the interceptor pair's turning parts into ``ctx.out_dir``."""
    return _build_pair(ctx, guns.swivel_rig(pair_style(), guns.INTERCEPTOR_RIG))


def build_hangar_pair(ctx: BuildContext) -> AssetOutputs:
    """Generate the hangar pair's turning parts into ``ctx.out_dir``."""
    return _build_pair(ctx, guns.hangar_rig(pair_style()))


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "build_hangar_pair", "build_interceptor_pair", "build_swivel_pair", "missing", "modules", "spec"]
