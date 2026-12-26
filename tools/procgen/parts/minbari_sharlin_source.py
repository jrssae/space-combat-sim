"""The Minbari Sharlin's source model, the faces its hull draws (``parts/minbari_sharlin_hull.py`` builds the hull).

The model is Canison's Thingiverse print model of the warcruiser (docs/third-party.md, "Reference-derived data"), committed as
downloaded in ``assets/source/minbari_sharlin/`` under Git LFS. Where the file there is still an LFS pointer (a clone without
``git lfs``), the asset cannot be built.

The model is open: parts pushed through one another, thin walls and loose slivers, with a third of its faces shut inside the hull. It
draws well as it is once five things are put right, and its openings stay openings:

* the faces no view from outside meets are left out (``parts/minbari_sharlin_data/faces.json``);
* the starboard ventral blade is wound inside out in the model and is turned;
* a thin plate seen from its back gets a back;
* the two aftmost openings in each side's upper ribs, shallow pockets in the model, run on inboard as the hangars' halls (:func:`halls`);
* the vanes, pods, stalks and claws, meshed far finer than their curves need, are thinned (:data:`KEEP`); the lobes and the ribs keep the
  model's own faces.
"""

from __future__ import annotations

import base64
import functools
import json
import zlib
from pathlib import Path

import numpy as np

from ..core import floating, stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from ..core.decimate import decimate
from .centauri_primus_source import missing as _missing
from .minbari_sharlin_halls import BACK_X, JAMB_M, OPENINGS, bounds, room

MODEL_FILE = REPO_ROOT / "assets" / "source" / "minbari_sharlin" / "Minbari_Sharlin_cruiser.stl"
DATA = Path(__file__).with_name("minbari_sharlin_data")
MAPPING = ("+y", "+z", "+x")  # the file's axes for starboard, up and aft
LENGTH_M = 1600.0
WELD_M = 2e-3
# The share of a part's drawn faces that is kept; a part not named keeps all of them.
KEEP = {"side_vane": 0.3, "aft_vane": 0.3, "pod": 0.34, "tail": 0.5, "dish": 0.55, "stalk_1": 0.45, "stalk_2": 0.4, "stalk_3": 0.4, "stalk_4": 0.4, "stalk_8": 0.4, "bow": 0.7}
CREASE_DEG = {"shell": 32.0, "rib": 40.0, "dorsal_fin": 24.0, "ventral_fin": 24.0, "bow": 30.0, "neck": 30.0}  # faces that meet at more than this shade apart
ROUND_CREASE_DEG = 40.0
HALL_SKIN_X = 126.0  # the skin behind the ribs lies inboard of this at the hangars
FLOOR_REACH_M = 1.5
RIM_POINTS = 18  # a floor's fan has this many faces
LEAST_THINNED = 60  # a piece of fewer faces is drawn as it is
CRUMB_FACES, GAP_M = 30, 0.05  # a scrap of so few faces, this far from everything else, is left out
# Small plates that lie flush on a vane's root block, by the plane they face out from, and how far they are moved off it.
PROUD_X, PROUD_M = (("aft_vane_l", -121.9908), ("side_vane_r", 181.1692), ("side_vane_l", -182.1485)), 0.08
LEAST_BACK_M2 = 0.4  # a sliver seen from its back needs none


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(MODEL_FILE)


def components(tris: np.ndarray) -> np.ndarray:
    """Each triangle's part of the model, numbered from 0: faces joined over an edge that only the two of them share. The model's parts
    touch and cross one another without sharing such edges, so this takes them apart where shared corners would not."""
    _, faces = stl_clean.welded(tris, WELD_M)
    count = int(faces.max()) + 1
    ends = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    keys, owner = ends[:, 0] * count + ends[:, 1], np.tile(np.arange(len(faces)), 3)
    order = np.argsort(keys, kind="stable")
    _, first, uses = np.unique(keys[order], return_index=True, return_counts=True)
    a, b = owner[order][first[uses == 2]], owner[order][first[uses == 2] + 1]
    parent = np.arange(len(faces))
    while True:
        pa, pb = parent[a], parent[b]
        differ = pa != pb
        if not differ.any():
            break
        np.minimum.at(parent, np.maximum(pa, pb)[differ], np.minimum(pa, pb)[differ])
        while not np.array_equal(up := parent[parent], parent):
            parent = up
    return np.unique(parent, return_inverse=True)[1]


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, as downloaded, and each triangle's part."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    tris, _ = refview.read_stl(MODEL_FILE)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    return tris, components(tris)


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads((DATA / "parts.json").read_text(encoding="utf-8"))


