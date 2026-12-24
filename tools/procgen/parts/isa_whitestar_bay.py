"""The White Star's bay, at the stern between the two central rear fins: the cut in the tail, the door that closes it and the hall behind.

Shut, the tail is the model's own: the skin over the mouth is one piece (``Cut.shut``), joined to the hull at the very same points, and the
hull's own mesh draws it. The plates are that skin cut up, a model of their own that takes its place while the door is not shut.
It opens to port: its plates drop just under the skin and follow one another, edge to edge, round the flank into the hull, where they part
into a stack; the bar behind the tail draws into its port stub, and the wall behind the cabin folds against the cabin's
port side and drops into the flank after them. Two Nials stand in the hall one behind the other.

Frame: the ship's (x to starboard, y up, z aft from the bow's tip; meters). A soup is (n, 3, 6): each corner's place and normal.
"""

from __future__ import annotations

from collections.abc import Sequence
from typing import NamedTuple

import numpy as np

MOUTH_Z, BACK_Z = 174.0, 139.6  # the mouth's plane and the hall's back wall
HALF_X = 5.5  # the door is this wide to each side
FLOOR_Y, ROOF_Y = -2.6, 7.35
HALL_X = 4.85  # the hall's half width: the cabin's flanks lie just outside it
# The hall's section, starboard, from the roof's middle down to the floor's.
ARCH = ((0.0, 7.35), (1.6, 7.26), (2.9, 6.9), (3.75, 6.2), (4.22, 5.3), (4.6, 4.1), (4.8, 2.6), (HALL_X, 0.6), (HALL_X, -2.6))
WALL_X, WALL_TOP, WALL_FOOT = 4.3, 7.5, 4.6  # the opening in the cabin's rear wall
WALL_LEAN_DEG, WALL_Z, WALL_Y = 20.3, 178.44, 6.0  # how the wall leans, and where it stands at this height
WALL_DEEP_M = 0.14  # its window is drawn no deeper than this, so that the wall folds flat
WALL_DROP_M, WALL_PARK_X, WALL_DOWN = 5.1, -6.2, (0.8, 0.92)  # where the folded wall goes at the end: down, to port, and when it drops
BAR = (10,)  # the bar behind the tail
LIP_Z = 195.0  # aft of this the tail's end goes with the bar
PLATES, BAR_PIECES, WALL_PLATES = 8, 3, 6
THICK_M, PITCH_M = 0.09, 0.115  # a plate, and the room each takes where they lie parked
SINK_M, CROWN_M, FALL_M = 0.18, 0.22, 0.38  # how far a plate drops to pass under the skin, how much higher the tail is in the middle than at the
# door's edge, and how much deeper it falls away over one plate's width beyond it
SILL_UP_M = 0.09  # the frame round the mouth ends this far above the skin, or its edge shows as dots of light along the shut door's foot
SEAM_LIP_M, PORT_LIP_M, SEAM_SUNK_M = 0.16, 0.42, 0.035  # the lip the hull reaches under the shut door with, so that no light comes through the seam (wider to port,
# where the plates drop away from it as they go under)
STEP_M = 0.3  # how deep a lower plate's port edge reaches, so that the rim's light does not show through the step up to the next plate
PARK_X, PARK_Z = -6.35, -2.2  # where the parked plates' middles lie, and how far ahead they end up
NIALS = ((0.0, 1.9, 148.5), (0.0, 1.9, 165.2))  # the middles of the two fighters, noses aft
SHIFT = np.array([-1.0, 1.0, 1.0])


# Every x the door is cut at: its plates' edges and its bar's.
SEAMS_X = tuple(sorted({round(float(v), 6) for v in (*np.linspace(-HALF_X, HALF_X, PLATES + 1)[1:-1], *np.linspace(-HALF_X, HALF_X, BAR_PIECES + 1)[1:-1])}))


class Plate(NamedTuple):
    """One moving piece of the door: its faces where it lies shut, the joint it turns about, and its way: (share of the opening, how far
    it has moved, how far it has turned about y, and then rolled about z, in degrees; a step without a roll has none)."""

    name: str
    soup: np.ndarray
    joint: tuple[float, float, float]
    way: tuple[tuple, ...]
    skin: int  # how many of the faces, from the first, are the ship's skin; then come the piece's edges and back
    metal: int = 0  # and how many of the last are bare metal


# --- cutting --------------------------------------------------------------------------------------------------------------------------
def split(soup: np.ndarray, axis: int, at: float) -> tuple[np.ndarray, np.ndarray]:
    """A soup cut by a plane: what lies below it and what lies above."""
    s = soup[:, :, axis] - at
    low, high = (s <= 1e-6).all(axis=1), (s >= -1e-6).all(axis=1) & ~(s <= 1e-6).all(axis=1)
    out: tuple[list, list] = ([soup[low]], [soup[high]])
    for tri, d in zip(soup[~low & ~high], s[~low & ~high], strict=True):
        for sign, into in ((-1.0, out[0]), (1.0, out[1])):
            ring = []
            for a in range(3):
                b = (a + 1) % 3
                if d[a] * sign >= 0.0:
                    ring.append(tri[a])
                if d[a] * d[b] < 0.0:
                    # From the low corner to the high one, so that both faces of an edge get the very same point.
                    p, q, dp, dq = (tri[a], tri[b], d[a], d[b]) if d[a] < 0.0 else (tri[b], tri[a], d[b], d[a])
                    point = p + (q - p) * (dp / (dp - dq))
                    point[axis] = at
                    ring.append(point)
            into.append(np.array([[ring[0], ring[k], ring[k + 1]] for k in range(1, len(ring) - 1)]).reshape(-1, 3, 6))
    return tuple(_whole(np.concatenate(part)) for part in out)  # type: ignore[return-value]


