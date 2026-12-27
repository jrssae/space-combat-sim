"""One arm of the Jadul station: the armored deck with its two ribbed pits and the framed panels on its sides, the dark band with its double
row of lamps under it, and the city of upright slabs that hangs from it. The other two arms are the same one turned about the middle.

The deck follows the source model's own sections, and the city keeps inside the outline measured from it (``narn_jadul_data/outline.json``);
the slabs, ribs and fittings are drawn here in the G'Quan's manner, since the model, made for a game table, has plain boxes there.

Frame: ``s`` out along the arm from the station's upright axis, ``t`` to its right, ``w`` up from the deck's lower edge; meters.
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..styles import narn_station as shared
from .narn_station_solids import UNSEEN, Heap, Steps, between, place, signed_volume

OUTLINE_FILE = Path(__file__).with_name("narn_jadul_data") / "outline.json"  # written by tools/refview/narn_jadul_measure.py
SEED = 289
END_M, DECK_HALF_M = 1671.0, 196.0  # the arm's tip, and the deck's half width at its lower edge
# The deck's sections: s, the rim's half width and height, and the pit's half width at the rim and on its floor with the floor's height.
DECK = (
    (190.0, 169.0, 80.0, 137.0, 137.0, 80.0), (465.0, 169.0, 80.0, 137.0, 137.0, 80.0), (609.0, 155.0, 121.0, 137.0, 137.0, 121.0), (687.0, 155.0, 121.0, 137.0, 137.0, 121.0),
    (860.0, 170.0, 77.0, 137.0, 137.0, 77.0), (891.0, 170.0, 77.0, 137.0, 137.0, 77.0), (910.0, 170.0, 77.0, 137.0, 123.0, 27.0), (1288.0, 170.0, 77.0, 137.0, 123.0, 27.0),
    (1307.0, 170.0, 77.0, 137.0, 137.0, 77.0), (1331.0, 170.0, 77.0, 137.0, 137.0, 77.0), (1341.0, 170.0, 77.0, 137.0, 119.0, 27.0), (1469.0, 170.0, 77.0, 137.0, 119.0, 27.0),
    (1479.0, 170.0, 77.0, 137.0, 137.0, 77.0), (1503.0, 170.0, 77.0, 137.0, 137.0, 77.0), (1669.0, 191.0, 9.0, 137.0, 137.0, 9.0),
)  # fmt: skip
PITS = ((910.0, 1288.0, 9), (1341.0, 1469.0, 9))  # each pit's floor, and its ribs side by side
RIB_TOP, RIB_HALF = 93.0, 7.0
SIDE_PANELS = ((255.0, 443.0), (478.0, 604.0), (613.0, 681.0), (690.0, 860.0), (877.0, 1285.0), (1297.0, 1470.0))
BAND = (152.0, 1641.0, 178.0, -40.0)  # the dark band under the deck: where it begins and ends, its half width and its lower edge
LEDGE = (150.0, 1649.0, 187.0, -52.0, -39.0)
DASH_ROWS, DASH_M, DASH_PITCH_M = (-11.5, -26.5), (15.0, 4.2), 27.0
MASTS_S, MASTS_T = 648.0, 52.0
# The city's three layers, outermost first: where they begin and end along the arm, half width, how much of the outline's depth they
# reach, and how long their steps are.
LAYERS = ((104.0, 1640.0, 163.0, (0.34, 0.62), (62.0, 150.0)), (84.0, 1545.0, 127.0, (0.66, 0.86), (80.0, 150.0)), (60.0, 1410.0, 84.0, (0.90, 1.0), (90.0, 170.0)))
FEET_M = 18.0  # how deep the collision reaches under a step, about the middle of its feet's lengths
TOWERS_S = {-1.0: (352.0, 418.0, 806.0, 1218.0), 1.0: (331.0, 668.0, 1064.0, 1131.0, 1405.0)}  # the lone towers that hang outside the city on either side


@functools.lru_cache(maxsize=1)
def outline() -> tuple[np.ndarray, np.ndarray]:
    """How deep the model's blocks hang by the distance from the middle."""
    data = json.loads(OUTLINE_FILE.read_text(encoding="utf-8"))["depth"]
    return np.array([p[0] for p in data], dtype=float), np.array([p[1] for p in data], dtype=float)


