"""Measure the Skylark transport's parts off its reference STL into the generator's table (``parts/skylark_data.json``; M10-T97).

The reference (``references/EA_Skylark_transport.stl``, gitignored, on the maintainer's machine) is built of 332 separate shells:
the capsule with its nose face, nose vanes and their struts, the bridge and its fittings; the belly fins; the spine with its two
rings of vanes and the collar; the side tanks with their dumbbells and fittings; the body, the dorsal fin, the centre engine's drum
and cone with the vanes round its neck; the nacelles with their intake and bell ribs; the claws and pylons; the blocks, grilles and
plates on the body's aft face. Each is measured as the crew shuttle's are (``ea_shuttle_measure.py``, whose readers this uses): a
stack of slabs across the axis that needs the fewest. Nothing of the mesh is copied.

The reference is mirrored to within a few centimetres, so a shell with a twin to port is measured once, on the starboard side, and
a shell astride the centre plane on its starboard half (``ea_shuttle_measure``'s sides ``r`` and ``c``). Many of its parts were
placed twice, the copy 0.07 to 0.16 m across from the first (the body, the aft face's blocks, plates and boxes, the cone's neck
vanes): two overlapping copies would z-fight in the game, so each such pair is measured as one shell, the first copy stretched
across to fill both (``merged``). The one flat disc (on the port intake's floor, with no starboard twin) is left out: it lies on the
floor, and would only z-fight it. One small bar on the port pylon has its starboard copy fused into the outer claw, so it is
measured from port and built as a pair.

    .venv/bin/python3 -I tools/refview/skylark_measure.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import ea_shuttle_measure as em  # noqa: E402
from tools.refview import refview  # noqa: E402
from tools.refview.ea_atmo_shuttle_measure import _clean, _square  # noqa: E402

STL = ROOT / "references" / "EA_Skylark_transport.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "skylark_data.json"
LICENCE = em.LICENCE  # the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data")
MAPPING = ("-x", "+z", "+y")
LENGTH_M = 60.0
MIN_PIECE_M = 0.3  # the smallest shell measured (every one of the reference's is larger)
TWIN_M = 0.12  # a port shell's box mirrors its starboard twin's this closely
CENTRE_M = 0.1  # a shell whose box centre lies this near the centre plane stands astride it
MIDDLE_M = 0.03  # a corner of the solid fin this near the centre plane lies on it
COPY_M = 0.03  # a copy matches its first in size and in height and length this closely
COPY_DX_M = (0.03, 0.3)  # and stands this far across from it
FLAT_M = 1e-3  # a shell thinner than this is a plate
# The shells the generator asks for by name: box centre (x, y, z) of the starboard (or centre) one. A name may stand for several.
NAMED: dict[str, tuple[tuple[float, float, float], ...]] = {
    "capsule": ((0.03, -0.45, 15.75),),
    "nose_face": ((0.03, -0.45, 2.31),),
    "bridge": ((0.02, 3.83, 13.55),),
    "belly_fin": ((5.04, -3.89, 9.42),),
    "dumbbell": ((5.44, -0.45, 15.53),),
    "tank": ((5.44, -0.45, 27.05),),
    "spine_plate": ((2.64, -0.32, 25.14),),
    "collar": ((0.03, -0.45, 32.28),),
    "front_bar": ((7.38, -0.54, 33.35),),
    "body": ((0.01, -0.45, 43.31),),
    "nacelle": ((13.46, -0.57, 45.56),),
    "dorsal_fin": ((0.01, 3.30, 48.07),),
    "drum": ((0.01, -0.49, 48.17),),
    "cone": ((0.01, -0.45, 56.25),),
    "claw_out": ((18.37, -0.44, 54.79),),
    "claw_in": ((9.05, -0.43, 54.36),),
    "corner_fin": ((16.46, -0.44, 51.95),),
    "aft_block": ((3.34, -0.33, 50.73),),
}
NAMED_TOL_M = 0.15
OUTBOARD_M = 8.5  # beyond this every part of the hull has a twin
ROUND = ("capsule", "drum", "cone", "dumbbell", "tank", "collar")  # lathes, read ray by ray where the faces read false
SLIVER_SHARE = 0.02  # an outline under this share of its slab's largest is a sliver
RAY_COUNT = 40  # the rays round a round shell: its own lathes' sides


def copies(boxes: dict[int, tuple[np.ndarray, np.ndarray]]) -> dict[int, int]:
    """Each second copy of a part placed twice and overlapping its first: copy -> first."""
    out: dict[int, int] = {}
    for i, (lo, hi) in boxes.items():
        if i in out or i in out.values():
            continue
        for j, (lo2, hi2) in boxes.items():
            if j <= i or j in out:
                continue
            dx = abs(0.5 * float(lo[0] + hi[0] - lo2[0] - hi2[0]))
            same = np.allclose(hi - lo, hi2 - lo2, atol=COPY_M) and np.allclose(lo[1:], lo2[1:], atol=COPY_M)
            if same and COPY_DX_M[0] < dx < min(COPY_DX_M[1], float(hi[0] - lo[0])):
                out[j] = i
                break
    return out


def merged(first: np.ndarray, copy: np.ndarray) -> np.ndarray:
    """A part placed twice as one: the first copy stretched across about the pair's middle to reach both copies' outer sides."""
    a, b = first.reshape(-1, 3), copy.reshape(-1, 3)
    lo, hi = min(a[:, 0].min(), b[:, 0].min()), max(a[:, 0].max(), b[:, 0].max())
    a_mid, width = 0.5 * float(a[:, 0].min() + a[:, 0].max()), float(np.ptp(a[:, 0]))
    out = first.copy()
    out[:, :, 0] = 0.5 * (lo + hi) + (first[:, :, 0] - a_mid) * (hi - lo) / width
    return out


def name_of(centre: np.ndarray) -> str:
    for name, centres in NAMED.items():
        if any(np.all(np.abs(centre - np.asarray(c)) < NAMED_TOL_M) for c in centres):
            return name
    return ""


def _rays(segments: np.ndarray, centre: np.ndarray, angles: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Where rays out from ``centre`` (x, y) at ``angles`` (from +y towards +x) cross a section's segments: the farthest and the
    nearest crossing's distance along each (nan: none)."""
    a, b = segments[:, 0, :2] - centre, segments[:, 1, :2] - centre
    d = np.column_stack([np.sin(angles), np.cos(angles)])
    e = b - a
    far, near = np.full(len(angles), np.nan), np.full(len(angles), np.nan)
    for k, (dx, dy) in enumerate(d):
        den = dx * e[:, 1] - dy * e[:, 0]
        ok = np.abs(den) > 1e-12
        t = np.where(ok, (a[:, 0] * e[:, 1] - a[:, 1] * e[:, 0]) / np.where(ok, den, 1.0), np.nan)
        s = np.where(ok, (a[:, 0] * dy - a[:, 1] * dx) / np.where(ok, den, 1.0), np.nan)
        hit = ok & (t > 1e-6) & (s >= -1e-9) & (s <= 1.0 + 1e-9)
        if hit.any():
            far[k], near[k] = float(t[hit].max()), float(t[hit].min())
    return far, near


