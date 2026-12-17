"""Measure the raider strike carrier's parts off its reference STL into the generator's table
(``parts/raider_carrier_data/shells.json``) and its build spec (M10-T122).

The reference (``assets/source/raider_strike_carrier/Rader_strike_carrier.stl``, under Git LFS) is built of 539 separate
shells: the bow drum with its open rim and the eight-sided bore through it, three collars and two rings round it, eighteen
cradles (an arm, a joint block, a beam, a pad and its clamp pins each) on the first collar and the rings, the spine, the centre
slab with its beams, bars and pipe elbows, a box hull each side with its slats, posts, housings and skirt fins, four tanks and
the engine. Each is measured as the crew shuttle's are (``ea_shuttle_measure.py``, whose readers this uses): a stack of slabs
across the axis that needs the fewest, the corners of its section where each slab starts and ends. The hull draws the model's own faces
(``parts/raider_carrier_source.py``); the table gives it its collision, its docking bay and its hardpoints.

The model is mirrored about its centre plane: a shell with a twin to port is measured once, on the starboard side, and a shell
astride the plane on its starboard half only. A shell lying askew (a cradle at its clock angle, a slot on a ring) is measured in
its own frame, kept with it: its faces' own, or the frame turned about the ship's axis to its clock angle.

The shells are sorted and measured at 112 m, the length the rules below were read at, and written at the built length
(``SCALE``). One change is made to the reference before anything is measured: the docking bay is widened and deepened so
that it takes a Brezebel transport (``BAY_WIDEN``, ``BAY_WALL_Z``), and the table and the harness's reference both carry it.

The script also writes the build spec the harness scores against (``references/screenshots/M10-T122 strike carrier/spec``,
local, never committed): the reference in the ship's frame, each triangle's piece, the list of every piece of 2 m or more with
its region, what the reference spends a region and the regions' cameras and bars.

    .venv/bin/python3 -I tools/refview/raider_carrier_measure.py
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.procgen.parts import raider_carrier_shells as rcs  # noqa: E402
from tools.refview import ea_shuttle_measure as em  # noqa: E402
from tools.refview import hull_measure as hm  # noqa: E402
from tools.refview import refview  # noqa: E402
from tools.refview.ea_atmo_shuttle_measure import _clean, _square  # noqa: E402

STL = ROOT / "assets" / "source" / "raider_strike_carrier" / "Rader_strike_carrier.stl"  # under Git LFS (M10-T148)
OUT = ROOT / "tools" / "procgen" / "parts" / "raider_carrier_data" / "shells.json"
SPEC_DIR = ROOT / "references" / "screenshots" / "M10-T122 strike carrier" / "spec"
LICENCE = em.LICENCE  # the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data")
MAPPING = ("+y", "+z", "+x")  # the file's axes for starboard, up and aft: the bow is the drum end, up the sensor housing
LENGTH_M = 293.2  # the one published length
MEASURED_M = 112.0  # every length below is at this one: the shells are sorted and measured at it, then written at LENGTH_M
SCALE = LENGTH_M / MEASURED_M
MIN_PIECE_M = 0.35  # the smallest shell measured: the joint blocks' bolt heads (0.3 m balls, 72 of them) are left out
# Shells of the reference that are left out on purpose, each with its reason and the box it lies in (ship's frame, m).
WAIVED = (("the rail across the hangar's back wall (the show's bay is one open square)", (-8.4, -1.2, 31.7), (8.4, 1.1, 32.9)),)
# The docking bay takes a Brezebel transport (60.0 x 39.1 x 25.4 m), which the reference's cannot at the built length: its hall,
# the mouth's frame and the back wall are widened about the drum's axis (the mouth keeps its proportions) and the back wall is
# moved aft. The drum's side channels, their floors 10.24 m from the axis, allow no more.
BAY_WIDEN = 1.12
BAY_WALL_Z = 35.9  # the back wall's face (32.01 on the reference): 63.1 m behind the mouth's frame at the built length
BORE_HALF = (8.4, 5.9)  # the bore's corners lie within this of the axis, the drum's other corners beyond it
CENTRE_M = 0.06
TWIN_M = 0.05
MIRROR = np.array([-1.0, 1.0, 1.0])

# Where the parts stand (m, the ship's frame: x to starboard, y up from the drum's axis, z aft from the spikes' tips).
BOW_Z = 11.9  # ahead of this on the drum: the spikes, the sensor housing, the mouth's frame
DRUM_R = 16.6  # the drum and its collars lie within this of the axis
BAND_Z = (20.95, 30.44, 40.5)  # the cradle rows end here: the first collar's, the mid ring's, the outer ring's
RING_R = (24.9, 32.8)  # a part of a ring's row whose middle lies further out than this is a cradle's
STERN_Z = 89.2  # the tanks and the engine start here
CORE_X = 12.45  # the centre section lies within this of the centre plane; the box hulls beyond it
SPINE_Z = (36.6, 48.7)
ENGINE_R = 6.0

REGIONS = ("bow", "drum", "ring_mid", "ring_outer", "cradles_drum", "cradles_mid", "cradles_outer", "spine", "centre", "box", "fuel", "engine")


def region_of(lo: np.ndarray, hi: np.ndarray) -> str:
    """The region a part belongs to, from its box."""
    c, size = 0.5 * (lo + hi), hi - lo
    r = float(math.hypot(c[0], c[1]))
    if c[2] > STERN_Z and r < ENGINE_R and abs(c[0]) < CORE_X and size[0] < 12.0:
        tank = abs(size[0] - 4.14) < 0.05 and abs(size[2] - 9.94) < 0.05
        return "fuel" if tank else "engine"
    if c[2] > BAND_Z[2]:
        if abs(c[0]) > CORE_X or size[0] > 2.0 * CORE_X + 1.0:
            return "box"
        return "spine" if c[2] < SPINE_Z[1] and size[0] < 6.0 else "centre"
    if r <= DRUM_R and max(size[0], size[1]) < 2.0 * DRUM_R + 1.0:
        if SPINE_Z[0] < c[2] and size[2] > 10.0:
            return "spine"
        return "bow" if c[2] < BOW_Z and hi[2] <= BOW_Z + 0.05 else "drum"
    if c[2] < BAND_Z[0]:
        return "cradles_drum" if r > DRUM_R else "drum"
    if c[2] < BAND_Z[1]:
        return "cradles_mid" if r > RING_R[0] else "ring_mid"
    return "cradles_outer" if r > RING_R[1] else "ring_outer"


# The shells the generator asks for by name: a rule on the shell's triangle count and box size (sorted, m).
def name_of(count: int, lo: np.ndarray, hi: np.ndarray, region: str) -> str:
    size, c = hi - lo, 0.5 * (lo + hi)
    s = sorted(float(v) for v in size)

    def like(*want: float) -> bool:
        return bool(np.allclose(s, sorted(want), atol=0.15))

    if count == 888:
        return "drum"
    if count == 1344:
        return "ring_mid" if size[0] < 50.0 else "ring_outer"
    if count == 384:
        return "collar"
    if count == 838:
        return "arm"
    if count == 18 and region.startswith("cradles"):
        return "pad"
    if count == 1632:
        return "tank" if region == "fuel" else "housing"
    if count == 3816:
        return "engine"
    if count == 1292:
        return "elbow"
    if count == 1270:
        return "feed"
    if count == 672:
        return "petal"
    if count in (116, 108):
        return "box"
    if count == 184 and region == "bow":
        return "mouth_frame"
    if region == "drum" and like(0.2, 19.9, 19.9):
        return "drum_cap"
    if region == "drum" and like(0.5, 11.6, 16.6):
        return "back_wall"
    if region == "spine":
        return "spine"
    if region == "centre" and like(6.6, 14.9, 32.3):
        return "slab"
    if region == "centre" and like(3.3, 10.8, 24.8):
        return "beam"
    if region == "centre" and like(3.7, 7.0, 32.3):
        return "bar"
    if region == "engine" and like(2.0, 10.6, 10.6):
        return "mount"
    if region == "box" and like(0.8, 1.7, 33.1):
        return "slat_sill"
    if region == "box" and (like(1.2, 10.8, 15.2) or like(1.7, 8.7, 12.0)):
        return "fin"
    if region == "bow" and c[2] < 8.0 and size[2] > 3.0:
        return "spike"
    return ""


def clock_frame(deg: float) -> np.ndarray:
    """The frame turned about the ship's axis so its y points out at ``deg`` from up (towards starboard): a cradle's own."""
    a = math.radians(deg)
    out = np.array([math.sin(a), math.cos(a), 0.0])
    return np.array([np.cross(out, [0.0, 0.0, 1.0]), out, [0.0, 0.0, 1.0]])


def clock_of(centre: np.ndarray) -> float:
    return math.degrees(math.atan2(centre[0], centre[1]))


ROUND_M = 0.012  # an outline whose corners all lie this near one circle is round
ROUND_SHARE = 0.003  # or within this share of its radius (the drum's wall wanders 3 cm at 14.9 m)
ROUND_GAP = math.radians(40.0)
ROUND_MIN = 10


def _circle(o: np.ndarray) -> tuple[float, float, float, float] | None:
    """The circle an outline's corners lie on at the slab's start and end (centre u, v and the two radii), or None."""
    if len(o) < ROUND_MIN:
        return None
    centre = 0.5 * (o[:, :2].mean(0) + o[:, 2:].mean(0))
    r0, r1 = np.linalg.norm(o[:, :2] - centre, axis=1), np.linalg.norm(o[:, 2:] - centre, axis=1)
    turn = np.sort(np.arctan2(*(o[:, :2] + o[:, 2:] - 2.0 * centre).T[::-1]))
    gap = float(np.diff(np.append(turn, turn[0] + 2.0 * np.pi)).max())  # all the way round, no arc
    slack = max(ROUND_M, ROUND_SHARE * float(max(r0.mean(), r1.mean())))
    if gap > ROUND_GAP or float(np.ptp(r0)) > slack or float(np.ptp(r1)) > slack:
        return None
    return float(centre[0]), float(centre[1]), float(r0.mean()), float(r1.mean())


def rounded(slabs: list, axis: int) -> list:
    """The slabs with every round outline kept as its circle, so the build chooses its sides."""
    hand = 1.0 if axis == 2 else -1.0
    out = []
    for t0, t1, outlines in slabs:
        kept = []
        for o in outlines:
            ring = np.asarray(o, dtype=float)
            found = _circle(ring)
            if found is None:
                kept.append(o)
                continue
            hole = em._area(0.5 * (ring[:, :2] + ring[:, 2:])) * hand < 0.0
            kept.append({"round": [round(v, 4) for v in found], **({"hole": True} if hole else {})})
        out.append([t0, t1, kept])
    return out


def measure(tris: np.ndarray, halved: bool, clocks: tuple[float, ...] = ()) -> tuple[np.ndarray, int, list, float]:
    """A shell's frame, stacking axis, slabs and likeness: in the ship's frame, its faces' own or a cradle's clock frame,
    whichever reads true first."""
    frames = [np.eye(3)] if halved else [_square(em.own_frame(tris)), np.eye(3), *(clock_frame(c) for c in clocks)]
    best = None
    for frame in frames:
        reading = em.measured(tris @ frame.T, halved)
        if best is None or reading[2] > best[3]:
            best = (frame, *reading)
        if reading[2] >= em.LIKENESS:
            break
    assert best is not None
    return best


TUBES = ("elbow", "feed", "tank")  # the shells read as rings along a bent centre line
TUBE_ROUND_M = 0.05
TUBE_CAP_MIN = 8


def tube_rings(tris: np.ndarray) -> list[list[float]]:
    """A tube's rings (centre x, y, z and radius), end to end: the mesh's own rings of corners, walked from one flat cap (or
    from the tip of a domed end) to the other."""
    v, inv = np.unique(tris.reshape(-1, 3).round(4), axis=0, return_inverse=True)
    f = inv.reshape(-1, 3)
    near: list[set[int]] = [set() for _ in v]
    for a, b, c in f:
        near[a] |= {b, c}
        near[b] |= {a, c}
        near[c] |= {a, b}
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normal /= np.linalg.norm(normal, axis=1, keepdims=True) + 1e-12
    _, group = np.unique(np.round(np.c_[normal, (normal * tris[:, 0]).sum(1)], 2), axis=0, return_inverse=True)
    seed: set[int] | None = None
    for k in np.argsort(-np.bincount(group), kind="stable"):
        if int((group == k).sum()) < TUBE_CAP_MIN:
            break
        ids = np.unique(f[group == k])
        if float(np.ptp(np.linalg.norm(v[ids] - v[ids].mean(0), axis=1))) < TUBE_ROUND_M:
            seed = set(ids.tolist())
            break
    if seed is None:
        axis = int(np.argmax(np.ptp(v, axis=0)))
        seed = {int(np.argmax(v[:, axis]))}
    def walk(start: set[int]) -> list[set[int]]:
        seen, layer, layers = set(start), start, []
        while layer:
            layers.append(layer)
            layer = set().union(*(near[i] for i in layer)) - seen
            seen |= layer
        return layers

    rings = []
    for layer in walk(walk(seed)[-1]):  # from a true end: the ring furthest from the first guess
        p = v[sorted(layer)]
        centre = p.mean(0)
        r = np.linalg.norm(p - centre, axis=1)
        if len(p) > 1 and float(np.ptp(r)) > 2.0 * TUBE_ROUND_M:
            raise ValueError(f"not a tube: a ring is {float(np.ptp(r)):.3f} m out of round")
        rings.append([*(round(float(c), 4) for c in centre), round(float(r.mean()) if len(p) > 1 else 0.0, 4)])
    return rings


def _wall_hit(ring: np.ndarray, angle: float) -> tuple[float, int]:
    """Where the ray from the axis at ``angle`` leaves the outline: its distance there and the edge it crosses (the edge from
    corner k to corner k + 1)."""
    d = np.array([math.cos(angle), math.sin(angle)])
    a, e = ring, np.roll(ring, -1, axis=0) - ring
    den = d[0] * e[:, 1] - d[1] * e[:, 0]
    with np.errstate(divide="ignore", invalid="ignore"):
        along = (a[:, 0] * e[:, 1] - a[:, 1] * e[:, 0]) / den
        on_edge = (a[:, 0] * d[1] - a[:, 1] * d[0]) / den
    hits = np.flatnonzero((np.abs(den) > 1e-12) & (on_edge >= 0.0) & (on_edge < 1.0) & (along > 0.0))
    k = int(hits[np.argmax(along[hits])])
    return float(along[k]), k


def notched(outline: np.ndarray, notches: list[tuple[float, float]], floor: float) -> list:
    """A drum section's outline (corners u, v; the same at both ends of its slab) with window pockets cut into it: each notch
    runs from one clock angle to another (degrees from up) and down to the floor's radius. The corners of the wall between a
    notch's two edges give way to its four: on the wall, down to the floor, along it, and back up to the wall. The outline keeps
    its own order, so the channels down the drum's sides, which no ray from the axis follows, stay as they are."""
    ring = np.asarray(outline, dtype=float)[:, :2]
    full = 2.0 * math.pi
    for a, b in notches:
        lo, hi = math.radians(90.0 - b) % full, math.radians(90.0 - a) % full  # clock degrees run the other way round
        (wall_lo, first), (wall_hi, last) = _wall_hit(ring, lo), _wall_hit(ring, hi)
        at = lambda t, r: (r * math.cos(t), r * math.sin(t))  # noqa: E731
        cut = np.array([at(lo, wall_lo), at(lo, floor), at(hi, floor), at(hi, wall_hi)])
        # The outline runs with the angle: from the corner after the first edge's start to the last edge's start give way.
        ring = np.concatenate([ring[:first + 1], cut, ring[last + 1:]]) if first <= last else np.concatenate([ring[last + 1:first + 1], cut])
    return [[round(float(u), 4), round(float(v), 4), round(float(u), 4), round(float(v), 4)] for u, v in ring]


