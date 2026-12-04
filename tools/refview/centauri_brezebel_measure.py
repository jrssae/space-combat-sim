"""Measure the Centauri Brezebel's parts off its reference STL into the generator's table (``parts/centauri_brezebel_data.json``;
M10-T97).

The reference (``references/Centauri_Brezebel_Transport.stl``, gitignored, on the maintainer's machine) is built of 589 separate
shells: the lens hull with its two arms, a fairing above and below each arm's root, a hooked fin above and below each arm's tip,
the dorsal fitting, the engine bay's machinery (the block, the main engine's drum and nozzle, mounts, tanks, pipes, the twelve RCS
blocks and their nozzles), the rails along the arms' inner walls, the slats across the fairings' fronts and the small fittings round
the bow's rim. The lens hull is the generator's own ellipse law (T15, which gives the reference's sections back at 0.97 and better);
every other shell of 0.3 m or more is measured as the crew shuttle's are (``ea_shuttle_measure.py``, whose readers this uses): a
stack of slabs across the axis that needs the fewest. Nothing of the mesh is copied, only the measured sections.

The reference is not mirrored: its port fins stand 0.44 m further out than its starboard ones, the dorsal fitting 0.2 m to port, and
the bay's fittings up to 0.37 m to either side. The build is mirrored, each pair at the mean of the two, each centre fitting on the
centre plane (``symmetrised``), and is scored against the reference so moved, as the Kestrel's vanes are. A pair is measured on its
starboard shell, a centre shell on its starboard half.

    .venv/bin/python3 -I tools/refview/centauri_brezebel_measure.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.procgen.parts import slabs as slab_parts  # noqa: E402
from tools.refview import ea_shuttle_measure as em  # noqa: E402
from tools.refview import refview  # noqa: E402
from tools.refview.sections import PLANE_AXES, SectionPlane, section_score  # noqa: E402

STL = ROOT / "references" / "Centauri_Brezebel_Transport.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "centauri_brezebel_data.json"
LICENCE = em.LICENCE  # the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data")
MAPPING = ("+y", "+z", "+x")
LENGTH_M = 60.0
MIN_PIECE_M = 0.3  # the smallest shell measured (the checklist's bar for a small craft)
TWIN_SIZE_M = 0.06  # twins' boxes are this alike in size
TWIN_PLACE_M = 0.15  # and in height and station
TWIN_ACROSS_M = 0.9  # and this far from mirroring each other across
LOPSIDED_M = (0.3, 0.3, 1.6)  # the second pass: size, place, across
CENTRE_M = 0.4  # a shell with no twin this near the centre plane is a centre fitting
# A shell is kept as the fewest triangles that still give it back this well (``fit``): the reference
# spends 71 649 triangles, the small-craft budget is 30 000, and most of its fittings are boxes, rods and coils drawn round.
LIKENESS_BAR = 0.92
NAMED_BAR = 0.95  # the hull's big parts, seen close
BARS = {"drum": 0.975, "fin_top": 0.96}  # the drum's steps are seen close, through the bay; so is the upper fin's hook
# A named shell's extra cut (axis, share of its size): the upper fin's hook top, which the three cuts a side never reach.
EDGE_CUTS = {"fin_top": (1, 0.985)}
WHOLE = ("bay_block",)  # kept as measured: its shallow pockets hold the grilles, which no thinning's score can see
LEAN_TOLS_M = (0.003, 0.006, 0.012, 0.025, 0.035, 0.045, 0.05, 0.1)
LEAN_SHARE = 0.12  # never thinned by more than this share of the shell's middle size
STAIRS = (1, 2, 3, 4, 6, 8, 12)  # a shell redrawn as this many straight slabs, each its section half way along
FIT_SHARES = (0.25, 0.5, 0.75)
SPEND = 0.2  # a fitting may cost at most this share of the reference's own triangles for it, or all of a small one's (SMALL_TRIS)
NAMED_SPEND = 2.0
SMALL_TRIS = 64
STRETCH = 1.5
MISS_SHARE = 0.5  # a shell no form gives back at the bar (a coil, a bent pipe) gets this share of its cap: its best costs too much
HULL_BOX = (39.0, 8.6, 59.9)  # the lens hull's box is this big at least: it is the generator's ellipse law, not measured
# The shells the generator asks for by name: box centre (x, y, z), after ``symmetrised``.
NAMED = {
    "fairing_top": (14.62, 1.745, 32.28),
    "fairing_bot": (14.62, -1.92, 32.28),
    "fin_top": (10.81, 6.635, 49.29),
    "fin_bot": (10.81, -6.835, 49.29),
    "dorsal": (0.0, 2.73, 6.60),
    "bay_block": (0.0, -0.14, 22.19),
    "drum": (0.0, -0.10, 28.39),
    "nozzle": (0.0, -0.08, 29.56),
}
NAMED_TOL_M = 0.2


def boxes_of(ref: np.ndarray, labels: np.ndarray) -> dict[int, tuple[np.ndarray, np.ndarray]]:
    return {int(i): (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in np.unique(labels)}


def _match(boxes: dict[int, tuple[np.ndarray, np.ndarray]], free: set[int], size_m: float, place_m: float, across_m: float) -> dict[int, int]:
    ids = sorted(free)
    centre = np.array([0.5 * (boxes[i][0] + boxes[i][1]) for i in ids])
    size = np.array([boxes[i][1] - boxes[i][0] for i in ids])
    found = []
    for a in range(len(ids)):
        if centre[a, 0] <= 0.0:
            continue
        across = np.abs(centre[a, 0] + centre[:, 0])
        place = np.abs(centre[:, 1:] - centre[a, 1:]).max(axis=1)
        alike = np.abs(size - size[a]).max(axis=1)
        ok = (centre[:, 0] < 0.0) & (across < across_m) & (place < place_m) & (alike < size_m)
        for b in np.flatnonzero(ok):
            found.append((float(across[b] + place[b] + alike[b]), ids[a], ids[b]))
    out: dict[int, int] = {}
    for _, a, b in sorted(found):
        if a not in out and b not in out:
            out[a], out[b] = b, a
    return out


def pairs(boxes: dict[int, tuple[np.ndarray, np.ndarray]]) -> dict[int, int]:
    """Each shell's mirror twin, matched closest first (the reference's twins are up to 0.44 m out of place across, so the nearest
    mirror image is taken, not the first); then the bay's few lopsided pairs, alike only roughly, so the build stays mirrored."""
    out = _match(boxes, set(boxes), TWIN_SIZE_M, TWIN_PLACE_M, TWIN_ACROSS_M)
    loose = {i for i, (lo, hi) in boxes.items() if i not in out and abs(0.5 * float(lo[0] + hi[0])) >= CENTRE_M}
    return {**out, **_match(boxes, loose, *LOPSIDED_M)}


