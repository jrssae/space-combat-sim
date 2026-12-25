"""The Falkosi's source model, the faces its hull draws (``parts/brakiri_falkosi.py`` builds the parts).

The model is "Badhaircut55"'s print model of the Brakiri Falkosi fighter (CC BY-NC-SA), committed as downloaded in
``assets/source/brakiri_falkosi/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still an LFS
pointer (a clone without ``git lfs``), the asset cannot be built.

Frame: x to starboard, y up (0 is the middle of the model's box), z aft from the nose, meters. The hull is drawn from its starboard half,
mirrored, and rounded (``core/curved_refine``): each corner of the model stays where it is, and long facets get corners on the curve
between them. The regions with paint of their own that the model bounds by its edges (the canopy's pane, the stern's slots) are found by
walking over the faces from a place in them up to the first sharp edge.
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import _halved, face_normals, refined, skinned
from .brakiri_avioki_source import clipped, mirrored
from .brakiri_avioki_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "brakiri_falkosi" / "Brakiri_Falkosi_fighter.stl"
DATA = Path(__file__).with_name("brakiri_falkosi_data") / "shells.json"
MIDDLE_M = 0.002  # a corner this near the center plane is put on it
# How far the hull is rounded: an edge is split where the curve stands this far (m) off it or it turns this much (degrees), in so many
# rounds; edges sharper than the crease stay straight, and none shorter than the least is split.
HULL_ROUND = (0.006, 9.0, 2, 33.0, 0.09)
CALM_M, CALM_COS, CALM_ROUNDS = 0.17, 0.82, 2  # normals this near each other (m) and this alike are evened out, in so many rounds
# The sharp rims of the two openings in the body, which the rounding above leaves straight: where they lie (the least z, the most x),
# the most (degrees) a rim turns at a corner that is still a curve, and in how many rounds its edges are halved.
RIM_FROM_Z, RIM_TO_X, RIM_TURN_DEG, RIM_ROUNDS = 10.55, 1.05, 50.0, 2
DOME_ROUND = (0.003, 9.0, 2, 60.0, 0.05)
TURNED_M = 0.1  # a face square to a triangle counts as this much farther from it
LEDGE_M = 0.17  # the ledge round the pane reaches this far from it
# The regions by name: a place in each, the way it faces, and the turn (degrees) from face to face that bounds it.
REGIONS = {"pane": ((0.1, 2.55, 1.6), (0.0, 0.9, -0.4), 21.0), "ledge": ((0.80, 2.11, 1.8), (-0.12, 0.94, -0.31), 17.0), "slot": ((0.85, 3.3, 12.7), (0.7, 0.7, 0.0), 12.0)}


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
    from tools.refview import brakiri_falkosi_measure as measure  # noqa: PLC0415

    return measure.ship()


def shell(name: str) -> np.ndarray:
    """The faces of the middle or starboard shells of one name, cleaned."""
    tris, labels = reference()
    from tools.refview.brakiri_falkosi_measure import FACES  # noqa: PLC0415

    out = []
    for i in np.unique(labels):
        own = tris[labels == i]
        if FACES[len(own)] == name and own[..., 0].mean() > -0.05:
            out.append(own)
    return stl_clean.cleaned(np.concatenate(out))


def _round_rims(tris: np.ndarray) -> np.ndarray:
    """The half hull with the openings' sharp rims halved along the curve through their corners, so an opening reads as round."""
    points, faces = stl_clean.welded(tris)
    for _ in range(RIM_ROUNDS):
        normals = face_normals(points[faces])
        edges = np.sort(np.stack([faces, np.roll(faces, -1, axis=1)], axis=2).reshape(-1, 2), axis=1)
        keys, inverse = np.unique(edges, axis=0, return_inverse=True)
        inverse = inverse.reshape(-1)
        beside: list[list[int]] = [[] for _ in keys]
        for corner, key in enumerate(inverse.tolist()):
            beside[key].append(corner // 3)
        middle = points[keys].mean(axis=1)
        cos = float(np.cos(np.radians(HULL_ROUND[3])))
        sharp = np.array([len(two) == 2 and float(normals[two[0]] @ normals[two[1]]) < cos for two in beside])
        sharp &= (middle[:, 2] > RIM_FROM_Z) & (middle[:, 0] < RIM_TO_X)
        sharp &= (middle[:, 2] < 13.0) | (middle[:, 1] < 2.36)  # over the dome the opening's lip is thin and straight: its two rims would cross
        ends: dict[int, list[int]] = {}
        for a, b in keys[sharp].tolist():
            ends.setdefault(a, []).append(b)
            ends.setdefault(b, []).append(a)
        off = np.zeros((len(keys), 3))
        for k in np.flatnonzero(sharp):
            a, b = keys[k].tolist()
            way = points[b] - points[a]
            size = float(np.sqrt(way @ way))
            for at, other, sign in ((a, b, 1.0), (b, a, -1.0)):
                if len(ends[at]) == 2:
                    past = points[at] - points[sum(ends[at]) - other]
                elif len(ends[at]) == 1 and points[at][0] == 0.0:  # the rim goes on in the mirrored half
                    past = (points[other] - points[at]) * (1.0, -1.0, -1.0)
                else:
                    continue
                on, back = sign * way / size, past / np.sqrt(past @ past)
                if on @ back > np.cos(np.radians(RIM_TURN_DEG)):
                    # Half the turn at this corner, as the curve through both edges leaves it.
                    along = (on + back) / np.sqrt((on + back) @ (on + back))
                    off[k] += 0.125 * size * (along - (along @ on) * on)
        wanted = (off * off).sum(axis=1) > 1e-8
        middle_of = np.full(len(keys), -1)
        middle_of[wanted] = len(points) + np.arange(int(wanted.sum()))
        points = np.concatenate([points, (middle + off)[wanted]])
        faces = _halved(points, faces, middle_of[inverse].reshape(-1, 3))
    return points[faces]


@functools.lru_cache(maxsize=1)
def half() -> np.ndarray:
    """The hull's starboard half, cut on the center plane."""
    tris = shell("hull").copy()
    tris[..., 0] = np.where(np.abs(tris[..., 0]) < MIDDLE_M, 0.0, tris[..., 0])
    return _round_rims(stl_clean.cleaned(clipped(tris, 0, 0.0, True)))


@functools.lru_cache(maxsize=4)
def region(name: str) -> np.ndarray:
    """The faces of the starboard half that belong to a region of its own paint."""
    seed, facing, turn_deg = REGIONS[name]
    tris = half()
    points, faces = stl_clean.welded(tris)
    normals, middles = face_normals(tris), tris.mean(axis=1)
    away = np.sqrt(((middles - np.asarray(seed)) ** 2).sum(axis=1)) + 9.0 * (normals @ np.asarray(facing) < 0.5)
    beside: dict[tuple[int, int], list[int]] = {}
    for f, row in enumerate(faces.tolist()):
        for k in range(3):
            a, b = row[k], row[(k + 1) % 3]
            beside.setdefault((min(a, b), max(a, b)), []).append(f)
    cos = float(np.cos(np.radians(turn_deg)))
    allowed = np.ones(len(tris), dtype=bool)
    if name == "ledge":
        pane = region("pane").reshape(-1, 3)
        allowed = np.array([all(((pane - corner) ** 2).sum(axis=1).min() < LEDGE_M**2 for corner in tri) for tri in tris])
    found, todo = {int(np.argmin(away))}, [int(np.argmin(away))]
    while todo:
        f = todo.pop()
        row = faces[f].tolist()
        for k in range(3):
            a, b = row[k], row[(k + 1) % 3]
            for g in beside[(min(a, b), max(a, b))]:
                if allowed[g] and g not in found and float(normals[f] @ normals[g]) > cos:
                    found.add(g)
                    todo.append(g)
    return tris[sorted(found)]


def _nearest(points: np.ndarray, ways: np.ndarray, tris: np.ndarray) -> np.ndarray:
    """The triangle each point lies on, or nearest to: by how far it is off the plane and out past the edges, and by how far the face
    there (its normal in ``ways``) is turned from it."""
    best, which = np.full(len(points), np.inf), np.zeros(len(points), dtype=np.int64)
    for i, (tri, normal) in enumerate(zip(tris, face_normals(tris), strict=True)):
        rel = points - tri[0]
        out = np.abs(rel @ normal)
        for k in range(3):
            a, b = tri[k], tri[(k + 1) % 3]
            side = np.cross(b - a, normal)
            side /= max(float(np.sqrt(side @ side)), 1e-12)
            out = np.maximum(out, (points - a) @ side)
        out += TURNED_M * (1.0 - ways @ normal)
        nearer = out < best
        best, which = np.where(nearer, out, best), np.where(nearer, i, which)
    return which


def _calmed(soup: np.ndarray) -> np.ndarray:
    """The normals evened out over a hand's breadth: the model is crumpled where its booms and wings run into the body, and each small
    facet there would catch the light on its own. Normals that differ more than a sharp edge's stay apart."""
    keys, where = np.unique(np.round(soup.reshape(-1, 6), 4), axis=0, return_inverse=True)
    places, ways = keys[:, :3], keys[:, 3:]
    for _ in range(CALM_ROUNDS):
        out = np.empty_like(ways)
        for k in range(0, len(places), 1000):
            some = places[k : k + 1000]
            near = (some**2).sum(axis=1)[:, None] + (places**2).sum(axis=1)[None] - 2.0 * some @ places.T
            share = np.clip(1.0 - near / CALM_M**2, 0.0, 1.0) * (ways[k : k + 1000] @ ways.T > CALM_COS)
            out[k : k + 1000] = share @ ways
        ways = out / np.sqrt((out * out).sum(axis=1, keepdims=True))
    calm = soup.copy()
    calm[..., 3:] = ways[where.reshape(-1)].reshape(-1, 3, 3)
    return calm


def _shaded(faces: np.ndarray) -> np.ndarray:
    """The faces with smooth normals of their own, taken from nothing beyond them; on the center plane they lie in it."""
    skin = skinned(faces, HULL_ROUND[3], True)
    points, normals = skin.corners()
    flat = (np.abs(points[..., 0]) < 1e-6) & (np.abs(normals[..., 0]) < 0.3)
    normals[flat, 0] = 0.0
    return np.concatenate([points, normals / np.sqrt((normals * normals).sum(axis=-1, keepdims=True))], axis=2)


@functools.lru_cache(maxsize=1)
def hull() -> tuple[np.ndarray, np.ndarray]:
    """The hull's starboard half as drawn, (n, 3, 6): each corner's place and its smooth normal; and each face's region ("" for none)."""
    off, deg, rounds, crease, least = HULL_ROUND
    whole = np.concatenate([half(), mirrored(half())])  # rounded whole, so the normals on the center plane lie in it
    soup = np.concatenate(refined(whole, off, deg, rounds, crease_deg=crease, least_m=least, by_area=True).corners(), axis=2)
    soup = _calmed(soup)
    middle = soup[..., :3].mean(axis=1)
    soup, middle = soup[middle[:, 0] > 0.0], middle[middle[:, 0] > 0.0]
    names = np.full(len(soup), "", dtype=object)
    faces, facing = half(), face_normals(soup[..., :3])
    for name in REGIONS:
        own = region(name)
        lo, hi = own.reshape(-1, 3).min(axis=0) - 0.05, own.reshape(-1, 3).max(axis=0) + 0.05
        near = np.flatnonzero(((middle > lo) & (middle < hi)).all(axis=1))
        round_it = faces[((faces.max(axis=1) > lo) & (faces.min(axis=1) < hi)).all(axis=1)]
        belongs = np.array([(np.abs(own - tri).max(axis=(1, 2)) < 1e-9).any() for tri in round_it])
        names[near[belongs[_nearest(middle[near], facing[near], round_it)]]] = name
    # The pane and its ledge keep their own shading, so the steps from the pane to the ledge round it and on to the hull stay crisp.
    for name in ("pane", "ledge"):
        own = np.flatnonzero(names == name)
        part = _shaded(soup[own, :, :3])
        soup[own] = _calmed(np.concatenate([part, mirrored(part)]))[: len(part)]
    return soup, names


@functools.lru_cache(maxsize=1)
def dome() -> np.ndarray:
    off, deg, rounds, crease, least = DOME_ROUND
    return np.concatenate(refined(shell("dome"), off, deg, rounds, crease_deg=crease, least_m=least).corners(), axis=2)


__all__ = ["DATA", "MODEL_FILE", "REGIONS", "clipped", "dome", "half", "hull", "mirrored", "missing", "reference", "region", "shell", "table"]