WINDOW_Z = ((17.68, 20.41), (27.2, 29.94))  # the drum's two rows of window pockets (m aft of the spikes' tips)
WINDOW_MAX_DEG = 12.0  # a window's two edges are no further apart than this round the drum


def drum_slabs(tris: np.ndarray) -> list:
    """The drum's slabs. The reference's drum is left open in places (seams along its window pockets, the wall under the mid
    collar in loose panels), so its section is read where it is whole: the open rim at the bow, in two arcs, then the body with
    the eight-sided bore through it, which runs unchanged to the aft end. The two rows of window pockets are cut into the body's
    outline as notches (:func:`notched`): each a pair of the wall's seams, down to the pockets' floor."""
    slabs = em.measure_shell(tris, 2)
    rim, body, last = slabs[0], slabs[1], slabs[-1]
    assert len(rim[2]) == 2 and len(body[2]) == 2 and len(last[2]) == 2, "the drum's rim is two arcs, its body a wall and a bore"
    for a, b in zip(body[2], last[2], strict=True):
        assert len(a) == len(b) and float(np.abs(np.asarray(a) - np.asarray(b)).max()) < 0.02, "the drum's body is one section end to end"
    seams = []
    for rim_ in em.open_rims(tris):
        corners = np.array([corner for corner, _ in rim_])
        if float(np.ptp(corners[:, 2])) > 5.0:  # a seam runs along the drum
            seams.append(clock_of(corners.mean(0)))
    seams.sort()
    pairs = [(a, b) for a, b in zip(seams[:-1], seams[1:], strict=True) if b - a < WINDOW_MAX_DEG]
    assert len(pairs) * 2 == len(seams), "the drum's seams pair up into windows"
    v = np.unique(tris.reshape(-1, 3).round(3), axis=0)
    in_row = (v[:, 2] > WINDOW_Z[0][0] - 0.01) & (v[:, 2] < WINDOW_Z[0][1] + 0.01)
    r = np.hypot(v[in_row, 0], v[in_row, 1])
    wall, bore = body[2]
    reach = float(np.linalg.norm(np.asarray(wall, dtype=float)[:, :2], axis=1).max())
    floor = float(np.median(r[(r > reach - 1.2) & (r < reach - 0.6)]))
    windowed = [notched(np.asarray(wall, dtype=float), pairs, floor), bore]
    out, z = [rim], body[0]
    for z0, z1 in WINDOW_Z:
        out += [[z, z0, body[2]], [z0, z1, windowed]]
        z = z1
    return _clean([*out, [z, last[1], body[2]]])