def _whole(soup: np.ndarray) -> np.ndarray:
    """Without the faces a cut has left no area of."""
    c = np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3])
    return soup[np.sqrt((c * c).sum(axis=1)) > 1e-6]


def between(soup: np.ndarray, axis: int, lo: float, hi: float) -> np.ndarray:
    return split(split(soup, axis, lo)[1], axis, hi)[0]


def flat(tris: np.ndarray) -> np.ndarray:
    """Faces with their own normals."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    n /= np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]
    return np.concatenate([tris, np.repeat(n[:, None], 3, axis=1)], axis=2)


def _rims(soup: np.ndarray) -> np.ndarray:
    """The edges only one face has, as that face runs them, (n, 2, 6)."""
    _, at = np.unique(np.round(soup[..., :3].reshape(-1, 3) / 2e-3).astype(np.int64), axis=0, return_inverse=True)
    at = at.reshape(-1, 3)
    pairs = np.concatenate([np.stack([at[:, k], at[:, (k + 1) % 3]], axis=1) for k in range(3)])
    ends = np.concatenate([np.stack([soup[:, k], soup[:, (k + 1) % 3]], axis=1) for k in range(3)])
    key = np.sort(pairs, axis=1) @ np.array([1, int(at.max()) + 1])
    _, back, count = np.unique(key, return_inverse=True, return_counts=True)
    return ends[count[back] == 1]


def _loops(edges: np.ndarray) -> list[np.ndarray]:
    """Edges joined end to end into rings of points."""
    todo, out = [e for e in edges if np.linalg.norm(e[1] - e[0]) > 1e-4], []
    while todo:
        ring = list(todo.pop())
        while todo:
            gap = [min(np.linalg.norm(e[0] - ring[-1]), np.linalg.norm(e[1] - ring[-1])) for e in todo]
            k = int(np.argmin(gap))
            if gap[k] > 3.0 or np.linalg.norm(ring[0] - ring[-1]) < 1e-4:
                break
            e = todo.pop(k)
            ring.append(e[1] if np.linalg.norm(e[0] - ring[-1]) <= np.linalg.norm(e[1] - ring[-1]) else e[0])
        if len(ring) > 3:
            out.append(np.array(ring[:-1] if np.linalg.norm(ring[0] - ring[-1]) < 0.02 else ring))
    return out


def _filled(ring: np.ndarray, axis: int) -> list[np.ndarray]:
    """A flat ring of points as triangles, cutting off one corner at a time."""
    u, v = (k for k in range(3) if k != axis)
    p = ring[:, [u, v]]
    if np.sum(p[:, 0] * np.roll(p[:, 1], -1) - np.roll(p[:, 0], -1) * p[:, 1]) < 0.0:
        ring, p = ring[::-1], p[::-1]
    left, out = list(range(len(p))), []

    def turn(a: np.ndarray, b: np.ndarray, c: np.ndarray) -> np.ndarray:
        return (b[..., 0] - a[..., 0]) * (c[..., 1] - a[..., 1]) - (b[..., 1] - a[..., 1]) * (c[..., 0] - a[..., 0])

    while len(left) > 3:
        best, best_worth = 0, -np.inf
        for k in range(len(left)):
            i, j, m = left[k - 1], left[k], left[(k + 1) % len(left)]
            area = float(turn(p[i], p[j], p[m]))
            others = p[[q for q in left if q not in (i, j, m)]]
            blocked = area <= 1e-9 or bool(((turn(p[i], p[j], others) > 1e-9) & (turn(p[j], p[m], others) > 1e-9) & (turn(p[m], p[i], others) > 1e-9)).any())
            sides = np.linalg.norm(p[[i, j, m]] - p[[j, m, i]], axis=1)
            worth = -1e9 + area if blocked else area / float(sides.max() ** 2 + 1e-9)
            if worth > best_worth:
                best, best_worth = k, worth
        out.append(ring[[left[best - 1], left[best], left[(best + 1) % len(left)]]])
        left.pop(best)
    return [*out, ring[left]]


def capped(soup: np.ndarray, axis: int, at: float, facing: float, off: float = 0.0) -> np.ndarray:
    """The faces that close a soup where a plane has cut it."""
    e = _rims(soup)[..., :3]
    e = e[(np.abs(e[..., axis] - at) < 1e-3).all(axis=1)]
    if not len(e):
        return np.zeros((0, 3, 6))
    ends = e.reshape(-1, 3)
    if axis == 0 and ends[:, 2].min() < MOUTH_Z + 0.01:  # a cut that runs out at the mouth's plane is closed along it
        ends = ends[ends[:, 2] < MOUTH_Z + 0.01]
        e = np.concatenate([e, [[ends[ends[:, 1].argmin()], ends[ends[:, 1].argmax()]]]])
    tris = np.array([t for ring in _loops(e) for t in _filled(ring, axis)])
    return turned_to(tris + np.eye(3)[axis] * off * facing, axis, facing)


def turned_to(tris: np.ndarray, axis: int, facing: float) -> np.ndarray:
    """Flat faces, each turned to look along an axis."""
    out = flat(tris)
    wrong = out[:, 0, 3 + axis] * facing < 0.0
    out[wrong] = flat(out[wrong][:, ::-1, :3])
    return _whole(out)


def _thick(soup: np.ndarray, deep: float = THICK_M) -> np.ndarray:
    """A piece of skin with a back and edges."""
    back = soup[:, ::-1].copy()
    back[..., :3] -= deep * back[..., 3:]
    back[..., 3:] *= -1.0
    e = _rims(soup)
    a, b = e[:, 0, :3], e[:, 1, :3]
    a1, b1 = a - deep * e[:, 0, 3:], b - deep * e[:, 1, 3:]
    return np.concatenate([soup, back, flat(np.concatenate([np.stack([b, a, a1], axis=1), np.stack([b, a1, b1], axis=1)]))])


# --- the tail and its door --------------------------------------------------------------------------------------------------------------
class Cut(NamedTuple):
    """The tail after the cut: each shell's faces left, the door's plates, the shut door as the hull draws it (the skin and the machinery
    over the mouth in one piece), and what is there for the open mouth alone: the faces that line the cut and the lip the skin reaches
    under the moving plates with. Both are drawn with the plates, never with the shut door: they end at the skin or, where the tail
    curves, come up through it, and would trace its outline in dots of light."""

    shells: dict[int, np.ndarray]
    lining: np.ndarray
    plates: tuple[Plate, ...]
    shut: np.ndarray
    shut_works: np.ndarray
    lip: np.ndarray


def _slot(soup: np.ndarray) -> np.ndarray:
    """Which faces are the sunken way under the deck, which the hall and the door take the place of."""
    c, n = soup[..., :3].mean(axis=1), np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3])
    n /= np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]
    under = (np.abs(c[:, 0]) < 5.3) & (c[:, 2] > BACK_Z - 0.4) & (c[:, 2] < 188.5) & (c[:, 1] > 2.3)
    return under & (((c[:, 1] < 3.2) & (n[:, 1] > 0.9)) | ((np.abs(n[:, 0]) > 0.8) & (np.abs(c[:, 0]) > 4.6)))


def _slide(k: int, turn: float, x: float) -> tuple:
    """A skin plate's way: down (or up, ``turn``) under the skin, then along the flank with its neighbors, keeping to the tail's curve and
    edge to edge with them; once inside the hull it sinks to its own place in the stack, and all go ahead together at the end."""
    pitch, start, end = 2.0 * HALF_X / PLATES, 0.10, 0.90

    def crown(at: float) -> float:
        return CROWN_M * (1.0 - abs(at) / HALF_X) - FALL_M * max(0.0, (-at - HALF_X) / pitch + 0.5)

    speed = (HALF_X - 0.5 * pitch - PARK_X) / (end - start)
    stop = -HALF_X - 0.5 * pitch  # the whole plate is inside from here on
    way = [(0.0, (0.0, 0.0, 0.0), 0.0), (start, (0.0, turn * SINK_M, 0.0), 0.0)]
    for at in [*(v for v in np.arange(x - pitch, stop - 1e-6, -pitch)), stop]:
        way.append((start + (x - at) / speed, (at - x, turn * (SINK_M + crown(x) - crown(at)), 0.0), 0.0))
    deep = turn * (crown(x) + SINK_M + FALL_M + PITCH_M * (PLATES - k - 0.5))
    way.append((start + (x - PARK_X) / speed + (0.05 if k < PLATES - 1 else 0.0), (PARK_X - x, deep, 0.0), 0.0))
    way.append((0.96, (PARK_X - x, deep, 0.0), 0.0))
    return tuple([w for i, w in enumerate(way) if i == 0 or w[0] > way[i - 1][0] + 1e-6] + [(1.0, (PARK_X - x, deep, PARK_Z), 0.0)])


def _seam_lip(hull_side: np.ndarray, axis: int, at: float, toward: float, wide: float = SEAM_LIP_M, back_m: float = 0.5 * SEAM_LIP_M) -> np.ndarray:
    """A narrow strip of skin that runs on from the hull's cut edge under the door, a little deeper than the skin, and
    ``back_m`` back under the hull's own edge."""
    e = _rims(hull_side) if len(hull_side) else np.zeros((0, 2, 6))
    e = e[(np.abs(e[..., axis] - at) < 1e-3).all(axis=1)]
    if not len(e):
        return np.zeros((0, 3, 6))
    a, b = e[:, 1].copy(), e[:, 0].copy()
    for p in (a, b):
        p[:, :3] -= SEAM_SUNK_M * p[:, 3:]
    way = np.zeros(3)
    way[axis] = toward
    a1, b1 = a.copy(), b.copy()
    for p in (a1, b1):
        run = way - (p[:, 3:] @ way)[:, None] * p[:, 3:]  # along the skin, not into the air
        p[:, :3] += wide * run / np.maximum(np.linalg.norm(run, axis=1), 1e-6)[:, None]
    back = [p.copy() for p in (a, b)]
    for p, q in zip(back, (a1, b1), strict=True):
        p[:, :3] -= back_m / wide * (q[:, :3] - p[:, :3])
    return _whole(np.concatenate([np.stack([back[0], back[1], b1], axis=1), np.stack([back[0], b1, a1], axis=1)]))


