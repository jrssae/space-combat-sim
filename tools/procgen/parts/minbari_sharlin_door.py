"""The door of the Minbari Sharlin's docking bay: leaves that lie in one plane just behind the bow plate's face and lean as it does.

Every leaf is a wedge between two seams that run from the mouth's middle, each seam along one side of the free opening. A leaf slides along
its neighbor's seam, so the leaves stay edge to edge: nothing shows between them, none lies over another, and the free opening keeps its
shape while it shrinks to a point. Open, the leaves stand inside the plate, wholly out of the mouth.

* ``iris``: six leaves; the opening is the mouth's own hexagon, smaller.
* ``triangle``: three leaves; the opening is a triangle that stands on its side, cut off by the mouth while it is bigger than that.

The leaves are a small model of their own beside the hull's, on maps of their own in the plate's paint, as the White Star's are
(``parts/isa_whitestar_door.py``); ``doors`` in ``hardpoints.json`` tells the game how each moves.

Frame: the Sharlin's own (1 600 m; x to starboard, y up, z aft).
"""

from __future__ import annotations

import dataclasses
import itertools
import json
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

from ..core import civilian as cv
from ..core.capital import HARDPOINTS_NAME
from ..core.chunks import ChunkCut, chunk_mesh_name
from ..core.portable_math import hypot
from ..core.textured_mesh import TexturedPart, phase_steps, write_textured_mesh
from ..core.textures import Marking
from ..styles.minbari_sharlin import minbari_sharlin, paints
from . import minbari_sharlin_halls as halls
from . import minbari_sharlin_paint as paint
from .centauri_primus_hull import mesh_of

DEEP_M, THICK_M = 4.6, 0.8  # how far behind the plate's face the leaves' seams lie, and how thick a leaf is there
SLOPE, HIGH_M = 0.13, 1.1  # a leaf's faces rise from its seams like a cut stone's, up to a flat top
LIGHT_M, RIM_M = 0.2, 0.9  # the line of light along a leaf's leading edge ends this far in, and its pale border
BACK = 0.2  # of its way along the neighbor's seam a leaf goes back again once the two part out of sight, so that it stays clear of the plate's edge
OVER_M = 0.7  # the leaves reach this far past the mouth's edge
ROLL_S = 2.4
STEPS = 24  # of a leaf's way, each even
ATLAS_PX = 1024
SKIN, LINE, BORDER, WALL = "collar", "hall_lamp", "mouth_rim", "hall_frame"


@dataclass(frozen=True)
class Design:
    """``sides``: the free opening's, open: how each looks outward (deg from starboard, turning over the top) and how far it lies from the
    middle, m. ``pace``: how far the leaves are on their way at a share of the time."""

    sides: tuple[tuple[float, float], ...]
    pace: float


def _mouth_sides() -> tuple[tuple[float, float], ...]:
    corners = halls.outline(halls.MOUTH) - (0.0, halls.MID_Y)
    out = []
    for a, b in zip(corners, np.roll(corners, -1, axis=0), strict=True):
        way = np.array([b[1] - a[1], a[0] - b[0]]) / hypot(*(b - a))
        out.append((float(np.degrees(np.arctan2(way[1], way[0]))) % 360.0, float(way @ a)))
    return tuple(out)


SIDES = _mouth_sides()
DESIGNS = {"iris": Design(SIDES, 1.0), "triangle": Design((SIDES[0], SIDES[2], SIDES[4]), 1.35)}


def clip(poly: np.ndarray, way: np.ndarray, at: float) -> np.ndarray:
    """What of a flat polygon lies where ``way`` . p >= ``at``."""
    out = []
    d = poly @ way - at
    for k in range(len(poly)):
        n = (k + 1) % len(poly)
        if d[k] >= 0.0:
            out.append(poly[k])
        if (d[k] >= 0.0) != (d[n] >= 0.0):
            out.append(poly[k] + (poly[n] - poly[k]) * d[k] / (d[k] - d[n]))
    return np.array(out).reshape(-1, 2)


def _hull(points: np.ndarray) -> np.ndarray:
    """The convex outline round flat points, counterclockwise."""
    p = np.unique(np.round(points, 6), axis=0)
    turn = lambda a, b, c: (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])  # noqa: E731
    ends = []
    for run in (p, p[::-1]):
        line: list[np.ndarray] = []
        for q in run:
            while len(line) > 1 and turn(line[-2], line[-1], q) <= 1e-6:
                line.pop()
            line.append(q)
        ends += line[:-1]
    return np.array(ends)


