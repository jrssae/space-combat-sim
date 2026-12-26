"""The Minbari Sharlin's source model, the faces its hull draws (``parts/minbari_sharlin_hull.py`` builds the hull).

The model is Canison's Thingiverse print model of the warcruiser (docs/third-party.md, "Reference-derived data"), committed as
downloaded in ``assets/source/minbari_sharlin/`` under Git LFS. Where the file there is still an LFS pointer (a clone without
``git lfs``), the asset cannot be built.

The model is open: parts pushed through one another, thin walls and loose slivers, with a third of its faces shut inside the hull. It
draws well as it is once five things are put right, and its openings stay openings:

* the faces no view from outside meets are left out (``parts/minbari_sharlin_data/faces.json``);
* the starboard ventral blade is wound inside out in the model and is turned;
* a thin plate seen from its back gets a back;
* the bow plate gets the docking bay's mouth and the hall behind it (``parts/minbari_sharlin_halls.py``); the window block that crosses the
  plate there is left out for the mouth's height, and the four prongs round it end at the plate;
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
from . import minbari_sharlin_halls as bay
from .centauri_primus_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "minbari_sharlin" / "Minbari_Sharlin_cruiser.stl"
DATA = Path(__file__).with_name("minbari_sharlin_data")
MAPPING = ("+y", "+z", "+x")  # the file's axes for starboard, up and aft
LENGTH_M = 1600.0
WELD_M = 2e-3
# The share of a part's drawn faces that is kept; a part not named keeps all of them.
KEEP = {"side_vane": 0.3, "aft_vane": 0.3, "pod": 0.34, "tail": 0.5, "dish": 0.55, "stalk_1": 0.45, "stalk_2": 0.6, "stalk_3": 0.4, "stalk_4": 0.4, "stalk_8": 0.4, "bow": 0.7}
CREASE_DEG = {"shell": 32.0, "rib": 40.0, "dorsal_fin": 24.0, "ventral_fin": 24.0, "bow": 30.0, "neck": 30.0}  # faces that meet at more than this shade apart
ROUND_CREASE_DEG = 40.0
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


@functools.lru_cache(maxsize=1)
def bay_kinds() -> dict[str, list[str]]:
    """What each face of the docking bay's two parts is, in the order they are drawn."""
    return {"hall": bay.room()[1], "mouth": bay.mouth()[1]}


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
    hall = np.concatenate([np.full(len(v), k in bay_kinds()) for k, v in out.items()])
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
            if name == "bow":
                faces = bay.parted(faces, components(faces))
            elif name == "stalk_2":
                faces = bay.before_plate(faces)
            if name in KEEP:
                faces = _thinned(faces, KEEP[name])
            if name == "stalk_2":
                faces = np.concatenate([faces, bay.lining()])
            if name == "shell":
                faces = bay.opened(faces)
            skin = skinned(faces, CREASE_DEG.get(name, ROUND_CREASE_DEG), by_area=True)
            out[name + s] = _proud(name + s, np.concatenate(skin.corners(), axis=2))
    for name, tris in (("hall", bay.room()[0]), ("mouth", bay.mouth()[0])):
        out[name] = np.concatenate(skinned(tris, ROUND_CREASE_DEG, by_area=True).corners(), axis=2)
    return _one_hull(out)


SIDED = ("rib", "side_vane", "aft_vane", "pod", "ventral_fin", "ventral_blade", "stalk_8")

__all__ = ["DATA", "KEEP", "LENGTH_M", "MODEL_FILE", "SIDED", "bay_kinds", "components", "drawn", "missing", "names", "pack", "reference", "table"]
