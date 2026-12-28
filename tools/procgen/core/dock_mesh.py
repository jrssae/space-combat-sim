"""The piece of a hull round each of its docking places: what the target menu's green wireframe shows of a bay or a cradle.

One rule for every hull, from its finished files alone (every generator gets the pieces without knowing): each place its hardpoints name
(:func:`places`) is cut out of the built meshes as a box round the middle of its mouth, sized by the mouth (:func:`cut`), with enough
of the hull round it to tell the ship. The game finds the lines on it as on a hull (``FeatureEdges``), so a changed hull changes its
bay's wireframe and a new one has them with no hand work. ``python3 -m tools.procgen docks <asset_id>...`` adds them to assets
already built.

* **Places.** The ``bays`` of a hull (not its launch tubes), its ``cradles``, and a station's ``main_docking_bay`` and ``cargo_bay``.
  Places of one kind (the same mouth and depth; the same craft and recess for cradles) share the first one's file, whichever side they
  are on.
* **Frame.** The mouth's middle is the origin, -z the way out and +y the place's up, so the menu's turn always starts in front of it.
* **Meshes.** The full mesh of every piece, not the far one: a far mesh closes the mouths and bends their frames.
* **Loose bits.** What a cut leaves small, or far from the mouth and joined to nothing there, is dropped.

``docks.json`` beside the manifest names, per place, its ``file`` (``<asset_id>_dock_<place>.glb``), its triangles and vertices: a file
of its own, because a menu reads it on a highlight and a big hull's manifest takes several frames to parse.
"""

from __future__ import annotations

import json
from collections.abc import Iterator, Mapping
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

from . import outline_mesh as om
from .glb import GlbPrimitive, write_glb

HARDPOINTS_NAME = "hardpoints.json"
DOCKS_NAME = "docks.json"
DOCK_VERSION = 1  # bump when the piece of an unchanged hull changes
MATERIAL = "dock"
REACH = 1.6  # the cut goes this many mouths (their longer side) out from the middle, each way
LEAST_SHARE = 0.05  # but on a ship no less than this share of the hull's radius, or a small mouth on a great hull is a patch of bare skin
SMALL_SHARE = 0.12  # a part narrower than this share of the cut's reach is left out
NEAR_SHARE = 0.6  # and one whose box stays farther than this share of it from the mouth's middle
CRADLE_M = 20.0  # what a cradle with no recess of its own counts as: about a fighter's length
DOCK_INWARD = 0.4  # the station's dock is cut this many mouths deep: its frame, not the hall behind, whose decks would fill the mouth
GRID = 1024.0  # corners lie on this many steps a meter, so that every machine writes the same bytes


@dataclass(frozen=True)
class Place:
    """One docking place in the asset's frame: the middle of its mouth, the way out, its up, the mouth's longer side (of a hall
    wider than its opening, halfway between the two), its kind, and how deep behind the mouth it is cut at most."""

    name: str
    at: tuple[float, float, float]
    out: tuple[float, float, float]
    up: tuple[float, float, float]
    mouth_m: float
    kind: tuple[Any, ...]
    inward_m: float = np.inf


def _vec(values: Any) -> np.ndarray:
    return np.asarray(values, dtype=float)


def _triple(values: np.ndarray) -> tuple[float, float, float]:
    return float(values[0]), float(values[1]), float(values[2])


