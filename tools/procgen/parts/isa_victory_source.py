"""The Victory class's source model, the faces its hull draws (``parts/isa_victory_hull.py`` builds the hull).

The model is Badhaircut55's Thingiverse print model of the destroyer (docs/third-party.md, "Reference-derived data"), committed as
downloaded in ``assets/source/isa_victory/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``),
the asset cannot be built.

It is about a thousand shells pushed into one another, more than half of their faces shut inside the hull, and it is drawn as it is but for this:

* each shell is thinned on its own (:data:`KEEP`), whole, so that no join between two shells opens; then the faces no view from outside
  meets, nor one from the deck and the hall of its hangar, are left out (``parts/isa_victory_data/faces.json``);
* the windows, pockets 0.2 m deep in the model's skin, are closed, and a pane to be lit is given for each in its place and size;
* the large tube over the dorsal guns, 1.8 m to starboard in the model, stands on the middle line.
"""

from __future__ import annotations

import base64
import functools
import json
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from ..core.decimate import decimate
from .centauri_primus_source import missing as _missing

FOLDER = REPO_ROOT / "assets" / "source" / "isa_victory"
MODEL_FILE = FOLDER / "ISA_Victory_destroyer.stl"
DATA = Path(__file__).with_name("isa_victory_data")
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft
LENGTH_M = 2990.0
WELD_M = 2e-3
WORKERS = 4
ROUND = 1.12  # a pocket whose floor is no longer than this times its width is round: a gun's bore, not a window
PANE_SIDE_M = (1.5, 13.0)  # a window's short side is no less than this and its long one no more; other pockets are grooves
# The shells moved: a box they lie in, and how far. A tube off the ship's middle line, and a fitting whose underside lies in the disc's.
MOVED = (((-30.0, -193.0, 1390.0), (30.0, -160.0, 1640.0), (-1.8, 0.0, 0.0)), ((22.0, -49.0, 1859.0), (29.0, -46.0, 1865.5), (0.0, -0.5, 0.0)))

# The share of a part's faces that is kept, and the least a shell comes down to. A part not named keeps all of them.
KEEP = {
    "pod_shell": 0.32, "pod_core": 0.3, "neck": 0.16, "neck_rail": 0.06, "band": 0.16, "blade": 0.16, "housing": 0.22, "hull": 0.2, "body": 0.2, "trough": 0.3, "rod": 0.12, "plate": 0.075,
    "bridge": 0.2, "wing": 0.6, "dome": 0.35, "pod_outer": 0.5, "pod_inner": 0.6, "pod_fin": 0.22, "belly": 0.35, "tube": 0.35, "barrel": 0.3, "stern_plate": 0.45, "small": 0.24,
    "tip_part": 0.28, "door": 0.3, "door_frame": 0.6,
}  # fmt: skip
CREASE_DEG = {"wing": 24.0, "pod_outer": 26.0, "pod_inner": 26.0, "plate": 30.0}  # faces that meet at more than this shade apart
ROUND_CREASE_DEG = 35.0
MOST, MOST_PER_M = 40.0, 5.0  # no shell keeps more faces than these with its box's diagonal, but for a part that is all one shell
LARGE_M = 400.0
UNCAPPED = ("stern_plate",)  # parts small for their detail: the plate with the rear guns' round muzzles
SCRAP = 8  # faces
STUCK = 1.5  # a shell that stays this far over its budget has its seams halved
LEAST_THINNED = 30  # a shell of fewer faces is drawn as it is
CELL_M, SAMPLE_M = 3.0, 2.0  # a thinned face is in sight when a seen face of its shell passes through one of its cells of space


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(MODEL_FILE)


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, as downloaded, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    tris, _ = refview.read_stl(MODEL_FILE)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    _, faces = stl_clean.welded(tris, WELD_M)
    return tris, np.unique(stl_clean.shell_labels(faces, int(faces.max()) + 1), return_inverse=True)[1]


