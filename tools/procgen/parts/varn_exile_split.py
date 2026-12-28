"""The ships the exile ship comes apart into (``varn_exile_hull.PIECES``), cut out of its finished asset.

The two lower ones, ``<out>/corner`` and ``<out>/bridge``, are whole capitals to the game: a manifest and hardpoints of their own, in a
frame of their own about their middle. The upper half stays the ship itself: ``<out>/parted`` holds what is left of the hull without one of
the lower two and without both, meshes alone in the whole ship's frame. All of them wear the whole ship's maps, so nothing changes on the
hull as it parts, and no picture is in memory twice. The frames lie whole tiles of the plating apart for the same reason.

The whole ship's hardpoints get a cradle for each of the lower two: where it hangs joined, which sections are its own, and its share of
the hull, the mass and the turning.
"""

from __future__ import annotations

import copy
import json
import math
from collections.abc import Iterable, Mapping
from pathlib import Path
from typing import Any

import numpy as np

from ..core import crossing, outline_mesh
from ..core.glb import GlbPrimitive, read_glb, write_glb
from ..core.capital import HARDPOINTS_NAME
from ..core.manifest import write_manifest
from . import varn_exile_hull as hull

UPPER, PARTED = "upper", "parted"
LOWER = ("corner", "bridge")
# The way each lower ship leaves the others, and how far below it comes home from (m).
OUT = {"corner": (0.6, -0.8, 0.0), "bridge": (-0.6, -0.8, 0.0)}
APPROACH_M = 260.0
MAP_KEYS = ("albedo", "normal", "orm", "emissive")
Placed = list[Any]


def _place(at: Iterable[float], by: np.ndarray) -> list[float]:
    return [round(float(v), 5) for v in np.asarray(list(at), dtype=float) - by]


def _soup(primitives: Iterable[GlbPrimitive]) -> np.ndarray:
    return np.concatenate([p.positions[p.indices].reshape(-1, 3, 3) for p in primitives]).astype(float)


def _joined(parts: Iterable[tuple[list[GlbPrimitive], np.ndarray]]) -> list[GlbPrimitive]:
    """One mesh of several, each moved ``by`` its own way: one primitive a material."""
    by_material: dict[str, list[tuple[GlbPrimitive, np.ndarray]]] = {}
    for primitives, by in parts:
        for p in primitives:
            by_material.setdefault(p.material, []).append((p, by))
    out = []
    for material, own in by_material.items():
        starts = np.cumsum([0, *(len(p.positions) for p, _ in own)])
        out.append(GlbPrimitive(
            np.concatenate([p.positions + by for p, by in own]).astype(np.float32), np.concatenate([p.normals for p, _ in own]), np.concatenate([p.uv for p, _ in own]),
            np.concatenate([p.indices.astype(np.int64) + s for (p, _), s in zip(own, starts, strict=False)]).astype(np.uint32), material, own[0][0].base_color,
        ))
    return out


def _chunk_parts(out_dir: Path, chunk: Mapping[str, Any]) -> list[tuple[list[GlbPrimitive], np.ndarray]]:
    """A section's drawn faces, fragment by fragment, each with its place in the whole ship's frame."""
    return [(read_glb(out_dir / entry["mesh"]).primitives, np.asarray(entry["offset"], dtype=float)) for entry in (chunk, *chunk.get("fragments", []))]