def radial(tris: np.ndarray, halved: bool) -> list:
    """A round shell (a lathe, open at an end or with a bore: the cone, the drum) read ray by ray: at every plane its corners lie on,
    the section's outer rim and its bore (where the centre is not solid), each sampled at ``RAY_COUNT`` angles about the box's
    axis, so the corners of one slab's two ends match. ``halved``: the starboard half, closed along the centre plane."""
    pts = tris.reshape(-1, 3)
    centre = 0.5 * (pts.min(axis=0) + pts.max(axis=0))[:2]
    count = RAY_COUNT // 2 + 1 if halved else RAY_COUNT
    angles = np.linspace(0.0, np.pi, count) if halved else np.linspace(0.0, 2.0 * np.pi, RAY_COUNT, endpoint=False)
    knots = em.knots_of(tris[:, :, 2])
    eps = 1e-4

    def rings(z: float) -> tuple[np.ndarray, np.ndarray | None]:
        seg = refview.section_segments(tris, 2, z)
        far, near = _rays(seg, centre, angles)
        far = np.where(np.isnan(far), 0.0, far)
        hollow = np.isfinite(near).all() and float(np.nanmin(far - near)) > 0.02
        to_xy = lambda r: centre + r[:, None] * np.column_stack([np.sin(angles), np.cos(angles)])  # noqa: E731
        return to_xy(far), (to_xy(near) if hollow else None)

    slabs = []
    for t0, t1 in zip(knots[:-1], knots[1:], strict=True):
        (o0, h0), (o1, h1) = rings(t0 + eps), rings(t1 - eps)
        outer = np.concatenate([o0, o1], axis=1)
        if h0 is not None and h1 is not None:
            hole = np.concatenate([h0, h1], axis=1)
            outlines = [np.concatenate([hole, outer[::-1]])] if halved else [outer[::-1], hole]
        else:
            outlines = [outer[::-1]]
        if halved:
            outlines = [np.where(np.abs(o) < 1e-9, 0.0, o) for o in outlines]
        slabs.append([round(float(t0), 4), round(float(t1), 4), [np.round(o, 4).tolist() for o in outlines]])
    return slabs