def depth(s: float) -> float:
    """The model's lowest point at ``s``, m (negative)."""
    return float(np.interp(s, *outline()))


def rim(s: float) -> tuple[float, float]:
    """The deck's half width and height at its upper edge."""
    at = [d[0] for d in DECK]
    return float(np.interp(s, at, [d[1] for d in DECK])), float(np.interp(s, at, [d[2] for d in DECK]))


def on_top(s0: float, s1: float, t0: float, t1: float) -> np.ndarray:
    """A place on the deck's top between two of its sections; ``t`` as a share of the rim's half width."""
    (h0, w0), (h1, w1) = rim(s0), rim(s1)
    return place([(s0, t0 * h0, w0), (s0, t1 * h0, w0), (s1, t1 * h1, w1), (s1, t0 * h1, w1)])


def on_side(s0: float, s1: float, sign: float, low: float = 0.0, high: float = 1.0) -> np.ndarray:
    """A place on the deck's sloped side, between two shares of its height."""
    def at(s: float, share: float) -> tuple[float, float, float]:
        half, up = rim(s)
        return (s, sign * (DECK_HALF_M + share * (half - DECK_HALF_M)), share * up)
    c = place([at(s0, low), at(s1, low), at(s1, high), at(s0, high)])
    return c if sign > 0.0 else c[[1, 0, 3, 2]]


def on_wall(s0: float, s1: float, low: float, high: float, t: float) -> np.ndarray:
    """A place on an upright wall along the arm, on the side ``t`` is."""
    c = place([(s0, t, low), (s1, t, low), (s1, t, high), (s0, t, high)])
    return c if t > 0.0 else c[[1, 0, 3, 2]]


def on_end(s: float, t0: float, t1: float, low: float, high: float) -> np.ndarray:
    """A place on an upright wall that faces out along the arm."""
    return place([(s, t1, low), (s, t0, low), (s, t0, high), (s, t1, high)])


# --- the deck ----------------------------------------------------------------------------------------------------------------------
def deck(heap: Heap, first: int, last: int) -> None:
    """The deck between two of its sections, closed at both ends, with a hull for each stretch: whole where it is, and round the pits its floor
    and its two rims apart, so a shot goes down into a pit."""
    def ring(d: tuple[float, ...]) -> np.ndarray:
        s, rim_t, rim_w, pit_t, floor_t, floor_w = d
        half = [(DECK_HALF_M, 0.0), (rim_t, rim_w), (pit_t, rim_w), (floor_t, floor_w)]
        return place([(s, -DECK_HALF_M, 0.0), *((s, t, w) for t, w in half), *((s, -t, w) for t, w in reversed(half[1:]))])
    loops = [ring(d) for d in DECK[first:last + 1]]
    strips = ("hull_dark", "hull", "hull", "machine", "trench", "machine", "hull", "hull")
    middle = np.mean(np.concatenate(loops), axis=0)
    tris, roles, lips = [], [], []
    for a, b in zip(loops, loops[1:], strict=False):
        for k, role in enumerate(strips):
            m = (k + 1) % len(strips)
            tris += [np.stack([a[k], b[m], a[m]]), np.stack([a[k], b[k], b[m]])]
            roles += [role, role]
        roles[-2 * len(strips):-2 * len(strips) + 2] = [UNSEEN, UNSEEN]  # the band covers its underside, but for a strip along either side
        for sign in (-1.0, 1.0):
            (sa, sb), t0, t1 = (-a[0][2], -b[0][2]), BAND[2] - 4.0, DECK_HALF_M
            quad = place([(sa, sign * t0, 0.0), (sb, sign * t0, 0.0), (sb, sign * t1, 0.0), (sa, sign * t1, 0.0)])
            lips.append(quad if np.cross(quad[1] - quad[0], quad[2] - quad[0])[1] < 0.0 else quad[::-1])
    if DECK[last][0] > BAND[1]:  # past the band's end the underside is open to the eye
        lips.append(place([(s, t, 0.0) for s, t in ((BAND[1] - 3.0, -BAND[2] + 4.0), (DECK[last][0], -BAND[2] + 4.0), (DECK[last][0], BAND[2] - 4.0), (BAND[1] - 3.0, BAND[2] - 4.0))]))
        lips[-1] = lips[-1] if np.cross(lips[-1][1] - lips[-1][0], lips[-1][2] - lips[-1][0])[1] < 0.0 else lips[-1][::-1]
    for ring_, step in ((loops[0], 1), (loops[-1], -1)):
        for k in range(1, len(ring_) - 1):
            tris.append(np.stack([ring_[0], ring_[k], ring_[k + 1]])[::step])
            roles.append("trench")
    soup = np.array(tris)
    keep = np.linalg.norm(np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0]), axis=1) > 1e-6
    soup, role_of = soup[keep], np.array(roles, dtype=object)[keep]
    at = soup - middle
    if (at[:, 0] * np.cross(at[:, 1], at[:, 2])).sum() < 0.0:
        soup = soup[:, ::-1]
    heap.add(soup, role_of)
    heap.add(np.array([q[list(k)] for q in lips for k in ((0, 1, 2), (0, 2, 3))]), "hull_dark")
    for d0, d1 in zip(DECK[first:last], DECK[first + 1:last + 1], strict=False):
        a, b = ring(d0), ring(d1)
        if min(d0[5], d1[5]) > 30.0:
            heap.hulls.append(np.concatenate([a[[0, 1, 2, 7]], b[[0, 1, 2, 7]]]))
            continue
        for part in ([0, 1, 4, 5], [1, 2, 3, 4], [0, 7, 6, 5]):
            heap.hulls.append(np.concatenate([a[part], b[part]]))


