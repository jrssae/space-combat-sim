"""The White Star's source model and the faces its hull draws (``parts/isa_whitestar_hull.py`` builds the hull).

The model is Chris Kuhn's White Star, CC0 (docs/third-party.md, "Reference-derived data"), committed as downloaded in
``assets/source/isa_whitestar/`` under Git LFS. It is drawn as it is but for five things:

* its shells are thinned, each on its own, to the counts in ``parts/isa_whitestar_data/shells.json``; machinery nobody can see from
  outside is left out, and so is every face of it that lies out of sight. The skin keeps all its faces, so no joint of it opens;
* the ribs behind the lower jaw's lip stand a little farther in, for their thinned ends would come through the lip;
* a shell with a twin to port is thinned once and mirrored, so the ship stays the same on both sides;
* the end of the tail is cut open for the bay (``parts/isa_whitestar_bay.py``), and what is cut out becomes its door;
* the lamps and lenses stay as they are: they close the holes the skin has behind them.

Frame: x to starboard, y up, z aft from the bow's tip, meters.
"""

from __future__ import annotations

import base64
import functools
import json
import zlib
from pathlib import Path

import numpy as np

from ..core import fbx, stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from ..core.decimate import decimate
from .centauri_primus_source import missing as _missing

FOLDER = REPO_ROOT / "assets" / "source" / "isa_whitestar"
MODEL_FILE = FOLDER / "White_Star_FBX.fbx"
DATA = Path(__file__).with_name("isa_whitestar_data") / "shells.json"
LENGTH_M = 268.0
HULL, FITTINGS, LIGHTS = "Main_Hull", "Accessory_Parts", "Emission_Parts"
FIRST = {HULL: 0, FITTINGS: 100, LIGHTS: 3000}  # the number of each mesh's first shell
MIRRORED = {8: 22, 12: 19, 13: 20, 3: 26, 4: 27, 1: 24, 2: 25, 6: 23, 11: 21, 17: 18}  # port shells and their starboard twins
BOTH_SIDES = (719, 761, 121, 148, 1373, 1400, 502, 857, 453, 973)  # thin open plates of machinery that show their backs
CREASE_DEG = {HULL: 48.0, FITTINGS: 34.0, LIGHTS: 30.0}  # faces that meet at more than this are shaded apart
CANOPY, NOTCH = 7, np.array([(5.8, 16.1, 87.0), (8.3, 18.0, 91.5)])  # the canopy's shell, and the box round a side lamp (starboard)
REACH_M = 1.5  # how far from a thinned corner the model's own normal is looked for
GLASS, WINDOW, LAMP, ENGINE = "LensGlass", "Window_Glass", "Lamp_Emit", "Engine_Emit"
# What each of the hull's shells is.
PARTS = {0: "upper", 5: "body", 7: "canopy", 8: "blade_l", 22: "blade_r", 9: "jaw", 10: "crossbar", 14: "crossbar", 15: "deck", 16: "cabin"}


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(MODEL_FILE)


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


class Model:
    """The model as downloaded, in the ship's frame: each triangle's corners, the texture's place at each corner, its mesh, material and
    shell."""

    def __init__(self) -> None:
        if reason := missing():
            raise FileNotFoundError(reason)
        meshes = fbx.read_meshes(MODEL_FILE)
        raw = np.concatenate([m.positions for m in meshes.values()])
        lo, hi = raw.min(axis=(0, 1)), raw.max(axis=(0, 1))
        scale = LENGTH_M / float(hi[2] - lo[2])
        self.tris = (raw - np.array([0.5 * (lo[0] + hi[0]), 0.5 * (lo[1] + hi[1]), lo[2]])) * scale
        self.uv = np.concatenate([m.uvs for m in meshes.values()])
        self.mesh = np.concatenate([np.full(len(m.positions), name) for name, m in meshes.items()])
        self.material = np.concatenate([np.asarray(m.materials)[m.material] for m in meshes.values()])
        self.shell = np.zeros(len(self.tris), dtype=np.int64)
        for name, first in FIRST.items():
            mine = np.flatnonzero(self.mesh == name)
            vertices, faces = stl_clean.welded(self.tris[mine])
            self.shell[mine] = first + np.unique(stl_clean.shell_labels(faces, len(vertices)), return_inverse=True)[1]


@functools.lru_cache(maxsize=1)
def model() -> Model:
    return Model()


@functools.lru_cache(maxsize=1)
def _seen_cells() -> np.ndarray:
    t = table()
    bits = np.frombuffer(zlib.decompress(base64.b64decode(t["seen"])), dtype=np.uint8)
    return np.unpackbits(bits)[: int(np.prod(t["cells"]))].reshape(t["cells"]).astype(bool)


