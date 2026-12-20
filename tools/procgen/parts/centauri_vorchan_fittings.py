"""The Centauri Vorchan's small fittings, drawn again from what its source model measures: thinned face by face, a pipe or a drum of a
few meters breaks up into splinters. Each of these shells is a simple solid, so it is taken as one:

- :func:`piped`: a bent pipe, swept along its measured middle line, its collars and flanges with it,
- :func:`turned`: a drum, a collar or a cup, turned from its measured outline,
- :func:`prism`: a plate, a block or a clamp, its outline carried straight through without the fine bevels,
- :func:`fitted`: any other, thinned no further than a set distance off its own surface,
- :func:`hub`, :func:`stud`, :func:`drum`, :func:`vent`: the parts made of several shells.

Everything is in the ship's frame, meters; faces look outward.
"""

from __future__ import annotations

import heapq

import numpy as np

from ..core import stl_clean
from ..core.floating import _point_triangle

SAMPLES = 220  # the points of a surface its thinned self is checked at


# --- the solids -------------------------------------------------------------------------------------------------------------------
def _unit(v: np.ndarray) -> np.ndarray:
    return v / max(float(np.linalg.norm(v)), 1e-12)


def _across(axis: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Two directions square to an axis and to each other, turning round it the right way."""
    side = _unit(np.cross(np.eye(3)[int(np.argmin(np.abs(axis)))], axis))
    return side, np.cross(axis, side)


def _skin(rings: list[np.ndarray], ends: tuple[bool, bool]) -> np.ndarray:
    """The faces between rings of as many corners each, one after the other, with flat ends where asked."""
    count = len(rings[0])
    after = np.roll(np.arange(count), -1)
    out = []
    for a, b in zip(rings[:-1], rings[1:], strict=True):
        out += [np.stack([a, a[after], b[after]], axis=1), np.stack([a, b[after], b], axis=1)]
    for ring, closed, first in ((rings[0], ends[0], True), (rings[-1], ends[1], False)):
        if closed:
            fan = np.stack([np.repeat(ring[:1], count - 2, axis=0), ring[1:-1], ring[2:]], axis=1)
            out.append(fan[:, ::-1] if first else fan)
    tris = np.concatenate(out)
    return tris[np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1) > 1e-6]


def swept(line: np.ndarray, radii: np.ndarray, sides: int, ends: tuple[bool, bool] = (False, False)) -> np.ndarray:
    """A round pipe along a line of points, mitred at each, ``radii`` at each; its corners stand a little outside the circle, so the
    pipe is as thick as the measured one."""
    ways = [_unit(b - a) if np.linalg.norm(b - a) > 1e-6 else None for a, b in zip(line[:-1], line[1:], strict=True)]
    for k, way in enumerate(ways):  # a step in the radius alone goes the way the pipe does
        if way is None:
            ways[k] = next(w for w in [*ways[k + 1:], *ways[:k][::-1]] if w is not None)
    turn = 2.0 * np.pi * (np.arange(sides) + 0.5) / sides
    grown = radii / np.sqrt(np.cos(np.pi / sides))
    side, _ = _across(ways[0])
    rings = []
    for k, at in enumerate(line):
        into, on = ways[max(k - 1, 0)], ways[min(k, len(ways) - 1)]
        side = _unit(side - (side @ into) * into)
        loop = np.outer(np.cos(turn), side) + np.outer(np.sin(turn), np.cross(into, side))
        mitre = _unit(into + on)
        loop = loop - np.outer((loop @ mitre) / max(float(into @ mitre), 0.5), into)  # slid along the pipe onto the mitre's plane
        rings.append(at + grown[k] * loop)
        side = side - (side @ on) * on  # carried round the bend without a twist
    return _skin(rings, ends)


def lathed(origin: np.ndarray, axis: np.ndarray, profile: np.ndarray, sides: int, ends: tuple[bool, bool] = (False, False), part: tuple[float, float] | None = None) -> np.ndarray:
    """A shape turned round an axis: ``profile`` is (how far along the axis, radius) from its back to its front, outside to inside.
    ``part``: only this arc of it (radians), open along the cut."""
    side, up = _across(axis)
    if part is None:
        turn = 2.0 * np.pi * (np.arange(sides) + 0.5) / sides
    else:
        turn = np.linspace(*part, sides + 1)
    round_ = np.outer(np.cos(turn), side) + np.outer(np.sin(turn), up)
    grown = 1.0 / np.sqrt(np.cos(0.5 * float(turn[1] - turn[0])))
    rings = [origin + t * axis + grown * r * round_ for t, r in profile]
    tris = _skin(rings, ends)
    if part is not None:  # without the faces that would close the cut
        tris = tris[~_closing(tris, rings)]
    return tris


def _closing(tris: np.ndarray, rings: list[np.ndarray]) -> np.ndarray:
    """Which faces of a part turned skin run from its last corner back to its first."""
    first, last = np.array([r[0] for r in rings]), np.array([r[-1] for r in rings])
    touches = lambda line: (np.abs(tris[:, :, None] - line[None, None]).max(axis=-1) < 1e-9).any(axis=(1, 2))  # noqa: E731
    return touches(first) & touches(last) & (len(rings[0]) > 2)


def extruded(outline: np.ndarray, origin: np.ndarray, u: np.ndarray, v: np.ndarray, low: float, high: float, ends: tuple[bool, bool]) -> np.ndarray:
    """A convex outline (points along ``u`` and ``v``, either way round) carried along their common normal from ``low`` to ``high``."""
    axis = np.cross(u, v)
    area = float((outline[:, 0] * np.roll(outline[:, 1], -1) - np.roll(outline[:, 0], -1) * outline[:, 1]).sum())
    flat = outline if area > 0.0 else outline[::-1]
    ring = origin + flat[:, :1] * u + flat[:, 1:] * v
    return _skin([ring + low * axis, ring + high * axis], ends)


# --- measuring the model's shells ---------------------------------------------------------------------------------------------------
def _normals(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    size = np.linalg.norm(n, axis=1)
    return n / np.maximum(size, 1e-12)[:, None], 0.5 * size


def _straightened(line: np.ndarray, tol: float) -> np.ndarray:
    """The points a line needs to stay within ``tol`` of itself (Douglas and Peucker)."""
    keep = {0, len(line) - 1}
    spans = [(0, len(line) - 1)]
    while spans:
        i, j = spans.pop()
        if j - i < 2:
            continue
        run = line[j] - line[i]
        s = np.clip((line[i + 1:j] - line[i]) @ run / max(float(run @ run), 1e-12), 0.0, 1.0)
        off = np.linalg.norm(line[i + 1:j] - line[i] - s[:, None] * run, axis=1)
        k = int(np.argmax(off))
        if off[k] > tol:
            keep.add(i + 1 + k)
            spans += [(i, i + 1 + k), (i + 1 + k, j)]
    return line[sorted(keep)]


def _furthest(start: int, near: list[dict[int, float]]) -> tuple[int, list[int], np.ndarray]:
    """The node furthest from ``start`` along the links, the way there, and how far each node is."""
    far, before = np.full(len(near), np.inf), np.full(len(near), -1)
    far[start], queue = 0.0, [(0.0, start)]
    while queue:
        d, at = heapq.heappop(queue)
        if d > far[at]:
            continue
        for to, step in near[at].items():
            if d + step < far[to]:
                far[to], before[to] = d + step, at
                heapq.heappush(queue, (d + step, to))
    end = int(np.argmax(np.where(np.isfinite(far), far, -1.0)))
    way = [end]
    while before[way[-1]] >= 0:
        way.append(int(before[way[-1]]))
    return end, way[::-1], far


def _unhooked(line: np.ndarray, count: np.ndarray, radius: float) -> np.ndarray:
    """A pipe's middle line without the stray points at its ends, where the rim of a cut or a flange's face leads it astray: those
    that few corners (``count``) stand round, and short turns back."""
    whole = float(np.median(count))
    for _ in range(2):
        while len(line) > 2:
            last, before = line[-1] - line[-2], line[-2] - line[-3]
            stray = count[-1] < 0.3 * whole and np.linalg.norm(last) < 3.0 * radius
            if not stray and (np.linalg.norm(last) > 1.5 * radius or (count[-1] >= 0.6 * whole and _unit(last) @ _unit(before) > 0.75)):
                break
            line, count = line[:-1], count[:-1]
        line, count = line[::-1], count[::-1]
    return line


def middle_lines(tris: np.ndarray, radius: float, branches: bool = False) -> list[np.ndarray]:
    """The line down the middle of a round pipe's skin: each corner goes ``radius`` inward, against its faces, and the corners that
    land together are one point of the line. With ``branches``, the lines of the pipes that leave it too."""
    vertices, faces = stl_clean.welded(tris, 0.02)
    n, area = _normals(tris)
    out = np.zeros_like(vertices)
    for k in range(3):
        np.add.at(out, faces[:, k], n * area[:, None])
    inner = vertices - radius * out / np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-12)
    homes: list[np.ndarray] = []
    members: list[list[np.ndarray]] = []
    of = np.zeros(len(inner), dtype=int)
    for k, p in enumerate(inner):
        d = np.linalg.norm(np.array(homes) - p, axis=1) if homes else np.array([np.inf])
        j = int(np.argmin(d))
        if d[j] > 0.45 * radius:
            j = len(homes)
            homes.append(p)
            members.append([])
        members[j].append(p)
        of[k] = j
    nodes = np.array([np.mean(m, axis=0) for m in members])
    near: list[dict[int, float]] = [{} for _ in nodes]
    for a, b in np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]):
        i, j = int(of[a]), int(of[b])
        if i != j:
            near[i][j] = near[j][i] = float(np.linalg.norm(nodes[i] - nodes[j]))
    weight = np.array([len(m) for m in members])
    end, _, _ = _furthest(int(np.argmax(weight)), near)
    _, way, _ = _furthest(end, near)
    lines = [_unhooked(nodes[way], weight[way], radius)]
    while branches:
        _, off = _along(nodes, lines[0])
        for line in lines[1:]:
            off = np.minimum(off, _along(nodes, line)[1])
        left = off > 2.0 * radius
        links = [{j: d for j, d in near[i].items() if left[j]} if left[i] else {} for i in range(len(nodes))]
        if not left.any() or not any(links):
            break
        start = int(np.argmax(np.where(left, off, -1.0)))
        _, way, far = _furthest(start, links)
        if len(way) < 2 or far[way[-1]] < 4.0 * radius:
            break
        stub = nodes[way]
        at, _ = _along(stub[-1:], lines[0])
        lines.append(np.concatenate([stub, _at(lines[0], float(at[0]))[None]]))
    return lines


def _along(points: np.ndarray, line: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far along a line the point nearest each of ``points`` lies, and how far off it they are."""
    runs = line[1:] - line[:-1]
    length = np.linalg.norm(runs, axis=1)
    s = np.clip(((points[:, None] - line[:-1]) * runs).sum(axis=-1) / np.maximum(length**2, 1e-12), 0.0, 1.0)
    off = np.linalg.norm(points[:, None] - line[:-1] - s[..., None] * runs, axis=-1)
    k = np.argmin(off, axis=1)
    row = np.arange(len(points))
    return np.concatenate([[0.0], np.cumsum(length)])[k] + s[row, k] * length[k], off[row, k]


def _at(line: np.ndarray, far: float) -> np.ndarray:
    """The point of a line this far along it, past its ends straight on."""
    length = np.linalg.norm(line[1:] - line[:-1], axis=1)
    start = np.concatenate([[0.0], np.cumsum(length)])
    k = int(np.clip(np.searchsorted(start, far) - 1, 0, len(length) - 1))
    return line[k] + (line[k + 1] - line[k]) * (far - start[k]) / length[k]


def piped(tris: np.ndarray, radius: float, sides: int, tol: float = 0.12, collars: float = 0.0, flange: tuple[float, float] | None = None,
          branches: bool = False, dive: bool = False) -> np.ndarray:
    """A pipe's shell as a pipe: swept along its middle line, straightened within ``tol`` of its radius. ``collars``: where the skin
    stands out past this many radii away from the ends, a ring that far out. ``flange``: the radius and the thickness of the disc each
    end stands on. ``branches``: the thinner runs that leave it too. ``dive``: each end turns down into the deck."""
    line, *others = middle_lines(tris, radius, branches)
    line = _straightened(line, tol * radius)
    points = np.unique(tris.reshape(-1, 3).round(3), axis=0)
    for end, beside in ((0, 1), (-1, -2)):  # carried on to where the skin itself ends
        way = _unit(line[end] - line[beside])
        ahead = (points - line[end]) @ way
        close = (ahead > 0.0) & (np.linalg.norm(points - line[end] - ahead[:, None] * way, axis=1) < (1.2 if flange is None else 2.5) * radius) & (ahead < (1.0 if flange is None else 3.0) * radius)
        if close.any():
            line[end] = line[end] + float(ahead[close].max()) * way
    if dive:
        down = np.array([0.0, -1.0 if line[:, 1].mean() > 0.0 else 1.0, 0.0])
        line = np.array([line[0] + 1.3 * radius * _unit(down + 0.3 * _unit(line[0] - line[1])), *line, line[-1] + 1.3 * radius * _unit(down + 0.3 * _unit(line[-1] - line[-2]))])
    total = float(np.linalg.norm(line[1:] - line[:-1], axis=1).sum())
    knots = [(float(t), radius) for t in np.concatenate([[0.0], np.cumsum(np.linalg.norm(line[1:] - line[:-1], axis=1))])]
    if collars:
        far, off = _along(points, line)
        out = np.sort(far[(off > collars * radius) & (far > 2.0 * radius) & (far < total - 2.0 * radius)])
        for run in np.split(out, np.flatnonzero(np.diff(out) > 3.0 * radius) + 1) if len(out) else []:
            a, b = float(run[0]), float(run[-1])
            if b - a > 0.2 * radius:
                wide = float(np.median(off[(far >= a) & (far <= b) & (off > collars * radius)]))
                knots = [k for k in knots if not a <= k[0] <= b] + [(a, radius), (a, wide), (b, wide), (b, radius)]
    if flange is not None:
        wide, thick = flange
        knots = [(0.0, wide), (thick, wide), (thick, radius), *(k for k in knots if thick < k[0] < total - thick), (total - thick, radius), (total - thick, wide), (total, wide)]
    knots.sort(key=lambda k: k[0])
    stubs = [swept(q := _straightened(o, 2.0 * tol * radius), np.full(len(q), radius), sides) for o in others]
    return np.concatenate([swept(np.array([_at(line, t) for t, _ in knots]), np.array([r for _, r in knots]), sides), *stubs])


def spun(tris: np.ndarray, axis: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A round shell's middle on its axis, and every corner's place along the axis and off it."""
    axis = _unit(np.asarray(axis, dtype=float))
    u, v = _across(axis)
    points = np.unique(tris.reshape(-1, 3).round(3), axis=0)
    flat = np.column_stack([points @ u, points @ v])
    a = np.column_stack([2.0 * flat, np.ones(len(flat))])
    reach = np.linalg.norm(flat - 0.5 * (flat.min(axis=0) + flat.max(axis=0)), axis=1)
    rim = reach > 0.93 * reach.max()
    cu, cv, _ = np.linalg.lstsq(a[rim], (flat[rim] ** 2).sum(axis=1), rcond=None)[0]
    along = points @ axis
    middle = cu * u + cv * v + float(along.min()) * axis
    return middle, along - along.min(), np.linalg.norm(flat - (cu, cv), axis=1)


def turned(tris: np.ndarray, axis: np.ndarray, sides: int, tol: float = 0.1, ends: tuple[bool, bool] = (False, False)) -> np.ndarray:
    """A round shell turned from its own outline, the outermost radius at each step along the axis."""
    middle, along, off = spun(tris, axis)
    steps = np.unique(along.round(1))
    outline = np.array([(along[near].mean(), off[near].max()) for s in steps if (near := np.abs(along - s) < 0.051).any()])
    outline = outline[outline[:, 1] > 0.6 * np.minimum(np.roll(outline[:, 1], 1), np.roll(outline[:, 1], -1))]  # a lone inner corner is not the outline
    return lathed(middle, _unit(np.asarray(axis, dtype=float)), _straightened(outline, tol), sides, ends)


def _hull_2d(points: np.ndarray) -> np.ndarray:
    """The convex outline round flat points, counterclockwise."""
    p = points[np.lexsort((points[:, 1], points[:, 0]))]
    half = []
    for run in (p, p[::-1]):
        chain: list[np.ndarray] = []
        for q in run:
            while len(chain) > 1 and np.cross(np.append(chain[-1] - chain[-2], 0.0), np.append(q - chain[-1], 0.0))[2] <= 1e-9:
                chain.pop()
            chain.append(q)
        half += chain[:-1]
    return np.array(half)


def _unbeveled(outline: np.ndarray, short: float) -> np.ndarray:
    """A convex outline with every side shorter than ``short`` taken away and its neighbors run on until they meet."""
    while len(outline) > 4:
        runs = np.roll(outline, -1, axis=0) - outline
        length = np.linalg.norm(runs, axis=1)
        for k in np.argsort(length, kind="stable"):
            if length[k] >= short:
                return outline
            a, b = outline[k - 1], runs[k - 1]
            c, d = outline[(k + 1) % len(outline)], runs[(k + 1) % len(outline)]
            turn = b[0] * d[1] - b[1] * d[0]
            if turn > 0.2 * np.linalg.norm(b) * np.linalg.norm(d):
                s = ((c - a)[0] * d[1] - (c - a)[1] * d[0]) / turn
                corner = a + s * b
                if np.linalg.norm(corner - outline[k]) < 3.0 * short:
                    outline = outline.copy()
                    outline[k] = corner
                    outline = np.delete(outline, (k + 1) % len(outline), axis=0)
                    break
        else:
            return outline
    return outline


def prism(tris: np.ndarray, axis: np.ndarray, short: float = 0.5, ends: tuple[bool, bool] | None = None) -> np.ndarray:
    """A convex block or plate as its outline across ``axis`` carried straight through, its bevels run out to their corners. An end the
    model leaves open, where it sinks into the hull, stays open unless ``ends`` says."""
    axis = _unit(np.asarray(axis, dtype=float))
    u, v = _across(axis)
    n, area = _normals(tris)
    points = tris.reshape(-1, 3)
    along = points @ axis
    low, high = float(along.min()), float(along.max())
    outline = _unbeveled(_hull_2d(np.unique(np.column_stack([points @ u, points @ v]).round(3), axis=0)), short)
    whole = 0.5 * abs(float((outline[:, 0] * np.roll(outline[:, 1], -1) - np.roll(outline[:, 0], -1) * outline[:, 1]).sum()))
    if ends is None:
        at = tris.mean(axis=1) @ axis
        half = 0.5 * (low + high)
        ends = (float(area[(n @ axis < -0.9) & (at < half)].sum()) > 0.3 * whole, float(area[(n @ axis > 0.9) & (at > half)].sum()) > 0.3 * whole)
    return extruded(outline, np.zeros(3), u, v, low, high, ends)


def _spread(tris: np.ndarray, count: int) -> np.ndarray:
    """About this many points over a surface: its corners, and points inside the faces by their area, the same every time."""
    _, area = _normals(tris)
    inside = np.random.default_rng(1)
    face = inside.choice(len(tris), count, p=area / area.sum())
    share = inside.dirichlet((1.0, 1.0, 1.0), count)
    corners = np.unique(tris.reshape(-1, 3).round(3), axis=0)
    if len(corners) > count:
        corners = corners[np.linspace(0, len(corners) - 1, count).round().astype(int)]
    return np.concatenate([corners, (tris[face] * share[..., None]).sum(axis=1)])


def apart(a: np.ndarray, b: np.ndarray, count: int = SAMPLES) -> float:
    """How far one surface strays from the other (m), both ways, all but the worst hundredth of the points."""
    return max(float(np.quantile(_point_triangle(_spread(x, count), y).min(axis=1), 0.99)) for x, y in ((a, b), (b, a)))


def _gap(points: np.ndarray, tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Each point's nearest triangle, and how far off it is."""
    d = _point_triangle(points, tris)
    at = np.argmin(d, axis=1)
    return at, d[np.arange(len(points)), at]


def _crossed(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """``np.cross`` of two rows of vectors, without its checks: they take longer than the sum on a handful of rows."""
    return a[:, (1, 2, 0)] * b[:, (2, 0, 1)] - a[:, (2, 0, 1)] * b[:, (1, 2, 0)]


def fitted(tris: np.ndarray, tol: float, weld_m: float = 0.02) -> np.ndarray:
    """A flat-sided shell in as few faces as its shape needs: corner after corner is drawn onto a neighbor, the one that moves the
    surface least first, while every corner of the model stays within ``tol`` meters of what is left. A rim's corners run along the rim
    only, so windows and open ends keep their outline."""
    vertices, faces = stl_clean.welded(stl_clean.cleaned(tris), weld_m)
    faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]
    model = vertices[faces]
    model_low, model_high = model.min(axis=1), model.max(axis=1)
    live = {k: tuple(int(c) for c in f) for k, f in enumerate(faces)}
    round_: list[set[int]] = [set() for _ in vertices]
    for k, f in live.items():
        for c in f:
            round_[c].add(k)
    held: dict[int, list[np.ndarray]] = {k: [] for k in live}  # the corners drawn away so far, each with the face it lies nearest
    stamp = [0] * len(vertices)
    flat = np.cross(vertices[faces[:, 1]] - vertices[faces[:, 0]], vertices[faces[:, 2]] - vertices[faces[:, 0]])
    first = flat / np.maximum(np.linalg.norm(flat, axis=1, keepdims=True), 1e-12)  # how each face looked at the start

    def beside(v: int) -> dict[int, int]:
        out: dict[int, int] = {}
        for k in round_[v]:
            for c in live[k]:
                if c != v:
                    out[c] = out.get(c, 0) + 1
        return out

    def drawn(v: int, onto: list[int]) -> list[tuple[int, float, list[int], np.ndarray, list[np.ndarray], np.ndarray]]:
        """The neighbors of these a corner can be drawn onto, each with how far the surface moves, the faces left round the corner, how
        they lie then, and the model's corners they hold, each with its nearest face. All are measured in one go: a call to NumPy costs
        far more than the few faces in it."""
        near = beside(v)
        rim = [c for c, uses in near.items() if uses == 1]
        if any(uses > 2 for uses in near.values()) or len(rim) not in (0, 2):
            return []
        if rim:
            run = vertices[rim[1]] - vertices[rim[0]]
            size = float(run @ run)
            s = float(np.clip((vertices[v] - vertices[rim[0]]) @ run / size, 0.0, 1.0)) if size > 1e-12 else 0.0
            if np.linalg.norm(vertices[v] - vertices[rim[0]] - s * run) > tol:
                return []
            onto = [c for c in onto if c in rim]
        ways = []
        for to in onto:
            stay = [k for k in round_[v] if to not in live[k]]
            if stay and len(set(near) & set(beside(to))) == near[to]:  # else it would pinch the skin
                ways.append((to, stay))
        if not ways:
            return []
        every = vertices[[[to if c == v else c for c in live[k]] for to, stay in ways for k in stay]]
        n = _crossed(every[:, 1] - every[:, 0], every[:, 2] - every[:, 0])
        size = np.sqrt((n * n).sum(axis=1))
        sound = (size >= 1e-6) & ((n * first[[k for _, stay in ways for k in stay]]).sum(axis=1) >= 0.55 * size)  # no sliver, none tipped over
        points = [vertices[v], *(q for k in round_[v] for q in held[k])]
        far = _point_triangle(np.array(points), every)
        out, end = [], 0
        for to, stay in ways:
            own = slice(end, end := end + len(stay))
            worst = float(far[:, own].min(axis=1).max())
            if worst <= tol and sound[own].all():
                out.append((to, worst, stay, every[own], points, np.argmin(far[:, own], axis=1)))
        return out

    barred: set[tuple[int, int]] = set()

    def best(v: int) -> tuple[float, float, int] | None:
        steps = [(round(worst, 6), round(float(np.linalg.norm(vertices[v] - vertices[to])), 6), to)
                 for to, worst, *_ in drawn(v, sorted(c for c in beside(v) if (v, c) not in barred))]
        return min(steps, default=None)

    queue: list[tuple[float, float, int, int, int]] = []
    waiting: set[int] = set()  # the corners in the queue

    def enter(v: int) -> None:
        waiting.discard(v)
        if round_[v] and (step := best(v)) is not None:
            heapq.heappush(queue, (*step, v, stamp[v]))
            waiting.add(v)

    for v in range(len(vertices)):
        enter(v)
    while queue:
        _, _, to, v, when = heapq.heappop(queue)
        if not round_[v]:
            continue
        if when != stamp[v]:  # the skin round it has changed since: weighed again
            enter(v)
            continue
        found = next(iter(drawn(v, [to])), None)
        if found is not None:
            _, _, stay, after, points, at = found
            mids = np.concatenate([after.mean(axis=1), 0.5 * (after + np.roll(after, -1, axis=1)).reshape(-1, 3)])
            near = np.all((model_low < mids.max(axis=0) + 2.0 * tol) & (model_high > mids.min(axis=0) - 2.0 * tol), axis=1)
            if not near.any() or _gap(mids, model[near])[1].max() > 1.3 * tol:  # a face would span a hollow
                barred.add((v, to))
                found = None
        if found is None:
            enter(v)
            continue
        for k in [k for k in round_[v] if to in live[k]]:
            for c in live[k]:
                round_[c].discard(k)
            del live[k], held[k]
        for k in stay:
            live[k] = tuple(to if c == v else c for c in live[k])
            round_[to].add(k)
            held[k] = []
        for q, k in zip(points, at, strict=True):
            held[stay[int(k)]].append(q)
        round_[v] = set()
        for c in (to, *sorted(beside(to))):
            stamp[c] += 1
            if c not in waiting:
                enter(c)
    return np.array([[vertices[c] for c in f] for f in live.values()])


def least_bent(tris: np.ndarray) -> np.ndarray:
    """The axis of a shell that is mostly one wall round it: the way its faces look least."""
    n, area = _normals(tris)
    _, axes = np.linalg.eigh((n.T * area) @ n)
    axis = axes[:, 0]
    return axis if axis[int(np.argmax(np.abs(axis)))] > 0.0 else -axis


def most_faced(tris: np.ndarray) -> np.ndarray:
    """The axis of a plate: the way most of its surface looks."""
    n, area = _normals(tris)
    _, axes = np.linalg.eigh((n.T * area) @ n)
    axis = axes[:, 2]
    return axis if axis[int(np.argmax(np.abs(axis)))] > 0.0 else -axis


# --- the parts made of several shells ------------------------------------------------------------------------------------------------
# A hub: a low domed wheel of twelve teeth, measured once for the six (its own height up, radius; m).
HUB_OUTLINE = np.array([(0.0, 2.1), (1.03, 2.1), (1.5, 1.65), (1.55, 1.15), (1.86, 0.6)])
HUB_TEETH, HUB_TOOTH_M, HUB_ROOT_DEG, HUB_TIP_DEG, HUB_TIP_UP_M = 12, 2.72, 8.5, 3.0, 0.78
# A drum: five half rings side by side, wide and narrow in turn (its place across, radius; m from the first ring's side).
DRUM_OUTLINE = np.array([(0.0, 2.7), (0.9, 2.7), (0.9, 2.42), (1.6, 2.42), (1.6, 2.7), (2.33, 2.7), (2.33, 2.42), (3.03, 2.42), (3.03, 2.7), (3.9, 2.7)])
DRUM_ARC, DRUM_SIDES = np.radians(66.0), 5
# A lamp: a short can with a wider lipped rim, leaning out along ``LAMP_WAY`` (on the top).
LAMP_WAY, LAMP_LONG_M, LAMP_SIDES = (0.829, 0.559), 2.0, 9
# The rib-topped blocks: half their length at the hull and at the top, where the ribs stand, and the end's slots.
BLOCK_RIBS, BLOCK_RIB_M, BLOCK_STEP_M, BLOCK_SLOTS, BLOCK_SLOT_DEEP_M = 10, 0.23, 1.176, 5, 0.8
LOUVER_M, LOUVER_DEEP_M, LOUVER_OFF_M = 0.16, 1.1, 1.9  # an engine's louver: half its thickness, its depth, and how far off the slot's floor it starts
PAD_PROUD_M = 0.2  # the pontoons' rounded pads stand this far off the deck, so deck and pad never share a plane


def _box(low: np.ndarray, high: np.ndarray, sides: str) -> np.ndarray:
    """The asked faces of a box: "x", "y", "z" for the low side of an axis, "X", "Y", "Z" for the high one."""
    out = []
    for c in sides:
        k = "xyz".index(c.lower())
        a, b = (k + 1) % 3, (k + 2) % 3
        corner = np.tile(low, (4, 1))
        corner[:, k] = high[k] if c.isupper() else low[k]
        corner[[1, 2], a] = high[a]
        corner[[2, 3], b] = high[b]
        quad = corner if c.isupper() else corner[::-1]
        out += [quad[[0, 1, 2]], quad[[0, 2, 3]]]
    return np.array(out)


def hub(ring: np.ndarray) -> np.ndarray:
    """A toothed wheel with its domed cap, standing off the hull where its ring does."""
    up = 1.0 if ring[..., 1].mean() > 0.0 else -1.0
    axis = np.array([0.0, up, 0.0])
    low, high = ring.reshape(-1, 3).min(axis=0), ring.reshape(-1, 3).max(axis=0)
    middle = 0.5 * (low + high)
    middle[1] = low[1] if up > 0.0 else high[1]
    out = [lathed(middle, axis, HUB_OUTLINE, HUB_TEETH, (False, True))]
    side, on = _across(axis)
    way = lambda deg: np.cos(np.radians(deg)) * side + np.sin(np.radians(deg)) * on  # noqa: E731
    for k in range(HUB_TEETH):
        at = 360.0 * k / HUB_TEETH
        root, tip = 2.02, HUB_TOOTH_M
        a, b = root * way(at - HUB_ROOT_DEG), root * way(at + HUB_ROOT_DEG)
        c, d = tip * way(at + HUB_TIP_DEG), tip * way(at - HUB_TIP_DEG)
        top, edge = HUB_OUTLINE[1, 0] * axis, HUB_TIP_UP_M * axis
        quads = [(a + top, d + edge, c + edge, b + top), (a, d, d + edge, a + top), (c, b, b + top, c + edge), (d, c, c + edge, d + edge)]
        out.append(middle + np.array([t for q in quads for t in ((q[0], q[1], q[2]), (q[0], q[2], q[3]))]))
    return np.concatenate(out)


def drum(first: np.ndarray) -> np.ndarray:
    """The five half rings lying on a pod's deck, from the innermost one."""
    low, high = first.reshape(-1, 3).min(axis=0), first.reshape(-1, 3).max(axis=0)
    up = 1.0 if low[1] + high[1] > 0.0 else -1.0
    crown = high[1] if up > 0.0 else low[1]
    origin = np.array([low[0], crown - up * DRUM_OUTLINE[0, 1], 0.5 * (low[2] + high[2])])
    axis = np.array([1.0, 0.0, 0.0])
    side, on = _across(axis)
    middle = float(np.arctan2(up * on[1], up * side[1]))
    return lathed(origin, axis, DRUM_OUTLINE, DRUM_SIDES, (True, True), (middle - DRUM_ARC, middle + DRUM_ARC))


def lamp(rim: np.ndarray) -> np.ndarray:
    """A short can leaning out of the deck under its lipped rim, its face set back."""
    low, high = rim.reshape(-1, 3).min(axis=0), rim.reshape(-1, 3).max(axis=0)
    wide = 0.5 * float(high[2] - low[2])
    way = np.array([LAMP_WAY[0], LAMP_WAY[1] * (1.0 if low[1] + high[1] > 0.0 else -1.0), 0.0])
    outer = 0.5 * (low + high) + 0.4 * way
    outline = np.array([(-LAMP_LONG_M, 0.85 * wide), (-0.8, 0.85 * wide), (-0.75, wide), (0.0, wide), (-0.02, 0.76 * wide), (-0.3, 0.76 * wide)])
    return lathed(outer, way, outline, LAMP_SIDES, (False, True))


def pad(rim: np.ndarray, deck: float, wider: float = 0.0) -> np.ndarray:
    """A rounded pad lying on a pontoon's deck (``deck``: the deck's height), standing a little proud of it; ``wider``: how much of its
    rim across is another shell."""
    low, high = rim.reshape(-1, 3).min(axis=0) - (wider, 0.0, 0.0), rim.reshape(-1, 3).max(axis=0) + (wider, 0.0, 0.0)
    cut = 0.45
    x0, x1, z0, z1 = low[0], high[0], low[2], high[2]
    flat = np.array([(x0, z0 + cut), (x0 + cut, z0), (x1 - cut, z0), (x1, z0 + cut), (x1, z1 - cut), (x1 - cut, z1), (x0 + cut, z1), (x0, z1 - cut)])
    up = 1.0 if deck > 0.0 else -1.0
    u, v = np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, -up])
    return extruded(flat * (1.0, -up), np.zeros(3), u, v, up * deck - 0.3, up * deck + PAD_PROUD_M, (False, True))