def armor(heap: Heap, rng: np.random.Generator) -> None:
    """The deck's plating: long red plates with dark channels between them over the slopes and the hump, stone along the rims and between the
    pits."""
    def field_(s0: float, s1: float, cols: int, rows: tuple[int, int], half: float, rise: tuple[float, float], role: str) -> None:
        edges = np.linspace(-half, half, cols + 1)
        edges[1:-1] += rng.uniform(-0.05, 0.05, cols - 1)
        for t0, t1 in zip(edges, edges[1:], strict=False):
            cuts = np.linspace(0.0, 1.0, int(rng.integers(*rows)) + 1)
            cuts[1:-1] += rng.uniform(-0.1, 0.1, len(cuts) - 2)
            for a, b in zip(cuts, cuts[1:], strict=False):
                q = on_top(s0 + (s1 - s0) * a + 2.2, s0 + (s1 - s0) * b - 2.2, t0 + 0.022, t1 - 0.022)
                up = float(rng.uniform(*rise))
                heap.plate(q, up, 1.6, role)
                if rng.random() < 0.45:
                    u, v = rng.uniform(0.12, 0.3), rng.uniform(0.1, 0.45)
                    heap.plate(between(q, (u, u + 0.35), (v, v + 0.4)), up + rng.uniform(1.6, 3.2), 0.8, str(rng.choice(["machine", "hull_dark", role])), sunk=0.5)
    field_(292.0, 465.0, 4, (1, 3), 0.80, (5.0, 9.0), "red")
    field_(465.0, 609.0, 4, (1, 3), 0.80, (5.0, 9.0), "red")
    field_(609.0, 687.0, 4, (1, 2), 0.80, (6.0, 10.0), "red")
    field_(687.0, 860.0, 4, (1, 3), 0.80, (5.0, 9.0), "red")
    field_(1503.0, 1667.0, 5, (1, 3), 0.95, (3.0, 6.0), "red_dark")
    for s0, s1, half in ((862.0, 889.0, 0.94), (1309.0, 1329.0, 0.94), (1481.0, 1501.0, 0.94)):
        field_(s0, s1, 5, (1, 2), half, (3.0, 5.5), "hull")
    for sign in (-1.0, 1.0):
        for s0, s1, n in ((292.0, 465.0, 2), (465.0, 609.0, 2), (609.0, 687.0, 1), (687.0, 860.0, 2), (891.0, 1307.0, 5), (1331.0, 1479.0, 2)):
            for k in range(n):
                a, b = s0 + (s1 - s0) * k / n + 1.6, s0 + (s1 - s0) * (k + 1) / n - 1.6
                low, high = (0.835, 0.985) if s1 < 870.0 else (0.83, 0.985)
                heap.plate(on_top(a, b, *sorted((sign * low, sign * high))), float(rng.uniform(3.0, 5.5)), 1.2, "hull")


