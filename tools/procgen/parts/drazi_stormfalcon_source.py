"""The Drazi Stormfalcon's source model, the faces its hull draws (``parts/drazi_stormfalcon_hull.py`` builds the hull).

The model is "badhaircut55"'s print model (Thingiverse thing:4287601, CC BY-NC-SA), committed as downloaded in
``assets/source/drazi_stormfalcon/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still an LFS
pointer (a clone without ``git lfs``), the asset cannot be built.

Nothing is modeled here. Each shell is closed (``core/shell_close``: the holes where a part ends inside another are filled between the
corners they have), the dense ones are thinned to the class's triangles, and the corners get smooth normals. A port shell is its starboard
twin's mirror image. Which part a shell belongs to comes from the measured table (``parts/drazi_stormfalcon_data/shells.json``, written by
``tools/refview/drazi_stormfalcon_measure.py``).
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..core import coplanar, shell_close, stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from ..core.decimate import decimate
from .brakiri_avioki_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "drazi_stormfalcon" / "Drazi_Stormfalcon_cruiser.stl"
DATA = Path(__file__).with_name("drazi_stormfalcon_data") / "shells.json"
CREASE_DEG = 35.0  # faces that meet at more than this are shaded apart
# How many faces a shell of a part is drawn with at most, all the small round parts far below the model's own: the budget goes to the hull, the
# cage and the long barrels.
MOST = {
    "fore_hull": 9500, "cage": 6400, "after_hull": 3900, "well": 3300, "waist_frame": 300, "conduit": 500, "keel": 420, "keel_root": 1100,
    "spine_barrel": 2200, "spine_plate": 140, "spine_ring": 260, "wing_inner": 1500, "wing_outer": 2000, "gun_pod": 1900, "outlet": 600,
    "outer_pod": 3000, "outer_fin": 520, "collar": 200, "collar_disc": 100, "pod_barrel": 2100, "pod_ring": 44, "pod_slat": 12, "pod_fitting": 180,
    "blister": 520, "blister_barrel": 620, "ball": 1500, "ball_barrel": 520, "ball_fitting": 300, "bulb_blister": 330,
    "conduit_fitting": 110, "well_fitting": 160,
}  # fmt: skip
# The well's own shells that need more than their part's share: the two toothed rings, their domes, the three pipes, and the lamps beside them.
FINER = {68691: 730, 68693: 730, 79676: 220, 79677: 220, 82923: 260, 97014: 260, 116633: 640, 108919: 300, 89951: 420, 106973: 420}
# These end along the skin of the part they stand in, where the least change of their open rim would show as teeth: it is closed after the thinning.
RIMS = ("fore_hull", "after_hull", "well", "wing_inner", "wing_outer", "gun_pod", "blister", "keel_root", "conduit", "waist_frame")
BALL_WELD_M = 0.05  # the ball's own corners lie closer than the print's weld, and would not thin


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(path)


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import drazi_stormfalcon_measure as measure  # noqa: PLC0415

    return measure.ship()


WING_END_M = (112.0, 0.35)  # what lies past the first is drawn in by the second
CAGE_FROM_Z = 631.62  # the cage starts 0.1 m behind the wall it stood flush with


BENT_M, SUNK_M, EVERY = 0.5, 3.0, 4  # a rim further out of a plane than the first gets a collar as deep as the second, with one corner in four


CRACK_M = 0.3  # a cut into a rim no wider than this is a crack between two of the model's plates


def _healed(points: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """The faces with the cracks that run in from their rims shut, from the blind end out: the two corners beside the end become one."""
    while True:
        same = np.arange(len(points))
        for ring in shell_close.rings(faces):
            taken: set[int] = set()
            for before, end, after in zip(np.roll(ring, 1).tolist(), ring, np.roll(ring, -1).tolist(), strict=True):
                a, b, c = points[[before, end, after]]
                wide, deep = np.sqrt(((a - c) ** 2).sum()), np.sqrt(min(((a - b) ** 2).sum(), ((c - b) ** 2).sum()))
                if before != after and wide < min(CRACK_M, 0.5 * deep) and not taken & {before, end, after}:
                    same[max(before, after)] = min(before, after)
                    taken |= {before, end, after}
        if (same == np.arange(len(points))).all():
            return faces
        faces = same[faces]
        faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]


SLIT = 0.005  # a hole with less area than this share of its rim's length squared is a slit


def _zipped(rim: np.ndarray) -> np.ndarray:
    """A slit closed from side to side, from its narrow end on."""
    best, shortest = [], np.inf
    for start in range(len(rim)):
        p = np.roll(rim, -start, axis=0)
        a, b, out, across = 0, len(p) - 1, [], 0.0
        while b - a > 1:
            one, other = (np.sqrt(((p[i] - p[j]) ** 2).sum()) for i, j in ((a + 1, b), (a, b - 1)))
            out.append((p[a], p[a + 1], p[b]) if one <= other else (p[a], p[b - 1], p[b]))
            a, b, across = (a + 1, b, across + one) if one <= other else (a, b - 1, across + other)
        if across < shortest:
            best, shortest = out, across
    return np.array(best)


def _collared(points: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """The faces' triangles, their slits closed, and a collar on each bent rim, down into the part the rim stands in, so that the hole is
    closed there. Filled at the rim itself, it would lie back on the skin round it, and the dark band along creases would follow the filling."""
    out = [points[faces]]
    corners = points[faces]
    normals = np.zeros_like(points)
    np.add.at(normals, faces.reshape(-1), np.repeat(np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0]), 3, axis=0))
    normals /= np.maximum(np.sqrt((normals * normals).sum(axis=1)), 1e-12)[:, None]
    for ring in shell_close.rings(faces):
        rim = points[ring]
        normal = 0.5 * np.cross(rim, np.roll(rim, -1, axis=0)).sum(axis=0)
        area = float(np.sqrt((normal * normal).sum()))
        length = np.sqrt(((rim - np.roll(rim, -1, axis=0)) ** 2).sum(axis=1)).sum()
        if area > 1.0 and area < SLIT * length * length:
            out.append(_zipped(rim))
            continue
        if area < 1.0 or np.ptp((rim - rim.mean(axis=0)) @ normal) < BENT_M * area:
            continue
        inward = 0.5 * normal / area - normals[ring][::EVERY]
        low = rim[::EVERY] + SUNK_M * inward / np.sqrt((inward * inward).sum(axis=1))[:, None]
        for k in range(len(rim)):
            a, b, at = rim[k], rim[(k + 1) % len(rim)], k // EVERY
            out.append(np.array([[a, b, low[at]]]))
            if k % EVERY == EVERY - 1 or k == len(rim) - 1:
                out.append(np.array([[b, low[(at + 1) % len(low)], low[at]]]))
    return np.concatenate(out)


FOOT_M, MIDDLE_Y = 12.0, 40.0  # how deep in the body a fin's foot closes, and the height of the body's middle


def _footed(shell: np.ndarray) -> np.ndarray:
    """A fin whose open foot follows the body's round skin, closed to a point inside the body: filled flat from corner to corner, the
    foot would stand out of the skin beside the fin."""
    points, faces = stl_clean.welded(stl_clean.cleaned(shell), stl_clean.WELD_M)
    faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]
    out = [points[faces]]
    for ring in shell_close.rings(faces):
        rim = points[ring]
        middle = rim.mean(axis=0)
        inward = np.array([0.0, MIDDLE_Y, middle[2]]) - middle
        deep = middle + FOOT_M * inward / np.sqrt((inward * inward).sum())
        out.append(np.stack([rim, np.roll(rim, -1, axis=0), np.tile(deep, (len(rim), 1))], axis=1))
    return np.concatenate(out)


def thinned(shell: np.ndarray, most: int, weld_m: float = stl_clean.WELD_M) -> np.ndarray:
    """A shell brought down to about ``most`` faces, then closed. The rim of one given open keeps its shape."""
    if most >= len(shell):
        return shell_close.closed(shell)
    points, faces = stl_clean.welded(shell, weld_m)
    faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]
    points, faces = decimate(points, _healed(points, faces), most)
    return shell_close.closed(_collared(points, faces), stl_clean.WELD_M)


def _shell(entry: dict) -> np.ndarray:
    tris, labels = reference()
    shell = tris[labels == entry["id"]]
    if entry["part"] == "spine_fin":
        return shell_close.closed(_footed(shell))
    if entry["part"] == "ball":
        return thinned(shell, MOST["ball"], BALL_WELD_M)
    shell = stl_clean.cleaned(shell) if entry["part"] in RIMS else shell_close.closed(shell)
    out = thinned(shell, FINER.get(entry["id"], MOST.get(entry["part"], 200)))
    if entry["part"] == "wing_inner":  # its end lies in one plane with a wall inside the gun pod: it stops in the pod's skin instead
        out[..., 0] = np.where(out[..., 0] > WING_END_M[0], out[..., 0] - WING_END_M[1], out[..., 0])
    if entry["part"] == "cage":
        out[..., 2] = np.maximum(out[..., 2], CAGE_FROM_Z)
    return out


@functools.lru_cache(maxsize=1)
def flat_shells() -> tuple[tuple[dict, np.ndarray], ...]:
    """Every shell of the table as drawn, (n, 3, 3), with its entry. Faces of two shells in one plane are set apart."""
    entries = table()["shells"]
    apart = coplanar.separate_pieces([_shell(e) for e in entries])
    return tuple(zip(entries, apart, strict=True))


def smooth(shell: np.ndarray) -> np.ndarray:
    """A shell with its corners' smooth normals, (n, 3, 6)."""
    return np.concatenate(skinned(shell, CREASE_DEG, by_area=True).corners(), axis=2)


__all__ = ["BALL_WELD_M", "CREASE_DEG", "DATA", "FINER", "MODEL_FILE", "MOST", "flat_shells", "missing", "reference", "smooth", "table", "thinned"]
