"""``vorlon_heavy_cruiser`` (1 528 m): the Vorlon heavy cruiser, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/vorlon_heavy_cruiser.md).

The hull is ``parts/vorlon_heavy_cruiser_hull.py``: a fan model's own faces ("Badhaircut55", CC BY-NC-SA, under Git LFS in
``assets/source/vorlon_heavy_cruiser``; the built asset keeps the model's license, docs/third-party.md). Its colors are
``styles/vorlon_heavy_cruiser.py``'s, its band, mark and lights ``parts/vorlon_heavy_cruiser_paint.py``'s; what it shares with the transport
is in ``parts/vorlon_ship.py`` and ``styles/vorlon_ship.py``.

* The four claws are the bow, and never move. A green beam runs from each tip to one point between them, the ``meeting`` point, and the main
  beam goes on from there almost any way its own hull leaves free.
* Six fighters, three a side, leave through an opening that forms in the side lobe's skin and closes without a trace: the skin itself
  gives way (``OPENING``, which the hull's surfaces carry for the game's shader).
* The drive is gravitic: four deep scoops at the stern that glow yellow with the thrust; no nozzle, no plume.

Options: ``spacing``, ``atlas_px``, ``detail_px``, ``far_mesh`` (``core/capital.build``); ``red`` (every ship in the second coloring, for a
look sheet).
"""

from __future__ import annotations

from ..core import capital as cap
from ..core import collision as col
from ..core import far_mesh
from ..core.context import AssetOutputs, BuildContext
from ..parts import vorlon_heavy_cruiser_hull as hull
from ..parts import vorlon_heavy_cruiser_paint as paint
from ..parts import vorlon_heavy_cruiser_source as source
from ..parts.vorlon_ship import finished
from ..styles.vorlon_heavy_cruiser import vorlon_heavy_cruiser

ASSET_ID = "vorlon_heavy_cruiser"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
LENGTH_M = source.LENGTH_M
ATLAS_PX = 4096
BLAST_J = 5.0e6 * 9000.0  # the reactor's: as much for each point of its hull as the other capitals'
SECTIONS = (
    cap.Section("claw_upper_r", "structure", 0.05),
    cap.Section("claw_lower_r", "structure", 0.05),
    cap.Section("fore", "bridge", 0.14),
    cap.Section("waist", "structure", 0.22),
    cap.Section("side_r", "hangar", 0.07),
    cap.Section("bulb", "reactor", 0.20, BLAST_J),
    cap.Section("stern", "engine", 0.07),
    cap.Section("crest", "structure", 0.03),
)
# Drawn in three: the claws ahead of the inner body, the claws' roots with the body, and everything aft.
HULL_SLICES, HULL_SLICE_Z = ("claws", "body", "stern"), (500.0, 925.0)
JUMP_POINT = cap.JumpPoint(ahead_m=2500.0)
BRIDGE = (0.0, 40.0, 700.0)  # in the inner body; it has no bridge view
CHASE_ANCHOR = (0.0, 620.0, 2700.0)  # behind and above, far enough for the whole ship
COLLISION = col.Budget(max_shapes=120, max_hull_points=24, max_excess_m=30.0)
COVER_TOLERANCE_M, COVER_REACH_M, COVER_SPACING_M = 12.0, 30.0, 6.0
OPENING = {"at": [hull.OPENING_X, hull.OPENING_Y, hull.OPENING_Z], "radius_m": hull.OPENING_R, "reach_m": hull.OPENING_REACH_M}


def spec(red: bool = False) -> cap.CapitalSpec:
    style = vorlon_heavy_cruiser(red)
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=hull.modules(style.style),
        sections=SECTIONS,
        style=style,
        bridge=cap.Pose(BRIDGE),
        pieces=(cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, walls_inside=True, high_quality_color=True, high_quality_finish=True),),
        jump_point=JUMP_POINT,
        meeting_point=cap.MeetingPoint("meeting", hull.MEETING_POINT),
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        markings=paint.markings(),
        indoors={cap.HULL_PIECE: hull.in_hall},
        far_care=far_mesh.FarCare(hold_tips=True),
    )


missing = source.missing


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the cruiser into ``ctx.out_dir``."""
    if reason := missing():
        raise FileNotFoundError(f"{ASSET_ID}: {reason}")
    options = {"cover_spacing": COVER_SPACING_M, **ctx.options}
    out = cap.build(spec(bool(ctx.option("red", False))), BuildContext(**{**ctx.__dict__, "options": options}))
    _name_opening(out.manifest)
    return finished(out, ctx, CHASE_ANCHOR)


def _name_opening(manifest: dict) -> None:
    """Tells every surface of the whole hull (not the far mesh, too coarse for it) where its skin opens, in the hull's own frame."""
    offset = manifest["centroid_offset"]
    at = [round(float(a) - float(o), 4) for a, o in zip(OPENING["at"], offset, strict=True)]
    for mesh in (manifest["mesh"], manifest["pieces"][cap.HULL_PIECE]["mesh"]):
        for surface in mesh["surfaces"]:
            if "sheen" in surface:
                surface["opening"] = {**OPENING, "at": at}


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "OPENING", "SECTIONS", "SHIP_CLASS", "build", "missing", "spec"]