def _nearest_owner(points: np.ndarray, faces: dict[str, np.ndarray]) -> np.ndarray:
    """The piece whose drawn faces' middles lie nearest each of ``points``."""
    names = list(faces)
    reach = []
    for name in names:
        middles = faces[name].mean(axis=1).astype(np.float32)
        best = [((middles[None] - block[:, None]) ** 2).sum(axis=2).min(axis=1) for block in np.array_split(points.astype(np.float32), max(1, len(points) // 200))]
        reach.append(np.concatenate(best))
    return np.array(names)[np.argmin(np.stack(reach), axis=0)]


def _shells(soup: np.ndarray) -> np.ndarray:
    """The number of the closed shell each face belongs to: faces that share a corner are one."""
    _, at = np.unique(np.round(soup.reshape(-1, 3), 3), axis=0, return_inverse=True)
    corners = at.reshape(-1, 3)
    label = np.arange(int(corners.max()) + 1)
    while True:
        low = label[corners].min(axis=1)
        new = label.copy()
        np.minimum.at(new, corners.ravel(), np.repeat(low, 3))
        new = new[new]
        if np.array_equal(new, label):
            return label[corners[:, 0]]
        label = new


def _far_parts(primitives: list[GlbPrimitive], faces: dict[str, np.ndarray]) -> dict[str, list[GlbPrimitive]]:
    """The far mesh cut in the three: every shell of it goes whole to the piece most of its faces lie on."""
    soup = _soup(primitives)
    owner = _nearest_owner(soup.mean(axis=1), faces)
    shell = _shells(soup)
    names = np.array(list(faces))
    votes = np.zeros((int(shell.max()) + 1, len(names)), dtype=int)
    np.add.at(votes, (shell, np.searchsorted(np.sort(names), owner)), 1)
    whose = np.sort(names)[votes.argmax(axis=1)][shell]
    out: dict[str, list[GlbPrimitive]] = {name: [] for name in faces}
    first = 0
    for p in primitives:
        count = len(p.indices) // 3
        for name in faces:
            kept = p.indices.reshape(-1, 3)[whose[first : first + count] == name]
            if len(kept):
                used, index = np.unique(kept, return_inverse=True)
                out[name].append(GlbPrimitive(p.positions[used], p.normals[used], p.uv[used], index.reshape(-1).astype(np.uint32), p.material, p.base_color))
        first += count
    return out


def _with_whole_maps(surfaces: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The surfaces with their maps in the whole ship's folder, one up."""
    out = copy.deepcopy(surfaces)
    for surface in out:
        for table in (surface, surface.get("world_detail", {}), *surface.get("detail", {}).values()):
            for key in MAP_KEYS:
                if key in table:
                    table[key] = f"../{table[key]}"
    return out


def _mesh_entry(out_dir: Path, stem: str, whole: Mapping[str, Any], near: list[GlbPrimitive], far: list[GlbPrimitive]) -> dict[str, Any]:
    """Writes a piece's near and far mesh; its ``mesh`` section, as the whole ship's is."""

    def entry(of: Mapping[str, Any], primitives: list[GlbPrimitive], file: str) -> dict[str, Any]:
        write_glb(out_dir / file, primitives, file.removesuffix(".glb"))
        points = np.concatenate([p.positions for p in primitives])
        made = {k: copy.deepcopy(v) for k, v in of.items() if k not in ("lods", "outline", "outline_iou", "surfaces")}
        used = {p.material for p in primitives}
        return {**made, "file": file, "triangles": sum(len(p.indices) // 3 for p in primitives), "vertices": len(points),
                "aabb_min": _place(points.min(axis=0), np.zeros(3)), "aabb_max": _place(points.max(axis=0), np.zeros(3)),
                "surfaces": _with_whole_maps([s for s in of["surfaces"] if s["name"] in used])}

    made = entry(whole, near, f"{stem}.glb")
    made["lods"] = [entry(whole["lods"][0], far, f"{stem}_far.glb")]
    return made


def _moved_collision(piece: Mapping[str, Any], by: np.ndarray) -> dict[str, Any]:
    out = copy.deepcopy(dict(piece))
    out["aabb_min"], out["aabb_max"] = _place(out["aabb_min"], by), _place(out["aabb_max"], by)
    out["bound"]["center"] = _place(out["bound"]["center"], by)
    for shape in out["shapes"]:
        if "points" in shape:
            shape["points"] = [_place(p, by) for p in shape["points"]]
        if "position" in shape:
            shape["position"] = _place(shape["position"], by)
    for volume in out["hit_volumes"]:
        volume["position"] = _place(volume["position"], by)
    return out


def _moved_chunk(chunk: Mapping[str, Any], by: np.ndarray) -> dict[str, Any]:
    out = copy.deepcopy(dict(chunk))
    out["joint"] = _place(out["joint"], by)
    for entry in (out, *out.get("fragments", [])):
        entry["offset"] = _place(entry["offset"], by)
        entry["mesh"] = f"../{entry['mesh']}"
        if "obj" in entry:
            entry["obj"] = f"../{entry['obj']}"
    return out


def _body(soup: np.ndarray, kg_m2: float, about: np.ndarray) -> tuple[float, np.ndarray]:
    """The mass of a skin of ``kg_m2`` and its turning about ``about``, along the three axes."""
    cross = np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0])
    mass = 0.5 * np.sqrt((cross * cross).sum(axis=1)) * kg_m2
    q = (soup.mean(axis=1) - about) ** 2
    return float(mass.sum()), np.array([(mass * (q[:, 1] + q[:, 2])).sum(), (mass * (q[:, 0] + q[:, 2])).sum(), (mass * (q[:, 0] + q[:, 1])).sum()])


def _middle(soup: np.ndarray) -> np.ndarray:
    """The middle of a skin's mass."""
    cross = np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0])
    area = np.sqrt((cross * cross).sum(axis=1))
    return (soup.mean(axis=1) * area[:, None]).sum(axis=0) / area.sum()


def _write_parted(folder: Path, whole: Mapping[str, Any], near: Mapping[str, list[GlbPrimitive]], far: Mapping[str, list[GlbPrimitive]]) -> list[Path]:
    """What is left of the hull once one of the lower ships is gone, or both: a mesh for each, named by the pieces it still has."""
    folder.mkdir(exist_ok=True)
    pieces, written = {}, []
    for names in ((UPPER,), *((UPPER, name) for name in LOWER)):
        key = "_".join(names)
        meshes = [_joined([(primitives[name], np.zeros(3)) for name in names]) for primitives in (near, far)]
        mesh = _mesh_entry(folder, f"varn_exile_{key}", whole["mesh"], *meshes)
        pieces[key] = {"mesh": mesh, "aabb_min": mesh["aabb_min"], "aabb_max": mesh["aabb_max"]}
        written += [folder / mesh["file"], folder / mesh["lods"][0]["file"]]
    path = folder / "manifest.json"
    path.write_text(json.dumps({"asset_id": "varn_exile/parted", "pieces": pieces}, indent=2) + "\n", encoding="utf-8", newline="\n")
    return [*written, path]


def frame_of(soup: np.ndarray, tile_m: float) -> np.ndarray:
    """A piece's own origin in the whole ship's frame: the middle of its box, to the nearest whole tile of the plating."""
    points = soup.reshape(-1, 3)
    return np.round(0.5 * (points.min(axis=0) + points.max(axis=0)) / tile_m) * tile_m


def _hardpoints(whole: Mapping[str, Any], name: str, sections: tuple[str, ...], by: np.ndarray, soup: np.ndarray, mass: float, inertia: np.ndarray) -> dict[str, Any]:
    lo, hi = soup.reshape(-1, 3).min(axis=0), soup.reshape(-1, 3).max(axis=0)
    size = hi - lo
    out: dict[str, Any] = {k: copy.deepcopy(whole[k]) for k in ("generator_version", "frame", "units", "muzzles", "rcs", "collision", "turrets", "bays", "marks", "rotors", "chunks_grouped")}
    out |= {"asset_id": f"varn_exile/{name}", "length_m": round(float(size[2]), 3), "span_m": round(float(size[0]), 3), "height_m": round(float(size[1]), 3)}
    out |= {"mass_kg": round(mass, 1), "inertia_estimate_kg_m2": [round(float(v), 1) for v in inertia], "center_of_mass": _place(_middle(soup), np.zeros(3))}
    for key in ("weapons", "engines", "lights", "seats"):
        out[key] = [{**copy.deepcopy(entry), "position": _place(entry["position"], by)} for entry in whole[key] if entry["section"] in sections]
    drives = {e["name"] for e in out["engines"]}
    out["pods"] = [{**copy.deepcopy(p), "center": _place(p["center"], by), "main": {**p["main"], "position": _place(p["main"]["position"], by)}} for p in whole["pods"] if p["name"] in drives]
    for engine in out["engines"]:
        engine["share"] = round(1.0 / len(drives), 6)
    out["nav_lights"] = {}
    ahead = float(lo[2]) - 6.0
    out["cockpit_camera"] = {"position": [0.0, 0.0, round(ahead, 3)], "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]}
    out["chase_anchor"] = {"position": [0.0, round(0.7 * float(size[1]), 3), round(1.2 * float(size[2]), 3)]}
    out["chunks"] = [_moved_chunk(c, by) for c in whole["chunks"] if c["name"] in sections]
    crossing.fill(out["weapons"], soup)
    return out


def _manifest(whole: Mapping[str, Any], name: str, sections: tuple[str, ...], by: np.ndarray, mesh: dict[str, Any]) -> dict[str, Any]:
    lo, hi = np.asarray(mesh["aabb_min"]), np.asarray(mesh["aabb_max"])
    total = math.fsum(s["hull_share"] for s in whole["sections"] if s["name"] in sections)
    own = [{**copy.deepcopy(s), "hull_share": round(s["hull_share"] / total, 9), "aabb_min": _place(s["aabb_min"], by), "aabb_max": _place(s["aabb_max"], by)}
           for s in whole["sections"] if s["name"] in sections]
    out = {k: copy.deepcopy(whole[k]) for k in ("generator_version", "seed", "frame", "units", "surface_spacing_m", "budget", "skin")}
    middle = 0.5 * (lo + hi)
    return out | {
        "asset_id": f"varn_exile/{name}", "aabb_min": _place(lo, np.zeros(3)), "aabb_max": _place(hi, np.zeros(3)), "centroid_offset": _place(whole["centroid_offset"], -by),
        "files": {"mesh": mesh["file"], "hardpoints": HARDPOINTS_NAME}, "mesh": mesh,
        "pieces": {"hull": {"mesh": copy.deepcopy(mesh), "aabb_min": _place(lo, np.zeros(3)), "aabb_max": _place(hi, np.zeros(3)), "sections": list(sections)}},
        "sections": own, "chunks": [s["name"] for s in own], "dimensions_m": {"length": round(float(hi[2] - lo[2]), 3), "span": round(float(hi[0] - lo[0]), 3), "height": round(float(hi[1] - lo[1]), 3)},
        "far": {**copy.deepcopy(whole["far"]), "centre": _place(middle, np.zeros(3)), "radius_m": round(0.5 * float(np.linalg.norm(hi - lo)), 3)},
        "collision": {**{k: whole["collision"][k] for k in ("max_shapes", "max_hull_points")}, "pieces": [_moved_collision(p, by) for p in whole["collision"]["pieces"] if p["name"] in sections]},
    }  # fmt: skip


def split(out_dir: Path) -> list[Path]:
    """Writes the three folders from the finished asset in ``out_dir`` and the cradles into its hardpoints; the files written."""
    whole = json.loads((out_dir / "manifest.json").read_text(encoding="utf-8"))
    points = json.loads((out_dir / HARDPOINTS_NAME).read_text(encoding="utf-8"))
    chunks = {c["name"]: c for c in points["chunks"]}
    near = {name: _joined(part for s in sections for part in _chunk_parts(out_dir, chunks[s])) for name, sections in hull.PIECES.items()}
    faces = {name: _soup(primitives) for name, primitives in near.items()}
    far = _far_parts(read_glb(out_dir / whole["mesh"]["lods"][0]["file"]).primitives, faces)
    tile_m = float(whole["mesh"]["surfaces"][0]["world_detail"]["tile_m"])
    skin = np.concatenate(list(faces.values()))
    kg_m2 = float(points["mass_kg"]) / _body(skin, 1.0, np.zeros(3))[0]
    # The skin says how the turning is shared; how much there is of it, the finished ship says.
    trim = np.asarray(points["inertia_estimate_kg_m2"]) / _body(skin, kg_m2, np.zeros(3))[1]
    share = {s["name"]: s["hull_share"] for s in whole["sections"]}
    written = _write_parted(out_dir / PARTED, whole, near, far)
    cradles = []
    for name in LOWER:
        folder = out_dir / name
        folder.mkdir(exist_ok=True)
        sections = hull.PIECES[name]
        by = frame_of(faces[name], tile_m)
        mesh = _mesh_entry(folder, f"varn_exile_{name}", whole["mesh"], *(_joined([(primitives[name], -by)]) for primitives in (near, far)))
        soup = faces[name] - by
        mass, inertia = _body(soup, kg_m2, np.zeros(3))
        own = _hardpoints(points, name, sections, by, soup, mass, inertia * trim)
        (folder / HARDPOINTS_NAME).write_text(json.dumps(own, indent=2) + "\n", encoding="utf-8", newline="\n")
        manifest = _manifest(whole, name, sections, by, mesh)
        written += [folder / mesh["file"], folder / mesh["lods"][0]["file"], folder / HARDPOINTS_NAME, *outline_mesh.add_outlines(folder, manifest)]
        written.append(write_manifest(folder, manifest))
        at_joint = _body(faces[name], kg_m2, np.zeros(3))[1] * trim
        middle = _middle(faces[name])
        cradles.append({
            "name": name, "craft": f"varn_exile_{name}", "joined": True, "sections": list(sections), "section": "", "position": [round(float(v), 3) for v in by],
            "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0], "release": list(OUT[name]), "approach_from": [round(float(v), 3) for v in by + APPROACH_M * np.asarray(OUT[name])],
            "hull_share": round(math.fsum(share[s] for s in sections), 9), "mass_kg": round(mass, 1), "inertia_kg_m2": [round(float(v), 1) for v in at_joint],
            "center_of_mass": [round(float(v), 3) for v in middle],
        })  # fmt: skip
    points["cradles"] = cradles
    (out_dir / HARDPOINTS_NAME).write_text(json.dumps(points, indent=2) + "\n", encoding="utf-8", newline="\n")
    return written


__all__ = ["LOWER", "PARTED", "UPPER", "frame_of", "split"]
