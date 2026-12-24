"""The Hyperion's section check (docs/agent-workflow.md, "STL fidelity"): the planes each part is cut at, against the reference model
(``references/EA Hyperion Class Heavy Cruiser.stl``) as ``tools/refview/ea_hyperion_measure.py`` puts it in the ship's frame
(``ship()``), with ``tools/refview/sections.py``.

The model is a print miniature: it gives the shape and the proportions, and only where one of the show's pictures clearly shows a part at
another size or place does the picture win. Each such plane is in :data:`WAIVED` with its picture.

Frame: the generator's (x to starboard from the hull's axis, y up from the middle of the model's box, z aft from the rods' tips). A
window is (u0, u1, v0, v1) in the plane's (u, v).
"""

from __future__ import annotations

from tools.refview.sections import SectionPlane

FORE = (-82.0, 82.0, -48.0, 35.5)
DECK = (-45.0, 45.0, 37.0, 70.0)
TOWER = (-55.0, 55.0, -128.0, 126.0)
WINGS = (-120.0, 120.0, -55.0, -5.0)
SPINE = (-30.0, 30.0, 16.0, 72.0)
MODULE = (-90.0, 90.0, -20.0, 71.0)
BLOCK = (-160.0, 160.0, -70.0, 75.0)


def _z(name: str, z: float, window: tuple[float, float, float, float], **kw: object) -> SectionPlane:
    return SectionPlane(f"{name}_z{z:.0f}", 2, z, window, **kw)  # type: ignore[arg-type]


PLANES: dict[str, list[SectionPlane]] = {
    "forward_hull": [_z("fore", z, FORE) for z in (99.0, 158.0, 213.0, 271.0, 312.0, 386.0)],
    "deck": [_z("deck", z, DECK) for z in (238.0, 282.0, 307.0, 400.0)],
    "command_tower": [_z("tower", z, TOWER) for z in (484.0, 524.0, 554.0)],
    "side_wings": [_z("wings", z, WINGS, outline=True) for z in (440.0, 465.0, 494.0)],
    "spine": [_z("spine", z, SPINE, outline=True) for z in (608.0, 702.0, 741.0, 929.0, 998.0)],
    "launch_module": [_z("module", z, MODULE, outline=True) for z in (835.0, 860.0, 888.0)],
    "engine_block": [_z("block", z, BLOCK, outline=True) for z in (1087.0, 1117.0)],
}

# Why a part's planes may be under 0.90: the picture that overrules the model there.
_NOSE = "the show's nose is narrower at the face and widens faster, and the keel pod's open chin starts under it, as in Pasted image (4), (7) and 04.jpg"
_DECK = "the front of the deck is rounder than the model's square step, as in 02.jpg and Pasted image (4)"
_SPINE = "a light cover over a wider, deep dark beam, as in Pasted image (6) and 03.jpg; the model has a narrow bar"
_BLOCK = "the block's floor is deeper than the model's and its long edges are round, as in Pasted image (4) and (6)"
WAIVED: dict[str, str] = {
    **dict.fromkeys(("fore_z99", "fore_z158"), _NOSE),
    "deck_z238": _DECK,
    **dict.fromkeys(("spine_z608", "spine_z702", "spine_z741"), _SPINE),
    **dict.fromkeys(("block_z1087", "block_z1117"), _BLOCK),
}

__all__ = ["PLANES", "WAIVED"]
