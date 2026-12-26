"""The Vree Xill's source model as closed, turnable solids (``parts/vree_xill_hull.py`` builds the hull from them).

The model is "Badhaircut55"'s print model (Thingiverse thing:4287694, CC BY-NC-SA), committed as downloaded in ``assets/source/vree_xill/``
under Git LFS (docs/third-party.md, "Reference-derived data"). Its shape is drawn as it is. What the import repairs:

* **winding:** some faces (the lanes' inner frame walls among them) are wound inside out and would not be drawn (:func:`oriented`);
* **open shells:** the saucer is a stack of round bands that only touch. Bands that belong together are welded on their shared rings and
  closed inside the ship, as three bodies of revolution that turn past each other: the fixed **core** (dome and belly plate) and **rim**,
  the **drive** ring between them, and the **battery** hub under the belly (:func:`solids`). Small open shells (frames, rods, windows,
  rim blocks) are carried a little into the body they stand on and capped (:func:`_seated`);
* **corners:** the round bands get twice their sides, the belly dish eight times (``core/curved_refine.turned``).

Frame: x to starboard, y up, z aft from the bow, meters; every round part turns about the upright through (0, 0, ``MIDDLE_Z``).
"""

from __future__ import annotations

import functools
import importlib.util
from collections.abc import Sequence
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import face_normals, skinned, turned
from ..core.portable_math import hypot

MODEL_FILE = REPO_ROOT / "assets" / "source" / "vree_xill" / "Vree_Xill_cruiser.stl"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft: the bow on the model's one line of symmetry
LENGTH_M, MIDDLE_Z = 500.0, 250.0
SIDES = 64  # the big bands' corners in the file
WELD_M = 1e-3
SAME_M = 0.1  # two shells of a kind whose boxes differ by less are one drawn twice

# The rings (radius, height) where bands meet; the file has them up to 0.4 m apart.
RINGS = ((36.0, 65.7), (122.3, 25.9), (217.8, 0.9), (107.4, 30.6), (102.1, -62.0), (175.9, -42.6), (187.0, -38.0), (100.0, -56.5), (38.8, -69.4), (46.95, -56.5))
RING_NEAR_M = 0.45
GAP_M = 0.25  # between a turning body and a standing one
# Where each body is closed inside the ship, from its first open ring to its last.
CORE_INSIDE = ((122.3, 25.9), (122.3, -19.6), (100.0, -19.6), (100.0, -56.5))
CORE_CAP_Y = 62.0  # under the top dish
RIM_INSIDE = ((217.8, 0.9), (217.8, -2.5), (206.0, -2.5), (206.0, -30.0), (187.0, -30.0), (187.0, -38.0))
DRIVE_OUTSIDE = ((217.8 - GAP_M, 0.9), (217.8 - GAP_M, -2.0), (205.6, -2.0), (205.6, -29.6), (187.0 - GAP_M, -29.6), (187.0 - GAP_M, -38.0))
DRIVE_INSIDE = ((122.3 + GAP_M, 25.9), (122.3 + GAP_M, -20.0), (100.0 + GAP_M, -20.0), (100.0 + GAP_M, -56.5))
INSIDE_WALLS = (CORE_INSIDE, RIM_INSIDE, DRIVE_OUTSIDE, DRIVE_INSIDE)
HUB_SEAT_Y = -55.5  # the hub reaches this far up into the belly plate
PLATE_INNER_M = 40.0  # the belly plate goes on under the hub to here
DISH_SEAT_M = 2.8  # how far the top dish's edge reaches down, past its own bowl
SEAT_M = 0.5  # how far a small open shell reaches into the body it stands on
PANEL_DEEP_M = 0.45  # a lane's floor lies more than this under its frame's top

BOWL_M, BOWL_CHORD_M = 22.5, 22.07  # the belly bowl's rim: its true corners, and the chords' middles between them
TURN_DEG, CREASE_DEG = 4.0, 28.0
ASIDE_MOST = 0.2  # a turned body's normal leans this little out of its upright's plane by the file's faces alone

Soups = dict[str, np.ndarray]


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    where = path.relative_to(REPO_ROOT).as_posix() if path.is_relative_to(REPO_ROOT) else str(path)
    if not path.is_file():
        return f"its source model is not on this machine ({where})"
    with path.open("rb") as f:
        if f.read(len(LFS_POINTER)).startswith(LFS_POINTER):
            return f"its source model has not been fetched ({where} is a Git LFS pointer; run `git lfs pull`)"
    if importlib.util.find_spec("PIL") is None:
        return "Pillow, which the model readers import, is not installed"
    return ""


