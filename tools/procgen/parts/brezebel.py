"""The Centauri Brezebel's measured parts (M10-T97; docs/assets-civilian.md, "Brezebel: the rebuild").

Every part but the lens hull is a shell measured off the reference's own (``tools/refview/centauri_brezebel_measure.py`` writes
``centauri_brezebel_data.json``): the fairings above and below each arm's root, the hooked fins at the arms' tips, the dorsal
fitting, the engine bay's machinery (the block, the main engine's drum and fan, mounts, tanks, pipes and coils, the twelve RCS
blocks), the rails and slats on the arms and the ports round the bow's rim. Each is a stack of slabs (``parts/slabs.py``), already
thinned by the measure script to the fewest triangles that give its shell back. Faces buried in the hull or in a bigger part are
marked hidden: the pieces keep them, so every shell stays closed for its sections and samples, and the game draws the mesh without
them (``drawn``). The burial volumes and masses keep the whole table.

Frame: the generator's (``parts/centauri.py``): x to starboard, y up from the reference's box centre, z aft from the nose. The
reference is not mirrored; the table is, each pair at the mean of the two (the measure script's ``symmetrised``).
"""

from __future__ import annotations

import json
import math
from collections.abc import Sequence
from functools import cache
from pathlib import Path

import numpy as np

from ..core import coplanar
from ..core.geometry import Mesh, box, lathe, rotation_x
from ..styles import Style
from . import Anchor, Collision, Part, brezebel_front, flat_fill, slabs
from .centauri import CENTRE, CENTRE_Y, RIGHT, LensSpec, Piece
from .ea_shuttle import HIDDEN, UNSEEN_TEXELS, charted, drawn, merged, soup
from .solids import Solid, box_solid, lathe_solid

DATA = Path(__file__).with_name("centauri_brezebel_data.json")
MIRROR = np.array([-1.0, 1.0, 1.0])
SEAM_M = 1e-6
HIDDEN_PUSH_M = 0.04  # a face this far out along its normal still inside the hull or a big part is buried
SEAMLESS = ("fin_top", "fin_bot", "fairing_top", "fairing_bot")  # broad faces whose slabs are made to meet (``_seamless``)
SEAM_SNAP_M = 0.06  # how far apart two slabs' outlines may be and still be made to meet
NEEDLE_M = 0.02  # an edge this short is a needle the thinning left, closed up (``welded``)
CORNER_SHARE = 0.9  # a face's corners are probed this far out from its middle (a buried face has its middle and two corners in)
HIDERS = ("fairing_top", "fairing_bot", "dorsal", "bay_block", "drum")  # the big parts that hide what stands in them
FIN_TOP_H = 12.53  # the upper fin's top above the centre plane
CAP_M = 0.65  # the fins' gold caps
LAMP_BOX_M = 0.45  # the light on an upper hook's tip: a fitting this small above the fin's cap
RCS_BLOCK_M = (1.29, 1.32, 1.91)  # an RCS block's sorted size
RCS_TOL_M = 0.08
RCS_PLATE_M = 1.0  # a block's nozzle plate: a small fitting on its outer face
RCS_PLATE_GAP_M = 0.2
GRILLE_FROM_X, GRILLE_TO_Z = 11.4, 23.1  # the grilles' vanes stand outboard of the one and ahead of the other
ARM_FROM_X = 10.0  # fittings outboard of this belong to the arm (its rails, the slats on the fairings' fronts)
BAY_END_Z = 32.0  # and aft of the bay, on the arm's fins
# Masses (kg), as T15 shared them out, now by part: the fittings share theirs by skin.
FAIRING_KG = 15_000.0
FIN_KG = 6_000.0
DORSAL_KG = 12_000.0
ENGINE_KG = 30_000.0
FITTINGS_KG = 68_000.0  # the bay's machinery, the rails and the rim's ports
# The dorsal fitting's windows and turret ring: five panes, each on the floor of its recess in the raked front, the ring on the flat top.
WINDOWS = 5
WINDOW_SIZE = (0.50, 1.13, 0.16)  # across and up the recess's floor, deep (half stands proud of the floor)
WINDOW_PITCH = brezebel_front.WINDOW_PITCH
WINDOW_Y = 0.5 * sum(brezebel_front.WINDOW_Y)
TURRET_AT = (0.0, 7.0)  # (x, z)
TURRET_RING = (1.2, 4.12, 4.3)  # radius, foot, top (the mount)
RAKE_PROBE_M = 0.4  # the face's rake is read this far above and below the row
FIN_RCS_AT = (12.1, 42.5)  # (h, z) of the cosmetic RCS port on each fin's outer face, by the hook's tip
FINGER_H = 10.6  # where a fin's blade hit box gives way to its hook's
_Z_TO_Y = rotation_x(-0.5 * math.pi)