def pack(flags: np.ndarray) -> str:
    """Yes or no for each triangle as text."""
    return base64.b64encode(zlib.compress(np.packbits(flags).tobytes(), 9)).decode("ascii")


@functools.lru_cache(maxsize=1)
def _flags() -> dict[str, np.ndarray]:
    data = json.loads((DATA / "faces.json").read_text(encoding="utf-8"))
    return {k: np.unpackbits(np.frombuffer(zlib.decompress(base64.b64decode(data[k])), dtype=np.uint8))[: data["triangles"]].astype(bool) for k in ("front", "back")}


def names() -> np.ndarray:
    """Each triangle's part name."""
    _, part = reference()
    named = np.full(int(part.max()) + 1, "shell", dtype=object)  # the loose slivers lie on the lobes
    for name, entry in table()["parts"].items():
        named[entry["ids"]] = name
    return named[part]


def _tidy(tris: np.ndarray) -> np.ndarray:
    """The faces with corners that lie together made one, those without area and all but one of any given twice left out."""
    vertices, faces = stl_clean.welded(tris, WELD_M)
    faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]
    low = faces.argmin(axis=1)
    turned = np.stack([faces[np.arange(len(faces)), (low + k) % 3] for k in range(3)], axis=1)
    _, first = np.unique(turned, axis=0, return_index=True)
    return vertices[faces[np.sort(first)]]