class Leaf:
    """One leaf in the plane of the door, from the mouth's middle: its outline shut and its way."""

    def __init__(self, design: Design, index: int) -> None:
        sides = design.sides
        (turn, self.reach), (then, beyond) = sides[index], sides[(index + 1) % len(sides)]
        unit = lambda deg: np.array([np.cos(np.radians(deg)), np.sin(np.radians(deg))])  # noqa: E731
        self.pace = design.pace
        self.way = unit(turn)  # square to its leading seam, the way the opening's side goes as it grows
        self.next = unit(then)  # the same of the neighbor along whose seam it slides
        self.corner = np.linalg.solve(np.array([self.way, self.next]), np.array([self.reach, beyond]))  # of the opening, open
        self.mouth = halls.outline(halls.MOUTH, OVER_M) - (0.0, halls.MID_Y)
        # Once the opening's corner is out of the mouth nobody sees the two meet: from there the leaf goes out the short way.
        sizes = np.linspace(0.0, 1.0, 201)
        inside = [self._in_mouth(s * self.corner) for s in sizes]
        self.leaves_at = float(sizes[inside.index(False)]) if False in inside else 1.0
        need = []
        for s in sizes:
            part = clip(clip(self.mouth, self.way, s * self.reach), -self.next, -s * beyond)
            if len(part):
                need.append(part - self.moved(s))
        self.outline = _hull(np.concatenate(need))

    def _in_mouth(self, p: np.ndarray) -> bool:
        a, b = self.mouth, np.roll(self.mouth, -1, axis=0)
        return bool((((b - a)[:, 0] * (p[1] - a[:, 1]) - (b - a)[:, 1] * (p[0] - a[:, 0])) > -1e-9).all())

    def moved(self, size: float) -> np.ndarray:
        """How far it stands from its shut place with the opening ``size`` of its full size."""
        along = self.corner - (self.corner @ self.way) * self.way
        return size * self.reach * self.way + (min(size, self.leaves_at) - BACK * max(size - self.leaves_at, 0.0)) * along

    def size_at(self, share: float) -> float:
        """The opening's size at a share of the time: gentle at both ends."""
        t = float(np.clip(share, 0.0, 1.0)) ** self.pace
        return 0.6 * t + 0.4 * t * t * (3.0 - 2.0 * t)

    def rise(self, p: np.ndarray) -> np.ndarray:
        """How far its face stands before its seams' plane."""
        return np.clip(SLOPE * (np.minimum(p @ self.way, -(p @ self.next)) - RIM_M), 0.0, HIGH_M)


def leaves(design: str) -> list[Leaf]:
    return [Leaf(DESIGNS[design], k) for k in range(len(DESIGNS[design].sides))]


def placed(flat: np.ndarray, before_m: np.ndarray | float = 0.0) -> np.ndarray:
    """Points of the door's plane in the ship, ``before_m`` ahead of it: it leans with the plate."""
    y = flat[..., 1] + halls.MID_Y
    return np.stack([flat[..., 0], y, halls.plate_z(y) + DEEP_M - before_m], axis=-1)


def shift(move: np.ndarray) -> np.ndarray:
    """A move in the door's plane as one in the ship."""
    return np.array([move[0], move[1], halls.PLATE_LEAN * move[1]])


def fronts(leaf: Leaf) -> list[tuple[np.ndarray, str]]:
    """The flat pieces of a leaf's face, in the door's plane, each with its paint."""
    lead, trail = leaf.way, -leaf.next  # how far a point lies from the leading seam and from the neighbor's
    top = RIM_M + HIGH_M / SLOPE
    skin = clip(clip(leaf.outline, lead, RIM_M), trail, RIM_M)
    bisect = lead - trail
    return [
        (clip(leaf.outline, -lead, -LIGHT_M), LINE),
        (clip(clip(leaf.outline, lead, LIGHT_M), -lead, -RIM_M), BORDER),
        (clip(clip(leaf.outline, lead, RIM_M), -trail, -RIM_M), BORDER),
        (clip(clip(skin, -bisect, 0.0), -lead, -top), SKIN),
        (clip(clip(skin, bisect, 0.0), -trail, -top), SKIN),
        (clip(clip(skin, lead, top), trail, top), SKIN),
    ]


def faces(leaf: Leaf) -> tuple[np.ndarray, list[str]]:
    """A leaf shut, as (n, 3, 6) corners with their normals, and each face's paint."""
    soup: list[np.ndarray] = []
    roles: list[str] = []

    def flat(corners: np.ndarray, role: str, looks: Sequence[float]) -> None:
        for k in range(1, len(corners) - 1):
            t = corners[[0, k, k + 1]]
            n = np.cross(t[1] - t[0], t[2] - t[0])
            size = float(np.sqrt(n @ n))
            if size < 1e-6:
                continue
            if n @ np.asarray(looks) < 0.0:
                t, n = t[::-1], -n
            soup.append(np.column_stack([t, np.tile(n / size, (3, 1))]))
            roles.append(role)

    ahead, astern = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0)
    for poly, role in fronts(leaf):
        if len(poly) > 2:
            flat(placed(poly, leaf.rise(poly)), role, ahead)
            flat(placed(poly, -THICK_M), role, astern)  # the hall sees the same seams, on a flat back
    middle = placed(leaf.outline.mean(axis=0))
    # Its edges, each cut where the face over it bends.
    rim = leaf.outline
    for a, b in zip(rim, np.roll(rim, -1, axis=0), strict=True):
        t = np.linspace(0.0, 1.0, 25)
        line = a + (b - a) * t[:, None]
        high = leaf.rise(line)
        bend = [0, *(k for k in range(1, 24) if abs(high[k + 1] - 2.0 * high[k] + high[k - 1]) > 1e-6), 24]
        for i, j in zip(bend[:-1], bend[1:], strict=True):
            side = np.concatenate([placed(line[[i, j]], high[[i, j]]), placed(line[[j, i]], -THICK_M)])
            flat(side, WALL, side.mean(axis=0) - middle)
    return np.array(soup), roles