def _desliver(slabs: list) -> list:
    """The slabs without the slivers a seam leaves beside the main outline (the capsule's bridge slot cuts a few)."""
    def area(o: list) -> float:
        o = np.asarray(o, dtype=float)
        return abs(em._area(0.5 * (o[:, :2] + o[:, 2:])))

    out = []
    for t0, t1, outlines in slabs:
        largest = max(area(o) for o in outlines)
        out.append([t0, t1, [o for o in outlines if area(o) >= SLIVER_SHARE * largest]])
    return out


def _filled(slabs: list) -> list:
    """The dorsal fin's slabs without the hollow in it: a skin 5 cm thick that nothing looks into, and the reference's sections read it
    solid. Skin and hollow meet at the crest on the centre plane, where a cut may give either one the other's corner: the skin takes
    the higher. Corners a hair off that plane are put on it."""
    def crest(ring: list) -> int:
        middle = [k for k, c in enumerate(ring) if abs(c[0]) < MIDDLE_M and abs(c[2]) < MIDDLE_M]
        return max(middle, key=lambda k: ring[k][1] + ring[k][3])

    area = lambda o: float(em._area(np.asarray(o)[:, :2] + np.asarray(o)[:, 2:]))  # noqa: E731
    out = []
    for t0, t1, outlines in slabs:
        solid = [[list(c) for c in o] for o in outlines if area(o) > 0.0]
        for hollow in (o for o in outlines if area(o) < 0.0):
            skin = max(solid, key=area)
            h, k = crest(hollow), crest(skin)
            if hollow[h][1] + hollow[h][3] > skin[k][1] + skin[k][3]:
                skin[k] = list(hollow[h])
        for ring in solid:
            for c in ring:
                c[0], c[2] = (0.0 if abs(c[u]) < MIDDLE_M else c[u] for u in (0, 2))
        out.append([t0, t1, solid])
    return out


def _reading(tris: np.ndarray, halved: bool, round_: bool) -> tuple[int, list, float]:
    """A shell's best reading: the crew shuttle's, or for a round shell a stack along its axis without slivers, or read ray by ray,
    whichever gives it back best."""
    best = em.measured(tris, halved)
    if not round_ or best[2] >= em.LIKENESS:
        return best
    filled = em.closed(tris)
    stack = _desliver(em.measure_shell(em.starboard(filled) if halved else filled, 2))
    rays = radial(tris, halved)
    for slabs in (stack, rays):
        score = em.likeness(filled, 2, slabs, halved)
        if score > best[2]:
            best = (2, slabs, score)
    return best


def measure(name: str, tris: np.ndarray, side: str) -> dict:
    """One shell's table entry, from its triangles in the ship's frame: in its own frame where that takes far fewer planes. A shell
    astride the centre plane is put on it and measured on its starboard half; if that reads false (a ring of vanes turned a few
    degrees, so no vane in it is its own mirror image), it is measured whole, where it sits (side ``a``)."""
    where = tris
    if side == "c":  # the reference's centre plane lies up to 3 cm to starboard of its box's: each such shell is put on the build's
        tris = tris - np.array([0.5 * float(tris[:, :, 0].min() + tris[:, :, 0].max()), 0.0, 0.0])
    round_ = name in ROUND
    frame = np.eye(3) if side == "c" or round_ else _square(em.own_frame(tris))
    axis, slabs, score = _reading(tris @ frame.T, side == "c", round_)
    if side == "c" and score < em.LIKENESS:
        whole = _reading(where, False, round_)
        if whole[2] > score + 0.02:
            (axis, slabs, score), side, tris = whole, "a", where
    lo, hi = tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)
    if score < em.LIKENESS:
        centre, size = 0.5 * (lo + hi), hi - lo
        print(f"  {'as a prism' if score < 0.0 else f'likeness {score:.3f}'} ({side}): {name or 'shell'} at ({centre[0]:+.2f}, "
              f"{centre[1]:+.2f}, {centre[2]:.2f}), {size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m")
    entry = {"name": name, "side": side, "axis": axis, "box": [round(float(a), 3) for a in (*lo, *hi)]}
    if not np.allclose(frame, np.eye(3)):
        entry["frame"] = [[round(float(a), 7) for a in row] for row in frame]
    slabs = _clean(slabs)
    return {**entry, "slabs": _filled(slabs) if name == "dorsal_fin" else slabs}