def boxes(tris: np.ndarray, label: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The low and high corner of every shell."""
    count = int(label.max()) + 1
    lo, hi = np.full((count, 3), np.inf), np.full((count, 3), -np.inf)
    np.minimum.at(lo, label, tris.min(axis=1))
    np.maximum.at(hi, label, tris.max(axis=1))
    return lo, hi


def name_of(lo: np.ndarray, hi: np.ndarray) -> str:
    """A shell's part, from its box."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    wide, tall, long = hi - lo
    near = 0.0 if x0 * x1 < 0.0 else min(abs(x0), abs(x1))
    far = max(abs(x0), abs(x1))
    middle = 0.5 * (y0 + y1)
    tip = (y0 > 540.0 and z0 > 1600.0) or (far > 600.0 and y1 < -560.0)
    rules = (
        ("door", 1393.0 < z0 and z1 < 1394.6 and y1 < -272.0 and wide > 50.0),
        ("door_frame", 1392.0 < z0 and z1 < 1396.0 and wide > 60.0),
        ("wing", tall > 300.0 and long > 600.0),
        ("pod_fin", tip and tall > 80.0 and wide < 80.0 and long > 400.0 and near > 60.0 and y0 > 0.0),
        ("pod_inner", tip and long > 600.0 and wide < 130.0),
        ("pod_outer", tip and long > 500.0),
        ("tip_part", tip),
        ("dome", long > 200.0 and z0 > 1950.0 and z0 < 2110.0 and (near > 450.0 or (y0 > 50.0 and wide < 60.0))),
        ("pod_shell", z1 < 730.0 and long > 600.0),
        ("neck", 1600.0 < long < 1750.0 and y1 < -200.0),
        ("blade", 1100.0 < long < 1250.0),
        ("hull", long > 1250.0),
        ("body", long > 1000.0),
        ("housing", long > 440.0 and y1 > -190.0 and z1 < 1900.0),
        ("belly", long > 600.0),
        ("body_low", long > 700.0),
        ("barrel", 60.0 < long < 160.0 and wide < 20.0 and tall < 25.0 and z1 < 1700.0),
        ("tube", 200.0 < long < 420.0 and wide < 50.0 and (z1 < 610.0 or 1390.0 < z0 < 1410.0)),
        ("pod_core", z1 < 720.0),
        ("neck_rail", long > 400.0 and y1 < -250.0 and z1 < 1500.0),
        ("band", long < 4.0 and wide > 90.0 and z1 < 1500.0),
        ("rod", long > 200.0 and z0 > 2600.0 and wide < 7.0),
        ("trough", z0 > 2600.0 and y1 < -260.0 and long > 300.0),
        ("plate", long < 16.0 and wide > 90.0 and z0 > 2030.0 and z1 < 2570.0),
        ("stern_plate", 2570.0 < z0 and z1 < 2650.0 and wide > 100.0),
        ("bridge", z1 < 2080.0 and z0 > 1830.0 and y1 > -72.0 and middle > -80.0),
    )
    return next((name for name, fits in rules if fits), "small")


def pack(flags: np.ndarray) -> str:
    """Yes or no for each triangle as text."""
    return base64.b64encode(zlib.compress(np.packbits(flags).tobytes(), 9)).decode("ascii")


@functools.lru_cache(maxsize=1)
def flags() -> dict[str, np.ndarray]:
    """What the measure script found of each triangle: whether a view from outside meets its ``front`` or its ``back``, whether it is a
    window's ``floor`` and whether it is a window's ``wall``."""
    data = json.loads((DATA / "faces.json").read_text(encoding="utf-8"))
    return {k: np.unpackbits(np.frombuffer(zlib.decompress(base64.b64decode(data[k])), dtype=np.uint8))[: data["triangles"]].astype(bool) for k in ("front", "back", "floor", "wall")}


def tidy(tris: np.ndarray) -> np.ndarray:
    """The faces with corners that lie together made one, those without area and all but one of any given twice left out."""
    vertices, faces = stl_clean.welded(tris, WELD_M)
    faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]
    low = faces.argmin(axis=1)
    turned = np.stack([faces[np.arange(len(faces)), (low + k) % 3] for k in range(3)], axis=1)
    _, first = np.unique(turned, axis=0, return_index=True)
    return vertices[faces[np.sort(first)]]


def _halved_seams(vertices: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """The faces with every second corner of the seams where three sheets meet drawn into its neighbor: the round holes in the frames, whose
    inner tubes hang in the sheet, come down from twelve corners to six. ``decimate`` leaves such seams as they are."""
    ends = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    edges, uses = np.unique(ends, axis=0, return_counts=True)
    taken, into = np.zeros(len(vertices), dtype=bool), np.arange(len(vertices))
    for a, b in edges[uses > 2]:
        if not taken[a] and not taken[b]:
            taken[[a, b]] = True
            into[b] = a
    faces = into[faces]
    return faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]