@cache
def measured() -> dict:
    """The measured shells (``tools/refview/centauri_brezebel_measure.py``)."""
    return json.loads(DATA.read_text(encoding="utf-8"))


@cache
def shells() -> tuple[tuple[dict, slabs.Shell], ...]:
    """Every measured shell with its entry: ``side`` ``c`` (astride the centre plane, its starboard half measured) or ``r`` (one of
    a mirrored pair, the port one built by the pipeline)."""
    return tuple((entry, _seamless(slabs.Shell.of(entry)) if entry["name"] in SEAMLESS else slabs.Shell.of(entry)) for entry in measured()["shells"])


def _seamless(shell: slabs.Shell) -> slabs.Shell:
    """The shell with each slab meeting the next where their outlines differ by little: the thinned stack's millimetre ledges
    between slabs would catch the light as streaks across a broad face (the fins, the fairings)."""
    out = list(shell.slabs)
    for k in range(len(out) - 1):
        a, b = out[k], out[k + 1]
        if abs(b.t0 - a.t1) > slabs.EPS or len(a.outlines) != len(b.outlines):
            continue
        ends, starts = list(a.outlines), list(b.outlines)
        for j, (x, y) in enumerate(zip(ends, starts, strict=True)):
            if len(x) != len(y):
                continue
            turns = [np.roll(y, -r, axis=0) for r in range(len(y))]  # the same ring, started at each corner
            gaps = [float(np.abs(t[:, :2] - x[:, 2:]).max()) for t in turns]
            r = int(np.argmin(gaps))
            if gaps[r] > SEAM_SNAP_M:
                continue
            x, y = x.copy(), turns[r].copy()
            x[:, 2:] = y[:, :2] = 0.5 * (x[:, 2:] + y[:, :2])
            ends[j], starts[j] = x, y
        out[k], out[k + 1] = slabs.Slab(a.t0, a.t1, tuple(ends)), slabs.Slab(b.t0, b.t1, tuple(starts))
    return slabs.Shell(shell.axis, tuple(out), shell.frame)


def named(name: str) -> tuple[dict, slabs.Shell]:
    return next((e, s) for e, s in shells() if e["name"] == name)


def box_of(entry: dict) -> tuple[np.ndarray, np.ndarray]:
    return np.array(entry["box"][:3]), np.array(entry["box"][3:])


def is_rcs_block(entry: dict) -> bool:
    lo, hi = box_of(entry)
    return bool(np.all(np.abs(np.sort(hi - lo) - np.array(RCS_BLOCK_M)) < RCS_TOL_M))


def region(entry: dict) -> str:
    """Where a shell goes: a named part, or the fittings of the arm, the bay or the bow's rim."""
    if entry["name"].startswith("fin_"):
        return entry["name"]
    if entry["name"].startswith("fairing"):
        return "fairing"
    if entry["name"] in ("dorsal",):
        return "dorsal"
    if entry["name"] in ("drum", "nozzle"):
        return "engine"
    lo, hi = box_of(entry)
    c = 0.5 * (lo + hi)
    if c[1] - CENTRE_Y > FIN_TOP_H - CAP_M and float((hi - lo).max()) < LAMP_BOX_M:
        return "fin_top"  # the light on the hook's tip
    if c[2] < LensSpec().rear_z - 0.5:
        return "rim"
    if c[0] > ARM_FROM_X or c[2] > BAY_END_Z:
        return "arm"
    return "bay"


def roles(entry: dict, tris: np.ndarray) -> list[str]:
    """Each face's paint: violet plating on the big parts with gold caps on the fins, dark machinery, grey RCS blocks, the main
    engine's fan glowing."""
    part = region(entry)
    if part.startswith("fin_"):
        lo, hi = box_of(entry)
        if float((hi - lo).max()) < LAMP_BOX_M:
            return ["stripe"] * len(tris)
        h = np.abs(tris[:, :, 1].mean(axis=1) - CENTRE_Y)
        return ["stripe" if x > FIN_TOP_H - CAP_M else "hull" for x in h]
    if part in ("fairing", "dorsal"):
        return ["hull"] * len(tris)
    if entry["name"] == "nozzle":
        return ["nozzle_throat"] * len(tris)
    if is_rcs_block(entry):
        return ["rcs"] * len(tris)
    return ["hull_dark"] * len(tris)