def in_sight(tris: np.ndarray) -> np.ndarray:
    """Which faces can be seen from somewhere outside: any of their points lies in a cell where the model's own skin is seen."""
    seen, t = _seen_cells(), table()
    lo, cell, dim = np.asarray(t["origin"]), float(t["cell_m"]), np.asarray(t["cells"])
    out = np.zeros(len(tris), dtype=bool)
    steps = 6
    for i in range(steps + 1):
        for j in range(steps + 1 - i):
            p = tris[:, 0] + (i / steps) * (tris[:, 1] - tris[:, 0]) + (j / steps) * (tris[:, 2] - tris[:, 0])
            at = np.clip(np.floor((p - lo) / cell).astype(np.int64), 0, dim - 1)
            out |= seen[at[:, 0], at[:, 1], at[:, 2]]
    return out


def _in_notch(tris: np.ndarray) -> np.ndarray:
    """Which faces lie wholly round one of the canopy's two side lamps."""
    p = np.abs(tris * [1.0, 0.0, 0.0]) + tris * [0.0, 1.0, 1.0]
    return ((p > NOTCH[0]) & (p < NOTCH[1])).all(axis=(1, 2))


def thinned(tris: np.ndarray, count: int) -> np.ndarray:
    """A shell brought down to about ``count`` faces, its open edges as they are."""
    tris = stl_clean.cleaned(tris)
    if len(tris) <= count:
        return tris
    vertices, faces = stl_clean.welded(tris)
    v, f = decimate(vertices, faces, count)
    return v[f]


@functools.lru_cache(maxsize=1)
def shells() -> dict[int, np.ndarray]:
    """Every shell of the skin and the machinery as drawn before the bay is cut, by its number."""
    m, keep = model(), {int(k): v for k, v in table()["keep"].items()}
    order = np.argsort(m.shell, kind="stable")
    ids, first = np.unique(m.shell[order], return_index=True)
    own = dict(zip(ids.tolist(), np.split(order, first[1:]), strict=True))
    glass = {i for i in own if FIRST[FITTINGS] <= i < FIRST[LIGHTS] and m.material[own[i][0]] != "Mech_Metal"}
    lamps = m.tris[m.mesh == LIGHTS].mean(axis=1)
    out = {}
    for i, count in sorted(keep.items()):
        if i in MIRRORED:
            continue
        if i in glass:  # the clear covers of the lamps: the lamps themselves are drawn
            lo, hi = m.tris[own[i]].min(axis=(0, 1)) - 0.4, m.tris[own[i]].max(axis=(0, 1)) + 0.4
            if m.material[own[i][0]] == GLASS and ((lamps > lo) & (lamps < hi)).all(axis=1).any():
                continue
        faces = m.tris[own[i]]
        if i == CANOPY:  # the notch round each side lamp keeps every face, or it tears open
            near = _in_notch(faces)
            faces = np.concatenate([faces[near], thinned(faces[~near], count - int(near.sum()))])
        elif i not in glass:
            faces = thinned(faces, count)
            if i >= FIRST[FITTINGS]:
                faces = faces[in_sight(faces)]
        out[i] = faces
    for port, starboard in MIRRORED.items():
        out[port] = (out[starboard] * np.array([-1.0, 1.0, 1.0]))[:, ::-1]
    return out


def skin(tris: np.ndarray, crease_deg: float) -> np.ndarray:
    """Faces with their corners' normals, (n, 3, 6)."""
    if not len(tris):
        return np.zeros((0, 3, 6))
    return np.concatenate(skinned(tris, crease_deg, by_area=True).corners(), axis=2)


def _with_model_normals(tris: np.ndarray, shell: np.ndarray) -> np.ndarray:
    """Thinned faces that take their shading from the model's own fine skin: each corner has the normal of the nearest point of the model
    that faces much the same way."""
    out = skin(tris, CREASE_DEG[HULL])
    fine = skin(shell, CREASE_DEG[HULL]).reshape(-1, 6)
    face = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    face /= np.maximum(np.linalg.norm(face, axis=1), 1e-12)[:, None]
    corners, facing = out.reshape(-1, 6), np.repeat(face, 3, axis=0)
    order = np.argsort(fine[:, 2], kind="stable")
    fine = fine[order]
    for k in range(len(corners)):
        lo, hi = np.searchsorted(fine[:, 2], (corners[k, 2] - REACH_M, corners[k, 2] + REACH_M))
        near = fine[lo:hi]
        off = ((near[:, :3] - corners[k, :3]) ** 2).sum(axis=1) + np.where(near[:, 3:] @ facing[k] > 0.6, 0.0, 1e3)
        if len(off) and off.min() < REACH_M * REACH_M:
            corners[k, 3:] = near[off.argmin(), 3:]
    return corners.reshape(-1, 3, 6)


# The clear covers of the belly's and the tail's lamps: how deep the lamps lie under each, and how squarely a face must look out (a
# cosine) to be its outer face and not its edge.
BEDS = {754: (0.4, 0.5), 799: (0.36, 0.7), 712: (0.36, 0.7), 800: (0.26, 0.7), 623: (0.26, 0.7)}
BED_WIDER_M, BED_TOP_M = 0.12, 0.04
BED_FROM_X = 2.9  # the casings beside the lower engine are one thin wall here: the beds at the sides end short of it


