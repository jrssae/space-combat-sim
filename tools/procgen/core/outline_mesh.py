"""The outline an unknown contact shows (Q176, Q181): the hull's big parts only, as a plain solid the HUD's depth outline runs on.

An unknown contact must not show what kind of ship it is, so its wireframe draws no lines inside the hull, only the outline of
its big parts. The game draws that outline from the depth of a solid (``wire_outline.gdshader``); this module makes the solid,
once per hull at build time, from the finished asset alone (every generator gets one without knowing):

* **Source.** Each mesh entry the game draws a wireframe from (the asset's ``mesh`` and every piece's): its wire mesh when it has
  one (``wire_mesh``), else its far mesh (a watertight skin, small parts already merged), else the mesh itself.
* **Big parts.** Vertices at the same place are one, so a seam is no cut; the triangles fall into connected parts, and a part
  whose box is less than ``SMALL_SHARE`` of the hull's radius across is dropped (aerials, turrets, greebles, loose plates).
* **Budget.** What is left is thinned to ``MAX_TRIANGLES`` (``decimate``): the outline is drawn about 150 to 500 pixels across.

The entry gains ``outline``: the file (``<source stem>_outline.glb``, beside the source, in the same frame), its triangles and
vertices. Only hulls that can be unknown get one (``wanted``): the catalogue's ships and capitals (with the pods a freighter
carries, ``pod.mesh``), the station and the display models (the cargo pod, the maintenance bot). ``python3 -m tools.procgen outline <asset_id>...`` adds them to assets already built.
"""

from __future__ import annotations

import json
from collections.abc import Iterable, Mapping
from pathlib import Path
from typing import Any

import numpy as np

from .decimate import decimate
from .glb import GlbPrimitive, read_glb, write_glb

OUTLINE_VERSION = 1  # bump when the outline of an unchanged hull changes
OUTLINE_SUFFIX = "outline"
SMALL_SHARE = 0.12  # a part narrower than this share of the hull's radius is left out
MAX_TRIANGLES = 3000
WELD_M = 0.001  # vertices nearer than about this are one
MATERIAL = "outline"
# The hulls that can be unknown beside the catalogue's: the station and the display models a mission sets out.
EXTRA_ASSETS = ("babylon5_station_ref", "cargo_pod_craft", "maintenance_bot")
CATALOGUE = Path(__file__).resolve().parents[3] / "data" / "ships" / "catalogue.json"
# Godot's import of the outline: one plain mesh, no levels of detail or shadow mesh (it is drawn small, for its depth only).
IMPORT_SIDECAR = ("[remap]\n\nimporter=\"scene\"\n\n[params]\n\nmeshes/generate_lods=false\nmeshes/create_shadow_meshes=false\n"
                  "meshes/light_baking=0\n")


def wanted(asset_id: str, catalogue: Path = CATALOGUE) -> bool:
    """Whether ``asset_id`` is a hull that can show as an unknown contact."""
    return asset_id in EXTRA_ASSETS or asset_id in catalogue_assets(catalogue)


def catalogue_assets(catalogue: Path = CATALOGUE) -> set[str]:
    """The asset of every ship and capital in the catalogue."""
    ships = json.loads(Path(catalogue).read_text(encoding="utf-8")).get("ships", [])
    return {str(ship["asset"]) for ship in ships if isinstance(ship, Mapping) and ship.get("asset")}


def mesh_entries(manifest: Mapping[str, Any]) -> list[dict[str, Any]]:
    """The mesh entries a wireframe is drawn from: the asset's own, its mounted pod's and each piece's, in that order."""
    out = []
    if isinstance(manifest.get("mesh"), dict) and manifest["mesh"].get("file"):
        out.append(manifest["mesh"])
    pod = manifest.get("pod")
    if isinstance(pod, dict) and isinstance(pod.get("mesh"), dict) and pod["mesh"].get("file"):
        out.append(pod["mesh"])
    for piece in (manifest.get("pieces") or {}).values():
        if isinstance(piece, dict) and isinstance(piece.get("mesh"), dict) and piece["mesh"].get("file"):
            out.append(piece["mesh"])
    return out


def hull_radius(manifest: Mapping[str, Any]) -> float:
    """Half the diagonal of the asset's box, m (the preview frames a hull by the same)."""
    lo = np.asarray(manifest["aabb_min"], dtype=float)
    hi = np.asarray(manifest["aabb_max"], dtype=float)
    return float(np.linalg.norm(hi - lo)) * 0.5


def read_triangles(path: Path) -> tuple[np.ndarray, np.ndarray]:
    """Every primitive of a ``.glb`` as one triangle list: ``(vertices, faces)``."""
    vertices: list[np.ndarray] = []
    faces: list[np.ndarray] = []
    base = 0
    for primitive in read_glb(path).primitives:
        vertices.append(np.asarray(primitive.positions, dtype=float))
        faces.append(np.asarray(primitive.indices, dtype=np.int64).reshape(-1, 3) + base)
        base += len(primitive.positions)
    if not vertices:
        return np.zeros((0, 3)), np.zeros((0, 3), dtype=np.int64)
    return np.concatenate(vertices), np.concatenate(faces)