def ribbed_block(tris: np.ndarray) -> np.ndarray:
    """The block behind a turret: ten ribs across its top, its slanted ends cut into slots."""
    low, high = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
    up = 1.0 if low[1] + high[1] > 0.0 else -1.0
    crown, foot = (high[1], low[1]) if up > 0.0 else (low[1], high[1])
    top, middle = crown - up * 0.36, 0.5 * (low[0] + high[0])
    half, narrow = 0.5 * (high[0] - low[0]), 0.5 * (high[0] - low[0]) - 1.43
    z0, z1 = low[2], high[2]
    out = []
    quad = lambda *c: out.extend([np.array([c[0], c[1], c[2]]), np.array([c[0], c[2], c[3]])])  # noqa: E731
    deep = BLOCK_SLOT_DEEP_M
    place = lambda x, y, z: np.array([middle + x, foot if y == 0 else top, z])  # noqa: E731
    quad(place(-half, 0, z0), place(-narrow, 1, z0), place(narrow, 1, z0), place(half, 0, z0))
    quad(place(half, 0, z1), place(narrow, 1, z1), place(-narrow, 1, z1), place(-half, 0, z1))
    quad(place(-narrow, 1, z0), place(-narrow, 1, z1), place(narrow, 1, z1), place(narrow, 1, z0))
    edges = np.linspace(z0, z1, 2 * BLOCK_SLOTS + 2)
    for s in (-1.0, 1.0):
        turn = quad if s > 0.0 else (lambda a, b, c, d: quad(d, c, b, a))
        turn(place(s * (half - deep), 0, z0), place(s * (narrow - deep), 1, z0), place(s * (narrow - deep), 1, z1), place(s * (half - deep), 0, z1))
        for k in range(BLOCK_SLOTS + 1):
            a, b = edges[2 * k], edges[2 * k + 1]
            turn(place(s * half, 0, a), place(s * narrow, 1, a), place(s * narrow, 1, b), place(s * half, 0, b))
            if k:
                turn(place(s * (half - deep), 0, a), place(s * (narrow - deep), 1, a), place(s * narrow, 1, a), place(s * half, 0, a))
            if k < BLOCK_SLOTS:
                turn(place(s * half, 0, b), place(s * narrow, 1, b), place(s * (narrow - deep), 1, b), place(s * (half - deep), 0, b))
    skin = np.array(out)
    if up < 0.0:
        skin = skin[:, ::-1]
    ribs = []
    for k in range(BLOCK_RIBS):
        x = middle + (k - 0.5 * (BLOCK_RIBS - 1)) * BLOCK_STEP_M
        a, b = np.array([x - BLOCK_RIB_M, min(top, crown), z0 + 0.5]), np.array([x + BLOCK_RIB_M, max(top, crown), z1 - 0.5])
        ribs.append(_box(a, b, "xXzZ" + ("Y" if up > 0.0 else "y")))
    return np.concatenate([skin, *ribs])