def beds() -> list[np.ndarray]:
    """The beds of the lamps set into the belly and the tail: the skin's holes are as wide as the model's clear covers, which are not
    drawn, so round the smaller lamps one looked into the ship. Each is the cover's outer face, sunk behind the lamps, and a wall up to
    the skin, both a little wider than the hole."""
    m, out = model(), []
    around = m.tris[m.shell == 5]
    facing = np.cross(around[:, 1] - around[:, 0], around[:, 2] - around[:, 0])
    facing /= np.maximum(np.linalg.norm(facing, axis=1), 1e-12)[:, None]
    for cover, (deep, square) in BEDS.items():
        faces = m.tris[m.shell == cover]
        normal = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
        near = np.argsort(((faces.mean(axis=1)[:, None] - around.mean(axis=1)[None]) ** 2).sum(axis=2), axis=1, kind="stable")[:, :40]
        outward = facing[near].mean(axis=1)
        points, sheet = stl_clean.welded(faces[(normal * outward).sum(axis=1) > square * np.linalg.norm(normal, axis=1) * np.linalg.norm(outward, axis=1)])
        corner = np.zeros_like(points)
        flat = np.cross(points[sheet[:, 1]] - points[sheet[:, 0]], points[sheet[:, 2]] - points[sheet[:, 0]])
        for k in range(3):
            np.add.at(corner, sheet[:, k], flat)
        corner /= np.maximum(np.linalg.norm(corner, axis=1), 1e-12)[:, None]
        edges = {(a, b) for f in sheet.tolist() for a, b in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0]))}
        rim = [(a, b) for a, b in sorted(edges) if (b, a) not in edges]
        aside = np.zeros_like(points)
        for a, b in rim:
            way = np.cross(points[b] - points[a], corner[a] + corner[b])
            aside[[a, b]] += way / max(float(np.linalg.norm(way)), 1e-12)
        aside /= np.maximum(np.linalg.norm(aside, axis=1), 1e-12)[:, None]
        wide = points + BED_WIDER_M * aside
        top, floor = wide - BED_TOP_M * corner, wide - deep * corner
        side = np.sign(points[:, 0].mean().round(1))
        if side:
            for part in (top, floor):
                part[:, 0] = side * np.maximum(side * part[:, 0], BED_FROM_X)
        wall = [t for a, b in rim for t in ((floor[a], top[b], floor[b]), (floor[a], top[a], top[b]))]
        out.append(skin(np.concatenate([floor[sheet], np.array(wall)]), CREASE_DEG[LIGHTS]))
    return out


SHARED_PLANE = (298, 928)  # two casings in the mouth whose tops lie in one plane with their neighbors'


LIP_M = 0.35


def _by_the_lip(tris: np.ndarray) -> bool:
    """Whether a piece of machinery is one of the ribs, or of what they carry, behind the lower jaw's lip."""
    x, y, z = np.abs(tris[..., 0]), tris[..., 1], tris[..., 2]
    return bool(x.min() > 0.9 and x.max() < 12.6 and y.min() > 1.2 and y.max() < 8.5 and z.min() > 13.0 and z.max() < 39.0)


@functools.lru_cache(maxsize=1)
def soups() -> dict[int, np.ndarray]:
    """Every shell as drawn, with its corners' normals; the lamps as the model has them."""
    m, out = model(), {}
    for i, tris in shells().items():
        if i < FIRST[FITTINGS]:
            if i in MIRRORED:
                continue
            out[i] = _with_model_normals(tris, m.tris[m.shell == i])
        else:
            out[i] = skin(np.concatenate([tris, tris[:, ::-1]]) if i in BOTH_SIDES else tris, CREASE_DEG[FITTINGS])
    for i in SHARED_PLANE:
        out[i][..., 1] -= 0.04
    for i, soup in out.items():
        if FIRST[FITTINGS] <= i < FIRST[LIGHTS] and _by_the_lip(soup[..., :3]):
            soup[..., 0] -= np.sign(soup[..., 0].mean()) * LIP_M
    for port, starboard in MIRRORED.items():
        twin = out[starboard][:, ::-1].copy()
        twin[..., [0, 3]] *= -1.0
        out[port] = twin
    for i in np.unique(m.shell[m.mesh == LIGHTS]):
        out[int(i)] = skin(m.tris[m.shell == i], CREASE_DEG[LIGHTS])
    return out


def material_of(shell: int) -> str:
    m = model()
    return str(m.material[np.flatnonzero(m.shell == shell)[0]])


__all__ = ["CREASE_DEG", "DATA", "ENGINE", "FITTINGS", "FOLDER", "GLASS", "HULL", "LAMP", "LENGTH_M", "LIGHTS", "MIRRORED", "MODEL_FILE", "PARTS", "WINDOW", "Model", "beds",
           "in_sight", "material_of", "missing", "model", "shells", "skin", "soups", "table", "thinned"]