def places(hardpoints: Mapping[str, Any]) -> Iterator[Place]:
    """Every docking place of a hull's or a station's hardpoints, in their order."""
    for bay in hardpoints.get("bays") or []:
        if bay.get("kind") != "bay":
            continue
        width, height = bay["mouth_m"]
        middle = _vec(bay["exit"]) + _vec(bay["up"]) * (height / 6.0)  # the exit lies a sixth of the mouth's height under it
        yield Place(str(bay["name"]), _triple(middle), _triple(_vec(bay["forward"])), _triple(_vec(bay["up"])),
                    0.5 * (max(width, height) + max(bay.get("aperture_m") or (width, height))), ("bay", width, height, bay.get("depth_m")))
    for cradle in hardpoints.get("cradles") or []:
        if cradle.get("joined"):
            continue  # a ship that is part of the hull until it comes apart, not a place to dock at
        recess = cradle.get("recess_m")
        yield Place(str(cradle["name"]), _triple(_vec(cradle["position"])), _triple(-_vec(cradle["approach"])), _triple(_vec(cradle["forward"])),
                    float(max(recess)) if recess else CRADLE_M, ("cradle", cradle.get("craft"), *(recess or ())))
    dock = hardpoints.get("main_docking_bay")
    if dock:
        corners = _vec(dock["main_docking_bay_opening"])
        middle = _vec(dock["main_docking_bay_mouth"]) + _vec(dock["pivot"])
        span = max(float(np.ptp(corners[:, 0] * axis[0] + corners[:, 1] * axis[1])) for axis in (dock["across"], dock["up"]))
        yield Place(str(dock["name"]), _triple(middle), _triple(-_vec(dock["axis"])), _triple(_vec(dock["up"])), span,
                    ("main_docking_bay",), DOCK_INWARD * span)
    cargo = hardpoints.get("cargo_bay")
    if cargo:
        lo, hi = _vec(cargo["cargo_bay_clear_min"]), _vec(cargo["cargo_bay_clear_max"])
        inward = _vec(cargo["cargo_bay_hold_forward"])
        front = np.where(inward > 0.5, lo, np.where(inward < -0.5, hi, 0.5 * (lo + hi)))  # the clear room's front side
        span = float(max((hi - lo)[np.abs(inward) < 0.5]))
        yield Place(str(cargo["name"]), _triple(front), _triple(-inward), _triple(_vec(cargo["up"])), span, ("cargo_bay",))


def frame(place: Place) -> np.ndarray:
    """The place's axes in the asset's frame, one a row: right, up and the way in."""
    out, up = _vec(place.out), _vec(place.up)
    out = out / np.sqrt(np.sum(out * out))
    up = up - out * np.sum(up * out)
    up = up / np.sqrt(np.sum(up * up))
    return np.stack([np.cross(out, up), up, -out])


def clip(triangles: np.ndarray, axis: int, limit: float, side: float) -> np.ndarray:
    """The triangles' parts where ``side`` times the coordinate is at most ``side * limit`` (``side`` 1 or -1). A cut edge gives both
    its triangles the same point: it is always worked out from the end that stays."""
    room = (limit - triangles[:, :, axis]) * side
    inside = room >= 0.0
    count = inside.sum(axis=1)
    out = [triangles[count == 3]]
    for stay in (1, 2):
        some = count == stay
        t, r, kept = triangles[some], room[some], inside[some]
        lone = np.argmax(kept if stay == 1 else ~kept, axis=1)  # the corner alone on its side of the cut
        row = np.arange(len(t))
        (a, b, c), (ra, rb, rc) = ([x[row, (lone + k) % 3] for k in range(3)] for x in (t, r))
        if stay == 1:
            ab, ac = a + (b - a) * (ra / (ra - rb))[:, None], a + (c - a) * (ra / (ra - rc))[:, None]
            out.append(np.stack([a, ab, ac], axis=1))
        else:
            ab, ac = b + (a - b) * (rb / (rb - ra))[:, None], c + (a - c) * (rc / (rc - ra))[:, None]
            out += [np.stack([ab, b, c], axis=1), np.stack([ab, c, ac], axis=1)]
    return np.concatenate(out)


def near_parts(vertices: np.ndarray, faces: np.ndarray, reach: float) -> np.ndarray:
    """The triangles of the parts whose box comes within ``reach`` of the origin."""
    if len(faces) == 0:
        return faces
    label = om.parts(len(vertices), faces)
    lo, hi = np.full((len(vertices), 3), np.inf), np.full((len(vertices), 3), -np.inf)
    np.minimum.at(lo, label, vertices)
    np.maximum.at(hi, label, vertices)
    off = np.maximum(np.maximum(lo, -hi), 0.0)
    return faces[(np.sum(off * off, axis=1) <= reach * reach)[label[faces[:, 0]]]]


def one_sided(faces: np.ndarray) -> np.ndarray:
    """The triangles, one of each: a sheet built to be seen from both sides has every triangle twice, and four faces at an edge would
    each be a line."""
    _, first = np.unique(np.sort(faces, axis=1), axis=0, return_index=True)
    return faces[np.sort(first)]