def pits(heap: Heap, rng: np.random.Generator) -> None:
    """The two pits: ribs along the arm whose ends stand up as teeth, a cross beam or two under them, and machinery on the floor between."""
    for s0, s1, count in PITS:
        floor_half = 112.0
        for k, t in enumerate(np.linspace(-floor_half + 5.0, floor_half - 5.0, count)):
            half = RIB_HALF * (1.0 if k % 2 == 0 else 0.7)
            top = RIB_TOP - (0.0 if k % 2 == 0 else 9.0)
            profile = [(s0 + 4.0, 24.0), (s0 + 0.32 * (top - 24.0) + 8.0, top), (s0 + 0.32 * (top - 24.0) + 30.0, top - 6.0), (s1 - 0.32 * (top - 24.0) - 30.0, top - 6.0),
                       (s1 - 0.32 * (top - 24.0) - 8.0, top), (s1 - 4.0, 24.0)]
            heap.body([place([(s, t + x, w) for s, w in profile]) for x in (-half, half)], "rib", solid=True)
            if k == count - 1:
                continue
            step, at = 226.0 / (count - 1), s0 + 24.0
            while at < s1 - 40.0:
                long = float(rng.uniform(16.0, 46.0))
                mid = t + 0.5 * step
                heap.block((at, mid - 5.6, 22.0), (min(at + long, s1 - 20.0), mid + 5.6, 27.0 + float(rng.uniform(4.0, 30.0))), str(rng.choice(["machine", "machine", "hull_dark"])))
                at += long + float(rng.uniform(5.0, 16.0))
        beams = 3 if s1 - s0 > 200.0 else 1
        for k in range(beams):
            at = s0 + (s1 - s0) * (k + 1.0) / (beams + 1.0)
            heap.block((at - 6.0, -131.0, 40.0), (at + 6.0, 131.0, 68.0 + 1.3 * k), "machine")


def side_panels(heap: Heap) -> None:
    """The pale panels along the deck's sides, each in its white frame with a dark joint round it."""
    for sign in (-1.0, 1.0):
        for k, (s0, s1) in enumerate(SIDE_PANELS):
            q = on_side(s0, s1, sign, 0.10, 0.94)
            heap.plate(q, 9.0 + 0.2 * k, 6.0, "frame", solid=True)
            across = np.linalg.norm(q[1] - q[0])
            u = 12.0 / across
            heap.plate(between(q, (u, 1 - u), (0.15, 0.85)), 10.2 + 0.2 * k, 0.6, "trench", sunk=0.0)
            n = max(1, round(across / 150.0))
            for i in range(n):
                a, b = u + 0.012 + (1 - 2 * u - 0.024) * i / n, u + 0.012 + (1 - 2 * u - 0.024) * (i + 1) / n
                heap.plate(between(q, (a + 0.006, b - 0.006), (0.26, 0.74)), 12.2 + 0.2 * k, 1.2, "pale", sunk=-9.0)
        for s0, s1 in ((200.0, 700.0), (700.0, 1200.0), (1200.0, 1500.0)):  # the stone lip along the lower edge
            heap.plate(on_side(s0, s1, sign, 0.0, 0.07), 4.4, 1.0, "frame")