@functools.lru_cache(maxsize=1)
def reference() -> np.ndarray:
    """The whole model as downloaded, in the ship's frame."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    tris, _ = refview.read_stl(MODEL_FILE)
    return refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)[0]


def reach(p: np.ndarray) -> np.ndarray:
    """How far points lie from the upright the ship turns about."""
    return hypot(p[..., 0], p[..., 2] - MIDDLE_Z)


# --- repairs ------------------------------------------------------------------------------------------------------------------------
def oriented(soup: np.ndarray) -> np.ndarray:
    """One shell with all its faces wound the same way, the way most of its area was."""
    _, faces = stl_clean.welded(soup, WELD_M)
    owner: dict[tuple[int, int], list[tuple[int, bool]]] = {}
    for f, row in enumerate(faces.tolist()):
        for a, b in zip(row, (*row[1:], row[0]), strict=True):
            owner.setdefault((min(a, b), max(a, b)), []).append((f, a < b))
    beside: list[list[tuple[int, bool]]] = [[] for _ in faces]
    for uses in owner.values():
        if len(uses) == 2:
            (f, one), (g, two) = uses
            beside[f].append((g, one == two))
            beside[g].append((f, one == two))
    cross = np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0])
    area = np.sqrt((cross * cross).sum(axis=1))
    turn = np.zeros(len(soup), dtype=int)
    for start in range(len(soup)):
        if turn[start]:
            continue
        turn[start], group, k = 1, [start], 0
        while k < len(group):
            for g, against in beside[group[k]]:
                if not turn[g]:
                    turn[g] = -turn[group[k]] if against else turn[group[k]]
                    group.append(g)
            k += 1
        own = np.array(group)
        if float((turn[own] * area[own]).sum()) < 0.0:
            turn[own] *= -1
    return np.where((turn > 0)[:, None, None], soup, soup[:, ::-1])


def _on_rings(soup: np.ndarray) -> np.ndarray:
    """The bands' corners on the rings they share with a neighbor put exactly there, at one of the 64 places round it."""
    out = soup.copy()
    p = out.reshape(-1, 3)
    r = reach(p)
    step = np.arctan2(p[:, 0], MIDDLE_Z - p[:, 2]) * SIDES / (2.0 * np.pi)
    for radius, height in RINGS:
        on = (np.abs(r - radius) < RING_NEAR_M) & (np.abs(p[:, 1] - height) < RING_NEAR_M)
        turn = np.round(step[on]) * (2.0 * np.pi / SIDES)
        p[on] = np.column_stack([radius * np.sin(turn), np.full(int(on.sum()), height), MIDDLE_Z - radius * np.cos(turn)])
    return out


def _round_bowl(soup: np.ndarray) -> np.ndarray:
    """The belly dish with its bowl's rim a circle: every second corner there is the middle of a chord in the file."""
    out = soup.copy()
    r = reach(out)
    on = (np.abs(r - BOWL_CHORD_M) < 0.15) & (out[..., 1] < -69.0)
    share = np.where(on, BOWL_M / np.maximum(r, 1e-9), 1.0)
    out[..., 0] *= share
    out[..., 2] = MIDDLE_Z + (out[..., 2] - MIDDLE_Z) * share
    return out


def _moved(soup: np.ndarray, ring: tuple[float, float], radius: float) -> np.ndarray:
    """The soup with its corners on ``ring`` moved to another radius, for the gap between two bodies."""
    out = soup.copy()
    on = (np.abs(reach(out) - ring[0]) < 0.01) & (np.abs(out[..., 1] - ring[1]) < 0.01)
    share = radius / ring[0]
    out[on, 0] *= share
    out[on, 2] = MIDDLE_Z + (out[on, 2] - MIDDLE_Z) * share
    return out