def solid(leaf: Leaf) -> np.ndarray:
    """A leaf shut as the points of the convex body it is, for the game to stop shots and craft on."""
    points = np.concatenate([placed(leaf.outline, -THICK_M), *(placed(p, leaf.rise(p)) for p, _ in fronts(leaf) if len(p))])
    points = np.unique(np.round(points, 3), axis=0)
    return points[_corners(points)]


def _corners(points: np.ndarray) -> list[int]:
    """Which of a few dozen points are corners of the convex body round them all."""
    size = float(np.ptp(points, axis=0).max())
    held: set[int] = set()
    for a, b, c in itertools.combinations(range(len(points)), 3):
        way = np.cross(points[b] - points[a], points[c] - points[a])
        if way @ way < 1e-6 * size * size:
            continue
        off = (points - points[a]) @ (way / np.sqrt(way @ way))
        if off.max() < 5e-3 or off.min() > -5e-3:
            held |= {a, b, c}
    return sorted(held)


def _coats(name: str, offset: np.ndarray) -> tuple[Marking, ...]:
    """The bow plate's coats, laid where the leaf lies shut."""
    return tuple(cv.moved_marking(dataclasses.replace(m, part=name), -offset) for _, m in paint.on_part("plate", paints(), name))


def add_door(out_dir: Path, manifest: Mapping[str, Any], seed: int, design: str, atlas_px: int = ATLAS_PX) -> list[Path]:
    """Writes the door's leaves beside the built hull (``manifest``) and what the game needs of them into its hardpoints; returns the files
    written."""
    stem, mesh = f"{manifest['asset_id']}_door", manifest["mesh"]
    offset = np.asarray(manifest["centroid_offset"], dtype=float)
    style = minbari_sharlin().style
    parts, cuts, plates = [], [], []
    for k, leaf in enumerate(leaves(design)):
        name = f"leaf_{k + 1}"
        soup, roles = faces(leaf)
        parts.append(TexturedPart(mesh_of(soup, np.array(roles, dtype=object), style).translated(-offset), phase_steps(name, False), _coats(name, offset), name))
        cuts.append(ChunkCut(name, (name,), (0.0, 0.0, 0.0)))
        way = [[round(t, 4), cv.r(shift(leaf.moved(leaf.size_at(t)))), 0.0] for t in np.linspace(0.0, 1.0, STEPS + 1).tolist()]
        plates.append({"file": chunk_mesh_name(stem, name), "plate": name, "joint": [0.0, 0.0, 0.0], "way": way,
                       "hull": [cv.r(p) for p in solid(leaf) - offset]})
    texel = cv.texel_of(parts, atlas_px)
    files, section = write_textured_mesh(out_dir, stem, parts, cv.at_texel(style, texel), atlas_px=atlas_px, texel_m=texel, seed=seed, occlusion=False,
                                         normal_scale=1, chunks=cuts, grid=False, detail_levels=cv.DETAIL_LEVELS, streamed=False)  # fmt: skip
    skin = next(s for s in mesh["surfaces"] if s["name"] == "hull")
    for surface in section["surfaces"]:
        surface.update({k: skin[k] for k in ("world_detail", "highlight") if k in skin})
    middle = placed(np.zeros(2)) - offset
    up = shift(np.array([0.0, 1.0]))
    up /= np.sqrt(up @ up)
    path = out_dir / HARDPOINTS_NAME
    points = json.loads(path.read_text(encoding="utf-8"))
    points["doors"] = [{"name": f"{halls.NAME}_door", "section": "bay", "position": cv.r(middle), "forward": cv.r((0.0, up[2], -up[1])), "up": cv.r(up),
                        "size_m": [2.0 * halls.MOUTH[0], 2.0 * halls.HALF_H, THICK_M], "roll_s": ROLL_S, "leaves": True, "mesh": section, "plates": plates}]  # fmt: skip
    path.write_text(json.dumps(points, indent=2) + "\n", encoding="utf-8", newline="\n")
    return files


__all__ = ["ATLAS_PX", "DEEP_M", "DESIGNS", "HIGH_M", "THICK_M", "Leaf", "add_door", "clip", "faces", "leaves", "placed", "shift", "solid"]