def band(heap: Heap, rng: np.random.Generator) -> np.ndarray:
    """The dark band and the ledge under it with small housings along it; gives the band's lamps, a double row all round."""
    s0, s1, half, low = BAND
    walls = np.concatenate([_quad(on_wall(s0, s1, low, 4.0, -half)), _quad(on_wall(s0, s1, low, 4.0, half)), _quad(on_end(s1, -half, half, low, 4.0)), _quad(on_end(s0, -half, half, low, 4.0)[::-1]),
                            *(_quad(place([(s0, -half, w), (s1, -half, w), (s1, half, w), (s0, half, w)])[::step]) for w, step in ((low, -1), (4.0, 1)))])  # fmt: skip
    walls = walls if signed_volume(walls) > 0.0 else walls[:, ::-1]
    heap.add(walls, np.array(["trench"] * 8 + [UNSEEN] * 4, dtype=object), walls.reshape(-1, 3))
    a0, a1, wide, under, top = LEDGE
    for sign in (-1.0, 1.0):  # the city's tops fill what lies between the ledge's rails
        heap.block((a0, sign * (LAYERS[0][2] - 4.0), under), (a1, sign * wide, top), "ledge", solid=True)
    heap.block((LAYERS[0][1] - 5.0, -LAYERS[0][2] + 3.0, under + 0.4), (a1 - 0.7, LAYERS[0][2] - 3.0, top - 0.4), "ledge")
    for sign in (-1.0, 1.0):
        at = 230.0
        while at < a1 - 90.0:
            long = float(rng.uniform(9.0, 34.0))
            if not (1470.0 < at + long and at < 1640.0):
                heap.plate(on_wall(at, at + long, under + float(rng.uniform(-9.0, 1.5)), top + float(rng.uniform(-3.0, 9.0)), sign * wide), float(rng.uniform(3.0, 9.0)), 1.0,
                           str(rng.choice(["hull", "machine", "ledge"])))
            at += long + float(rng.uniform(18.0, 70.0))
    lit = [on_wall(300.0, s1 - 8.0, 0.0, 1.0, sign * half) for sign in (-1.0, 1.0)]
    end = on_end(s1, -half + 6.0, half - 6.0, 0.0, 1.0)
    out = [_lamps(q, seed) for seed, q in enumerate([*lit, end])]
    return np.concatenate(out)


def _quad(q: np.ndarray) -> np.ndarray:
    return np.stack([q[[0, 1, 2]], q[[0, 2, 3]]])


def _lamps(wall: np.ndarray, seed: int) -> np.ndarray:
    right = wall[1] - wall[0]
    return shared.window_panes(wall[0], right, (0.0, 1.0, 0.0), float(np.linalg.norm(right)), DASH_PITCH_M, DASH_M, DASH_ROWS, 1.0, 0.86, SEED + seed, off_m=0.35)


def masts(heap: Heap) -> None:
    """The pair of crossed masts on the hump."""
    for k, t in enumerate((-MASTS_T, MASTS_T)):
        foot = place((MASTS_S, t, 121.0))
        heap.block((MASTS_S - 11.0, t - 11.0, 116.4), (MASTS_S + 11.0, t + 11.0, 137.0), "hull_dark", solid=True)
        heap.bar(foot, foot + (0.0, 38.0, 0.0), 4.5, "steel", 8)
        for turn, (up, long, role) in enumerate(((146.0, 34.0, "steel"), (152.0, 28.0, "frame"))):
            along = np.array([1.0, 0.0, 0.0]) if (turn + k) % 2 == 0 else np.array([0.0, 0.0, 1.0])
            middle = np.array([foot[0], up, foot[2]])
            heap.bar(middle - long * along, middle + long * along, 3.6, role, 6)
            for end in (-1.0, 1.0):
                heap.bar(middle + end * (long - 6.0) * along, middle + end * (long + 5.0) * along, 5.6, "hull_dark", 6)


# --- the hanging city --------------------------------------------------------------------------------------------------------------
@functools.lru_cache(maxsize=1)
def layers() -> tuple[Steps, ...]:
    """The city's masses, outermost first; each begins just above the underside of the one round it, so little of it is drawn unseen."""
    rng = np.random.default_rng(SEED)
    out: list[Steps] = []
    for s0, s1, half, share, step in LAYERS:
        edges = [s0]
        while edges[-1] < s1 - step[0]:
            edges.append(min(s1, edges[-1] + float(rng.uniform(*step))))
        edges[-1] = s1
        tops, lows = [], []
        for a, b in zip(edges, edges[1:], strict=False):
            full = max(depth(a), depth(b), depth(0.5 * (a + b)) - 12.0)
            low = min(-84.0, float(rng.uniform(*share)) * full) if full < -110.0 else -84.0 - 20.0 * float(rng.random())
            top = -45.0
            if out:
                top = max(out[-1].lowest_top_of(a, b) + 9.0 if b <= out[-1].edges[-1] else -46.0, low + 30.0)
                low = min(low, top - 40.0)
            lows.append(low)
            tops.append(top)
        out.append(Steps(tuple(edges), tuple(tops), tuple(lows), half))
    return tuple(out)