def symmetrised(ref: np.ndarray, labels: np.ndarray | None = None) -> np.ndarray:
    """The reference with each pair of twins moved across to the mean of the two and each centre fitting onto the centre plane: what
    the build has, and what it is scored against."""
    labels = refview.shells(ref) if labels is None else labels
    boxes = boxes_of(ref, labels)
    twin = pairs(boxes)
    out = ref.copy()
    for i, (lo, hi) in boxes.items():
        middle = 0.5 * float(lo[0] + hi[0])
        if i in twin:
            tlo, thi = boxes[twin[i]]
            target = 0.5 * (middle - 0.5 * float(tlo[0] + thi[0]))
        elif abs(middle) < CENTRE_M:
            target = 0.0
        else:
            continue
        out[labels == i] += np.array([target - middle, 0.0, 0.0])
    return out


def to_json(shell: slab_parts.Shell) -> list:
    return [[round(float(sl.t0), 4), round(float(sl.t1), 4), [[[round(float(a), 4) for a in row] for row in o] for o in sl.outlines]]
            for sl in shell.slabs]  # fmt: skip


def stairs(slabs: list, n: int) -> list:
    """The stack redrawn as about ``n`` straight slabs, each its section half way along: a rod, a box or a coil in a few planes. The
    cuts fall on the measured planes, always where the section gains or loses an outline (a bore, a gap), so no hole is lost."""
    knots = sorted({float(sl[0]) for sl in slabs} | {float(sl[1]) for sl in slabs})
    keep = {knots[0], knots[-1]}
    for a, b in zip(slabs[:-1], slabs[1:], strict=True):
        if b[0] - a[1] > 1e-9 or len(a[2]) != len(b[2]):
            keep |= {float(a[1]), float(b[0])}
    spare = max(n + 1 - len(keep), 0)
    keep |= {knots[round(k)] for k in np.linspace(0, len(knots) - 1, spare + 2)[1:-1]}
    edges = sorted(keep)
    out = []
    for a, b in zip(edges[:-1], edges[1:], strict=True):
        mid = 0.5 * (a + b)
        at = next((sl for sl in slabs if sl[0] <= mid <= sl[1]), None)
        if at is None:
            continue
        f = (mid - at[0]) / max(at[1] - at[0], 1e-9)
        rings = []
        for o in at[2]:
            o = np.asarray(o, dtype=float)
            uv = (1.0 - f) * o[:, :2] + f * o[:, 2:]
            rings.append(np.concatenate([uv, uv], axis=1).tolist())
        out.append([float(a), float(b), rings])
    return out