def louvers(slot: np.ndarray, places: np.ndarray) -> np.ndarray:
    """Upright bars from top to bottom across an engine's slot, at ``places`` across, standing aft of its glowing back wall."""
    low, high = slot.reshape(-1, 3).min(axis=0), slot.reshape(-1, 3).max(axis=0)
    back = low[2] + LOUVER_OFF_M
    bars = [_box(np.array([x - LOUVER_M, low[1] + 0.4, back]), np.array([x + LOUVER_M, high[1] - 0.4, back + LOUVER_DEEP_M]), "xXZ") for x in places]
    return np.concatenate(bars)


def grid_bars(block: np.ndarray) -> np.ndarray:
    """The bars across the recess in a pod's block, for the model's wire grid there."""
    up = 1.0 if block[..., 1].mean() > 0.0 else -1.0
    crown = float((block[..., 1] * up).max())
    x, z = GRID_AT
    edges = np.linspace(z - 3.4, z + 3.4, 2 * GRID_BARS)
    heights = sorted((up * (crown - 0.4), up * (crown - 0.06)))
    return np.concatenate([_box(np.array([x - 0.95, heights[0], edges[2 * k]]), np.array([x + 0.95, heights[1], edges[2 * k + 1]]), "zZ" + ("Y" if up > 0.0 else "y"))
                           for k in range(GRID_BARS)])