def _slab_role(rng: np.random.Generator) -> str:
    return "slab" if rng.random() < 0.72 else "slab_b"


def clothe(heap: Heap, layer: Steps, over: Steps | None, sign: float, wide: tuple[float, float], rise: tuple[float, float], rng: np.random.Generator, panes: list[np.ndarray]) -> None:
    """Upright slabs side by side on one long side of a layer, with thin dark slits between them, each cut by a dark slot or two and most
    with a finer thing on it: a rib, a ledge, a sunk grille, small housings. They hang a little past the layer's own underside."""
    for k in range(len(layer.tops)):
        a, b = layer.edges[k], layer.edges[k + 1]
        while a < b - 8.0:
            width = float(rng.uniform(*wide))
            end = b - 1.2 if b - a - width < wide[0] + 4.0 else a + width
            top = -46.0 if over is None or a >= over.edges[-1] else over.lowest_top_of(a, end) + 14.0
            low = layer.lows[k] + float(rng.uniform(-16.0, 34.0))
            if top - low > 24.0:
                _slab(heap, a + 1.2, end - 1.2, low, top, sign * layer.half, float(rng.uniform(*rise)), rng, panes, over is not None)
            a = end + float(rng.uniform(1.0, 3.4))


def _slab(heap: Heap, s0: float, s1: float, low: float, top: float, t: float, rise: float, rng: np.random.Generator, panes: list[np.ndarray], covered: bool) -> None:
    """One upright slab, in one to three pieces over each other."""
    tall, width, cuts = top - low, s1 - s0, [low]
    if tall > 230.0:
        cuts.append(low + tall * float(rng.uniform(0.18, 0.42)))
    if tall > 460.0:
        cuts.append(low + tall * float(rng.uniform(0.55, 0.8)))
    cuts.append(top)
    for i, (w0, w1) in enumerate(zip(cuts, cuts[1:], strict=False)):
        slot = 0.0 if i == 0 else float(rng.choice([3.0, 8.0, 12.0]))
        up = rise + (float(rng.uniform(-1.6, 1.6)) if i else 0.0)
        q = on_wall(s0, s1, w0 + slot, w1 - 0.6, t)
        heap.plate(q, up, 1.3, _slab_role(rng))
        high = w1 - w0 - slot
        seen_top = 0.86 if covered and i == len(cuts) - 2 else 0.95
        if high < 40.0:
            continue
        lit = np.exp(-abs(s0 - 230.0) / 260.0) * 0.20 + 0.012
        if width > 18.0 and rng.random() < lit:
            _cluster(panes, q, up, width, high, rng)
            continue
        kind = rng.random()
        if kind < 0.27 and width > 12.0:  # one or two long ribs
            for u in ([0.5] if width < 24.0 else [0.2, 0.8]):
                h = 2.2 / width
                heap.plate(between(q, (u - h, u + h), (0.05, seen_top * float(rng.uniform(0.7, 1.0)))), up + float(rng.uniform(2.5, 5.0)), 0.8, "slab_b", sunk=0.4)
        elif kind < 0.47 and width > 15.0:  # dark slots across, one over the other
            v = float(rng.uniform(0.08, 0.3))
            for _ in range(int(rng.integers(1, 4))):
                if v > seen_top - 0.1:
                    break
                heap.plate(between(q, (0.14, 0.86), (v, v + min(9.0, 0.12 * high) / high)), up + 0.35, 0.2, "trench", sunk=0.2)
                v += float(rng.uniform(0.12, 0.3))
        elif kind < 0.62 and width > 16.0:  # a narrower slab on the slab
            u = float(rng.uniform(0.1, 0.35))
            v = float(rng.uniform(0.05, 0.4))
            heap.plate(between(q, (u, u + 0.55), (v, min(seen_top, v + float(rng.uniform(0.3, 0.6))))), up + float(rng.uniform(2.0, 5.5)), 1.2, _slab_role(rng), sunk=0.5)
        elif kind < 0.76:  # small housings
            for _ in range(2):
                u, v = float(rng.uniform(0.08, 0.6)), float(rng.uniform(0.05, seen_top - 0.12))
                heap.plate(between(q, (u, u + 0.3), (v, v + min(0.1, 14.0 / high))), up + float(rng.uniform(2.0, 6.0)), 0.8, str(rng.choice(["machine", "slab_b"])), sunk=0.4)
        elif kind < 0.86 and width > 14.0:  # a sunk grille's dark face with bars
            v = float(rng.uniform(0.1, 0.5))
            g = between(q, (0.2, 0.8), (v, min(seen_top, v + 60.0 / high)))
            heap.plate(g, up + 0.4, 0.2, "trench", sunk=0.2)
            for r in (0.2, 0.5, 0.8):
                heap.plate(between(g, (0.0, 1.0), (r - 0.05, r + 0.05)), up + 1.8, 0.5, "slab_b", sunk=0.3)