def fit(solid: np.ndarray, axis: int, slabs: list, halved: bool, edge: tuple[int, float] | None = None) -> float:
    """How well a stack gives its shell back: the per-piece fill's own cut (through the middle, across the longest side), the
    mean of three cuts across each axis, and the ``edge`` cut if any, whichever is worst."""
    built = slab_parts.triangles(slab_parts.Shell.of({"axis": axis, "slabs": slabs}))
    if halved:
        built = np.concatenate([built, (built * em.MIRROR)[:, ::-1]])
    lo, hi = solid.reshape(-1, 3).min(axis=0), solid.reshape(-1, 3).max(axis=0)
    scores, piece = [], 1.0
    for a in range(3):
        u, v = PLANE_AXES[a]
        window = (lo[u] - 0.05, hi[u] + 0.05, lo[v] - 0.05, hi[v] + 0.05)
        pixel = max(min(window[1] - window[0], window[3] - window[2]) / 60.0, 0.003)
        for share in FIT_SHARES:
            plane = SectionPlane("fit", a, float(lo[a] + share * (hi[a] - lo[a])), window)
            scores.append(section_score(solid, built, plane, pixel).iou)
            if a == int(np.argmax(hi - lo)) and share == 0.5:
                piece = scores[-1]
    if edge is not None:
        a, share = edge
        u, v = PLANE_AXES[a]
        window = (lo[u] - 0.05, hi[u] + 0.05, lo[v] - 0.05, hi[v] + 0.05)
        pixel = max(min(window[1] - window[0], window[3] - window[2]) / 60.0, 0.003)
        piece = min(piece, section_score(solid, built, SectionPlane("edge", a, float(lo[a] + share * (hi[a] - lo[a])), window), pixel).iou)
    return min(piece, float(np.mean(scores)))


def cheapest(solid: np.ndarray, axis: int, slabs: list, halved: bool, bar: float, cap: int, edge: tuple[int, float] | None = None) -> tuple[list, float]:
    """The fewest-triangle stack within ``cap`` triangles that gives the shell back at ``bar`` or better (``fit``): the measured stack
    thinned, or redrawn in a few straight slabs; past the cap, up to ``STRETCH`` times it, where only that reaches the bar; else the
    best within ``MISS_SHARE`` of the cap."""
    size = np.sort(np.ptp(solid.reshape(-1, 3), axis=0))
    top = max(LEAN_SHARE * float(size[1]), LEAN_TOLS_M[0])
    whole = slab_parts.Shell.of({"axis": axis, "slabs": slabs})
    found = {"whole": slabs}
    for tol in (t for t in LEAN_TOLS_M if t <= top):
        found[f"lean {tol}"] = to_json(slab_parts.lean(whole, tol))
        for n in STAIRS:
            if n < len(slabs):
                found[f"stairs {n} {tol}"] = to_json(slab_parts.lean(slab_parts.Shell.of({"axis": axis, "slabs": stairs(slabs, n)}), tol))
    twice = 2 if halved else 1
    cost = {k: twice * len(slab_parts.triangles(slab_parts.Shell.of({"axis": axis, "slabs": v}))) for k, v in found.items() if v}
    order = sorted(cost, key=cost.get)
    best: tuple[float, list] = (-1.0, slabs)
    for key in (k for k in order if cost[k] <= STRETCH * cap):
        score = fit(solid, axis, found[key], halved, edge)
        if score >= bar:
            return found[key], score
        if cost[key] <= MISS_SHARE * cap and score > best[0] + 0.005:
            best = (score, found[key])
    return (best[1], best[0]) if best[0] >= 0.0 else (found[order[0]], fit(solid, axis, found[order[0]], halved, edge))