def revolved(profile: Sequence[tuple[float, float]], sides: int = SIDES) -> np.ndarray:
    """A (radius, height) line turned round the ship's upright; its faces look to the left of the line's way with radius to the right
    and height up. A radius of 0 is a point."""
    turn = np.arange(sides) * (2.0 * np.pi / sides)
    rings = [np.column_stack([r * np.sin(turn), np.full(sides, y), MIDDLE_Z - r * np.cos(turn)]) for r, y in profile]
    out = []
    for (one, two), (a, b) in zip(zip(profile[:-1], profile[1:], strict=True), zip(rings[:-1], rings[1:], strict=True), strict=True):
        a1, b1 = np.roll(a, -1, axis=0), np.roll(b, -1, axis=0)
        if two[0] > 0.0:
            out.append(np.stack([a, b1, b], axis=1))
        if one[0] > 0.0:
            out.append(np.stack([a, a1, b1], axis=1))
    return np.concatenate(out)


def _open_loops(soup: np.ndarray) -> list[np.ndarray]:
    """The outlines a wound shell is open along, each its corners in the way its faces run them."""
    points, faces = stl_clean.welded(soup, WELD_M)
    ways = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]).tolist()
    have = {tuple(w) for w in ways}
    after: dict[int, list[int]] = {}
    for a, b in ways:
        if (b, a) not in have:
            after.setdefault(a, []).append(b)
    out = []
    for start in list(after):
        path = [start]
        while after.get(path[-1]):
            at = after[path[-1]].pop(0)
            if at in path:  # a loop is closed; the path goes on from where it touches the rest
                ring = path[path.index(at) :]
                del path[path.index(at) + 1 :]
                if len(ring) > 2:
                    out.append(points[ring])
            else:
                path.append(at)
    return out


def _ears(flat: np.ndarray) -> list[tuple[int, int, int]]:
    """A simple polygon that runs to the left (n, 2) as triangles."""
    left, out = list(range(len(flat))), []
    cross = lambda a, b, c: (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])  # noqa: E731
    while len(left) > 3:
        for k in range(len(left)):
            i, j, m = left[k - 1], left[k], left[(k + 1) % len(left)]
            a, b, c = flat[i], flat[j], flat[m]
            if cross(a, b, c) <= 1e-9:
                continue
            if not any(cross(a, b, flat[q]) >= 0 and cross(b, c, flat[q]) >= 0 and cross(c, a, flat[q]) >= 0 for q in left if q not in (i, j, m)):
                break
        out.append((i, j, m))
        left.pop(k)
    return [*out, tuple(left)]


def _seated(soup: np.ndarray, into: np.ndarray) -> np.ndarray:
    """An open shell carried on by ``into`` at its opening and closed there."""
    out = [soup]
    for ring in _open_loops(soup):
        deep, after = ring + into, np.roll(ring, -1, axis=0)
        # The shell's faces run the opening one way, so its new walls run it the other.
        out += [np.stack([after, ring, deep], axis=1), np.stack([after, deep, after + into], axis=1)]
        way = into / np.sqrt(float((into * into).sum()))
        side = np.cross(way, (0.0, 0.0, 1.0) if abs(way[2]) < 0.9 else (1.0, 0.0, 0.0))
        side /= np.sqrt(float((side * side).sum()))
        flat = np.column_stack([deep @ side, deep @ np.cross(way, side)])
        area = float((flat[:, 0] * np.roll(flat[:, 1], -1) - np.roll(flat[:, 0], -1) * flat[:, 1]).sum())
        order = np.arange(len(ring)) if area > 0.0 else np.arange(len(ring))[::-1]
        out.append(deep[order][np.array(_ears(flat[order]))])
    return np.concatenate(out)


def _filled(soup: np.ndarray, most: int = 12) -> np.ndarray:
    """A shell with its small holes (a missing face, a hairline between two corners) closed, each by a fan from its first corner."""
    holes = [ring[::-1] for ring in _open_loops(soup) if len(ring) <= most]
    return np.concatenate([soup, *(np.stack([ring[0], ring[k], ring[k + 1]])[None] for ring in holes for k in range(1, len(ring) - 1))])


def rounded(soup: np.ndarray, rounds: int) -> np.ndarray:
    """More sides round the ship's upright: ``curved_refine.turned`` works about z, so the soup is laid on its side for it."""
    laid = np.stack([soup[..., 0], MIDDLE_Z - soup[..., 2], soup[..., 1]], axis=-1)
    laid = turned(laid, (0.0, 0.0), TURN_DEG, rounds)
    return np.stack([laid[..., 0], laid[..., 2], MIDDLE_Z - laid[..., 1]], axis=-1)