def _cluster(panes: list[np.ndarray], q: np.ndarray, up: float, width: float, high: float, rng: np.random.Generator) -> None:
    """One cluster of lit windows on a slab."""
    right, tall = q[1] - q[0], q[3] - q[0]
    n = np.cross(right, tall)
    n /= np.linalg.norm(n)
    rows = int(rng.integers(3, 7))
    at = float(rng.uniform(0.15, 0.7)) * high
    span = min(width - 6.0, 34.0)
    start = q[0] + right / np.linalg.norm(right) * 0.5 * (width - span) + n * up
    panes.append(shared.window_panes(start, right, (0.0, 1.0, 0.0), span, 6.4, (3.4, 2.6), [at + 7.0 * r for r in range(rows) if at + 7.0 * r < high - 6.0], 1.0, 0.72, int(rng.integers(1, 1 << 20)), off_m=0.3))


def undersides(heap: Heap, layer: Steps, rng: np.random.Generator) -> None:
    """The feet of a layer: blocks of unlike length under each step, and a thin mast under some."""
    for k, low in enumerate(layer.lows):
        a, b = layer.edges[k] + 3.0, layer.edges[k + 1] - 3.0
        n = max(1, round((b - a) / 48.0))
        heap.hulls.append(place([(s, sign * layer.half, w) for s in (a, b) for sign in (-0.95, 0.95) for w in (low - FEET_M, low + 2.0)]))
        for i in range(n):
            s0, s1 = a + (b - a) * i / n + 1.5, a + (b - a) * (i + 1) / n - 1.5
            for t0, t1 in ((-0.95, -0.36), (-0.30, 0.30), (0.36, 0.95)):
                if rng.random() < 0.24:
                    continue
                room = max(8.0, low - depth(0.5 * (s0 + s1)))
                long = min(float(rng.uniform(8.0, 28.0)) if rng.random() < 0.9 else 46.0, room + 26.0)
                q = place([(s0, t0 * layer.half, low), (s1, t0 * layer.half, low), (s1, t1 * layer.half, low), (s0, t1 * layer.half, low)])
                heap.plate(q, long, 3.0, _slab_role(rng), sunk=2.0 + 0.1 * i, solid=long > 40.0)
                if rng.random() < 0.14:
                    middle = q.mean(axis=0) - (0.0, long, 0.0)
                    heap.body([place([(-middle[2] + x, middle[0] + y, middle[1] + z) for x, y in ((-r, -r), (r, -r), (r, r), (-r, r))]) for z, r in ((2.0, 6.0), (-float(rng.uniform(26.0, 58.0)), 4.6))],
                              "slab_b")