# --- which shell is drawn how -----------------------------------------------------------------------------------------------------
X, Y, Z = np.eye(3)
ROUGH_M = 0.14  # a fitting without a recipe keeps within this of the model
TINY_M = 0.07  # the pods' slotted bars and the boxes their pipes pass through, whose shape is its fine steps
TIGHTER = {  # by name: how far the shells that show more, or less, may stray (m)
    "turret_house": 0.12, "gun_house": 0.08, "pod": 0.1, "pontoon": 0.1, "neck_bar": 0.12, "slot": 0.12, "bay": 0.08, "strap": 0.12, "strap_cap": 0.12, "lip_rib": 0.16,
    "beak_hood": 0.08, "neck_plate": 0.09, "pod_front": 0.06, "turret_detail": 0.07, "tail": 0.12, "core": 0.1, "rail": 0.05, "hump_slat": 0.16, "fin_rib": 0.1}
# A pipe by its shell's name and faces: radius (m), sides, and what else :func:`piped` takes.
PIPES = {
    ("beak_pipe", 1200): (1.05, 12, 0.14), ("core_fitting", 480): (0.9, 10, 0.12), ("core_fitting", 502): (0.9, 10, 0.12), ("core_plate", 48): (0.9, 8, 0.12),
    ("core_plate", 70): (0.9, 8, 0.12), ("core_fitting", 360): (0.14, 4, 0.5), ("pod_pipe", 1200): (0.0, 9, 0.2), ("pod_pipe", 912): (0.65, 8, 0.2),
    ("pod_pipe", 1174): (0.78, 8, 0.2), ("pod_pipe", 1344): (0.3, 4, 0.8, 0.0, None, True), ("pod_pipe", 2688): (0.3, 4, 0.8, 0.0, None, True),
    ("pontoon_pipe", 1148): (2.6, 14, 0.06, 1.06, None, False, True), ("pontoon_pipe", 1510): (2.6, 14, 0.06, 1.06, None, False, True), ("pontoon_pipe", 1584): (0.62, 8, 0.2),
    ("pontoon_pipe", 2494): (1.44, 12, 0.12), ("gun_pipe", 1096): (0.44, 7, 0.3, 0.0, (0.9, 0.3)), ("pod_plate", 528): (0.6, 8, 0.2)}  # fmt: skip