def clipped(soup: np.ndarray, axis: int, at: float, above: bool) -> np.ndarray:
    """The part of the triangles on one side of the plane ``axis = at``. A corner is a row of numbers, its place first, and what follows
    (a normal) is blended along the cut edge. Both sides of a cut get the same corners on it."""
    side = (soup[..., axis] - at) * (1.0 if above else -1.0)
    across = (side.max(axis=1) > 0.0) & (side.min(axis=1) < 0.0)
    out = [soup[(side >= 0.0).all(axis=1) & (side.max(axis=1) > 0.0)]]
    for tri, d in zip(soup[across], side[across], strict=True):
        ring = []
        for k in range(3):
            a, b, da, db = tri[k], tri[(k + 1) % 3], d[k], d[(k + 1) % 3]
            if da >= 0.0:
                ring.append(a)
            if da * db < 0.0:
                low, high, dl, dh = (a, b, da, db) if tuple(a) < tuple(b) else (b, a, db, da)  # the same sum from either side
                point = low + (high - low) * (dl / (dl - dh))
                point[axis] = at
                ring.append(point)
        out += [np.stack([ring[0], ring[k], ring[k + 1]])[None] for k in range(1, len(ring) - 1)]
    return np.concatenate(out)


def shaded(soup: np.ndarray, turned_body: bool = False) -> np.ndarray:
    """The faces with a normal at each corner, (n, 3, 6): smooth round the bands, sharp over their edges. A ``turned_body``'s normals lie
    in the plane through its upright, so the file's long thin faces draw no streaks across a round band."""
    out = np.concatenate(skinned(stl_clean.cleaned(soup), CREASE_DEG, by_area=True).corners(), axis=2)
    if not turned_body:
        return out
    p, n = out[..., :3], out[..., 3:]
    far = np.maximum(reach(p), 1e-9)
    along = np.stack([(p[..., 2] - MIDDLE_Z) / far, np.zeros_like(far), -p[..., 0] / far], axis=-1)
    aside = (n * along).sum(axis=-1)
    level = n - (np.where((np.abs(aside) < ASIDE_MOST) & (far > 1.0), aside, 0.0))[..., None] * along
    return np.concatenate([p, level / np.sqrt((level * level).sum(axis=-1, keepdims=True))], axis=-1)


# --- the model's parts --------------------------------------------------------------------------------------------------------------
def kind_of(shell: np.ndarray) -> str:
    """What a shell of the file is, from its reach and its height."""
    r, y = reach(shell), shell[..., 1]
    low, high, inner, outer = float(y.min()), float(y.max()), float(r.min()), float(r.max())
    if len(shell) > 1000:
        return "rim"
    if len(shell) > 100:
        if outer < 45.0:
            return "top_dish" if low > 0.0 else "belly_dish"
        if low > 0.0:
            return "drive_top" if outer > 200.0 else ("flat" if outer > 110.0 else "dome")
        return "drive_belly" if outer > 110.0 else "plate"
    if inner > 200.0:
        return "rim_block"
    if len(shell) == 64:
        return "collar"
    if outer < 46.0:
        return "window"
    return "rod" if len(shell) < 20 else ("lane_top" if high > 0.0 else "lane_belly")


def _same_place(one: np.ndarray, two: np.ndarray) -> bool:
    """Whether two shells fill the same box: the file has every window twice, a few centimeters apart, and both drawn would flicker."""
    a, b = one.reshape(-1, 3), two.reshape(-1, 3)
    return bool(np.abs(np.stack([a.min(axis=0) - b.min(axis=0), a.max(axis=0) - b.max(axis=0)])).max() < SAME_M)


@functools.lru_cache(maxsize=1)
def shells() -> dict[str, list[np.ndarray]]:
    """The file's 191 shells by kind, each window once, wound right, the bands' shared rings brought together."""
    whole = reference()
    points, faces = stl_clean.welded(whole, WELD_M)
    labels = stl_clean.shell_labels(faces, len(points))
    out: dict[str, list[np.ndarray]] = {}
    for k in np.unique(labels):
        own = oriented(whole[labels == k])
        kind = kind_of(own)
        if any(_same_place(own, other) for other in out.get(kind, ())):
            continue
        out.setdefault(kind, []).append(own if kind in ("lane_top", "lane_belly", "rod", "rim_block", "window") else _on_rings(own))
    return out