def ends(heap: Heap, part: Steps, layer: Steps, over: Steps | None, rng: np.random.Generator) -> None:
    """Slabs on the outer end of a layer and on the steps that look out along the arm, for the cells in ``part`` of it."""
    for k in range(len(layer.tops)):
        s, low = layer.edges[k + 1], layer.lows[k]
        last = k == len(layer.tops) - 1
        if s not in part.edges[1:]:
            continue
        top = (-54.0 if over is None or s >= over.edges[-1] else over.lowest_top_of(s, s + 1.0) + 14.0) if last else layer.lows[k + 1] - 4.0
        if top - low < 30.0:
            continue
        cols = np.linspace(-layer.half + 1.0, layer.half - 1.0, max(3, round(layer.half / 22.0)) + 1)
        for t0, t1 in zip(cols, cols[1:], strict=False):
            q = on_end(s, float(t0) + 1.0, float(t1) - 1.0, low + float(rng.uniform(-10.0, 18.0)), top)
            heap.plate(q, float(rng.uniform(3.0, 9.0)), 1.3, _slab_role(rng))


def towers(heap: Heap, rng: np.random.Generator, panes: list[np.ndarray]) -> list[np.ndarray]:
    """The lone thin towers outside the city: a shaft with a crossed housing or two and a thin foot, held to the wall by struts. Gives their
    lower ends."""
    feet = []
    outer = layers()[0]
    for sign in (-1.0, 1.0):
        for s in TOWERS_S[sign]:
            t, r = sign * float(rng.uniform(197.0, 207.0)), float(rng.uniform(7.5, 10.0))
            low = max(0.86 * depth(s), -120.0 - float(rng.uniform(0.40, 0.62)) * abs(depth(s)))
            shaft = lambda w0, w1, half, role, solid=False: heap.body(  # noqa: E731
                [place([(s - half, t - half, w), (s + half, t - half, w), (s + half, t + half, w), (s - half, t + half, w)]) for w in (w0, w1)], role, solid)  # noqa: B023
            shaft(low, -49.0, r, "tower")
            shaft(low - 38.0, low + 2.0, 0.55 * r, "tower")
            shaft(-78.0, -44.0, r + 7.0, "hull")
            heap.hulls.append(place([(s + a, t + b, w) for w, half in ((low - 38.0, 0.55 * r), (low, r), (-46.0, r)) for a in (-half, half) for b in (-half, half)]))
            knobs = [low + 40.0 + float(rng.uniform(0.0, 12.0))]
            if low < -260.0:
                knobs.append(low * 0.55)
            for w in knobs:
                heap.block((s - 22.0, t - r - 3.0, w), (s + 22.0, t + r + 3.0, w + 17.0), "tower")
                heap.block((s - r - 3.5, t - 21.0, w + 4.0), (s + r + 3.5, t + 21.0, w + 25.0), "hull")
                heap.hulls.append(place([(s + a * x, t + b * y, w + z) for x, y in ((22.0, r + 3.0), (r + 3.5, 21.0)) for a in (-1, 1) for b in (-1, 1) for z in (2.0, 21.0)]))
                heap.block((s - 13.0, t - 13.0, w - 9.0), (s + 13.0, t + 13.0, w + 36.0), "tower")
                face = on_wall(s - 20.0, s + 20.0, w, w + 17.0, t + sign * (r + 3.0))
                panes.append(shared.window_panes(face[0], face[1] - face[0], (0.0, 1.0, 0.0), 40.0, 6.4, (3.4, 2.6), (5.0, 11.5), 1.0, 0.8, int(rng.integers(1, 1 << 20)), off_m=0.3))
            deep = max(low + 70.0, outer.at(s)[1] + 14.0)
            for w in np.linspace(-110.0, deep, 1 + min(2, int((-110.0 - deep) // 40.0))) if deep < -110.0 else (-110.0,):
                heap.block((s - 3.0, sign * (outer.half - 4.0), w), (s + 3.0, t, w + 7.0), "machine")
            feet.append(place((s, t, low - 38.0)))
    return feet


__all__ = ["BAND", "DECK", "DECK_HALF_M", "END_M", "LEDGE", "MASTS_S", "MASTS_T", "OUTLINE_FILE", "PITS", "armor", "band", "clothe", "deck", "depth", "ends", "layers", "masts",
           "on_end", "on_side", "on_top", "on_wall", "outline", "pits", "rim", "side_panels", "towers", "undersides"]