def split(name: str, tris: np.ndarray, side: str) -> list[dict]:
    """A shell welded together from several solids (the nacelle: its body and bell, the ribbed intake, a pod above and below with
    its cap), measured solid by solid: one stack along the ship's axis would cut the tilted pods at hundreds of planes. Flat
    bulkheads inside it and chips are left out."""
    out = []
    for part in em.manifold_parts(tris):
        lo, hi = part.reshape(-1, 3).min(0), part.reshape(-1, 3).max(0)
        if len(part) < 4 or float((hi - lo).max()) < MIN_PIECE_M or float((hi - lo).min()) < 5e-3:
            continue  # a loose face or a flat bulkhead
        out.append(measure(SPLIT[name](0.5 * (lo + hi), hi - lo), part, side))
    return out


def _nacelle_part(centre: np.ndarray, size: np.ndarray) -> str:
    if float(size[2]) > 10.0:
        return "nacelle"
    if float(size.max()) > 3.0:
        return "intake"
    return "pod" if float(size.max()) > 1.2 else "pod_cap"


SPLIT = {"nacelle": _nacelle_part}


def parts(ref: np.ndarray, labels: np.ndarray) -> list[np.ndarray]:
    """The reference's parts as measured: each shell, a part placed twice as its merged pair."""
    ids = [int(i) for i in np.unique(labels)]
    boxes = {i: (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in ids}
    second = copies(boxes)
    print(f"{len(second)} parts placed twice, merged")
    return [merged(ref[labels == i], ref[labels == second_of]) if (second_of := next((c for c, f in second.items() if f == i), None)) is not None
            else ref[labels == i] for i in ids if i not in second]  # fmt: skip


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    found = parts(ref, refview.shells(ref))
    boxes = [(p.reshape(-1, 3).min(0), p.reshape(-1, 3).max(0)) for p in found]

    def twin_of(k: int) -> int | None:
        lo, hi = boxes[k]
        for j, (lo2, hi2) in enumerate(boxes):
            if j != k and abs(lo[0] + hi2[0]) < TWIN_M and abs(hi[0] + lo2[0]) < TWIN_M and np.all(np.abs(lo[1:] - lo2[1:]) < TWIN_M) \
                    and np.all(np.abs(hi[1:] - hi2[1:]) < TWIN_M):  # fmt: skip
                return j
        return None

    order = sorted(range(len(found)), key=lambda k: (round(float(boxes[k][0][2]), 2), round(float(boxes[k][0][1]), 2), float(boxes[k][0][0])))
    shells = []
    for k in order:
        lo, hi = boxes[k]
        if float((hi - lo).max()) < MIN_PIECE_M:
            continue
        centre = 0.5 * (lo + hi)
        if abs(centre[0]) < CENTRE_M:
            side = "c"
        elif twin_of(k) is None:
            side = "a"
        elif centre[0] > 0.0:
            side = "r"
        else:
            continue  # the starboard twin stands in for it
        if float((hi - lo).min()) < FLAT_M:
            print(f"  left out, a flat disc on the intake's floor: ({centre[0]:+.2f}, {centre[1]:+.2f}, {centre[2]:.2f})")
            continue
        tris = found[k]
        if side == "a" and centre[0] < -OUTBOARD_M:
            # Outboard, every part has a twin: this one's starboard copy is fused into a neighbour, so it is built as a pair.
            print(f"  mirrored to starboard, its twin fused into a neighbour: ({centre[0]:+.2f}, {centre[1]:+.2f}, {centre[2]:.2f})")
            tris, centre, side = (tris * np.array([-1.0, 1.0, 1.0]))[:, ::-1], centre * np.array([-1.0, 1.0, 1.0]), "r"
        name = name_of(centre)
        if name in SPLIT:
            shells += split(name, tris, side)
            continue
        shells.append(measure(name, tris, side))
    empty = [s for s in shells if not s["slabs"]]
    for s in empty:
        print(f"  left out, no solid to read: {s['name'] or 'shell'} at {s['box']}")
    shells = [s for s in shells if s["slabs"]]
    missing = set(NAMED) - {s["name"] for s in shells}
    if missing:
        raise SystemExit(f"no shell found for {sorted(missing)}")
    OUT.write_text(json.dumps({"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "min_piece_m": MIN_PIECE_M,
                               "shells": shells}, separators=(",", ":")) + "\n", encoding="utf-8")  # fmt: skip
    slabs = sum(len(s["slabs"]) for s in shells)
    corners = sum(len(o) for s in shells for _, _, outlines in s["slabs"] for o in outlines)
    sides = {k: sum(s["side"] == k for s in shells) for k in "cra"}
    print(f"{len(shells)} shells {sides} ({slabs} slabs, {corners} corners) -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