TURNED_ROUND = {  # axis, sides, how far the outline may stray (m), closed ends
    ("neck_pipe", 284): (Z, 12, 0.1, (False, False)), ("neck_plate", 166): (Z, 14, 0.1, (True, True)), ("core_plate", 166): (Z, 14, 0.1, (True, True)),
    ("beak_plate", 98): (Y, 10, 0.2, (False, False)), ("beak_hood", 96): (Z, 10, 0.1, (False, False)), ("beak_hood", 98): (Z, 10, 0.1, (False, False)),
    ("pod_plate", 144): (X, 8, 0.2, (False, False))}  # fmt: skip
CARRIED = {("pod_plate", 54): Z, ("core_plate", 58): Z, ("core_plate", 38): Z, ("pontoon_clamp", 54): Z, ("hump_slat", 54): Z, ("core_plate", 62): X}  # :func:`prism`
DRUM_PARTS = {("pod_pipe", 347), ("pod_pipe", 348), ("pod_plate", 28), ("pod_plate", 191), ("pod_plate", 192)}
LAMP_PARTS = {("pontoon_plate", n) for n in (10, 11, 12, 106, 127, 138, 150)} | {("pod_plate", n) for n in (9, 12, 106)}
PAD_PARTS = {("pontoon_plate", 18), ("pontoon_plate", 162)}
GRID_AT, GRID_BARS = (59.5, 181.0), 6  # the wire grids in the pods' blocks: their middle across and along, and the bars drawn for each