def thinned(tris: np.ndarray, share: float, capped: bool = True) -> np.ndarray:
    """A shell thinned to a share of its faces; its open edges stay as they are."""
    if len(tris) <= LEAST_THINNED or share >= 1.0:
        return tris
    vertices, faces = stl_clean.welded(tris, WELD_M)
    size = float(np.linalg.norm(np.ptp(vertices, axis=0)))
    most = MOST + MOST_PER_M * size if capped and size < LARGE_M else np.inf
    want = max(LEAST_THINNED // 2, round(min(share * len(faces), most)))
    v, f = decimate(vertices, faces, want)
    if len(f) > STUCK * want:
        v, f = decimate(vertices, _halved_seams(vertices, faces), want)
    return v[f]


def _samples(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Points all over the faces, no farther apart than :data:`SAMPLE_M`, and the face each lies on."""
    side = np.sqrt(((tris - np.roll(tris, 1, axis=1)) ** 2).sum(axis=2)).max(axis=1)
    steps = np.maximum(1, np.ceil(side / SAMPLE_M)).astype(int)
    points, owner = [], []
    for n in np.unique(steps):
        mine = np.flatnonzero(steps == n)
        i, j = np.meshgrid(np.arange(n), np.arange(n))
        inside = i + j < n
        a, b = (i[inside] + 1.0 / 3.0) / n, (j[inside] + 1.0 / 3.0) / n
        for some in np.array_split(mine, len(mine) * len(a) // 3_000_000 + 1):
            t = tris[some]
            points.append((t[:, None, 0] * (1.0 - a - b)[:, None] + t[:, None, 1] * a[:, None] + t[:, None, 2] * b[:, None]).reshape(-1, 3))
            owner.append(np.repeat(some, len(a)))
    return np.concatenate(points), np.concatenate(owner)


def _cells(points: np.ndarray) -> np.ndarray:
    at = np.floor(points / CELL_M).astype(np.int64) + 1024
    return (at[:, 0] * 4096 + at[:, 1]) * 4096 + at[:, 2]


def in_sight(tris: np.ndarray, seen: np.ndarray) -> np.ndarray:
    """Which of a thinned shell's faces run where ``seen`` faces of the shell as downloaded do."""
    if not len(seen) or not len(tris):
        return np.zeros(len(tris), dtype=bool)
    open_ = np.unique(_cells(_samples(seen)[0]))
    points, owner = _samples(tris)
    out = np.zeros(len(tris), dtype=bool)
    out[owner[np.isin(_cells(points), open_)]] = True
    return out


def _loose(faces: np.ndarray) -> np.ndarray:
    """A number per face, the same for faces that hang together."""
    _, joined = np.unique(faces, return_inverse=True)
    joined = joined.reshape(faces.shape)
    return np.unique(stl_clean.shell_labels(joined, int(joined.max()) + 1), return_inverse=True)[1]


def _pane(corners: np.ndarray, out: np.ndarray) -> np.ndarray | None:
    """The rectangle, (4, 3), round a window's floor, its long sides as the floor's lie; None where the floor is a groove."""
    side = np.cross([0.0, 1.0, 0.0] if abs(out[1]) < 0.9 else [0.0, 0.0, 1.0], out)
    side /= np.linalg.norm(side)
    up = np.cross(out, side)
    flat = np.stack([corners @ side, corners @ up], axis=1)
    turns = np.radians(np.arange(0.0, 90.0, 1.0))
    ways = np.stack([np.cos(turns), np.sin(turns)], axis=1)
    spans = [(np.ptp(flat @ w), np.ptp(flat @ np.array([-w[1], w[0]]))) for w in ways]
    w = ways[int(np.argmin([a * b for a, b in spans]))]
    s, t = flat @ w, flat @ np.array([-w[1], w[0]])
    if min(np.ptp(s), np.ptp(t)) < PANE_SIDE_M[0] or max(np.ptp(s), np.ptp(t)) > PANE_SIDE_M[1]:
        return None
    along, across = w[0] * side + w[1] * up, -w[1] * side + w[0] * up
    level = float((corners @ out).max()) * out
    return np.array([level + a * along + b * across for a, b in ((s.min(), t.min()), (s.max(), t.min()), (s.max(), t.max()), (s.min(), t.max()))])


def _is_round(pane: np.ndarray) -> bool:
    """Whether a pocket's floor is as long as it is wide."""
    sides = np.linalg.norm(pane[1:3] - pane[0:2], axis=1)
    return bool(sides.max() < ROUND * sides.min())


def flattened(tris: np.ndarray, floor: np.ndarray, wall: np.ndarray) -> tuple[np.ndarray, list[tuple[np.ndarray, np.ndarray]]]:
    """A shell with every window's floor lifted to the rim of its pocket, so that its skin runs on over it, and each window's pane: the
    rectangle round its floor, at the rim, and the way it looks."""
    if not floor.any():
        return tris, []
    vertices, faces = stl_clean.welded(tris, WELD_M)
    mine = np.flatnonzero(floor | wall)
    group = _loose(faces[mine])
    panes = []
    for g in range(int(group.max()) + 1):
        some = mine[group == g]
        low = np.unique(faces[some[floor[some]]])
        if not len(low):
            continue
        rim = np.setdiff1d(np.unique(faces[some]), low)
        t = tris[some[floor[some]]]
        out = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]).sum(axis=0)
        out /= np.linalg.norm(out)
        pane = _pane(vertices[low], out)
        if not len(rim) or (pane is not None and _is_round(pane)):
            continue
        height = vertices[rim] @ out
        rim = rim[height > (vertices[low] @ out).max() + 1e-3] if (height > (vertices[low] @ out).max() + 1e-3).any() else rim
        level = vertices[rim] - np.outer(vertices[rim] @ out, out)
        flat = vertices[low] - np.outer(vertices[low] @ out, out)
        vertices[low] = vertices[rim[((flat[:, None] - level[None]) ** 2).sum(axis=2).argmin(axis=1)]]
        pane = _pane(vertices[low], out)
        if pane is not None:
            panes.append((pane, out))
    return vertices[faces], panes