def _upstand(soup: np.ndarray, at: float) -> np.ndarray:
    """A strip that stands ``STEP_M`` up from a lower plate's port edge at x ``at``, facing port."""
    e = _rims(soup)[..., :3]
    e = e[(np.abs(e[..., 0] - at) < 1e-3).all(axis=1)]
    up = e + [0.0, STEP_M, 0.0]
    return _whole(turned_to(np.concatenate([np.stack([e[:, 0], e[:, 1], up[:, 1]], axis=1), np.stack([e[:, 0], up[:, 1], up[:, 0]], axis=1)]), 0, -1.0))


def cut(shells: dict[int, np.ndarray], loose: dict[int, np.ndarray]) -> Cut:
    """Opens the tail: ``shells`` are the skin's shells as soups, ``loose`` the machinery's, some of which goes with the cabin's wall."""
    left = {**shells, **loose}
    top, bottom, bar, shut, lips = [], [], [], [], []
    lining: list[np.ndarray] = []
    before, after = split(left[5], 2, BACK_Z - 0.3)
    left[5] = np.concatenate([before, after[~_slot(after)]])
    # The deck over the hall, and the canopy's rim where it dips into it: hidden under the canopy and the cabin.
    before, after = split(left[15], 2, MOUTH_Z)
    left[15] = np.concatenate([split(before, 0, -5.2)[0], split(before, 0, 5.2)[1], after])
    inside = left[7][..., :3].mean(axis=1)
    left[7] = left[7][~((inside[:, 2] > 156.0) & (np.abs(inside[:, 0]) < 7.0) & (inside[:, 1] < np.interp(np.abs(inside[:, 0]), (2.0, 4.6, 5.6), (7.6, 6.0, 4.0))))]
    sill = _rims(split(left[5], 2, MOUTH_Z)[1])[..., :3].reshape(-1, 3)
    sill = np.unique(np.round(sill[(np.abs(sill[:, 2] - MOUTH_Z) < 1e-3) & (sill[:, 1] < -1.0)], 4), axis=0)[::-1]
    ends = [[turn * HALF_X, float(np.interp(turn * HALF_X, sill[::-1, 0], sill[::-1, 1])), MOUTH_Z] for turn in (1.0, -1.0)]
    sill = np.concatenate([[ends[0]], sill[np.abs(sill[:, 0]) < HALF_X - 0.01], [ends[1]]])
    for shell in (5, 15, *BAR):
        ahead, aft = split(left[shell], 2, MOUTH_Z)
        port, rest = split(aft, 0, -HALF_X)
        middle, starboard = split(rest, 0, HALF_X)
        shut.append(middle)
        # Every cut between plates is made through all of it at once, so that both sides of each have the same points along it.
        middle = np.concatenate(split(middle, 2, LIP_Z))
        for at in () if shell in BAR else SEAMS_X:
            middle = np.concatenate(split(middle, 0, at))
        keep = np.concatenate([port, starboard])
        lips += [_seam_lip(port, 0, -HALF_X, 1.0, PORT_LIP_M), _seam_lip(starboard, 0, HALF_X, -1.0)]
        if shell != 15:
            front = _seam_lip(ahead, 2, MOUTH_Z, 1.0, back_m=0.5)  # from astern the eye looks far in under this edge
            lips.append(front[(np.abs(front[..., 0]) < HALF_X + 0.1).all(axis=1) & (front[..., 1].mean(axis=1) < 0.0)])
        left[shell] = np.concatenate([ahead, keep])
        lining += [capped(part, 0, at, turn, 0.06 if shell in BAR else 0.0) for part, at, turn in ((port, -HALF_X, 1.0), (starboard, HALF_X, -1.0)) if shell != 15 and len(part)]
        if shell in BAR:
            bar.append(middle)
        elif shell == 15:
            top.append(middle)
        else:
            up = middle[..., 1].mean(axis=1) > np.interp(middle[..., 2].mean(axis=1), (174.0, 197.0), (1.0, 1.0))
            top.append(middle[up])
            bottom.append(middle[~up])
    # The cabin's rear wall, and what is set in it.
    wall, panes, tail_lamps = [], [], []
    for shell in (16, *loose):
        ahead, aft = split(left[shell], 2, 176.6) if shell == 16 else (left[shell][:0], left[shell])
        if shell != 16:
            c = left[shell][..., :3].reshape(-1, 3)
            if len(c) and c[:, 2].min() > LIP_Z and np.abs(c[:, 0]).max() < HALF_X and c[:, 2].max() < 200.0:
                tail_lamps.append(aft)
                left[shell] = aft[:0]
                continue
            if not (len(c) and c[:, 2].min() > 174.0 and np.abs(c[:, 0]).max() < WALL_X and c[:, 1].min() > 4.0 and c[:, 1].max() < WALL_TOP + 0.3):
                continue
            panes.append(aft)
            left[shell] = aft[:0]
            continue
        port, rest = split(aft, 0, -WALL_X)
        middle, starboard = split(rest, 0, WALL_X)
        lower, upper = split(middle, 1, WALL_TOP)
        flat_back = (lower[..., 5].mean(axis=1) > 0.2) | (lower[..., 2].mean(axis=1) > 177.2)
        wall.append(lower[flat_back])
        shut.append(lower[flat_back])
        left[shell] = np.concatenate([ahead, port, starboard, upper, lower[~flat_back]])
        rim = _rims(lower[flat_back])[..., :3]
        edge = rim[(np.abs(np.abs(rim[..., 0]) - WALL_X) < 1e-3).all(axis=1) | (np.abs(rim[..., 1] - WALL_TOP) < 1e-3).all(axis=1)]
        front = edge.copy()
        front[..., 2] = MOUTH_Z
        tunnel = np.concatenate([np.stack([edge[:, 0], edge[:, 1], front[:, 0]], axis=1), np.stack([edge[:, 1], front[:, 1], front[:, 0]], axis=1)])
        n = flat(tunnel)
        out = (n[:, 0, 3:5] * (n[..., :2].mean(axis=1) - np.array([0.0, 5.5]))).sum(axis=1) > 0.0
        n[out] = flat(n[out][:, ::-1, :3])
        lining.append(_whole(n))
    foot = 4.75
    for turn in (-1.0, 1.0):  # the underside of the cabin's walls, which the deck hides while the door is shut
        a, b, c, d = (np.array([turn * x, y, z]) for x, y, z in ((WALL_X, foot, MOUTH_Z), (HALF_X, 4.4, MOUTH_Z), (HALF_X, 4.4, 178.2), (WALL_X, foot, 178.2)))
        lining.append(turned_to(np.array([[a, b, c], [a, c, d]]), 1, -1.0))
    lining.append(bulkhead(sill + [0.0, SILL_UP_M, 0.0]))

    plates: list[Plate] = []
    edges = np.linspace(-HALF_X, HALF_X, PLATES + 1)
    for name, skin, turn in (("top", np.concatenate(top), -1.0), ("bottom", np.concatenate(bottom), 1.0)):
        skin, _ = split(skin, 2, LIP_Z)
        for k in range(PLATES):
            soup = between(skin, 0, edges[k], edges[k + 1])
            x = 0.5 * (edges[k] + edges[k + 1])
            whole = _thick(soup)
            if name == "bottom" and k:
                whole = np.concatenate([whole, _upstand(soup, float(edges[k]))])
            plates.append(Plate(f"{name}_{k + 1}", whole, (x, float(soup[..., 1].mean()), 184.0), _slide(k, turn, x), len(soup)))
    ends = [split(np.concatenate(part), 2, LIP_Z)[1] for part in (top, bottom)]
    third = np.linspace(-HALF_X, HALF_X, BAR_PIECES + 1)
    for k in range(BAR_PIECES):
        x, far = 0.5 * (third[k] + third[k + 1]), (-5.9, -9.4, -12.9)[k]
        reach = (0.62, 0.76, 0.9)[k]
        piece = between(np.concatenate(bar), 0, third[k], third[k + 1])
        closed = np.concatenate([piece, capped(piece, 0, third[k], -1.0), capped(piece, 0, third[k + 1], 1.0)])
        plates.append(Plate(f"bar_{k + 1}", closed, (x, 1.7, 196.0), ((0.0, (0.0, 0.0, 0.0), 0.0), (0.12, (0.0, 0.0, 0.0), 0.0), (reach, (far, 0.0, 0.0), 0.0), (1.0, (far, 0.0, 0.0), 0.0)), len(piece)))
        for name, end, lift in zip(("lip_top", "lip_bottom"), ends, ((0.0, 0.0, -0.3), (0.0, 1.5, 0.0)), strict=True):
            outside = between(end, 0, third[k], third[k + 1])
            lamps = [between(lamp, 0, third[k], third[k + 1]) for lamp in tail_lamps] if name == "lip_bottom" else []
            lip = np.concatenate([outside, _thick(outside)[len(outside) :], *lamps])
            plates.append(Plate(f"{name}_{k + 1}", lip, (x, 1.2, 196.0), ((0.0, (0.0, 0.0, 0.0), 0.0), (0.12, lift, 0.0), (reach, (far, *lift[1:]), 0.0), (1.0, (far, *lift[1:]), 0.0)), len(outside), sum(len(lamp) for lamp in lamps)))
    skin = split(np.concatenate(wall), 1, WALL_FOOT)[1]  # its foot stands under the deck
    skin[..., 2] = np.maximum(skin[..., 2], WALL_Z - np.tan(np.radians(WALL_LEAN_DEG)) * (skin[..., 1] - WALL_Y) - WALL_DEEP_M)
    skin = skin[flat(skin[..., :3])[:, 0, 5] > -0.3]  # the inner sheet of the model's wall would stand before the window
    frames = np.concatenate(panes)
    frames[..., 2] = np.maximum(frames[..., 2], WALL_Z - np.tan(np.radians(WALL_LEAN_DEG)) * (frames[..., 1] - WALL_Y) - WALL_DEEP_M + 0.02)
    edges = np.linspace(-WALL_X, WALL_X, WALL_PLATES + 1)
    wide = edges[1] - edges[0]
    for k in range(WALL_PLATES):
        soup = between(skin, 0, edges[k], edges[k + 1])
        x = 0.5 * (edges[k] + edges[k + 1])
        frame = _whole(between(frames, 0, edges[k], edges[k + 1]))
        plates.append(Plate(f"wall_{k + 1}", np.concatenate([_thick(soup, 0.06), frame]), (x, WALL_Y, WALL_Z), _fold(x, k, wide), len(soup), len(frame)))
    return Cut(left, _whole(np.concatenate([p for p in lining if len(p)])), tuple(plates), np.concatenate(shut), np.concatenate([*panes, *tail_lamps]),
               np.concatenate(lips))


