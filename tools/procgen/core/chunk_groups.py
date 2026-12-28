"""Which faces of a capital break away together (docs/architecture/capital-ships/framework-hulls-damage.md, "What holds together").

A damage section is a list of modules, and some of them stand apart from the rest of it: the lattice walls of the Omega's hangar arms
were its hub's, and drifted off with the hub. So before its chunks are closed, each hull's faces are dealt out again:

* a small solid that lies on another section's hull (``CLINGS``), such as the ribs and rails that run on over a neighbor, goes with that one;
* a chunk is cut into its **islands**, the parts of it whose faces touch. The largest stays the chunk;
* another as large (an engine of a pair) becomes a **fragment** of its own, which leaves with the section on its own motion;
* a smaller one goes to the chunk of its piece it touches most, whatever section that is;
* before all that a shell (``SHELLS``: a sphere, a station's corners) is broken into a few fragments along ragged lines, and a hull whose outer
  hull and inner one are different sections is torn across both (``core/chunk_tears.py``).

Only + - * / and sqrt on arrays, and an integer hash: the same bits on every machine.
"""

from __future__ import annotations

from collections.abc import Callable, Iterator, Mapping, Sequence
from dataclasses import dataclass, field, replace
from typing import TYPE_CHECKING

import numpy as np

from .chunk_openings import WELD_M, Skin, dot, groups
from .glb import GlbPrimitive

if TYPE_CHECKING:
    from .chunk_tears import Tear

TOUCH_M = 2.0  # faces that pass through neighboring cells this wide touch
AS_LARGE = 0.8  # an island at least this share of its chunk's largest is a fragment, not a loose part
CLINGS = 2.0  # a solid that touches another chunk this many times as much as the rest of its own belongs there
FITTING_M, FITTING_SHARE = 10.0, 0.1  # if it is at least this long, and at most this share of its chunk's skin
SMALL_PART_M = 60.0  # a sheet of a shell no longer than this goes to one fragment whole: a lamp, a clamp, an axle
FINE_M = 8.0  # a shell's edge longer than this is halved where a break passes it
RAGGED = 0.2  # how far a break wanders from its line, as a share of the distance from the axis
RAGGED_M = 24.0  # and the length along the axis over which it turns
SHELLS: Mapping[str, Mapping[str, tuple[tuple[float, float], ...]]] = {
    "ea_asimov": {"habitat": ((10.0, 3.0), (-1.0, 10.0), (-10.0, -4.0), (2.0, -10.0))},
    "ea_mining_transport": {"sphere_fore": ((3.0, 10.0), (-6.0, -10.0)), "sphere_aft": ((10.0, 1.0), (-8.0, 7.0))},
    "centauri_station": {name: ((0.0, 1.0), (0.0, -1.0)) for name in ("upper_fore", "upper_aft", "lower_fore", "lower_aft")},
}
"""By asset and section: the lines its shell breaks along, each a direction from the axis (starboard, up), counterclockwise."""
RIDES: Mapping[str, Mapping[str, str]] = {"ea_mining_transport": {"pins": "sphere_aft"}, "ea_asteroid_colony": {"face": "rock_middle"}}
"""Sections that hang together by another section's hull only: each island stays in the nearest fragment of that one."""

_STEPS = [(x, y, z) for x in (0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) > (0, 0, 0)]  # half of a cell's neighbors


@dataclass
class Placed:
    """A surface of a ``section`` in the frame it was written in, whose origin lies ``at`` in the body frame."""

    surface: GlbPrimitive
    at: np.ndarray
    section: str = ""

    def __len__(self) -> int:
        return len(self.surface.indices) // 3

    @property
    def tris(self) -> np.ndarray:
        """Its triangles in the body frame."""
        return self.surface.positions.astype(float)[self.surface.indices].reshape(-1, 3, 3) + self.at


@dataclass
class Fragment:
    """What breaks away as one body: its surfaces, the section it leaves with, the section and number of the fragment it is stuck in
    (``rides``), and by section the numbers of the collision shapes that are part of it."""

    section: str
    surfaces: list[Placed]
    rides: tuple[str, int] | None = None
    shapes: dict[str, list[int]] = field(default_factory=dict)

    @property
    def tris(self) -> np.ndarray:
        return np.concatenate([p.tris for p in self.surfaces])

    def drawn_from(self, origin: np.ndarray) -> list[GlbPrimitive]:
        """Its surfaces in the frame at ``origin`` (body frame), one per material. Those written there already keep their bytes."""
        moved = [p.surface if np.array_equal(p.at, origin) else replace(p.surface, positions=p.surface.positions.astype(float) + (p.at - origin))
                 for p in self.surfaces]
        return _joined(moved)

    @property
    def middle(self) -> np.ndarray:
        """The middle of its skin."""
        tris = self.tris
        size = areas(tris)
        return (tris.mean(axis=1) * size[:, None]).sum(axis=0) / max(float(size.sum()), 1e-12)


