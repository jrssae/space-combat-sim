"""``varn_exile`` (950 m): the ship of the exiles who came for Epsilon III, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/varn_exile.md). A capital by its budget class.

The structure is ``parts/varn_exile_hull.py``: the source model's own faces ("Badhaircut55", CC BY-NC-SA 4.0, under Git LFS in
``assets/source/varn_exile``), closed, its corner guns moved farther out ahead. This file adds the running lights and names the damage
sections. The built asset keeps the model's license (docs/third-party.md, "Reference-derived data").

Layout (authored frame: x to starboard, y up, z aft from the bow): long hulls and tanks round an open middle, four corners and two
bridges. The upper half, the lower starboard corner, and the lower port corner with the lower bridge are three ships joined into one
(``varn_exile_hull.PIECES``): each has its own sections, guns and drives, and half, a fifth and three tenths of the hull's points.

Options: ``spacing``, ``cover_spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import functools

import numpy as np

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.far_levels import FarLevel
from ..core.far_mesh import FarCare
from ..core.textured_mesh import import_sidecar
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import varn_exile_hull as hull
from ..parts import varn_exile_paint as paint
from ..parts import varn_exile_source as source
from ..parts.varn_exile_split import split
from ..styles.varn_exile import exile_style, lights

ASSET_ID = "varn_exile"
GENERATOR_VERSION = 2
SHIP_CLASS = "capital"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096
FINE_MAPS = ("albedo", "emissive")  # the maps imported with the better compression, twice the size

REACTOR_BLAST_J = 5.0e6 * 1200.0  # docs/assets-capital.md, "Sections, mounts and blasts": 5e6 J a point of D0
SECTIONS = (
    cap.Section("upper_bridge", "bridge", 0.08),
    cap.Section("upper_core", "reactor", 0.12, REACTOR_BLAST_J),
    cap.Section("upper_hull_r", "engine", 0.08),  # and its port twin, upper_hull_l
    cap.Section("upper_gun_r", "engine", 0.07),
    cap.Section("lower_bridge", "habitat", 0.10),
    cap.Section("lower_hull_r", "engine", 0.11),
    cap.Section("lower_gun_r", "engine", 0.09),
)
# Its own jump point opens this far ahead of the bow; its drive is in the upper half.
JUMP_POINT = cap.JumpPoint(ahead_m=950.0)
# Its shells have far more skin than a plain hull this long: a coarser grid keeps the far mesh's paint from taking 13 GB.
FAR_LEVELS = (FarLevel(triangles=7_500, cells=256),)
FAR_CARE = FarCare(own_shells=True)  # closed shells in an open lattice: one skin round them all fattens the struts and clogs the gaps
COVER_SPACING_M = 8.0  # and at every sample the cover check takes 12 GB
BUDGET = col.Budget(max_shapes=64, max_hull_points=32)

BEACON = (1.0, 0.22, 0.05)
LAMP_M, LAMP_RANGE_M = 2.4, 350.0
UP, DOWN, AFT, RIGHT, LEFT = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0), (-1.0, 0.0, 0.0)


def bridge() -> tuple[float, float, float]:
    """The view from the bridge: just ahead of the upper bridge's two slotted heads, on the middle line."""
    points = np.concatenate([soup[..., :3].reshape(-1, 3) for e, soup in source.shells() if (e["module"], e["kind"]) == ("upper_bridge", "bridge_head")])
    return 0.0, round(float(points[:, 1].mean()), 2), round(float(points[:, 2].min()) - 6.0, 2)


def _farthest(module: str, way: tuple[float, float, float]) -> tuple[float, float, float]:
    """The middle of the module's face that stands farthest out ``way``."""
    soup = hull.soup_of(module)[0]
    reach = soup[..., :3] @ np.asarray(way)
    out = reach.min(axis=1)
    middle = soup[out > out.max() - 0.05][..., :3].reshape(-1, 3)
    x, y, z = 0.5 * (middle.min(axis=0) + middle.max(axis=0)) - 0.2 * np.asarray(way)
    return round(float(x), 3), round(float(y), 3), round(float(z), 3)


def light_modules() -> list[cp.Module]:
    """The running lights: green to starboard and red to port on the hulls' flanks, white on the upper half's top, a beacon below."""

    def lamp(name: str, role: str, colour: tuple[float, float, float], where: tuple[float, float, float], way: tuple[float, float, float], section: str) -> cp.Module:
        module = fittings.lamp(name, role, colour, LAMP_RANGE_M, LAMP_M)
        return module.mounted(where, way, AFT if way in (UP, DOWN) else UP).in_section(section).on_side(cp.LONE)

    flank = _farthest("upper_hull_r", RIGHT)
    return [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), flank, RIGHT, "upper_hull_r"),
        lamp("light_port", "port", (1.0, 0.05, 0.03), (-flank[0], *flank[1:]), LEFT, "upper_hull_l"),
        lamp("light_top", "top", (1.0, 1.0, 1.0), _farthest("upper_gun_r", UP), UP, "upper_gun_r"),
        lamp("light_keel", "beacon", BEACON, _farthest("lower_gun_r", DOWN), DOWN, "lower_gun_r"),
    ]


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process: the build and whoever asks for them share one set."""
    return (*hull.modules(exile_style().style), *light_modules())


def modules() -> list[cp.Module]:
    """Every module in its place and section (center modules and the starboard one of each pair)."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=exile_style(),
        bridge=cap.Pose(bridge()),
        pieces=(cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX),),
        jump_point=JUMP_POINT,
        collision=BUDGET,
        cover_tolerance_m=8.0,
        cover_reach_m=36.0,
        far_care=FAR_CARE,
        far_levels=FAR_LEVELS,
        markings=paint.markings(hull.MODULES, lights()),
    )


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the exile ship into ``ctx.out_dir``. Its paint and its lights import with the better compression: the usual one turns
    dark violet-grays pink and green block by block."""
    out = cap.build(spec(), dataclasses.replace(ctx, options={"cover_spacing": COVER_SPACING_M, **ctx.options}))
    for path in out.files:
        for key in FINE_MAPS:
            if path.name in (f"{ASSET_ID}_{key}.png.import", f"{ASSET_ID}_{key}_low.png.import"):
                path.write_text(import_sidecar(key, high_quality=True), encoding="utf-8", newline="\n")
    # The ships it comes apart into are cut from the finished files; a small test build without far meshes has none.
    return dataclasses.replace(out, files=(*out.files, *split(out.out_dir))) if ctx.option("far_mesh", True) else out


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "SECTIONS", "SHIP_CLASS", "bridge", "build", "light_modules", "missing", "modules", "spec"]