@cache
def redrawn() -> dict[tuple[float, ...], tuple[str, int]]:
    """The shells drawn from their own corners (``parts/brezebel_front.py``) instead of their slabs, by their boxes: the dorsal
    fitting, the bow's round ports, and each grille's vanes counted from inboard."""
    out, vanes = {}, {True: [], False: []}
    for entry, _ in shells():
        lo, hi = box_of(entry)
        if entry["name"] == "dorsal":
            out[tuple(entry["box"])] = ("dorsal", 0)
        elif region(entry) == "rim" and hi[1] < CENTRE_Y:
            out[tuple(entry["box"])] = ("port", 0)
        elif not entry["name"] and lo[0] > GRILLE_FROM_X and hi[2] < GRILLE_TO_Z:
            vanes[bool(lo[1] > CENTRE_Y)].append(tuple(entry["box"]))
    for upper, boxes in vanes.items():
        for k, box_ in enumerate(sorted(boxes, key=lambda b: b[0] + b[3])):
            out[box_] = ("vane_top" if upper else "vane_bot", k)
    return out


def skin(entry: dict, shell: slabs.Shell) -> np.ndarray:
    """A shell's triangles, each flat side in the fewest triangles and its needle edges closed up; one astride the centre plane
    as its two mirrored halves, without the wall between them."""
    kind, index = redrawn().get(tuple(entry["box"]), ("", 0))
    if kind == "dorsal":
        half = brezebel_front.dorsal()
        return np.concatenate([half, (half * MIRROR)[:, ::-1]])
    if kind == "port":
        lo, hi = box_of(entry)
        return brezebel_front.port(0.5 * (lo + hi) * (0.0 if entry["side"] == "c" else 1.0, 1.0, 1.0))
    if kind:
        return brezebel_front.vane(index, kind == "vane_top")
    tris = slabs.flat_sides(slabs.triangles(shell))
    tris = welded(flat_fill.redraw(tris, slabs.facet_charts(tris)[0]))
    if entry["side"] != "c":
        return tris
    tris = tris[(np.abs(tris[:, :, 0]).max(axis=1) > SEAM_M) & (np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1) > 1e-9)]
    return np.concatenate([tris, (tris * MIRROR)[:, ::-1]])


def welded(tris: np.ndarray) -> np.ndarray:
    """A skin without the needle faces thinning leaves: each edge under ``NEEDLE_M`` closed up into one corner, the one nearer
    the centre plane so mirrored halves still meet, and the faces left flat dropped (the Skylark's rebuild does the same)."""
    corners, index = np.unique(np.round(tris.reshape(-1, 3), 7), axis=0, return_inverse=True)
    index = index.reshape(-1, 3)
    root = np.arange(len(corners))
    rank = np.lexsort((corners[:, 2], corners[:, 1], np.abs(corners[:, 0])))
    order = np.empty_like(rank)
    order[rank] = np.arange(len(rank))

    def find(k: int) -> int:
        while root[k] != k:
            k = root[k]
        return k

    for f, i in np.argwhere(np.linalg.norm(np.roll(tris, -1, axis=1) - tris, axis=2) < NEEDLE_M):
        a, b = find(index[f, i]), find(index[f, (i + 1) % 3])
        if a != b and float(np.linalg.norm(corners[a] - corners[b])) < NEEDLE_M:
            keep, drop = (a, b) if order[a] < order[b] else (b, a)
            root[drop] = keep
    out = corners[np.array([find(k) for k in range(len(corners))])[index]]
    return out[np.linalg.norm(np.cross(out[:, 1] - out[:, 0], out[:, 2] - out[:, 0]), axis=1) > 1e-10]


def solid_of(entry: dict, shell: slabs.Shell) -> Solid:
    """A shell's burial volume; one measured on its starboard half stands for both."""
    if entry["name"] == "dorsal":
        return brezebel_front.dorsal_solid()
    lo, hi = box_of(entry)
    if entry["side"] == "c":
        lo = np.array([-hi[0], lo[1], lo[2]])
        return Solid(lambda p, m: slabs.contains(shell, p * np.where(p[:, :1] < 0.0, MIRROR, 1.0), m), (lo, hi))
    return Solid(lambda p, m: slabs.contains(shell, p, m), (lo, hi))