def surface_gap(ref: np.ndarray, built: np.ndarray) -> float:
    """How far the reference shell's corners stand from the built skin at most (m)."""
    from tools.procgen.core.floating import _point_triangle  # noqa: PLC0415

    pts = np.unique(ref.reshape(-1, 3).round(3), axis=0)
    best = np.full(len(pts), np.inf)
    for s in range(0, len(pts), 512):
        for u in range(0, len(built), 2048):
            best[s:s + 512] = np.minimum(best[s:s + 512], _point_triangle(pts[s:s + 512], built[u:u + 2048]).min(1))
    return float(best.max())


def ship_frame() -> np.ndarray:
    """The reference in the ship's frame at the measured length, the drum's axis on y = 0."""
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), MEASURED_M)
    labels = refview.shells(ref)
    rings = [i for i in np.unique(labels) if int((labels == i).sum()) == 1344]
    pts = ref[np.isin(labels, rings)].reshape(-1, 3)
    axis_y = 0.5 * float(pts[:, 1].min() + pts[:, 1].max())
    return ref - np.array([0.0, axis_y, 0.0])


def waived_as(lo: np.ndarray, hi: np.ndarray) -> str:
    """Why a shell is left out, "" when it is not."""
    return next((why for why, w_lo, w_hi in WAIVED if np.all(lo >= np.array(w_lo)) and np.all(hi <= np.array(w_hi))), "")