def redrawn(entry: dict, tris: np.ndarray, deck: tuple[float, float]) -> np.ndarray:
    """One of the model's shells as drawn (``entry``: its row of the table; ``deck``: the pontoons' lowest and highest). A shell drawn
    with another one comes back empty."""
    name, kind = entry["name"], (entry["name"], entry["faces"])
    low, high = np.asarray(entry["box"][:3]), np.asarray(entry["box"][3:])
    size, middle = float((high - low).max()), 0.5 * (low + high)
    top = middle[1] > 0.0
    none = np.zeros((0, 3, 3))
    if kind in DRUM_PARTS and 4.0 < size < 5.5 and 44.0 < middle[0] < 49.0:
        return none
    if kind in LAMP_PARTS and size < 3.0 and middle[0] < 41.0 or kind in PAD_PARTS or kind in (("core_fitting", 408), ("pod_front", 16)):
        return none
    if name == "pod_plate" and size < 2.2 and np.abs(middle[[0, 2]] - GRID_AT).max() < 4.0 and kind[1] in (10, 11, 20):
        return none
    if kind in PIPES:
        radius, *rest = PIPES[kind]
        if not radius:  # the pods' two sizes of bent pipe
            radius = 0.5 * float(np.sort(high - low)[0]) - 0.05 if size < 8.0 else 1.0
        return piped(tris, radius, *rest)
    if kind in TURNED_ROUND:
        return turned(tris, *TURNED_ROUND[kind])
    if kind in CARRIED:
        return prism(tris, CARRIED[kind])
    if kind == ("pod_plate", 192):
        return turned(tris, Y if top else -Y, 10, 0.1, (False, True))
    if kind == ("core_fitting", 744):
        return hub(tris)
    if kind in (("pod_pipe", 374), ("pod_pipe", 375)):
        return drum(tris)
    if kind in (("pontoon_pipe", 648), ("pod_plate", 648)):
        return lamp(tris)
    if kind == ("pontoon_pipe", 360):
        return pad(tris, deck[1])
    if kind == ("pontoon_plate", 54):
        return pad(tris, deck[0], 0.18)
    if kind in (("core_fitting", 1430), ("core_fitting", 1453)):
        return ribbed_block(tris)
    return fitted(tris, TINY_M if entry["faces"] in (42, 78) else TIGHTER.get(name, ROUGH_M))


__all__ = ["apart", "drum", "extruded", "fitted", "grid_bars", "hub", "lamp", "lathed", "least_bent", "louvers", "middle_lines", "most_faced", "pad", "piped", "prism", "redrawn", "ribbed_block", "spun",
           "swept", "turned"]