def is_hull(lo: np.ndarray, hi: np.ndarray) -> bool:
    return bool(np.all(hi - lo >= np.asarray(HULL_BOX)))


def reference() -> tuple[np.ndarray, np.ndarray]:
    """The reference in the ship's frame, symmetrised, and its shell labels."""
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    labels = refview.shells(ref)
    return symmetrised(ref, labels), labels


def main() -> int:
    ref, labels = reference()
    boxes = boxes_of(ref, labels)
    twin = pairs(boxes)
    shells, skipped = [], 0
    for i, (lo, hi) in sorted(boxes.items(), key=lambda kv: (round(float(kv[1][0][2]), 2), round(float(kv[1][0][1]), 2), float(kv[1][0][0]))):
        if float((hi - lo).max()) < MIN_PIECE_M:
            skipped += 1
            continue
        if is_hull(lo, hi):
            continue
        centre = 0.5 * (lo + hi)
        if i in twin:
            if centre[0] < 0.0:
                continue  # the starboard twin stands in for it
            side = "r"
        elif abs(centre[0]) < 1e-6:
            side = "c"
        else:
            side = "a"  # off the centre line with no twin: built where it sits
        name = next((n for n, c in NAMED.items() if np.all(np.abs(centre - np.asarray(c)) < NAMED_TOL_M)), "")
        halved = side == "c"
        frame = np.eye(3) if halved else em.own_frame(ref[labels == i])
        whole = ref[labels == i] @ frame.T
        first = em.measured(whole, halved)
        parts = [(whole, first)] if first[2] >= em.LIKENESS or halved else [(part, None) for part in em.manifold_parts(whole)]
        for part, reading in parts:
            plo, phi = part.reshape(-1, 3).min(axis=0), part.reshape(-1, 3).max(axis=0)
            if float((phi - plo).max()) < MIN_PIECE_M or float((phi - plo).min()) < em.MIN_THICK_M:
                continue  # a chip, or a loose flat face with no solid behind it
            axis, slabs, score = reading or em.measured(part)
            solid = em.closed(part)
            cap = max(min(len(part), SMALL_TRIS), int((NAMED_SPEND if name else SPEND) * len(part)))
            if name not in WHOLE:
                bar = BARS.get(name, NAMED_BAR if name else LIKENESS_BAR)
                slabs, score = cheapest(solid if score >= 0.0 else part, axis, slabs, halved, bar, cap, EDGE_CUTS.get(name))
            if score < LIKENESS_BAR:
                size = phi - plo
                print(f"  {'as a prism' if score < 0.0 else f'likeness {score:.2f}'}: shell at ({centre[0]:+.2f}, {centre[1]:+.2f}, {centre[2]:.2f}), "
                      f"{size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m")
            world = (part @ frame).reshape(-1, 3)
            entry = {"name": name, "side": side, "axis": axis, "box": [round(float(a), 3) for a in (*world.min(axis=0), *world.max(axis=0))]}
            if not np.allclose(frame, np.eye(3)):
                entry["frame"] = [[round(float(a), 7) for a in row] for row in frame]
            shells.append({**entry, "slabs": slabs})
    missing = set(NAMED) - {s["name"] for s in shells}
    if missing:
        raise SystemExit(f"no shell found for {sorted(missing)}")
    OUT.write_text(json.dumps({"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "min_piece_m": MIN_PIECE_M,
                               "shells": shells}, separators=(",", ":")) + "\n", encoding="utf-8")  # fmt: skip
    slabs = sum(len(s["slabs"]) for s in shells)
    corners = sum(len(o) for s in shells for _, _, outlines in s["slabs"] for o in outlines)
    print(f"{len(shells)} shells ({slabs} slabs, {corners} corners), {skipped} under {MIN_PIECE_M} m left out -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