def cut(triangles: np.ndarray, place: Place, radius_m: float) -> tuple[np.ndarray, np.ndarray]:
    """The piece of a hull (``(n, 3, 3)`` corners, the asset's frame) round ``place``, in the place's own frame."""
    reach = max(REACH * place.mouth_m, LEAST_SHARE * radius_m if place.kind[0] == "bay" else 0.0)
    from_mouth = triangles - _vec(place.at)
    local = np.stack([from_mouth[..., 0] * a[0] + from_mouth[..., 1] * a[1] + from_mouth[..., 2] * a[2] for a in frame(place)], axis=-1)
    local = local[((local.max(axis=1) >= -reach) & (local.min(axis=1) <= reach)).all(axis=1)]
    for axis in range(3):
        for side in (1.0, -1.0):
            far = min(reach, place.inward_m) if axis == 2 and side > 0 else reach
            local = clip(local, axis, side * far, side)
    corners = np.round(local.reshape(-1, 3) * GRID) / GRID
    v, f = om.weld(corners, np.arange(len(corners), dtype=np.int64).reshape(-1, 3))
    f = one_sided(f)
    f = om.big_parts(v, f, SMALL_SHARE * reach)
    f = near_parts(v, f, NEAR_SHARE * reach)
    return om.compact(v, f) if len(f) else (np.zeros((0, 3)), np.zeros((0, 3), dtype=np.int64))


def read_hardpoints(out_dir: Path, manifest: Mapping[str, Any]) -> Mapping[str, Any]:
    """The asset's hardpoints: its ``hardpoints.json``, or its manifest's (the station's); empty without any."""
    path = Path(out_dir) / HARDPOINTS_NAME
    if path.is_file():
        return json.loads(path.read_text(encoding="utf-8"))
    return manifest.get("hardpoints") or {}


def _hull(out_dir: Path, manifest: Mapping[str, Any]) -> np.ndarray:
    """The corners of every triangle of the built hull, its turning pieces at rest on their pivots."""
    out = []
    pieces = manifest.get("pieces") or {"hull": {"mesh": manifest["mesh"]}}
    for piece in pieces.values():
        vertices, faces = om.read_triangles(Path(out_dir) / piece["mesh"]["file"])
        out.append((vertices + _vec(piece.get("pivot") or (0.0, 0.0, 0.0)))[faces])
    return np.concatenate(out)


def write_piece(out_dir: Path, name: str, vertices: np.ndarray, faces: np.ndarray) -> tuple[list[Path], dict[str, Any]]:
    """Writes one place's piece as ``name`` with how Godot imports it: the files written and its entry in ``docks.json``."""
    path = Path(out_dir) / name
    normals = np.round(om.normals(vertices, faces), 4) + 0.0
    write_glb(path, [GlbPrimitive(vertices, normals, np.zeros((len(vertices), 2)), faces.reshape(-1), MATERIAL)], path.stem)
    sidecar = path.with_name(name + ".import")
    sidecar.write_text(om.IMPORT_SIDECAR, encoding="utf-8", newline="\n")
    return [path, sidecar], {"file": name, "triangles": len(faces), "vertices": len(vertices), "version": DOCK_VERSION}


def write_docks(out_dir: Path, docks: Mapping[str, Any]) -> Path:
    """Writes ``docks.json``: each docking place's name and its piece's entry."""
    path = Path(out_dir) / DOCKS_NAME
    path.write_text(json.dumps(docks, indent=1, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    return path


def add_docks(out_dir: Path, manifest: Mapping[str, Any]) -> list[Path]:
    """Writes the piece of each kind of docking place the hull has and names it for every place; the files written (none without any)."""
    found = list(places(read_hardpoints(out_dir, manifest)))
    if not found:
        return []
    hull, radius = _hull(out_dir, manifest), om.hull_radius(manifest)
    written: list[Path] = []
    docks: dict[str, Any] = {}
    kinds: dict[tuple[Any, ...], dict[str, Any]] = {}
    for place in found:
        if place.kind not in kinds:
            v, f = cut(hull, place, radius)
            if len(f) == 0:
                raise ValueError(f"{manifest['asset_id']}: nothing of the hull lies round its docking place {place.name}")
            name = f"{manifest['asset_id']}_dock_{place.name}.glb"
            files, kinds[place.kind] = write_piece(out_dir, name, v, f)
            written += files
        docks[place.name] = kinds[place.kind]
    return [*written, write_docks(out_dir, docks)]


__all__ = ["DOCKS_NAME", "DOCK_VERSION", "Place", "add_docks", "clip", "cut", "frame", "one_sided", "places", "read_hardpoints", "write_docks", "write_piece"]