def weld(vertices: np.ndarray, faces: np.ndarray, weld_m: float = WELD_M) -> tuple[np.ndarray, np.ndarray]:
    """Vertices within about ``weld_m`` of each other as one, and the triangles that do not collapse."""
    cells = np.round(np.asarray(vertices, dtype=float) / weld_m).astype(np.int64)
    _, first, inverse = np.unique(cells, axis=0, return_index=True, return_inverse=True)
    welded = inverse.reshape(-1)[faces]
    keep = (welded[:, 0] != welded[:, 1]) & (welded[:, 1] != welded[:, 2]) & (welded[:, 0] != welded[:, 2])
    return np.asarray(vertices, dtype=float)[first], welded[keep]


def parts(count: int, faces: np.ndarray) -> np.ndarray:
    """Each vertex's connected part, as the smallest vertex index in it."""
    label = np.arange(count, dtype=np.int64)
    if len(faces) == 0:
        return label
    while True:
        low = label[faces].min(axis=1)
        before = label.copy()
        for k in range(3):
            np.minimum.at(label, faces[:, k], low)
        label = label[label]  # pointer jumping: a long chain settles in few rounds
        if np.array_equal(label, before):
            return label


def big_parts(vertices: np.ndarray, faces: np.ndarray, min_span_m: float) -> np.ndarray:
    """The triangles of the parts whose box is at least ``min_span_m`` across (its diagonal)."""
    if len(faces) == 0:
        return faces
    label = parts(len(vertices), faces)
    used = np.unique(faces)
    lo = np.full((len(vertices), 3), np.inf)
    hi = np.full((len(vertices), 3), -np.inf)
    np.minimum.at(lo, label[used], vertices[used])
    np.maximum.at(hi, label[used], vertices[used])
    span = np.zeros(len(vertices))
    roots = np.unique(label[used])
    span[roots] = np.linalg.norm(hi[roots] - lo[roots], axis=1)
    return faces[span[label[faces[:, 0]]] >= min_span_m]


def compact(vertices: np.ndarray, faces: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Only the vertices the triangles use, renumbered in order."""
    used, inverse = np.unique(faces, return_inverse=True)
    return vertices[used], inverse.reshape(-1, 3)


def outline(vertices: np.ndarray, faces: np.ndarray, radius_m: float, max_triangles: int = MAX_TRIANGLES) -> tuple[np.ndarray, np.ndarray]:
    """The outline solid of a triangle list: welded, its small parts dropped, thinned to the budget."""
    v, f = weld(vertices, faces)
    f = big_parts(v, f, SMALL_SHARE * radius_m)
    if len(f) == 0:
        return np.zeros((0, 3)), np.zeros((0, 3), dtype=np.int64)
    v, f = compact(v, f)
    if len(f) > max_triangles:
        v, f = decimate(v, f, max_triangles)
        v, f = compact(v, f)
    return v, f


def normals(vertices: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """Area-weighted vertex normals (the solid is drawn unlit; the importer wants them)."""
    n = np.zeros_like(vertices)
    face = np.cross(vertices[faces[:, 1]] - vertices[faces[:, 0]], vertices[faces[:, 2]] - vertices[faces[:, 0]])
    for k in range(3):
        np.add.at(n, faces[:, k], face)
    length = np.linalg.norm(n, axis=1, keepdims=True)
    return np.where(length > 0.0, n / np.where(length > 0.0, length, 1.0), np.array([0.0, 1.0, 0.0]))


def _source(entry: Mapping[str, Any]) -> str:
    """The file an entry's outline is made from: its wire mesh (``wire_mesh``), else its far mesh (the last level), else its own."""
    if isinstance(entry.get("wire"), Mapping):
        return str(entry["wire"]["file"])
    lods = entry.get("lods") or []
    return str(lods[-1]["file"]) if lods and isinstance(lods[-1], Mapping) and lods[-1].get("file") else str(entry["file"])


def add_outline(out_dir: Path, entry: dict[str, Any], radius_m: float) -> Path | None:
    """Writes the outline of one mesh entry beside its source and records it in the entry; the file, or None for no big part."""
    source = _source(entry)
    vertices, faces = read_triangles(Path(out_dir) / source)
    v, f = outline(vertices, faces, radius_m)
    entry.pop("outline", None)
    if len(f) == 0:
        return None
    name = f"{Path(source).stem}_{OUTLINE_SUFFIX}.glb"
    path = Path(out_dir) / name
    primitive = GlbPrimitive(v, normals(v, f), np.zeros((len(v), 2)), f.reshape(-1), MATERIAL)
    write_glb(path, [primitive], Path(name).stem)
    path.with_name(name + ".import").write_text(IMPORT_SIDECAR, encoding="utf-8")
    entry["outline"] = {"file": name, "triangles": int(len(f)), "vertices": int(len(v)), "source": source,
                        "version": OUTLINE_VERSION}
    return path


def add_outlines(out_dir: Path, manifest: dict[str, Any]) -> list[Path]:
    """Every mesh entry's outline (``add_outline``), sized by the whole hull; the files written."""
    radius = hull_radius(manifest)
    written = []
    done: dict[str, Any] = {}  # source file -> its outline entry (a capital's hull and its first piece share one)
    for entry in mesh_entries(manifest):
        source = _source(entry)
        if source in done:
            entry.pop("outline", None)
            if done[source] is not None:
                entry["outline"] = dict(done[source])
            continue
        path = add_outline(out_dir, entry, radius)
        done[source] = entry.get("outline")
        if path is not None:
            written.append(path)
    return written


def files_of(manifest: Mapping[str, Any]) -> Iterable[str]:
    """The outline files a manifest names."""
    for entry in mesh_entries(manifest):
        if isinstance(entry.get("outline"), Mapping):
            yield str(entry["outline"]["file"])
