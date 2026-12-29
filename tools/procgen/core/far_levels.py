"""The far levels a hull asks for: which lighter meshes stand in for it, from where, nearest first.

Every hull has the one far mesh of ``far_mesh`` (``STANDARD``). One that is costly to draw whole can ask for a nearer, finer level too, and
the game goes from the whole hull through each to the last. Each level is made from the whole piece, never from another level.
The last is what "the far mesh" means everywhere else: the wireframes, the outline solids and the shadows are taken from it.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

FAR_SUFFIX = "far"  # the far mesh's files are the piece's own name with this after it
FAR_FROM_LENGTHS = 7.9  # the swap, in hull lengths: an Omega (1 714 m) fades over 12.2 to 14.9 km, about 100 px long on 1 080 lines
FAR_MARGIN_SHARE = 0.1  # the cross-fade either side of the swap, a share of its distance

Vec = tuple[float, float, float]


@dataclass(frozen=True)
class FarLevel:
    """One level: it takes over ``lengths`` hull lengths off, with ``triangles`` over all pieces (None: the class's far triangles), its
    skin cut on a grid of ``cells`` along the hull (None: the build's), its files named after the piece's with ``suffix``. ``kept`` are boxes round the hull piece's
    faces that go into the level as they are, over the skin (corner and corner, in the hull's own authored frame): a narrow bevel that
    flashes in the star's light, which the grid would round off. ``marks`` paints the hull's marks into its maps (``far_marks``).
    ``openings`` are mouths too narrow for the level's skin, which closes them: each one's middle (authored frame), the way it faces,
    its width and its height, painted dark there so it still reads as open."""

    lengths: float = FAR_FROM_LENGTHS
    triangles: int | None = None
    cells: int | None = None
    suffix: str = FAR_SUFFIX
    kept: tuple[tuple[Vec, Vec], ...] = ()
    marks: bool = False
    openings: tuple[tuple[Vec, Vec, float, float], ...] = ()


STANDARD: tuple[FarLevel, ...] = (FarLevel(),)


def problems(lods: Sequence[Mapping[str, Any]]) -> list[str]:
    """What is wrong with a mesh entry's ``lods``: levels out of order, no lighter than the one before, or fades that overlap."""
    out = []
    for k, (near, far) in enumerate(zip(lods, lods[1:], strict=False)):
        if far["from_m"] <= near["from_m"]:
            out.append(f"lods[{k + 1}] must take over farther out than lods[{k}]")
        elif near["from_m"] + _margin(near) >= far["from_m"] - _margin(far):
            out.append(f"lods[{k + 1}] fades in before lods[{k}] is whole")
        if far["triangles"] >= near["triangles"]:
            out.append(f"lods[{k + 1}] is no lighter than lods[{k}]")
    return out


def _margin(lod: Mapping[str, Any]) -> float:
    return float(lod.get("margin_m", FAR_MARGIN_SHARE * lod["from_m"]))


__all__ = ["FAR_FROM_LENGTHS", "FAR_MARGIN_SHARE", "FAR_SUFFIX", "STANDARD", "FarLevel", "problems"]