def _out(p: np.ndarray) -> np.ndarray:
    """The level way out from the upright to a shell's middle."""
    way = p.reshape(-1, 3).mean(axis=0) - (0.0, 0.0, MIDDLE_Z)
    way[1] = 0.0
    return way / np.sqrt(float((way * way).sum()))


def _lane(shell: np.ndarray, up: float) -> tuple[np.ndarray, np.ndarray]:
    """A lane's frame, seated in the drive ring, and its floor panel."""
    normals = face_normals(shell)
    middle = shell.mean(axis=1)
    cross = np.cross(shell[:, 1] - shell[:, 0], shell[:, 2] - shell[:, 0])
    facing = normals[np.argmax((cross * cross).sum(axis=1))]  # the floor's own great triangle; the frame's top lies along it
    top = normals @ facing > 0.9
    height = middle @ facing
    floor = top & (height < height[top].max() - PANEL_DEEP_M)
    seated = _seated(shell, np.array([0.0, -up * SEAT_M, 0.0]))
    is_floor = np.zeros(len(seated), dtype=bool)
    is_floor[: len(shell)] = floor
    return seated[~is_floor], seated[is_floor]


@functools.lru_cache(maxsize=1)
def solids() -> Soups:
    """The ship as closed bodies and what stands on them, each a plain triangle soup with the file's corners: ``core``, ``rim``,
    ``drive`` and ``battery``, then ``top_dish``, ``rods``, ``rim_blocks``, ``windows``, and the lanes' ``frames`` and ``lanes``."""
    s = shells()
    rim = s["rim"][0]
    lip = (reach(rim).max(axis=1) < 187.1) & (rim[..., 1].max(axis=1) < -37.0)  # the ledge under the lanes' ends turns with them
    plate = s["plate"][0]
    slope = plate[..., 1].min(axis=1) < -57.0  # the step up from the drive ring to the plate
    core = [s["dome"][0], s["flat"][0], revolved(CORE_INSIDE), revolved(((36.0, 65.7), (36.0, CORE_CAP_Y), (0.0, CORE_CAP_Y)))[:, ::-1],
            revolved(((100.0, -56.5), (PLATE_INNER_M, -56.5), (0.0, -56.5)))]
    drive = [s["drive_top"][0], s["drive_belly"][0], rim[lip], plate[slope]]
    for ring, radius in (((217.8, 0.9), 217.8 - GAP_M), ((122.3, 25.9), 122.3 + GAP_M), ((187.0, -38.0), 187.0 - GAP_M), ((100.0, -56.5), 100.0 + GAP_M)):
        drive = [_moved(d, ring, radius) for d in drive]
    drive += [revolved(DRIVE_OUTSIDE), revolved(DRIVE_INSIDE)[:, ::-1]]
    hub = [_round_bowl(s["belly_dish"][0]), s["collar"][0], revolved(((46.95, -56.5), (46.95, HUB_SEAT_Y), (0.0, HUB_SEAT_Y)), len(s["collar"][0]) // 2)[:, ::-1]]
    lanes = [_lane(shell, up) for kind, up in (("lane_top", 1.0), ("lane_belly", -1.0)) for shell in s[kind]]
    return {
        "core": np.concatenate(core),
        "rim": _filled(np.concatenate([rim[~lip], revolved(RIM_INSIDE)[:, ::-1]])),
        "drive": np.concatenate(drive),
        "battery": np.concatenate(hub),
        "top_dish": _seated(_filled(s["top_dish"][0]), np.array([0.0, -DISH_SEAT_M, 0.0])),
        "rods": np.concatenate([_seated(q, np.array([0.0, SEAT_M, 0.0])) for q in s["rod"]]),
        "rim_blocks": np.concatenate([_seated(q, -SEAT_M * _out(q)) for q in s["rim_block"]]),
        "windows": np.concatenate([_seated(q, -2.0 * SEAT_M * _out(q)) for q in s["window"]]),
        "frames": np.concatenate([a for a, _ in lanes]),
        "lanes": np.concatenate([b for _, b in lanes]),
    }  # fmt: skip


__all__ = ["INSIDE_WALLS", "LENGTH_M", "LFS_POINTER", "MIDDLE_Z", "MODEL_FILE", "clipped", "kind_of", "missing", "oriented", "reach", "reference", "revolved", "rounded", "shaded", "shells", "solids"]