def _fold(x: float, k: int, wide: float) -> tuple:
    """A wall plate's way: a step ahead, across to the cabin's port side, a quarter turn, upright (the wall leans) and flat against that side,
    in two stacks one behind the other; when the last skin plate has gone by, down past the deck and to port into the flank, out of sight."""
    stack, place = k // (WALL_PLATES // 2), k % (WALL_PLATES // 2)
    across = -WALL_X + 0.22 + 0.17 * place - x
    ahead = MOUTH_Z + 0.12 + (0.5 + stack) * (wide + 0.04) - WALL_Z
    a = 0.12 + 0.36 * abs(across) / (2.0 * WALL_X)
    near = across + 0.5 * wide
    flat_ = (90.0, -WALL_LEAN_DEG)
    away = WALL_PARK_X + 0.17 * place - x
    return ((0.0, (0.0, 0.0, 0.0), 0.0, 0.0), (0.08, (0.0, 0.0, -0.45), 0.0, 0.0), (a, (near, 0.0, -0.45), 0.0, 0.0), (a + 0.12, (across, 0.0, -0.45 - 0.5 * wide), *flat_),
            (a + 0.24, (across, 0.0, ahead), *flat_), (WALL_DOWN[0], (across, 0.0, ahead), *flat_), (WALL_DOWN[1], (across, -WALL_DROP_M, ahead), *flat_), (1.0, (away, -WALL_DROP_M, ahead), *flat_))  # fmt: skip