def _thinned(tris: np.ndarray, share: float) -> np.ndarray:
    """A part's faces thinned to a share, each of its pieces on its own: thinned as one, its open edges tangle the thinning."""
    piece = components(tris)
    small = np.bincount(piece)[piece] < LEAST_THINNED
    out = [tris[small]]
    for k in np.unique(piece[~small]):
        vertices, faces = stl_clean.welded(tris[piece == k], WELD_M)
        v, f = decimate(vertices, faces, max(LEAST_THINNED // 2, round(share * len(faces))))
        out.append(v[f])
    return np.concatenate(out)


def _crosses(faces: np.ndarray, lo: np.ndarray, hi: np.ndarray, back_x: float) -> np.ndarray:
    """Which faces of the skin behind the ribs run through a hall (starboard, its height and length from ``lo`` to ``hi``)."""
    low, high = faces.min(axis=1), faces.max(axis=1)
    return (high[:, 0] < HALL_SKIN_X) & (high[:, 0] > back_x) & (low[:, 1] < hi[1]) & (high[:, 1] > lo[1]) & (low[:, 2] < hi[2]) & (high[:, 2] > lo[2])


def _around(faces: np.ndarray, lo: np.ndarray, hi: np.ndarray, back_x: float) -> np.ndarray:
    """Faces with a window cut in them, from ``lo`` to ``hi`` in height and along the ship. It ends at the hall's back wall: a large face
    that runs on inboard of ``back_x`` keeps that part, or the hull would be open there."""
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    far = 1.0e4
    beside = clip_slab(faces, 2, lo[2], hi[2])
    parts = [clip_slab(faces, 2, -far, lo[2]), clip_slab(faces, 2, hi[2], far), clip_slab(beside, 1, -far, lo[1]), clip_slab(beside, 1, hi[1], far),
             clip_slab(clip_slab(beside, 1, lo[1], hi[1]), 0, -back_x, back_x)]
    return np.concatenate([p for p in parts if len(p)] or [faces[:0]])


def halls(faces: np.ndarray) -> tuple[np.ndarray, dict[str, np.ndarray]]:
    """The hull's faces without the floors of the hangar openings, and each side's halls (``parts/minbari_sharlin_halls.py``), drawn from
    the opening's own rim. A floor is the fan of faces round its middle."""
    out: dict[str, np.ndarray] = {}
    gone = np.zeros(len(faces), dtype=bool)
    patches = []
    for side, turn in (("_r", 1.0), ("_l", -1.0)):
        flip = np.array([turn, 1.0, 1.0])
        rooms = []
        for opening in OPENINGS.values():
            at_hub = np.sqrt(((faces * flip - np.asarray(opening.hub)) ** 2).sum(axis=2)) < FLOOR_REACH_M
            fan = np.flatnonzero(at_hub.any(axis=1))
            gone[fan] = True
            rim = np.unique(np.round((faces[fan] * flip)[~at_hub[fan]], 3), axis=0)
            y0, y1, z0, z1 = bounds(opening)
            margin = np.array([0.0, JAMB_M, JAMB_M])
            lo, hi = np.minimum(np.array([0.0, y0, z0]) - margin, rim.min(axis=0)), np.maximum(np.array([0.0, y1, z1]) + margin, rim.max(axis=0))
            behind = np.flatnonzero(_crosses(faces * flip, lo, hi, BACK_X))
            gone[behind] = True
            patches.append(_around(faces[behind], lo, hi, BACK_X))
            tris, _ = room(opening, rim)
            rooms.append(tris if turn > 0.0 else (tris * flip)[:, ::-1])
        out["hall" + side] = np.concatenate(rooms)
    return np.concatenate([faces[~gone], *patches]), out


@functools.lru_cache(maxsize=1)
def hall_kinds() -> list[str]:
    """What each face of a side's halls is, in :func:`halls`' order: the same to both sides, whatever the rims."""
    around = np.linspace(0.0, 2.0 * np.pi, RIM_POINTS, endpoint=False)
    return [k for o in OPENINGS.values() for k in room(o, np.column_stack([np.full(RIM_POINTS, 130.0), o.middle[0] + 14.0 * np.sin(around), o.middle[1] + 20.0 * np.cos(around)]))[1]]


def _proud(part: str, faces: np.ndarray) -> np.ndarray:
    """The small plates that lie flush on a vane's root block moved off it, so the two do not flicker."""
    for name, x in PROUD_X:
        if name == part:
            faces[..., 0] += PROUD_M * np.sign(x) * (np.abs(faces[..., 0] - x) < 0.004)
    return faces


def _one_hull(out: dict[str, np.ndarray]) -> dict[str, np.ndarray]:
    """The parts without the crumbs that touch nothing: scraps of inner walls that only show through a gap a few pixels wide."""
    faces = np.concatenate([v[..., :3] for v in out.values()])
    group = floating.groups(faces, GAP_M)[floating.parts(faces)]
    size = np.bincount(group)
    hall = np.concatenate([np.full(len(v), k.startswith("hall")) for k, v in out.items()])
    kept = (group == int(np.argmax(size))) | (size[group] > CRUMB_FACES) | hall
    ends = np.cumsum([len(v) for v in out.values()])[:-1]
    return {k: v[own] for (k, v), own in zip(out.items(), np.split(kept, ends), strict=True)}


@functools.lru_cache(maxsize=1)
def drawn() -> dict[str, np.ndarray]:
    """Every part's faces as drawn, (n, 3, 6): each corner's place and its normal, by name and side (``pod_r``)."""
    tris, _ = reference()
    front, back = _flags()["front"], _flags()["back"]
    label = names()
    side = np.where(tris[:, :, 0].mean(axis=1) > 0.0, "_r", "_l")
    big = 0.5 * np.sqrt((np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]) ** 2).sum(axis=1)) > LEAST_BACK_M2
    out: dict[str, np.ndarray] = {}
    for name in sorted(set(label)):
        for s in ("_r", "_l") if name in SIDED else ("",):
            mine = (label == name) & ((side == s) if s else True)
            faces = _tidy(np.concatenate([tris[mine & front], tris[mine & back & big][:, ::-1]]))
            if name in KEEP:
                faces = _thinned(faces, KEEP[name])
            if name == "shell":
                faces, deep = halls(faces)
                out |= {k: np.concatenate(skinned(v, ROUND_CREASE_DEG, by_area=True).corners(), axis=2) for k, v in deep.items()}
            skin = skinned(faces, CREASE_DEG.get(name, ROUND_CREASE_DEG), by_area=True)
            out[name + s] = _proud(name + s, np.concatenate(skin.corners(), axis=2))
    return _one_hull(out)


SIDED = ("rib", "side_vane", "aft_vane", "pod", "ventral_fin", "ventral_blade", "stalk_8")

__all__ = ["DATA", "KEEP", "LENGTH_M", "MODEL_FILE", "SIDED", "components", "drawn", "hall_kinds", "halls", "missing", "names", "pack", "reference", "table"]
