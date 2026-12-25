"""``vorlon_destroyer`` (100 m): the Vorlon transport, on the capital framework (``core/capital.py``; docs/assets-capital/ships/vorlon_destroyer.md).

The hull is ``parts/vorlon_destroyer_hull.py``: a fan model's own faces ("Badhaircut55", CC BY-NC-SA, under Git LFS in
``assets/source/vorlon_destroyer``; the built asset keeps the model's license, docs/third-party.md). Its skin and lights are
``styles/vorlon_destroyer.py``'s.

* The four prongs are the bow. A green beam runs from each tip to one point between them, the ``meeting`` point, and the main beam goes
  on from there almost any way its own hull leaves free.
* Four petals stand open at the stern and close in a fight or at a dock: each swings about its hinge and draws in across as it goes.
* The drive is gravitic: a ring of slots at the stern that glows yellow with the thrust; no nozzle, no plume.

Options: ``spacing``, ``atlas_px``, ``detail_px``, ``far_mesh`` (``core/capital.build``); ``red`` (every ship in the second coloring, for a
look sheet).
"""

from __future__ import annotations

import json
from pathlib import Path

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.manifest import write_manifest
from ..parts import vorlon_destroyer_hull as hull
from ..parts import vorlon_destroyer_source as source
from ..styles.vorlon_destroyer import vorlon_destroyer

ASSET_ID = "vorlon_destroyer"
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
LENGTH_M = source.LENGTH_M
ATLAS_PX, PETAL_ATLAS_PX = 2048, 1024
FAR_MATTE = 0.6  # how dull a far mesh is at least: the few flat faces would flash white under a wet gloss
BLAST_J = 5.0e6 * 4500.0  # the reactor's, as an Omega's: this ship is as tough as one
SECTIONS = (
    cap.Section("fore", "bridge", 0.16),
    cap.Section("waist", "structure", 0.18),
    cap.Section("head", "reactor", 0.26, BLAST_J),
    cap.Section("stern", "engine", 0.12),
    cap.Section("prong_top", "structure", 0.03),
    cap.Section("prong_bottom", "structure", 0.03),
    cap.Section("prong_r", "structure", 0.03),
    *(cap.Section(name, "structure", 0.04, piece=name) for name in hull.PETALS),
)
JUMP_POINT = cap.JumpPoint(ahead_m=300.0)
BRIDGE = (0.0, 8.0, 28.0)
CHASE_ANCHOR = (0.0, 45.0, 190.0)  # behind and above, clear of the open petals
COLLISION = col.Budget(max_shapes=40, max_hull_points=24, max_excess_m=1.5)


def pieces() -> tuple[cap.PieceSpec, ...]:
    """The hull, and each petal hinged at the stern."""
    out = [cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX)]
    for name in hull.PETALS:
        at, axis = hull.hinge(name)
        out.append(cap.PieceSpec(name, PETAL_ATLAS_PX, pivot=at, axis=axis, closed_deg=source.CLOSED_DEG, move_s=hull.MOVE_S, closed_width=source.CLOSED_WIDTH))
    return tuple(out)


def spec(red: bool = False) -> cap.CapitalSpec:
    style = vorlon_destroyer(red)
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=hull.modules(style.style),
        sections=SECTIONS,
        style=style,
        bridge=cap.Pose(BRIDGE),
        pieces=pieces(),
        jump_point=JUMP_POINT,
        meeting_point=cap.MeetingPoint("meeting", hull.MEETING_POINT),
        collision=COLLISION,
        markings=hull.markings(),
    )


missing = source.missing


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the transport into ``ctx.out_dir``."""
    if reason := missing():
        raise FileNotFoundError(f"{ASSET_ID}: {reason}")
    out = cap.build(spec(bool(ctx.option("red", False))), ctx)
    path = Path(ctx.out_dir) / cap.HARDPOINTS_NAME
    data = json.loads(path.read_text(encoding="utf-8"))
    data["chase_anchor"]["position"] = list(CHASE_ANCHOR)
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")
    _dull_far_meshes(out.manifest)
    write_manifest(Path(ctx.out_dir), out.manifest)
    return out


def _dull_far_meshes(node: object) -> None:
    """Takes the gloss off every far mesh the manifest names, on the hull and each petal."""
    if isinstance(node, dict):
        if "from_m" in node:
            for surface in node.get("surfaces", ()):
                if "sheen" in surface:
                    surface["matte"] = FAR_MATTE
        for value in node.values():
            _dull_far_meshes(value)
    elif isinstance(node, list):
        for value in node:
            _dull_far_meshes(value)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "SECTIONS", "SHIP_CLASS", "build", "missing", "pieces", "spec"]