@cache
def hiders() -> tuple[tuple[str, Solid], ...]:
    """The volumes a face buried in is left out: the lens hull's bow and arms, and the big measured parts."""
    lens = LensSpec()
    arm = lens.arm_solid()
    lo, hi = arm.bounds()
    port = Solid(lambda p, m: arm.contains(p * MIRROR, m), (np.array([-hi[0], lo[1], lo[2]]), np.array([-lo[0], hi[1], hi[2]])))
    return (("bow", lens.bow_solid()), ("arm_r", arm), ("arm_l", port), *((n, solid_of(*named(n))) for n in HIDERS))


def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def buried(entry: dict, tris: np.ndarray) -> np.ndarray:
    """The faces of a shell lying inside the hull or a big part: never seen, so not drawn. A face reaching out of it (a
    fitting sunk part way into the arm) stays drawn. The redrawn fittings' faces are large and stand half in the hull: one of
    theirs is left out only when all of it lies inside."""
    mid = tris.mean(axis=1)
    near = mid[:, None, :] + CORNER_SHARE * (tris - mid[:, None, :])
    probe = np.concatenate([mid[:, None, :], near], axis=1) + HIDDEN_PUSH_M * _normals(tris)[:, None, :]
    inside = np.zeros(probe.shape[:2], dtype=bool)
    whole = tuple(entry["box"]) in redrawn()
    for name, solid in hiders():
        if name != entry["name"] or whole:
            inside |= solid.contains(probe.reshape(-1, 3), 0.0).reshape(inside.shape)
    return inside[:, 0] & (inside[:, 1:].sum(axis=1) >= (3 if whole else 2))


def hit(tris: np.ndarray, origin: Sequence[float], way: Sequence[float]) -> np.ndarray | None:
    """Where a ray first meets a skin (Moller-Trumbore), or None."""
    o, d = np.asarray(origin, dtype=float), np.asarray(way, dtype=float)
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    p = np.cross(d, e2)
    det = np.einsum("ij,ij->i", e1, p)
    ok = np.abs(det) > 1e-12
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    s = o - a
    u = np.einsum("ij,ij->i", s, p) * inv
    q = np.cross(s, e1)
    v = (q @ d) * inv
    t = np.einsum("ij,ij->i", e2, q) * inv
    hit = ok & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 0.0)
    return o + float(t[hit].min()) * d if hit.any() else None


def on_skin(name: str, origin: Sequence[float], way: Sequence[float]) -> np.ndarray:
    """The point where a ray meets a named part's skin."""
    point = hit(skin(*named(name)), origin, way)
    if point is None:
        raise ValueError(f"the ray from {origin} misses {name}")
    return point


def dorsal_face() -> tuple[np.ndarray, np.ndarray]:
    """The middle of the window row on the floor of the dorsal fitting's recesses, and the way it looks (forward and up)."""
    below, at, above = (on_skin("dorsal", (0.0, y, -1.0), (0.0, 0.0, 1.0)) for y in (WINDOW_Y - RAKE_PROBE_M, WINDOW_Y, WINDOW_Y + RAKE_PROBE_M))
    up = (above - below) / np.linalg.norm(above - below)
    return at, np.array([0.0, up[2], -up[1]])


def rcs_blocks() -> list[tuple[np.ndarray, np.ndarray]]:
    """The right side's RCS blocks (box corners), the upper three then the lower three, fore to aft."""
    found = [box_of(e) for e, _ in shells() if e["side"] == "r" and is_rcs_block(e)]
    return sorted(found, key=lambda b: (-(b[0][1] + b[1][1]), b[0][2]))


def rcs_nozzles() -> list[tuple[np.ndarray, np.ndarray]]:
    """Where each right-side RCS block fires (in ``rcs_blocks`` order): the middle of its nozzle plate's outer face, and outward."""
    boxes = [box_of(e) for e, _ in shells() if e["side"] == "r"]
    plates = [(a, b) for a, b in boxes if float((b - a).max()) < RCS_PLATE_M]
    found = []
    for lo, hi in rcs_blocks():
        up = 0.5 * (lo[1] + hi[1]) > CENTRE_Y
        face = hi[1] if up else lo[1]
        on = [(a, b) for a, b in plates if np.all(a[[0, 2]] >= lo[[0, 2]] - 0.01) and np.all(b[[0, 2]] <= hi[[0, 2]] + 0.01)
              and a[1] < face + RCS_PLATE_GAP_M and b[1] > face - RCS_PLATE_GAP_M]  # fmt: skip
        assert len(on) == 1, (lo, hi, len(on))
        a, b = on[0]
        found.append((np.array([0.5 * (a[0] + b[0]), b[1] if up else a[1], 0.5 * (a[2] + b[2])]), np.array([0.0, 1.0 if up else -1.0, 0.0])))
    return found


