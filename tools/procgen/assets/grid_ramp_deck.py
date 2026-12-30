"""``grid_ramp_deck``: the armored deck that closes the ramp's big gun bay round a rapid gun. The bay is cut in the station's skin
for the heavy turret, twice as wide as the rapid gun's casemate; the station's older defense grid has a rapid gun there, and this
deck covers the rest of the opening: a plate with the casemate's mouth in it, a curb round its edge that sits on the skin, two
access hatches a side and warning stripes round the mouth. An original model built from primitives.

Frame: the rapid gun's (``grid_rapid_gun``, built size), so the deck hangs under the same mount: -Z out of the hull, the skin at
``skin_z``. The gun's hatch leaves slide apart just under the plate.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import numpy as np

from ..core.civilian import DETAIL_LEVELS, at_texel, texel_of
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Material, Mesh, box
from ..core.manifest import build_manifest, write_manifest
from ..core.markings import Marking
from ..core.obj import write_obj
from ..core.textured_mesh import TexturedPart, phase_steps, write_textured_mesh
from ..parts import grid_turret_kit as kit
from ..parts.station_ref_grid_bays import BAYS
from ..styles import Style

ASSET_ID = "grid_ramp_deck"
GENERATOR_VERSION = 1
FRONT, RIGHT, UP = (0.0, 0.0, -1.0), (-1.0, 0.0, 0.0), (0.0, 1.0, 0.0)


@dataclass(frozen=True)
class DeckSpec:
    """Sizes in metres, in the rapid gun's frame. ``hole`` and ``mouth`` are outlines (x0, x1, y0, y1): the heavy turret's opening
    laid round the casemate's, their middles on each other."""

    mouth: tuple[float, float, float, float] = BAYS["rapid_fire"].outline
    skin_z: float = BAYS["rapid_fire"].skin_m
    plate_m: float = 0.6  # the plate lies on the skin's level, over the hatch leaves
    curb_m: float = 2.0
    curb_lap_m: float = 1.2  # how far the curb reaches over the skin
    curb_proud_m: float = 0.9
    stripe_m: float = 1.5

    @property
    def hole(self) -> tuple[float, float, float, float]:
        x0, x1, z0, z1 = BAYS["heavy_cannon"].outline
        y = 0.5 * (self.mouth[2] + self.mouth[3])
        return (x0, x1, y + z0, y + z1)


DEFAULT_SPEC = DeckSpec()


def _slab(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, material: Material) -> Mesh:
    return box((x1 - x0, y1 - y0, z1 - z0), material, center=(0.5 * (x0 + x1), 0.5 * (y0 + y1), 0.5 * (z0 + z1)))


def _frame(outer: tuple[float, float, float, float], inner: tuple[float, float, float, float], z0: float, z1: float, material: Material) -> Mesh:
    """A flat rectangular ring between two outlines."""
    ax0, ax1, ay0, ay1 = outer
    bx0, bx1, by0, by1 = inner
    return kit.join([_slab(ax0, bx0, ay0, ay1, z0, z1, material), _slab(bx1, ax1, ay0, ay1, z0, z1, material),
                     _slab(bx0, bx1, ay0, by0, z0, z1, material), _slab(bx0, bx1, by1, ay1, z0, z1, material)])


def parts(style: Style, spec: DeckSpec = DEFAULT_SPEC) -> tuple[list[tuple[str, Mesh]], list[Marking]]:
    """The deck's named meshes and the stripes painted on them."""
    hull, plate, steel, dark = (style.material(k) for k in ("drum_grey", "spine", "vane_frame", "recess"))
    x0, x1, y0, y1 = spec.hole
    mx0, mx1, my0, my1 = spec.mouth
    top = spec.skin_z - spec.plate_m
    lap, wide = spec.curb_lap_m, spec.curb_m
    inside = (x0 + wide - lap, x1 - wide + lap, y0 + wide - lap, y1 - wide + lap)  # the curb's inner edge
    deck = _frame(tuple(v + s * 0.5 for v, s in zip(inside, (-1.0, 1.0, -1.0, 1.0))), spec.mouth, top, spec.skin_z, plate)
    curb = _frame((x0 - lap, x1 + lap, y0 - lap, y1 + lap), inside, spec.skin_z - spec.curb_proud_m, spec.skin_z + 0.5, hull)
    hatches, fittings = [], []
    for side in (-1.0, 1.0):
        a, b = sorted((side * (mx1 + spec.stripe_m + 1.2), side * (inside[1] - 1.2)))
        middle = 0.5 * (y0 + y1)
        for low, high in ((inside[2] + 1.6, middle - 0.6), (middle + 0.6, inside[3] - 1.6)):
            hatches.append(_slab(a, b, low, high, top - 0.22, top + 0.1, hull))
            fittings.append(_slab(0.5 * (a + b) - 1.6, 0.5 * (a + b) + 1.6, 0.5 * (low + high) - 0.35, 0.5 * (low + high) + 0.35, top - 0.42, top - 0.1, dark))
            for x in (a + 0.7, b - 0.7):
                for y in (low + 0.7, high - 0.7):
                    fittings.append(kit.cyl((x, y, top - 0.4), (x, y, top - 0.1), 0.28, steel, 10))
    marks: list[Marking] = []
    half, tall = 0.5 * spec.stripe_m, my1 - my0
    for y in (my0 - half, my1 + half):
        marks += kit.hazard_stripes("ramp_plate", (0.0, y, top), RIGHT, UP, FRONT, (mx1 - mx0 + 2.0 * spec.stripe_m, spec.stripe_m), 1.4)
    for x in (mx0 - half, mx1 + half):
        marks += kit.hazard_stripes("ramp_plate", (x, 0.5 * (my0 + my1), top), UP, (1.0, 0.0, 0.0), FRONT, (tall, spec.stripe_m), 1.4)
    return [("ramp_plate", deck), ("ramp_curb", curb), ("ramp_hatches", kit.join(hatches)), ("ramp_fittings", kit.join(fittings))], marks


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the deck into ``ctx.out_dir``. Option: ``model_atlas_px`` (default 1 024)."""
    out_dir = Path(ctx.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    style = kit.fine_style(1.8 * kit.SIZE, 1.5 * kit.SIZE)  # the turrets' own paint, at the size they are built
    named, marks = parts(style)
    whole = Mesh.concatenate(m for _, m in named)
    files: list[Path] = write_obj(out_dir / f"{ASSET_ID}.obj", whole, ASSET_ID, (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",))
    textured = [TexturedPart(mesh, phase_steps(name, False), tuple(m for m in marks if m.part == name), name) for name, mesh in named]
    atlas_px = int(ctx.option("model_atlas_px", 1024))
    texel = texel_of(textured, atlas_px)
    paths, section = write_textured_mesh(out_dir, ASSET_ID, textured, at_texel(style, texel), atlas_px=atlas_px, texel_m=texel,
                                             seed=ctx.seed, occlusion=False, normal_scale=1, grid=False, detail_levels=DETAIL_LEVELS)
    files += paths
    lo, hi = whole.bounds()
    manifest = build_manifest(asset_id=ASSET_ID, generator_version=GENERATOR_VERSION, seed=ctx.seed, aabb_min=lo, aabb_max=hi,
                              centroid_offset=(0.0, 0.0, 0.0), files={"obj": f"{ASSET_ID}.obj", "mesh": section["file"]},
                              extra={"dimensions_m": {k: round(float(v), 3) for k, v in zip(("span", "height", "depth"), np.asarray(hi) - lo)},
                                     "mesh": section})
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(ASSET_ID, out_dir, manifest, tuple(files), ())