def with_bay(ref: np.ndarray, labels: np.ndarray, names: dict[int, str], boxes: dict) -> np.ndarray:
    """The reference with the docking bay widened and deepened: the drum's bore, the mouth's frame and the back wall (with its
    rail) stretched about the axis, the wall and its rail moved aft."""
    out = ref.copy()
    wide = np.array([BAY_WIDEN, BAY_WIDEN, 1.0])
    wall_z = min(float(boxes[i][0][2]) for i, name in names.items() if name == "back_wall")
    for i, name in names.items():
        mine = labels == i
        if name == "drum":
            v = out[mine]
            bore = (np.abs(v[..., 0]) < BORE_HALF[0]) & (np.abs(v[..., 1]) < BORE_HALF[1])
            v[bore] *= wide
            out[mine] = v
        elif name == "mouth_frame":
            out[mine] *= wide
        elif name == "back_wall" or waived_as(*boxes[i]):
            out[mine] = out[mine] * wide + np.array([0.0, 0.0, BAY_WALL_Z - wall_z])
    return out


def frame_bridges(tris: np.ndarray) -> np.ndarray:
    """The faces the reference's mouth frame lacks: its front between the slots of each row is open in the file (twelve edges
    with one face), where the frame is plainly one bar with pockets cut in it. One quad per gap, facing the bow."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    flat = np.abs(normal[:, 2]) > 0.9 * np.linalg.norm(normal, axis=1)
    front = float(tris[..., 2].min())
    floors = tris[flat & (tris[:, :, 2].min(1) > front + 0.05)]  # the pockets' floors, behind the front plane
    out = []
    for sign in (1.0, -1.0):
        row = floors[(sign * floors[:, :, 1].mean(1) > 0.0) & (np.abs(floors[:, :, 0]).max(1) < np.abs(floors[:, :, 1]).min(1))]
        edges = sorted({round(float(x), 3) for x in row[..., 0].reshape(-1)})
        y_far, y_near = sign * np.abs(row[..., 1]).max(), sign * np.abs(row[..., 1]).min()
        far = sorted({round(float(v[0]), 3) for v in row.reshape(-1, 3) if abs(v[1] - y_far) < 1e-3})  # the slots' ends on the far edge
        near = sorted({round(float(v[0]), 3) for v in row.reshape(-1, 3) if abs(v[1] - y_near) < 1e-3})
        assert len(far) == len(near) == 8 and len(edges) == 16, (far, near)
        for k in (1, 3, 5):
            quad = np.array([[far[k], y_far, front], [far[k + 1], y_far, front], [near[k + 1], y_near, front], [near[k], y_near, front]])
            if sign < 0.0:
                quad = quad[::-1]
            out += [quad[[0, 1, 2]], quad[[0, 2, 3]]]
    return np.array(out)


def _scaled_outline(outline: list | dict) -> list | dict:
    if isinstance(outline, dict):
        return {**outline, "round": [round(float(v) * SCALE, 4) for v in outline["round"]]}
    return [[round(float(v) * SCALE, 4) for v in corner] for corner in outline]


def at_built_length(shell: dict) -> dict:
    """A measured shell at the built length."""
    out = {**shell, "box": [round(float(v) * SCALE, 3) for v in shell["box"]]}
    if "rings" in shell:
        out["rings"] = [[round(float(v) * SCALE, 4) for v in ring] for ring in shell["rings"]]
    else:
        out["slabs"] = [[round(float(t0) * SCALE, 4), round(float(t1) * SCALE, 4), [_scaled_outline(o) for o in outlines]] for t0, t1, outlines in shell["slabs"]]
    return out


def cameras(lo: np.ndarray, hi: np.ndarray, names: tuple[tuple[str, float, float], ...], pass_max: float) -> list[dict]:
    centre, view = 0.5 * (lo + hi), float(np.linalg.norm(hi - lo)) * 1.05
    return [dict(name=n, az=az, el=el, centre=[round(float(v), 2) for v in centre], view_m=round(view, 1), pass_max=pass_max) for n, az, el in names]


VIEWS = (("bow", 0.0, 0.0), ("stern", 180.0, 0.0), ("port", 90.0, 0.0), ("starboard", -90.0, 0.0), ("top", 0.0, 89.0), ("keel", 0.0, -89.0),
         ("bow_quarter", 35.0, 25.0), ("stern_quarter", 145.0, -25.0))  # fmt: skip
# The harness's bars for a 293 m hull: a camera's depth tolerance and the strict share's reach (the Omega's are 1.5 m and 1 m
# at 1.7 km), and what each region may lack plus stand extra a camera.
TOL_M, STRICT_M, PASS_MAX, STRICT_MIN = 0.65, 0.5, 0.03, 0.95
# What the build may spend a region against the reference's own spend (triangles; the cruiser row is 60 000 in all).
BUDGET_SHARE = 0.75


# Every measured shell gives its reference shell's corners back this closely (m). The drum's own bar is wider: its window
# pockets' floors are read as one radius, and the reference's wander 4 cm about it.
GAP_M = {"": 0.03, "drum": 0.08}


def main() -> int:
    ref = ship_frame()
    labels = refview.shells(ref)
    ids = [int(i) for i in np.unique(labels)]
    boxes = {i: (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in ids}
    counts = {i: int((labels == i).sum()) for i in ids}
    arm_clocks = sorted({round(clock_of(0.5 * (boxes[i][0] + boxes[i][1])), 1) for i in ids if counts[i] == 838})
    # Sorted on the reference as it is; measured with the bay's change in it.
    regions_of = {i: region_of(*boxes[i]) for i in ids}
    names = {i: name_of(counts[i], *boxes[i], regions_of[i]) for i in ids}
    left_out = {i: waived_as(*boxes[i]) for i in ids}
    ref = with_bay(ref, labels, names, boxes)
    frame = next(i for i in ids if names[i] == "mouth_frame")
    bridges = frame_bridges(ref[labels == frame])
    ref, labels = np.concatenate([ref, bridges]), np.concatenate([labels, np.full(len(bridges), frame, dtype=labels.dtype)])
    boxes = {i: (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in ids}

    def twin_of(i: int) -> int | None:
        lo, hi = boxes[i]
        for j, (lo2, hi2) in boxes.items():
            if j != i and abs(lo[0] + hi2[0]) < TWIN_M and abs(hi[0] + lo2[0]) < TWIN_M and np.all(np.abs(lo[1:] - lo2[1:]) < TWIN_M) \
                    and np.all(np.abs(hi[1:] - hi2[1:]) < TWIN_M):  # fmt: skip
                return j
        return None

    shells, skipped, lone, worst_twin, worst_gap, stands_for = [], 0, 0, 0.0, 0.0, {}
    waived: dict[str, int] = {}
    order = sorted(ids, key=lambda i: (round(float(boxes[i][0][2]), 2), round(float(boxes[i][0][1]), 2), float(boxes[i][0][0])))
    for i in order:
        lo, hi = boxes[i]
        if float((hi - lo).max()) < MIN_PIECE_M:
            skipped += 1
            continue
        reason = left_out[i]
        if reason:
            waived[reason] = waived.get(reason, 0) + 1
            continue
        centre = 0.5 * (lo + hi)
        twin = twin_of(i)
        region, name = regions_of[i], names[i]
        tris = ref[labels == i]
        entry = {"id": i, "name": name, "region": region}
        if abs(centre[0]) < CENTRE_M and abs(lo[0] + hi[0]) < TWIN_M:
            side = "c"
        elif twin is None:
            side, lone = "a", lone + 1
            print(f"  no twin: {name or 'shell'} {i} at ({centre[0]:+.2f}, {centre[1]:+.2f}, {centre[2]:.2f}), {counts[i]} triangles")
        elif centre[0] > 0.0:
            side = "r"
            lo2, hi2 = boxes[twin]
            worst_twin = max(worst_twin, float(np.abs(np.array([-hi[0], lo[1], lo[2], -lo[0], hi[1], hi[2]]) - np.array([*lo2, *hi2])).max()))
            stands_for[twin] = i
        else:
            continue  # the starboard twin stands in for it
        box = [round(float(a), 3) for a in (*lo, *hi)]
        if name in TUBES:
            shell = {**entry, "side": "a" if side == "c" else side, "box": box, "rings": tube_rings(tris)}
        elif name == "drum":
            shell = {**entry, "side": "a", "axis": 2, "box": box, "slabs": drum_slabs(tris)}
        else:
            # A shell on the centre line: whole if it is round (its circles mirror themselves), else its starboard half.
            near = tuple(c for c in arm_clocks if abs(c - clock_of(centre)) < 25.0) if region.startswith("cradles") else ()
            frame, axis, slabs, score = measure(tris, False, near)
            slabs = rounded(_clean(slabs), axis)
            if side == "c" and not any(isinstance(o, dict) for _, _, outlines in slabs for o in outlines):
                half = measure(tris, True)
                if half[3] >= em.LIKENESS:
                    frame, axis, slabs, score = half[0], half[1], _clean(half[2]), half[3]
                else:
                    side = "a"
            elif side == "c":
                side = "a"
            if score < em.LIKENESS:
                size = hi - lo
                print(f"  {'as a prism' if score < 0.0 else f'likeness {score:.3f}'}: {name or 'shell'} {i} at ({centre[0]:+.2f}, {centre[1]:+.2f}, "
                      f"{centre[2]:.2f}), {size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m, {counts[i]} triangles")
            shell = {**entry, "side": side, "axis": axis, "box": box}
            if not np.allclose(frame, np.eye(3)):
                shell["frame"] = [[round(float(a), 7) for a in row] for row in frame]
            shell["slabs"] = slabs
        built = rcs.triangles(shell)
        gap = surface_gap(tris, rcs.both_sides(shell, built) if shell["side"] == "c" else built)
        worst_gap = max(worst_gap, gap)
        if gap > GAP_M.get(name, GAP_M[""]):
            print(f"  off by {gap:.3f} m: {name or 'shell'} {i} at ({centre[0]:+.2f}, {centre[1]:+.2f}, {centre[2]:.2f}), {counts[i]} triangles")
        shells.append(at_built_length(shell))

    table = {"source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "min_piece_m": round(MIN_PIECE_M * SCALE, 3), "shells": shells}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps({"_licence": LICENCE, **table}, separators=(",", ":")) + "\n", encoding="utf-8")
    built = sum(len(rcs.both_sides(s, rcs.triangles(s))) for s in shells)
    kinds = (sum(rcs.is_tube(s) for s in shells), sum(rcs.is_round(s) and not rcs.is_tube(s) for s in shells))
    print(f"{len(shells)} shells ({kinds[0]} tubes, {kinds[1]} with round outlines; {built} triangles at the reference's sides), {skipped} under "
          f"{MIN_PIECE_M * SCALE:.2f} m left out, {lone} without a twin; at {MEASURED_M:g} m twins' boxes within {worst_twin:.3f} m, corners within "
          f"{worst_gap:.3f} m -> {OUT}")

    # The build spec (local): the reference, its pieces, the component list, the regions' spend, budgets, cameras and bars.
    SPEC_DIR.mkdir(parents=True, exist_ok=True)
    # At the built length, without the shells left out on purpose.
    kept = ~np.isin(labels, [i for i in ids if left_out[i]])
    ref, labels = ref[kept] * SCALE, labels[kept]
    ids = [i for i in ids if not left_out[i]]
    np.save(SPEC_DIR / "carrier_ship_frame.npy", ref)
    np.savez_compressed(SPEC_DIR / "carrier_pieces.npz", comp=labels)
    pieces = hm.component_list(ref, labels, lambda lo, hi: "")
    for p in pieces:
        p["region"], p["name"] = regions_of[p["id"]], names[p["id"]]
        p["table"] = stands_for.get(p["id"], p["id"])  # the measured shell that builds it (its starboard twin's for a port piece)
    spend = hm.region_spend(labels, pieces)
    all_spend = {r: int(sum(counts[i] for i in ids if regions_of[i] == r)) for r in REGIONS}
    regions = {}
    for r in REGIONS:
        mine = [i for i in ids if regions_of[i] == r and float((boxes[i][1] - boxes[i][0]).max()) >= MIN_PIECE_M]
        lo = np.min([boxes[i][0] for i in mine], axis=0) * SCALE
        hi = np.max([boxes[i][1] for i in mine], axis=0) * SCALE
        regions[r] = dict(piece_regions=[r], strict_min=STRICT_MIN, cameras=cameras(lo, hi, VIEWS, PASS_MAX), lo=[round(float(v), 2) for v in lo],
                          hi=[round(float(v), 2) for v in hi], ref_tris=all_spend[r], listed_tris=spend.get(r, 0),
                          budget_tris=int(BUDGET_SHARE * all_spend[r]), pieces=sum(p["region"] == r for p in pieces))
    spec = {"source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "component_min_m": hm.COMPONENT_MIN_M, "pieces": pieces,
            "left_out": {"bolt heads (0.3 m balls on the cradles' joint blocks)": skipped, **waived},
            "harness": {"tol_m": TOL_M, "strict_m": STRICT_M, "regions": regions}}
    (SPEC_DIR / "carrier_spec.json").write_text(json.dumps(spec, indent=1) + "\n", encoding="utf-8")
    print(f"spec: {len(pieces)} pieces of {hm.COMPONENT_MIN_M} m or more -> {SPEC_DIR / 'carrier_spec.json'}")
    for r in REGIONS:
        g = regions[r]
        print(f"  {r:14s} {g['pieces']:4d} pieces  reference {g['ref_tris']:6d} triangles  budget {g['budget_tris']:6d}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