def _corners(primitives: Sequence[GlbPrimitive]) -> np.ndarray:
    return np.concatenate([p.positions[p.indices].reshape(-1, 3, 3) for p in primitives]).astype(float)


def areas(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return 0.5 * np.sqrt(dot(n, n))


def cells(tris: np.ndarray, size_m: float = TOUCH_M) -> Iterator[tuple[np.ndarray, np.ndarray]]:
    """The cells each triangle passes through (whole numbers of ``size_m``), and which triangle each is of; a share of the triangles at a
    time, as a long strut names the same cells a thousand times over."""
    step = 0.7 * size_m
    longest = np.max([np.sqrt(dot(e, e)) for e in (tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 1], tris[:, 0] - tris[:, 2])], axis=0)
    parts = np.maximum(1, np.ceil(longest / step)).astype(np.int64)
    for n in np.unique(parts):
        i, j = (v.reshape(-1) for v in np.meshgrid(np.arange(n + 1), np.arange(n + 1), indexing="ij"))
        i, j = i[i + j <= n] / n, j[i + j <= n] / n
        mine = np.flatnonzero(parts == n)
        for some in np.array_split(mine, max(1, len(mine) * len(i) // 1_000_000)):
            t = tris[some]
            points = t[:, None, 0] + (t[:, 1] - t[:, 0])[:, None] * i[None, :, None] + (t[:, 2] - t[:, 0])[:, None] * j[None, :, None]
            here = np.floor(points / size_m).astype(np.int64)
            new = np.ones(here.shape[:2], dtype=bool)
            new[:, 1:] = (here[:, 1:] != here[:, :-1]).any(axis=2)  # the next point along is mostly in the same cell
            yield here[new], np.repeat(some, len(i)).reshape(new.shape)[new]


def _numbered(tris: np.ndarray, label: np.ndarray) -> tuple[np.ndarray, np.ndarray, int, int]:
    """Every cell with each ``label`` of the triangles in it, one time, as ``cell * labels + label``; then the lowest corner, and how many
    cells lie side by side in y and in z, with one to spare on each side."""
    corners, count = tris.reshape(-1, 3), int(label.max()) + 1
    low = np.floor(corners.min(axis=0) / TOUCH_M).astype(np.int64) - 2
    _, wide, deep = (int(v) + 3 for v in np.floor(corners.max(axis=0) / TOUCH_M).astype(np.int64) - low)
    found = []
    for at, of in cells(tris):
        at = at - low
        found.append(np.unique(((at[:, 0] * wide + at[:, 1]) * deep + at[:, 2]) * count + label[of]))
    return np.unique(np.concatenate(found)), low, wide, deep


def _once(tris: np.ndarray) -> np.ndarray:
    """The cells ``tris`` pass through, each one time."""
    key, low, wide, deep = _numbered(tris, np.zeros(len(tris), dtype=np.int64))
    return np.stack([key // deep // wide, key // deep % wide, key % deep], axis=1) + low


def solids(tris: np.ndarray, part: np.ndarray) -> np.ndarray:
    """Per triangle the number of its solid: the triangles of one ``part`` that share corners, straight or through others."""
    solid, count = np.zeros(len(tris), dtype=np.int64), 0
    for k in np.unique(part):
        mine = np.flatnonzero(part == k)
        at = np.round(tris[mine].reshape(-1, 3) / WELD_M).astype(np.int64)
        at -= at.min(axis=0)
        _, wide, deep = (int(v) + 1 for v in at.max(axis=0))
        places, faces = np.unique((at[:, 0] * wide + at[:, 1]) * deep + at[:, 2], return_inverse=True)
        faces = faces.reshape(-1, 3)
        whole = groups(len(places), faces[:, :2].reshape(-1), np.repeat(faces[:, 2], 2))
        solid[mine] = count + np.unique(whole[faces[:, 0]], return_inverse=True)[1].reshape(-1)
        count = int(solid[mine].max()) + 1
    return solid


class Contacts:
    """Where the solids of one piece touch: every cell a solid passes through as one number, neighbors a fixed step apart."""

    def __init__(self, tris: np.ndarray, solid: np.ndarray) -> None:
        self.count = int(solid.max()) + 1
        once, _, wide, deep = _numbered(tris, solid)
        self.key, self.of = once // self.count, once % self.count
        self.steps = [(x * wide + y) * deep + z for x, y, z in _STEPS]

    def islands(self, part: np.ndarray) -> np.ndarray:
        """Per solid a label of its island: the solids of the same ``part`` that touch, straight or through others."""
        many = int(part.max()) + 1
        cell, where = np.unique(self.key * many + part[self.of], return_inverse=True)
        one, two = [], []
        for step in self.steps:
            there = np.minimum(np.searchsorted(cell, cell + step * many), len(cell) - 1)
            meets = np.flatnonzero(cell[there] == cell + step * many)
            one.append(meets)
            two.append(there[meets])
        label = np.zeros(self.count, dtype=np.int64)
        label[self.of] = groups(len(cell), np.concatenate(one), np.concatenate(two))[where.reshape(-1)]
        return np.unique(label, return_inverse=True)[1].reshape(-1)

    def between(self, island: np.ndarray) -> list[tuple[int, int, int]]:
        """Every two islands that touch, as (how much, one, the other), the closest pair first."""
        many = int(island.max()) + 1
        found = np.unique(self.key * many + island[self.of])
        key, who = found // many, found % many
        pairs = []
        for step in (0, *self.steps):
            first, last = np.searchsorted(key, key + step, "left"), np.searchsorted(key, key + step, "right")
            for k in range(int((last - first).max(initial=0))):
                row = np.flatnonzero(first + k < last)
                a, b = who[row], who[first[row] + k]
                pairs.append((np.minimum(a, b) * many + np.maximum(a, b))[(a != b) & ((step != 0) | (a < b))])
        pair, much = np.unique(np.concatenate(pairs), return_counts=True)
        return sorted(((int(n), int(p) // many, int(p) % many) for p, n in zip(pair, much, strict=True)), key=lambda c: (-c[0], c[1], c[2]))


def wander(z: np.ndarray, salt: int, turn_m: float = RAGGED_M) -> np.ndarray:
    """A ragged line's distance from a straight one, from -1 to 1, along it; it turns every ``turn_m``."""

    def chance(k: np.ndarray) -> np.ndarray:
        h = ((k * 73856093) ^ (salt * 2654435761)) & 0xFFFFFFFF
        for _ in range(2):
            h = ((h ^ (h >> 15)) * 0x2C1B3C6D) & 0xFFFFFFFF
            h = h ^ (h >> 13)
        return (h & 0xFFFFFF) / float(0x800000) - 1.0

    step = np.floor(z / turn_m)
    share = z / turn_m - step
    k = step.astype(np.int64)
    return chance(k) * (1.0 - share) + chance(k + 1) * share


def _breaks(points: np.ndarray, lines: Sequence[tuple[float, float]]) -> list[tuple[np.ndarray, np.ndarray]]:
    """Per break how far each point lies past it, counterclockwise, and how far out along it."""
    out = []
    for k, (u, v) in enumerate(lines):
        t = RAGGED * wander(points[:, 2], k + 1)
        a, b = u - t * v, v + t * u
        size = np.sqrt(a * a + b * b)
        out.append(((a * points[:, 1] - b * points[:, 0]) / size, (a * points[:, 0] + b * points[:, 1]) / size))
    return out


def sector_of(points: np.ndarray, lines: Sequence[tuple[float, float]]) -> np.ndarray:
    """Which fragment of a shell round the z axis each point lies in."""
    past = [across >= 0.0 for across, _ in _breaks(points, lines)]
    out = np.zeros(len(points), dtype=np.int64)
    for k, (u, v) in enumerate(lines):
        after = (k + 1) % len(lines)
        wide = u * lines[after][1] - v * lines[after][0] <= 0.0  # half a turn or more to the next line
        out[(past[k] | ~past[after]) if wide else (past[k] & ~past[after])] = k
    return out


def halved(p: GlbPrimitive, cut: np.ndarray, breaks: Callable[[np.ndarray], list[tuple[np.ndarray, np.ndarray]]]) -> tuple[GlbPrimitive, np.ndarray]:
    """``p`` with the long edges of its triangles ``cut`` halved wherever one of the ``breaks`` passes them, until they are short; and which of
    the new triangles come of those. An edge's two triangles halve it alike, so no gap opens. ``breaks`` gives per break how far a point lies
    past it, and how far out along it (a break has no part before 0)."""
    keep = p.indices.reshape(-1, 3)[~cut]
    faces = p.indices.reshape(-1, 3)[cut]
    rows = np.concatenate([a.astype(float) for a in (p.positions, p.normals, p.uv, p.colors) if a is not None], axis=1)
    done = []
    while len(faces):
        at = rows[:, :3].astype(np.float32).astype(float)
        split = np.zeros(faces.shape, dtype=bool)
        for e in range(3):
            one, two = at[faces[:, e]], at[faces[:, (e + 1) % 3]]
            half = 0.5 * np.sqrt(dot(two - one, two - one))
            for across, out_along in breaks(0.5 * (one + two)):
                split[:, e] |= (half > 0.5 * FINE_M) & (np.abs(across) < half) & (out_along > -half)
        done.append(faces[~split.any(axis=1)])
        faces, split = faces[split.any(axis=1)], split[split.any(axis=1)]
        if not len(faces):
            break
        middle = np.full(faces.shape, -1, dtype=np.int64)
        for e in range(3):
            mine = np.flatnonzero(split[:, e])
            middle[mine, e] = len(rows) + np.arange(len(mine))
            rows = np.concatenate([rows, 0.5 * (rows[faces[mine, e]] + rows[faces[mine, (e + 1) % 3]])])
        out = []
        for (a, b, c), (ab, bc, ca) in zip(faces.tolist(), middle.tolist(), strict=True):
            ring = [v for v in (a, ab, b, bc, c, ca) if v >= 0]
            start = next(i for i, v in enumerate(ring) if v in (ab, bc, ca))  # a fan from a middle has no flat triangle
            ring = ring[start:] + ring[:start]
            out += [(ring[0], ring[i], ring[i + 1]) for i in range(1, len(ring) - 1)]
        faces = np.array(out, dtype=np.int64)
    fine = np.concatenate([np.zeros((0, 3), dtype=np.int64), *done])
    n = rows[:, 3:6]
    normals = np.where((np.arange(len(rows)) < len(p.positions))[:, None], n, n / np.maximum(np.sqrt(dot(n, n)), 1e-12)[:, None])
    made = replace(p, positions=rows[:, :3], normals=normals, uv=rows[:, 6:8], colors=rows[:, 8:12] if p.colors is not None else None,
                   indices=np.concatenate([keep, fine]))
    return made, np.arange(len(keep) + len(fine)) >= len(keep)


def broken(primitives: Sequence[GlbPrimitive], lines: Sequence[tuple[float, float]]) -> tuple[list[GlbPrimitive], np.ndarray]:
    """The surfaces of a shell round the z axis, cut finer along its breaks, and which fragment each triangle goes to."""
    skin = Skin(_corners(primitives))
    corner, sheet = skin.tris.reshape(-1, 3), np.repeat(skin.sheet, 3)
    lo, hi = np.full((int(skin.sheet.max()) + 1, 3), np.inf), np.full((int(skin.sheet.max()) + 1, 3), -np.inf)
    np.minimum.at(lo, sheet, corner)
    np.maximum.at(hi, sheet, corner)
    lo, hi = (np.where(np.isfinite(v), v, 0.0) for v in (lo, hi))
    size = hi - lo
    small = np.sqrt(dot(size, size)) <= SMALL_PART_M
    count = sum(len(p.indices) // 3 for p in primitives)
    of = np.zeros(count, dtype=np.int64)
    of[skin.origin] = skin.sheet
    whole = small[of]
    home = sector_of(0.5 * (lo + hi), lines)[of]
    out, dealt, first = [], [], 0
    for p in primitives:
        mine = slice(first, first + len(p.indices) // 3)
        first = mine.stop
        made, cut = halved(p, ~whole[mine], lambda at: _breaks(at, lines))
        part = np.zeros(len(cut), dtype=np.int64)
        part[~cut] = home[mine][whole[mine]]
        part[cut] = sector_of(_corners([made])[cut].mean(axis=1), lines)
        out.append(made)
        dealt.append(part)
    return out, np.concatenate(dealt)


def picked(p: GlbPrimitive, mask: np.ndarray) -> GlbPrimitive:
    """The triangles ``mask`` of ``p``, with the corners they use."""
    used, indices = np.unique(p.indices.reshape(-1, 3)[mask], return_inverse=True)
    return replace(p, positions=p.positions[used], normals=p.normals[used], uv=p.uv[used], indices=indices.reshape(-1),
                   colors=p.colors[used] if p.colors is not None else None)


def _joined(parts: Sequence[GlbPrimitive]) -> list[GlbPrimitive]:
    """One surface per material, in the order they come."""
    out: dict[tuple[str, bool], list[GlbPrimitive]] = {}
    for p in parts:
        if len(p.indices):
            out.setdefault((p.material, p.colors is not None), []).append(p)
    joined = []
    for some in out.values():
        base = np.cumsum([0, *(len(p.positions) for p in some)])
        joined.append(some[0] if len(some) == 1 else replace(
            some[0], positions=np.concatenate([p.positions for p in some]), normals=np.concatenate([p.normals for p in some]),
            uv=np.concatenate([p.uv for p in some]), colors=np.concatenate([p.colors for p in some]) if some[0].colors is not None else None,
            indices=np.concatenate([p.indices + b for p, b in zip(some, base, strict=False)])))
    return joined


def _clinging(touch: Contacts, tris: np.ndarray, solid: np.ndarray, size: np.ndarray, of_part: np.ndarray) -> np.ndarray:
    """``of_part``, each solid's part, with the small solids that lie on another part's hull given to that one."""
    count, parts = touch.count, int(of_part.max()) + 1
    lo, hi = np.full((count, 3), np.inf), np.full((count, 3), -np.inf)
    np.minimum.at(lo, solid, tris.min(axis=1))
    np.maximum.at(hi, solid, tris.max(axis=1))
    much = np.zeros(count * parts, dtype=np.int64)
    pairs = np.array(touch.between(np.arange(count)), dtype=np.int64).reshape(-1, 3)
    np.add.at(much, pairs[:, 1] * parts + of_part[pairs[:, 2]], pairs[:, 0])
    np.add.at(much, pairs[:, 2] * parts + of_part[pairs[:, 1]], pairs[:, 0])
    much = much.reshape(count, parts)
    each = np.arange(count)
    own = much[each, of_part].copy()
    much[each, of_part] = -1
    best = much.argmax(axis=1)
    small = size <= FITTING_SHARE * np.bincount(of_part, weights=size, minlength=parts)[of_part]
    return np.where(small & (np.sqrt(dot(hi - lo, hi - lo)) >= FITTING_M) & (much[each, best] > CLINGS * own), best, of_part)


def _homes(tris: np.ndarray, part: np.ndarray, section: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Per triangle the fragment it goes to, and per fragment the section it leaves with; ``part`` is its chunk, or its share of a shell. A
    section's largest fragment comes first."""
    solid = solids(tris, part)
    touch = Contacts(tris, solid)
    leaves, whose = np.zeros(int(part.max()) + 1, dtype=np.int64), np.zeros(touch.count, dtype=np.int64)
    leaves[part], whose[solid] = section, part
    size = np.bincount(solid, weights=areas(tris), minlength=touch.count)
    whose = _clinging(touch, tris, solid, size, whose)
    island = touch.islands(whose)
    count = int(island.max()) + 1
    size = np.bincount(island, weights=size, minlength=count)
    of_part = np.zeros(count, dtype=np.int64)
    of_part[island] = whose
    of_section = leaves[of_part]
    largest = np.zeros(len(leaves))
    np.maximum.at(largest, of_part, size)
    root = size >= AS_LARGE * largest[of_part]
    group = np.arange(count)  # islands joined so far, by their least number; a group holds one root at most

    def top(i: int) -> int:
        while group[i] != i:
            i = int(group[i])
        return i

    held = {int(i): int(i) for i in np.flatnonzero(root)}  # a group's root
    for _, one, two in touch.between(island):
        a, b = sorted((top(one), top(two)))
        if a == b or (a in held and b in held):
            continue
        group[b] = a
        if b in held:
            held[a] = held.pop(b)
    main = {int(p): int(min(np.flatnonzero(root & (of_part == p)), key=lambda i: (-size[i], i))) for p in np.unique(of_part)}
    goes = np.array([held.get(top(i), main[int(of_part[i])]) for i in range(count)])
    roots = sorted(held.values(), key=lambda i: (of_section[i], -size[i], i))
    number = np.zeros(count, dtype=np.int64)
    number[roots] = np.arange(len(roots))
    return number[goes][island][solid], of_section[roots]


def dealt_out(chunks: Mapping[str, tuple[Sequence[GlbPrimitive], np.ndarray]],
              shells: Mapping[str, tuple[tuple[float, float], ...]] | None = None, tear: Tear | None = None) -> list[Fragment]:
    """The fragments of one render piece, each section's largest first. ``chunks``: by section its open skin and where that one's origin lies in
    the body frame, which is on its axis if it is one of the ``shells``. The sections of ``tear`` are dealt out anew among themselves."""
    sections, surfaces, part, section = list(chunks), [], [], []
    torn = [sections.index(name) for name in tear.sections] if tear is not None else []  # their parts come first, in this order
    parts = len(torn)
    for k, name in enumerate(sections):
        some = [p for p in chunks[name][0] if len(p.indices)]
        lines = (shells or {}).get(name)
        if tear is not None and name in tear.sections:
            some, goes = tear.apart(name, some, np.asarray(chunks[name][1], dtype=float))
            surfaces += [Placed(p, np.asarray(chunks[name][1], dtype=float), name) for p in some]
            part.append(goes)
            section.append(np.array(torn)[goes])
            continue
        if lines:
            some, share = broken(some, lines)
        else:
            share = np.zeros(sum(len(p.indices) // 3 for p in some), dtype=np.int64)
        surfaces += [Placed(p, np.asarray(chunks[name][1], dtype=float), name) for p in some]
        part.append(parts + share)
        section.append(np.full(len(share), k))
        parts += int(share.max()) + 1
    goes, leaves = _homes(np.concatenate([p.tris for p in surfaces]), np.concatenate(part), np.concatenate(section))
    return [Fragment(sections[k], _taken(surfaces, goes == f)) for f, k in enumerate(leaves)]


def _taken(surfaces: Sequence[Placed], mask: np.ndarray) -> list[Placed]:
    """The triangles ``mask`` of ``surfaces``, counted through all of them."""
    out, first = [], 0
    for p in surfaces:
        mine = mask[first:first + len(p)]
        first += len(p)
        if mine.any():
            out.append(p if mine.all() else replace(p, surface=picked(p.surface, mine)))
    return out


def ride(fragment: Fragment, on: Sequence[Fragment]) -> list[Fragment]:
    """``fragment``'s islands as a set per fragment ``on`` they are stuck in, each island with the one nearest it."""
    tris, points = fragment.tris, [f.tris.mean(axis=1) for f in on]
    solid = solids(tris, np.zeros(len(tris), dtype=np.int64))
    touch = Contacts(tris, solid)
    island = touch.islands(np.zeros(touch.count, dtype=np.int64))[solid]
    nearest = []
    for i in range(int(island.max()) + 1):
        corners = tris[island == i].reshape(-1, 3)
        middle = 0.5 * (corners.min(axis=0) + corners.max(axis=0))
        far = [float(dot(p - middle, p - middle).min()) for p in points]
        nearest.append(far.index(min(far)))
    goes = np.array(nearest)[island]
    return [Fragment(fragment.section, _taken(fragment.surfaces, goes == k), (on[k].section, k)) for k in range(len(on)) if (goes == k).any()]


def deal_shapes(fragments: Sequence[Fragment], sections: Mapping[str, Sequence[tuple[np.ndarray, np.ndarray]]]) -> None:
    """Gives every collision shape (by section, its box in the body frame) to the fragment most of whose skin of that section lies in it, or
    is nearest it."""
    for section, boxes in sections.items():
        skins = []
        for f in fragments:
            mine = [p.tris for p in f.surfaces if p.section == section]
            if mine:
                skins.append((f, np.concatenate(mine)))
        if len(skins) > 1:
            skins = [(f, (_once(tris) + 0.5) * TOUCH_M) for f, tris in skins]
        for k, (lo, hi) in enumerate(boxes):
            if len(skins) == 1:
                best = 0
            else:
                inside = [int(np.all((at >= lo - TOUCH_M) & (at <= hi + TOUCH_M), axis=1).sum()) for _, at in skins]
                middle = 0.5 * (lo + hi)
                far = [0.0 if any(inside) else float(dot(at - middle, at - middle).min()) for _, at in skins]
                best = min(range(len(skins)), key=lambda i: (-inside[i], far[i], i))
            skins[best][0].shapes.setdefault(section, []).append(k)


__all__ = ["RIDES", "SHELLS", "Contacts", "Fragment", "Placed", "areas", "broken", "deal_shapes", "dealt_out", "ride", "sector_of", "solids"]