def _boxes(tris: np.ndarray, name: str) -> list[Collision]:
    """Hit boxes round fittings: one per fitting, neighbours made one where the box round both holds little else."""
    parts = [(t.reshape(-1, 3).min(axis=0), t.reshape(-1, 3).max(axis=0)) for t in tris]
    return [Collision("box", 0.5 * (lo + hi), size=np.maximum(hi - lo, 0.05), name=f"{name}{k}") for k, (lo, hi) in enumerate(merged(parts))]


def _union(solids: Sequence[Solid]) -> Solid:
    lo = np.min([s.bounds()[0] for s in solids], axis=0)
    hi = np.max([s.bounds()[1] for s in solids], axis=0)
    return Solid(lambda p, m: np.any([s.contains(p, m) for s in solids], axis=0), (lo, hi))


def _area(tris: np.ndarray) -> float:
    return float(0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1).sum())


def _charted(tris: np.ndarray, unseen: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A shell's atlas charts; one wholly buried takes a sliver of the atlas (it is never drawn)."""
    if unseen.all():
        chart, uv = slabs.flat_chart(tris)
        return chart, UNSEEN_TEXELS * uv
    return charted(tris, unseen)


def _fin_boxes(tris: np.ndarray, upper: bool) -> list[Collision]:
    """A fin's hit boxes along its lean: the blade and the hook."""
    pts = tris.reshape(-1, 3)
    h = np.abs(pts[:, 1] - CENTRE_Y)
    root, top = pts[h < 3.0], pts[h > 9.0]
    lean = math.atan2(float(top[:, 0].mean() - root[:, 0].mean()), float(np.abs(top[:, 1] - CENTRE_Y).mean() - np.abs(root[:, 1] - CENTRE_Y).mean()))
    lean = lean if upper else -lean
    c, s = math.cos(lean), math.sin(lean)
    basis = np.array([[c, s, 0.0], [-s, c, 0.0], [0.0, 0.0, 1.0]])  # columns: outward, up the lean, aft
    out = []
    for name, keep in (("blade", h <= FINGER_H), ("hook", h >= FINGER_H - 0.3)):
        local = pts[keep] @ basis
        lo, hi = local.min(axis=0), local.max(axis=0)
        out.append(Collision("box", basis @ (0.5 * (lo + hi)), basis=basis, size=hi - lo, name=name))
    return out


def fittings(style: Style) -> list[Piece]:
    """Every measured part as the generator's pieces: the fins, the fairing, the dorsal fitting with its windows and turret ring,
    the main engine, and the fittings of the bay, the arm and the bow's rim."""
    by_region: dict[tuple[str, str], list[tuple[dict, slabs.Shell]]] = {}
    for entry, shell in shells():
        by_region.setdefault((region(entry), entry["side"]), []).append((entry, shell))
    area = {key: sum(_area(skin(e, s)) for e, s in members) for key, members in by_region.items()}
    fitting_area = sum(a * (2.0 if side == "r" else 1.0) for (r, side), a in area.items() if r in ("bay", "arm", "rim")) or 1.0

    def mesh_of(members: list[tuple[dict, slabs.Shell]], around: Sequence[np.ndarray] = ()) -> tuple[Mesh, np.ndarray]:
        batches, tris = [], []
        for entry, shell in members:
            t = skin(entry, shell)
            hidden = buried(entry, t)
            batches.append((t, [HIDDEN + r if h else r for r, h in zip(roles(entry, t), hidden, strict=True)], hidden))
        seen = [t[~h] for t, _, h in batches]
        apart = coplanar.separate_pieces([*seen, *around])[: len(seen)]
        if any(not np.array_equal(a, b) for a, b in zip(apart, seen, strict=True)):
            # The reference lays some fittings face to face (the bay's stacked panels): set one back so they never z-fight.
            # The centre pieces (``around``) stay put, so the hull stays mirror symmetric.
            moved = coplanar.separate_pieces([*(t for t, _, _ in batches), *around])[: len(batches)]
            batches = [(m, kinds, h) for m, (_, kinds, h) in zip(moved, batches, strict=True)]
        tris = [t[~h] for t, _, h in batches]
        return soup(style, batches, _charted), [t for t in tris if len(t)]

    pieces, centre = [], []
    for (part, side), members in sorted(by_region.items(), key=lambda kv: (kv[0][1] != "c", kv[0])):
        mesh, tris = mesh_of(members, centre if side == "r" else ())
        if side == "c":
            centre += tris
        if not tris:
            continue  # wholly buried: never seen, and inside what hides it
        solid = _union([solid_of(e, s) for e, s in members])
        whole = np.concatenate(tris)
        name = {"fairing": "fairing", "arm": "rail"}.get(part, part) + ("_r" if side == "r" else "")
        anchors = {}
        if part.startswith("fin_"):
            upper = part == "fin_top"
            collision = _fin_boxes(whole, upper)
            h, z = FIN_RCS_AT
            y = CENTRE_Y + (h if upper else -h)
            anchors["rcs"] = Anchor(on_skin(part, (20.0, y, z), (-1.0, 0.0, 0.0)), (1.0, 0.0, 0.0))
            mass = FIN_KG
        elif part == "fairing":
            collision = [Collision("box", 0.5 * (lo + hi), size=hi - lo, name=half)
                         for half, keep in (("top", whole[:, :, 1].mean(axis=1) > CENTRE_Y), ("bot", whole[:, :, 1].mean(axis=1) <= CENTRE_Y))
                         for lo, hi in [(whole[keep].reshape(-1, 3).min(axis=0), whole[keep].reshape(-1, 3).max(axis=0))]]  # fmt: skip
            mass = FAIRING_KG
        elif part == "dorsal":
            collision = _boxes(whole[None], "body")
            mass = DORSAL_KG
        elif part == "engine":
            collision = _boxes(whole[None], "drum")
            mass = ENGINE_KG
        else:
            collision = _boxes([t for t in tris], "box")
            mass = FITTINGS_KG * area[(part, side)] / fitting_area  # a right piece's twin weighs the same
        group = {"fin_top": "arm_r", "fin_bot": "arm_r", "fairing": "arm_r", "arm": "arm_r"}.get(part, "bow")
        piece_side = RIGHT if side == "r" else CENTRE
        if part == "dorsal":
            pieces += _dorsal(mesh, solid, collision, style)
            continue
        pieces.append(Piece(Part(name, mesh, anchors=anchors, collision=collision, mass_kg=mass, group=group), solid, piece_side))
    return pieces


def _dorsal(body: Mesh, body_solid: Solid, collision: list[Collision], style: Style) -> list[Piece]:
    """The fitting with its turret ring, and its five windows. Anchors: ``turret`` (the ring's top, up), ``windows`` (the row's
    middle on the face, forward)."""
    dark, glass = style.material("hull_dark"), style.material("window")
    face, out = dorsal_face()
    up = np.cross(out, [1.0, 0.0, 0.0])
    basis = np.column_stack([[1.0, 0.0, 0.0], up, -out])
    windows, window_solids = [], []
    for k in range(WINDOWS):
        c = face + np.array([(k - 0.5 * (WINDOWS - 1)) * WINDOW_PITCH, 0.0, 0.0])
        windows.append(box(WINDOW_SIZE, glass).transformed(basis, c))
        window_solids.append(box_solid(WINDOW_SIZE).transformed(basis, c))
    r, foot, top = TURRET_RING
    tx, tz = TURRET_AT
    ring = lathe([(0.0, 0.0), (0.0, r), (top - foot, r), (top - foot, 0.0)], 32, dark, creases={1, 2}).transformed(_Z_TO_Y, (tx, foot, tz))
    ring_solid = lathe_solid([(0.0, r), (top - foot, r)]).transformed(_Z_TO_Y, (tx, foot, tz))
    fitting = Part("dorsal", Mesh.concatenate([body, ring]), anchors={"turret": Anchor((tx, top, tz), (0.0, 1.0, 0.0)), "windows": Anchor(face, -out)},
                   collision=collision, mass_kg=DORSAL_KG, group="bow")  # fmt: skip
    glass_part = Part("windows", Mesh.concatenate(windows), group="bow")
    return [Piece(fitting, _union([body_solid, ring_solid]), CENTRE), Piece(glass_part, _union(window_solids), CENTRE)]


__all__ = ["DATA", "dorsal_face", "drawn", "fittings", "hit", "measured", "named", "on_skin", "rcs_blocks", "rcs_nozzles", "shells"]