def _without_scraps(tris: np.ndarray) -> np.ndarray:
    """A big shell's faces without the few that hang apart from the rest: what is left of it inside its neighbors."""
    if len(tris) < 20 * SCRAP:
        return tris
    group = _loose(stl_clean.welded(tris, WELD_M)[1])
    return tris[np.bincount(group)[group] > SCRAP]


def _drawn_shell(job: tuple) -> tuple[np.ndarray, list[tuple[np.ndarray, np.ndarray]]]:
    """One shell as drawn, (n, 3, 6), and its windows' panes."""
    tris, floor, wall, front, share, capped, crease = job
    flat, panes = flattened(tris, floor, wall)
    skin = thinned(tidy(flat), share, capped)
    skin = _without_scraps(skin[in_sight(skin, flat[front])])
    return (np.concatenate(skinned(skin, crease, by_area=True).corners(), axis=2) if len(skin) else np.zeros((0, 3, 6))), panes


@functools.lru_cache(maxsize=1)
def drawn() -> tuple[dict[str, list[np.ndarray]], np.ndarray, np.ndarray]:
    """Every part's shells as drawn, by the part's name, each shell's faces with a normal at every corner, (n, 3, 6); then the windows' panes,
    (m, 4, 3) round each, and the ways they look."""
    tris, shell = reference()
    tris = tris.copy()
    f = flags()
    lo, hi = boxes(tris, shell)
    order = np.argsort(shell, kind="stable")
    names, jobs = [], []
    for k, mine in enumerate(np.split(order, np.cumsum(np.bincount(shell))[:-1])):
        if not (f["front"][mine] | f["back"][mine]).any():
            continue
        name = name_of(lo[k], hi[k])
        for low, high, way in MOVED:
            if (lo[k] > low).all() and (hi[k] < high).all():
                tris[mine] += np.array(way)
        names.append(name)
        jobs.append((tris[mine], f["floor"][mine], f["wall"][mine], f["front"][mine], KEEP.get(name, 1.0), name not in UNCAPPED, CREASE_DEG.get(name, ROUND_CREASE_DEG)))
    by_size = sorted(range(len(jobs)), key=lambda i: -len(jobs[i][0]))
    with ProcessPoolExecutor(WORKERS) as pool:
        done = dict(zip(by_size, pool.map(_drawn_shell, [jobs[i] for i in by_size], chunksize=4), strict=True))
    out: dict[str, list[np.ndarray]] = {}
    panes: list[tuple[np.ndarray, np.ndarray]] = []
    for i, name in enumerate(names):
        soup, some = done[i]
        panes += some
        if len(soup):
            out.setdefault(name, []).append(soup)
    return out, np.array([p for p, _ in panes]), np.array([o for _, o in panes])


__all__ = ["DATA", "FOLDER", "KEEP", "LENGTH_M", "MODEL_FILE", "boxes", "drawn", "flags", "flattened", "in_sight", "missing", "name_of", "pack", "reference", "thinned", "tidy"]