# --- the mouth and the hall -----------------------------------------------------------------------------------------------------------
def _ring(z: float, inset: float = 0.0) -> np.ndarray:
    """The hall's section as a closed ring at a z, clockwise seen from astern; ``inset`` draws it in."""
    half = np.array(ARCH)
    whole = np.concatenate([half, (half * [-1.0, 1.0])[::-1][:-1]])
    middle = np.array([0.0, 2.0])
    if inset:
        reach = np.linalg.norm(whole - middle, axis=1)[:, None]
        whole = middle + (whole - middle) * (reach - inset) / reach
        whole[:, 1] = np.maximum(whole[:, 1], FLOOR_Y)
    return np.column_stack([whole, np.full(len(whole), z)])


def bulkhead(sill: np.ndarray) -> np.ndarray:
    """The wall round the hall's mouth, from the arch out to the skin; ``sill`` is the line the skin's
    underside is cut along, starboard to port."""
    ring = _ring(MOUTH_Z)
    outer = np.array([(0.0, 7.9), (1.8, 7.9), (3.4, 7.9), (4.35, 7.4), (4.62, 5.9), (5.2, 4.72), (5.5, 4.4), (5.5, 0.6), (5.5, -2.7)])
    outer = np.concatenate([outer, (outer * [-1.0, 1.0])[::-1][:-1]])
    outer = np.column_stack([outer, np.full(len(outer), MOUTH_Z)])
    r, o = np.roll(ring, -1, axis=0), np.roll(outer, -1, axis=0)
    below = np.concatenate([sill, outer[len(outer) // 2 + 1 :][:1], outer[len(outer) // 2 : len(outer) // 2 + 1]]) if len(sill) else np.zeros((0, 3))
    under = np.array(_filled(below, 2)) if len(sill) else np.zeros((0, 3, 3))
    return turned_to(np.concatenate([np.stack([ring, outer, o], axis=1), np.stack([ring, o, r], axis=1), under]), 2, 1.0)


def door_inside() -> np.ndarray:
    """What the hall sees of the shut door: a plain dark wall across the mouth. The skin over it is drawn from outside alone."""
    ring = _ring(MOUTH_Z + 0.02)
    return turned_to(np.array(_filled(ring, 2)), 2, -1.0)


def rim_lamp() -> np.ndarray:
    """The strip of light round the mouth, just inside its edge; it goes with the door, so the game lights it as the door opens."""
    # It stands a little into the mouth: farther out the corners of the cabin's walls would cut across it.
    a, b = _ring(MOUTH_Z + 0.05, 0.32), _ring(MOUTH_Z + 0.05, 0.08)
    keep = np.arange(len(a)) != 8  # none along the sill
    a1, b1 = np.roll(a, -1, axis=0), np.roll(b, -1, axis=0)
    return turned_to(np.concatenate([np.stack([a, b, b1], axis=1)[keep], np.stack([a, b1, a1], axis=1)[keep]]), 2, 1.0)


def _box(lo: Sequence[float], hi: Sequence[float], leave: str = "") -> np.ndarray:
    """A block; ``leave`` names the sides not drawn (a capital is the high side)."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    q = {"x": ((x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)), "X": ((x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)), "y": ((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)),
         "Y": ((x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)), "z": ((x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)), "Z": ((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))}  # fmt: skip
    return flat(np.array([t for k, (a, b, c, d) in q.items() if k not in leave for t in ((a, b, c), (a, c, d))]))


def _both(soup: np.ndarray) -> np.ndarray:
    """A starboard piece and its port twin."""
    twin = soup[:, ::-1].copy()
    twin[..., [0, 3]] *= -1.0
    return np.concatenate([soup, twin])


def _disk(x: float, y: float, z: float, rings: Sequence[tuple[float, float]], sides: int = 8) -> np.ndarray:
    """A turned stand on the floor: (radius, height) from its foot up."""
    turn = 2.0 * np.pi * np.arange(sides) / sides
    p = np.array([[(x + r * np.cos(a), y + h, z + r * np.sin(a)) for a in turn] for r, h in rings])
    q = np.roll(p, -1, axis=1)
    out = np.concatenate([np.stack([p[:-1], p[1:], q[1:]], axis=2).reshape(-1, 3, 3), np.stack([p[:-1], q[1:], q[:-1]], axis=2).reshape(-1, 3, 3)])
    top = np.stack([np.broadcast_to(p[-1].mean(axis=0), p[-1].shape), q[-1], p[-1]], axis=1)
    return _whole(flat(np.concatenate([out, top])))


RIBS_Z = tuple(np.linspace(143.2, 171.2, 8))
RIB_M = 0.26


def _arch_tube(z: float, inset: float, thick: float, lo: int = 0, hi: int = 99) -> np.ndarray:
    """A rib round the hall, four-sided, standing in from its wall; ``lo`` and ``hi`` pick a part of the section's edges."""
    half = np.array(ARCH)[:-1] if hi > 8 else np.array(ARCH)[lo:hi]
    if hi > 8:
        half = np.concatenate([half, [[ARCH[-1][0], FLOOR_Y]]])
    middle = np.array([0.0, 2.0])
    reach = np.linalg.norm(half - middle, axis=1)[:, None]
    near, far = middle + (half - middle) * (reach - inset - thick) / reach, middle + (half - middle) * (reach - inset) / reach
    lines = [np.column_stack([p, np.full(len(p), z + dz)]) for p, dz in ((far, -0.5 * thick), (near, -0.3 * thick), (near, 0.3 * thick), (far, 0.5 * thick))]
    out = [t for a, b in zip(lines[:-1], lines[1:], strict=True) for t in (np.stack([a[:-1], a[1:], b[1:]], axis=1), np.stack([a[:-1], b[1:], b[:-1]], axis=1))]
    tris = flat(np.concatenate(out))
    inward = (tris[:, 0, 3:] * (np.array([0.0, 2.0, z]) - tris[..., :3].mean(axis=1))).sum(axis=1)
    tris[inward < 0.0] = flat(tris[inward < 0.0][:, ::-1, :3])
    return tris


def hall() -> list[tuple[str, np.ndarray]]:
    """The hall, seen from inside: arched walls under heavy ribs, a paved way down the middle between dark machinery, tall lamps low in
    the walls between the ribs, a stand under each fighter and a back wall with a shut inner door."""
    z = np.array([BACK_Z, *RIBS_Z, MOUTH_Z])
    rings = np.array([_ring(at) for at in z])
    p, q = rings[:-1], rings[1:]
    p1, q1 = np.roll(p, -1, axis=1), np.roll(q, -1, axis=1)
    shell = np.concatenate([np.stack([p, q1, q], axis=2).reshape(-1, 3, 3), np.stack([p, p1, q1], axis=2).reshape(-1, 3, 3)])
    shell = flat(shell)
    shell = shell[shell[..., 1].mean(axis=1) > FLOOR_Y + 0.01]
    into = (shell[:, 0, 3:5] * (np.array([0.0, 2.0]) - shell[..., :2].mean(axis=1))).sum(axis=1) < 0.0
    shell[into] = flat(shell[into][:, ::-1, :3])
    out = [("hall", shell)]
    ring = _ring(BACK_Z)
    back = np.stack([ring, np.roll(ring, -1, axis=0), np.broadcast_to(np.array([0.0, 2.0, BACK_Z]), ring.shape)], axis=1)
    out.append(("hall_back", turned_to(back, 2, 1.0)))
    out += [("hall_rib", _both(_arch_tube(at, 0.0, RIB_M * (1.6 if k % 2 else 1.0)))) for k, at in enumerate(RIBS_Z)]
    # The paved way, and the sunken machinery to its sides.
    y = FLOOR_Y
    plates, light, dark = [], [], []
    rng = np.random.default_rng(33)
    for at in np.arange(BACK_Z, MOUTH_Z - 0.5, 1.72):
        cuts = [-2.7, float(rng.uniform(-1.6, -0.6)), float(rng.uniform(0.5, 1.6)), 2.7]
        for a, b in zip(cuts[:-1], cuts[1:], strict=True):
            quad = np.array([[(a, y + 0.5, at), (a, y + 0.5, at + 1.72), (b, y + 0.5, at + 1.72)], [(a, y + 0.5, at), (b, y + 0.5, at + 1.72), (b, y + 0.5, at)]])
            quad[..., 2] = np.minimum(quad[..., 2], MOUTH_Z)
            (plates, light, dark)[int(rng.choice(3, p=(0.5, 0.25, 0.25)))].append(turned_to(quad, 1, 1.0))
    out += [("hall_deck", np.concatenate(plates)), ("hall_deck_light", np.concatenate(light)), ("hall_deck_dark", np.concatenate(dark))]
    side = np.array([[(2.7, y + 0.5, BACK_Z), (2.7, y, BACK_Z), (2.7, y, MOUTH_Z)], [(2.7, y + 0.5, BACK_Z), (2.7, y, MOUTH_Z), (2.7, y + 0.5, MOUTH_Z)],
                     [(2.7, y, BACK_Z), (HALL_X, y, BACK_Z), (HALL_X, y, MOUTH_Z)], [(2.7, y, BACK_Z), (HALL_X, y, MOUTH_Z), (2.7, y, MOUTH_Z)]])  # fmt: skip
    end = np.array([[(-2.7, y, MOUTH_Z), (2.7, y, MOUTH_Z), (2.7, y + 0.5, MOUTH_Z)], [(-2.7, y, MOUTH_Z), (2.7, y + 0.5, MOUTH_Z), (-2.7, y + 0.5, MOUTH_Z)]])
    trench = flat(side)
    trench[trench[:, 0, 4] < -0.5] = flat(trench[trench[:, 0, 4] < -0.5][:, ::-1, :3])
    trench[trench[:, 0, 3] < -0.5] = flat(trench[trench[:, 0, 3] < -0.5][:, ::-1, :3])
    machines = [trench]
    for k, at in enumerate(RIBS_Z[:-1]):
        mid = at + 0.5 * (RIBS_Z[1] - RIBS_Z[0])
        if k % 2:
            machines.append(_disk(3.75, y, mid, ((0.85, 0.0), (0.8, 0.25), (0.5, 0.55), (0.45, 0.75))))
        else:
            machines += [_box((3.0, y, mid - 0.9), (4.3, y + 0.45, mid + 0.2), "y"), _box((3.3, y, mid + 0.45), (4.6, y + 0.28, mid + 0.95), "y"), _box((4.35, y, mid - 1.1), (4.8, y + 0.8, mid - 0.2), "y")]
    out.append(("hall_machine", np.concatenate([_both(np.concatenate(machines)), turned_to(end, 2, 1.0)])))
    # The lamps: a bright strip up each wall behind every second rib, small ones up the roof.
    lamps = [_arch_tube(at + 0.55, 0.03, 0.1, 5, 8) for at in RIBS_Z[:-1]]
    out.append(("hall_lamp", _both(np.concatenate(lamps))))
    small = [_box((3.05, 6.3, at + 1.9), (3.25, 6.5, at + 2.1), "") for at in RIBS_Z[1:-1:2]]
    out.append(("hall_lamp_small", _both(np.concatenate(small))))
    # A stand under each fighter: two bowed struts from a foot, a cross beam on top.
    stands = []
    for _, middle_y, at in NIALS:
        for dz in (-2.6, 2.2):
            stands += [_box((0.45, y + 0.5, at + dz - 0.12), (0.7, middle_y - 1.75, at + dz + 0.12), "y"), _box((0.25, y + 0.5, at + dz - 0.3), (0.95, y + 0.75, at + dz + 0.3), "y")]
    out.append(("hall_strut", _both(np.concatenate(stands))))
    # The back wall: a shut door in a frame, a step before it, a panel each side.
    b = BACK_Z
    out.append(("hall_door", np.concatenate([_box((-1.5, y + 0.5, b), (-0.03, 1.4, b + 0.12), "z"), _box((0.03, y + 0.5, b), (1.5, 1.4, b + 0.12), "z")])))
    out.append(("hall_rib", np.concatenate([_box((-1.95, y + 0.5, b), (-1.5, 1.85, b + 0.4), "z"), _box((1.5, y + 0.5, b), (1.95, 1.85, b + 0.4), "z"), _box((-1.5, 1.4, b), (1.5, 1.85, b + 0.4), "z")])))
    out.append(("hall_machine", _both(np.concatenate([_box((2.5, -1.3, b), (4.4, 0.9, b + 0.25), "z"), _box((2.7, 1.3, b), (3.9, 3.0, b + 0.2), "z"), _box((0.4, 2.6, b), (2.1, 4.6, b + 0.22), "z")]))))
    out.append(("hall_lamp", _both(_box((2.12, -1.6, b), (2.26, 1.7, b + 0.12), "z"))))
    return out


def skirt(canopy: np.ndarray) -> np.ndarray:
    """The wall under the canopy's neck, which the model leaves hanging over the way in the tail's back: from its lower rim down."""
    e = _rims(canopy)[..., :3]
    e = e[(e[..., 1] < 4.6).all(axis=1) & (e[..., 2] > 128.0).all(axis=1) & (np.abs(e[..., 0]) < 9.0).all(axis=1)]
    e = e[~((np.abs(e[..., 0]).min(axis=1) < HALF_X) & (e[..., 2].max(axis=1) > BACK_Z))]  # none across the hall
    down = e.copy()
    down[..., 1] = 2.6
    tris = flat(np.concatenate([np.stack([e[:, 1], e[:, 0], down[:, 0]], axis=1), np.stack([e[:, 1], down[:, 0], down[:, 1]], axis=1)]))
    inward = (tris[:, 0, [3, 5]] * (tris[..., [0, 2]].mean(axis=1) - np.array([0.0, 147.0]))).sum(axis=1) < 0.0
    tris[inward] = flat(tris[inward][:, ::-1, :3])
    return _whole(tris)


def pose(plate: Plate, opened: float) -> tuple[np.ndarray, np.ndarray]:
    """How far a plate has moved, and how it is turned (a matrix for places as columns), when the door is open by a share."""
    steps = np.array([[w[0], *w[1], w[2], w[3] if len(w) > 3 else 0.0] for w in plate.way])
    at = np.array([np.interp(opened, steps[:, 0], steps[:, k]) for k in range(1, 6)])
    (cy, cz), (sy, sz) = np.cos(np.radians(at[3:])), np.sin(np.radians(at[3:]))
    turn = np.array([[cy, 0.0, sy], [0.0, 1.0, 0.0], [-sy, 0.0, cy]])
    roll = np.array([[cz, -sz, 0.0], [sz, cz, 0.0], [0.0, 0.0, 1.0]])
    return at[:3], roll @ turn


def posed(plate: Plate, opened: float) -> np.ndarray:
    """A plate's faces with the door open by a share."""
    move, r = pose(plate, opened)
    j = np.array(plate.joint)
    out = plate.soup.copy()
    out[..., :3] = (out[..., :3] - j) @ r.T + j + move
    out[..., 3:] = out[..., 3:] @ r.T
    return out


__all__ = ["ARCH", "BACK_Z", "FLOOR_Y", "HALF_X", "HALL_X", "MOUTH_Z", "NIALS", "ROOF_Y", "Cut", "Plate", "bulkhead", "cut", "door_inside", "flat", "hall", "pose", "posed", "rim_lamp", "skirt", "split"]
