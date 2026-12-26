"""The gates a hull build passes every round (M10-T99; docs/howto-capital-ship.md, sections 5, 6, 8 and 10).

Each takes plain triangles or ``Mesh`` parts, so any capital, station or liner can call it from its tests or a review script:
  * one hull: no group of parts stands off the rest (``core/floating``);
  * bleed-through: pieces mostly buried in another part, and smooth shading across hard corners (``core/bleed``);
  * flicker: same-facing faces of different pieces within 2 cm, per level of detail (``core/coplanar``);
  * open skin: from no direction does the eye look through the back of a panel (``core/open_skin``);
  * a sliced hull's sections: neighbours' cut planes agree, no section too long to switch detail on its own, no flicker across
    a cut plane (Babylon 5's sections, M7-T19), none of the walls that hide a joint standing in the open;
  * the skin: metres a texel per region of the atlas, and the detail tile's contrast falling as its features grow;
  * turrets only on the model's own guns: every mount on a seat the generator exported, none on a painted mark (M10-T68);
  * no engine light painted in a nozzle: the game draws it, by the thrust; or, on a drive with no plume, all of it on the ``drive``
    surface, which the game dims with the thrust;
  * moving parts keep all their geometry: nothing of the fixed hull inside a rotor's swept volume, nothing of the rotor outside;
  * a bay's hall as drawn: nothing standing in its open space, no see-through gap in its walls, its depth (M10-T68).
"""
from __future__ import annotations

import json
from collections.abc import Callable, Iterable, Mapping, Sequence
from pathlib import Path

import numpy as np

from tools.procgen.core import bleed, coplanar, floating, open_skin
from tools.procgen.core import sections as cut_sections
from tools.procgen.core.geometry import Mesh

JOIN_TOLERANCE_M = 0.01  # how far two neighbours' cut planes may disagree: PieceSections.JOIN_TOLERANCE_M (src/rendering/piece_sections.gd)
SECTION_MAX_M = 1500.0  # a section longer than the near range (Babylon 5's props fade there) keeps one end at the wrong detail
CUT_BAND_M = 1.0  # how near a cut plane faces are taken for the flicker scan across it
SEAT_TOLERANCE_M = 0.05  # how far a turret's mount may stand from the seat of the gun the model shows
MARK_CLEAR_M = 2.0  # how far past a painted mark's edge a mount must stand
MARK_DEPTH_M = 20.0  # a mount this near a mark's panel (a house's height and more) stands on it
TEXT_WIDTH = 0.75  # a painted letter's width over its height; a ship's name is taken at NAME_CHARS letters
NAME_CHARS = 16
DRIVE_REACH = 3.0  # light this near an engine, in its radii, is the drive's
HALL_CLEAR_M = 0.5  # how far inside a hall's walls, deck, roof and back a drawn face counts as standing in its open space
HALL_RAYS = 96  # directions cast from each point inside a hall when looking for a see-through gap
ROTOR_TOLERANCE_M = 1.0  # how far a face may reach across a rotor's swept volume's boundary (an axle seated in its bearing)
BLOCK_SIZES = (8, 16, 32, 64, 128)  # the block sizes, in pixels of a 1 024 px tile, the contrast is measured at (the Nova review's)


def one_hull(parts: Iterable[np.ndarray], gap_m: float = 0.05) -> list[tuple[float, np.ndarray, np.ndarray, int]]:
    """The groups standing off the hull (distance, box corners, triangle count), worst first; empty for one connected hull."""
    return floating.loose_groups(np.concatenate(list(parts)), gap_m)


def bleed_scan(parts: Sequence[tuple[str, Mesh]], solids: Sequence[tuple[str, np.ndarray]] = ()) -> list[bleed.Finding]:
    """Balloon shading (smooth normals across hard corners) on every part, and with ``solids`` (closed parts' triangles), the
    pieces poking through them."""
    found = bleed.bulbous_parts(parts)
    if solids:
        pieces = [(f"{name}#{k}", name, mesh.vertices[mesh.faces][floating.parts(mesh.vertices[mesh.faces]) == k])
                  for name, mesh in parts for k in np.unique(floating.parts(mesh.vertices[mesh.faces]))]
        found += bleed.buried_pieces(pieces, solids)
    return found


def flicker_scan(levels: Mapping[str, Sequence[tuple[str, Mesh]]]) -> dict[str, list[coplanar.FlickerHit]]:
    """The flicker hits on each level of detail (``LOD0``, ``LOD1``, ``far``: whatever the caller has), each part split into its
    pieces. The final pass wants every list empty (section 10)."""
    return {level: coplanar.flicker_hits(parts, pieces=True) for level, parts in levels.items()}


def see_through(parts: Iterable[np.ndarray]) -> list[open_skin.Place]:
    """Where the eye looks through the hull, largest first: the nearest face is turned away from it, and the game does not draw a
    face's back (an overhang without an underside, a hollow whose inner walls were left out). Empty for a closed hull. A built
    asset's near and far mesh with its halls and turning pieces: ``python3 -m tools.procgen.core.open_skin <id>``."""
    return open_skin.open_places(np.concatenate(list(parts)))


def section_joins(sections: Sequence[Mapping], tol_m: float = JOIN_TOLERANCE_M) -> list[str]:
    """What is wrong with a sliced piece's section list (the manifest's ``mesh.sections``, bow to stern): neighbours whose cut planes
    disagree, an inner end left open, a section longer than ``SECTION_MAX_M``."""
    problems = []
    for k, s in enumerate(sections):
        z0, z1 = s.get("z0"), s.get("z1")
        if k > 0 and z0 is None or k < len(sections) - 1 and z1 is None:
            problems.append(f"{s['name']}: an inner end is open")
        if k > 0 and z0 is not None and sections[k - 1].get("z1") is not None and abs(float(z0) - float(sections[k - 1]["z1"])) > tol_m:
            problems.append(f"{sections[k - 1]['name']} / {s['name']}: cut planes {sections[k - 1]['z1']} and {z0} disagree")
        lo, hi = s.get("aabb_min"), s.get("aabb_max")
        if lo is not None and hi is not None and float(hi[2]) - float(lo[2]) > SECTION_MAX_M:
            problems.append(f"{s['name']}: {float(hi[2]) - float(lo[2]):.0f} m long, over {SECTION_MAX_M:.0f} m")
    return problems


def cut_plane_flicker(sections: Sequence[tuple[str, Mesh]], planes: Sequence[float], band_m: float = CUT_BAND_M) -> list[coplanar.FlickerHit]:
    """Flicker between neighbouring sections at their cut planes (z, in the piece's frame): each section's faces within ``band_m``
    of a plane, scanned against the others'."""
    hits = []
    for z in planes:
        near = []
        for name, mesh in sections:
            tris = mesh.vertices[mesh.faces]
            keep = np.abs(tris[:, :, 2].mean(1) - z) <= band_m
            if keep.any():
                n = int(keep.sum())
                near.append((name, Mesh(tris[keep].reshape(-1, 3), np.arange(3 * n).reshape(-1, 3), np.zeros(n, dtype=int), mesh.materials[:1])))
        if len(near) > 1:
            hits += coplanar.flicker_hits(near)
    return hits


def _area_outside(walls: np.ndarray, tris: np.ndarray) -> float:
    """How much (m2) of ``walls``, all in one plane across z, lies outside the closed shells ``tris``, or in one plane with an end of theirs."""
    if not len(walls):
        return 0.0
    weights = np.array([[1 / 3, 1 / 3, 1 / 3], [0.8, 0.1, 0.1], [0.1, 0.8, 0.1], [0.1, 0.1, 0.8], [0.45, 0.45, 0.1], [0.1, 0.45, 0.45], [0.45, 0.1, 0.45]])
    size = 0.5 * np.linalg.norm(np.cross(walls[:, 1] - walls[:, 0], walls[:, 2] - walls[:, 0]), axis=1)
    points = np.einsum("bk,tkc->tbc", weights, walls)
    inside = cut_sections.solid_of(tris)(points.reshape(-1, 3))
    return float((size * (~inside).reshape(points.shape[:2]).mean(axis=1)).sum())


def open_walls(tris: np.ndarray, planes: Sequence[float], held: bool = False) -> dict[float, float]:
    """How much (m2) of the walls hung at each cut plane of a sliced hull (``core/sections.skirts``) stands outside its solids. A wall
    reaches 6 m in from the border, so a cut through a bar thinner than that leaves it standing in the open beside the bar, in one plane
    with every other bar's. ``tris`` is the whole hull before it is cut, its parts closed; ``held``: its walls are held inside it
    (``capital.PieceSpec.walls_inside``). A plane through a bay's hall needs the build's own ``open_volume`` and is not judged here:
    :func:`walls_in_the_open` judges the files."""
    tris = np.asarray(tris, dtype=float)
    normals = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normals = np.repeat((normals / np.maximum(np.linalg.norm(normals, axis=1), 1e-12)[:, None])[:, None], 3, axis=1)
    solid = cut_sections.solid_of(tris) if held else None
    out = {}
    for z in planes:
        near = (tris[:, :, 2].min(axis=1) < z) & (tris[:, :, 2].max(axis=1) > z)
        cuts = cut_sections.cuts_from_planes(("fore", "aft"), (z,))
        halves = cut_sections.cut_corners(tris[near], normals[near], np.zeros((int(near.sum()), 3, 2)), np.zeros(int(near.sum()), dtype=np.int8), cuts)
        out[float(z)] = max(_area_outside(cut_sections.skirts(corners, [(z, side)], solid=solid).positions, tris)
                            for corners, side in zip(halves, (1.0, -1.0), strict=True))
    return out


def walls_in_the_open(folder: Path, tris: np.ndarray) -> dict[str, float]:
    """How much (m2) of the joint walls in each render section's file of the built hull in ``folder`` stands outside its solids, by section
    and cut (``"fore z0"``). ``tris`` is the whole hull, its parts closed, in the generator's frame."""
    from tools.procgen.core.glb import read_glb  # noqa: PLC0415
    from tools.refview import compare  # noqa: PLC0415

    mesh = compare.read_asset_manifest(folder)
    shift = np.asarray(mesh["centroid_offset"], dtype=float)
    out = {}
    for section in mesh["mesh"]["sections"]:
        hull = read_glb(folder / section["file"]).primitives[0]
        drawn = hull.positions.astype(float)[np.asarray(hull.indices).reshape(-1, 3)] + np.asarray(section["origin"])
        walls = drawn[len(drawn) - int(section["skirt_triangles"]):]  # they are written last
        for key in ("z0", "z1"):
            if section[key] is not None:
                mine = walls[np.abs(walls[:, :, 2] - section[key]).max(axis=1) < 2.0 * cut_sections.SKIRT_INSET_M]
                out[f"{section['name']} {key}"] = _area_outside(mine + shift, tris)
    return out


def metres_per_texel(tris: np.ndarray, uvs: np.ndarray, atlas_px: int, regions: Mapping[str, tuple[Sequence[float], Sequence[float]]]) -> dict[str, float]:
    """The area-weighted median metres a texel over each region's faces (a region: its box, ``(lo, hi)``; a face belongs to the
    region its middle lies in). ``tris`` (n, 3, 3) in metres, ``uvs`` (n, 3, 2) in the atlas's 0..1. A figure near 1 m on a hull
    seen at 50 m means its fine pattern must live in the detail tile, not the atlas (section 6)."""
    world = 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    e1, e2 = uvs[:, 1] - uvs[:, 0], uvs[:, 2] - uvs[:, 0]
    texels = 0.5 * np.abs(e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]) * atlas_px * atlas_px
    ok = (texels > 1e-9) & (world > 1e-9)
    m = np.sqrt(world[ok] / texels[ok])
    mid, w = tris[ok].mean(1), world[ok]
    out = {}
    for name, (lo, hi) in regions.items():
        inside = np.all((mid >= np.asarray(lo)) & (mid <= np.asarray(hi)), axis=1)
        if not inside.any():
            continue
        order = np.argsort(m[inside])
        cum = np.cumsum(w[inside][order])
        out[name] = round(float(m[inside][order][np.searchsorted(cum, 0.5 * cum[-1])]), 3)
    return out


def asset_texels(folder: Path, atlas_px: int | None = None) -> tuple[np.ndarray, np.ndarray, int]:
    """A built asset's faces and their atlas coordinates, for :func:`metres_per_texel`: every piece's mesh (its glb) in the asset's
    authored frame, and the atlas size from the manifest."""
    from tools.procgen.core.glb import read_glb  # noqa: PLC0415
    from tools.refview import compare  # noqa: PLC0415

    manifest = compare.read_asset_manifest(folder)
    offset = np.asarray(manifest.get("centroid_offset", (0.0, 0.0, 0.0)), float)
    files = compare.asset_pieces(manifest) or [(compare.asset_mesh_name(manifest), np.zeros(3))]
    tris, uvs = [], []
    for file, pivot in files:
        for p in read_glb(folder / file).primitives:
            idx = np.asarray(p.indices, dtype=np.int64).reshape(-1, 3)
            tris.append(np.asarray(p.positions, float)[idx] + offset + pivot)
            uvs.append(np.asarray(p.uv, float)[idx])
    px = atlas_px or int((manifest.get("mesh") or next(iter(manifest["pieces"].values()))["mesh"])["atlas_px"])
    return np.concatenate(tris), np.concatenate(uvs), px


def block_std_curve(img: np.ndarray, sizes: Sequence[int] = BLOCK_SIZES) -> dict[int, float]:
    """The detail tile's contrast by feature size: the std of its luminance averaged over blocks of each size. A tile whose
    contrast sits in fine features (lines, grain, chips) falls as the block grows; one of soft metre-sized rectangles does not,
    and reads as magnified pixels (the Omega's v4)."""
    lum = img[..., :3].mean(-1) if img.ndim == 3 else img
    lum = np.asarray(lum, float)
    out = {}
    for s in sizes:
        h, w = (lum.shape[0] // s) * s, (lum.shape[1] // s) * s
        if h == 0 or w == 0:
            break
        out[s] = float(lum[:h, :w].reshape(h // s, s, w // s, s).mean((1, 3)).std())
    return out


def contrast_ratio(curve: Mapping[int, float]) -> float:
    """The contrast at the biggest block over the finest's: the number the tile check reports."""
    sizes = sorted(curve)
    return curve[sizes[-1]] / curve[sizes[0]] if len(sizes) > 1 and curve[sizes[0]] > 0 else 1.0


TILE_RATIO_MAX = 0.6  # the Nova's tile measured 0.49 and reads sharp; the Omega's v4 tile 0.77 and read as big pixels


def falls_with_size(curve: Mapping[int, float], ratio: float = TILE_RATIO_MAX) -> bool:
    """Whether the tile's contrast falls as its features grow (section 6). A tile whose crisp plates are flat by design may stay
    over the bar (the Omega's approved v5 measures 0.62); report the ratio and say so."""
    return contrast_ratio(curve) <= ratio


def mounts_off_seats(hardpoints: Mapping, kinds: Sequence[str] = ("turret",), tol_m: float = SEAT_TOLERANCE_M) -> list[str]:
    """The mounts of ``kinds`` in a hull's ``hardpoints.json`` standing on no ``seats`` entry (a gun the model shows): empty
    when every turret is on one of the model's own guns (docs/howto-capital-ship.md, "Turrets only where the model has them")."""
    seats = np.array([s["position"] for s in hardpoints.get("seats", [])], dtype=float).reshape(-1, 3)
    out = []
    for w in hardpoints.get("weapons", []):
        if w["kind"] in kinds and (not len(seats) or float(np.linalg.norm(seats - np.asarray(w["position"]), axis=1).min()) > tol_m):
            out.append(w["name"])
    return out


def doubled_seats(hardpoints: Mapping, gap_m: float = 1.0) -> list[tuple[str, str]]:
    """Pairs of seats closer than ``gap_m``: one gun the model shows exported twice, so two turrets would be drawn on it."""
    seats = hardpoints.get("seats", [])
    return [(a["name"], b["name"]) for i, a in enumerate(seats) for b in seats[i + 1:]
            if float(np.linalg.norm(np.subtract(a["position"], b["position"]))) < gap_m]


def mounts_on_marks(hardpoints: Mapping) -> list[tuple[str, str]]:
    """(mount, mark) pairs where a weapon mount or a seat stands on a painted mark (a name board, an emblem, a sticker): within
    its panel's outline and :data:`MARK_CLEAR_M` beyond, and within :data:`MARK_DEPTH_M` of its plane."""
    points = [*hardpoints.get("weapons", []), *hardpoints.get("seats", [])]
    out = []
    for mark in hardpoints.get("marks", []):
        n, up = np.asarray(mark["normal"], dtype=float), np.asarray(mark["up"], dtype=float)
        side = np.cross(up, n)
        height = float(mark["height_m"])
        letters = NAME_CHARS if mark.get("text") == "name" else len(str(mark.get("text", "")))
        width = float(mark.get("width_m", height * TEXT_WIDTH * float(mark.get("stretch", 1.0)) * max(letters, 1)))
        for p in points:
            d = np.asarray(p["position"], dtype=float) - np.asarray(mark["position"], dtype=float)
            if (abs(float(d @ n)) < MARK_DEPTH_M and abs(float(d @ up)) < 0.5 * height + MARK_CLEAR_M
                    and abs(float(d @ side)) < 0.5 * width + MARK_CLEAR_M):
                out.append((p["name"], mark["name"]))
    return out


def _mouth_axes(exhaust: Sequence[float]) -> np.ndarray:
    """An engine mouth's width and height directions, the height as upright as the exhaust lets it be (``CapitalPlumes.seat_basis``)."""
    out = np.asarray(exhaust, float) / np.linalg.norm(exhaust)
    across = np.cross((0.0, 1.0, 0.0), out)
    across = across / np.linalg.norm(across) if np.linalg.norm(across) > 1e-3 else np.array([1.0, 0.0, 0.0])
    return np.stack([across, np.cross(out, across)])


def painted_engine_light(folder: Path, hardpoints: Mapping, limit: int = 8) -> dict[str, list[str]]:
    """The engines whose bell holds light in the hull's glow map, near and on the far mesh, by mesh file (the game draws an engine's
    light itself, so a coasting ship's nozzles must be dark). An engine without a ``throat`` is listed too: its bell is unknown."""
    from PIL import Image  # noqa: PLC0415

    from tools.procgen.core.glb import read_glb  # noqa: PLC0415
    from tools.refview import compare  # noqa: PLC0415

    mesh = compare.read_asset_manifest(folder)["pieces"]["hull"]["mesh"]
    maps = [(mesh["file"], next(s["emissive"] for s in mesh["surfaces"] if not s["blend"]))]
    maps += [(lod["file"], lod["file"].replace(".glb", "_emissive.png")) for lod in mesh.get("lods", [])]
    out = {}
    for file, emissive in maps:
        glow = np.asarray(Image.open(folder / emissive).convert("RGB")).max(axis=2)
        parts = [p for p in read_glb(folder / file).primitives if p.uv is not None]
        at = np.concatenate([np.asarray(p.positions, float)[np.asarray(p.indices).reshape(-1, 3)].mean(axis=1) for p in parts])
        uv = np.concatenate([np.asarray(p.uv, float)[np.asarray(p.indices).reshape(-1, 3)].mean(axis=1) for p in parts])
        texel = np.clip((uv * [glow.shape[1], glow.shape[0]]).astype(int), 0, [glow.shape[1] - 1, glow.shape[0] - 1])
        lit = []
        for engine in hardpoints["engines"]:
            throat = engine.get("throat")
            if throat is None:
                lit.append(f"{engine['name']}: no throat")
                continue
            inward = (at - engine["position"]) @ -np.asarray(engine["exhaust"], float)
            axes = _mouth_axes(engine["exhaust"])
            across = (at - engine["position"]) @ axes.T / throat["half_m"]
            inside = (inward > -0.1) & (inward < 1.2 * throat["depth_m"]) & (np.hypot(*across.T) < 1.0)
            if glow[texel[inside, 1], texel[inside, 0]].max(initial=0) > limit:
                lit.append(engine["name"])
        if lit:
            out[file] = lit
    return out


def drive_light(folder: Path, engines: Mapping[str, tuple[Sequence[float], float]], limit: int = 16) -> dict[str, dict[str, list[str]]]:
    """Where the glow round each of ``engines`` (name: place, radius) is painted, by mesh file, near and far: ``stuck`` lists the engines
    with light on a surface the game does not dim, ``drive`` those with light on the ``drive`` surface. Round is within
    :data:`DRIVE_REACH` radii; a face is lit when the middle of it holds more than ``limit`` of 255. Engines whose sections turn as a
    piece stand on its axis and light all of it: that piece alone is searched for them, each lit face for the nearest of them."""
    from PIL import Image  # noqa: PLC0415

    from tools.procgen.core.glb import read_glb  # noqa: PLC0415
    from tools.procgen.core.textured_mesh import DRIVE_SURFACE  # noqa: PLC0415
    from tools.refview import compare  # noqa: PLC0415

    manifest = compare.read_asset_manifest(folder)
    pieces = manifest.get("pieces", {})
    turning = {name: piece for name, piece in pieces.items() if piece.get("spin_rad_s")}
    listed = json.loads((folder / "hardpoints.json").read_text(encoding="utf-8")).get("engines", []) if turning else []
    held = {e["name"]: name for e in listed for name, piece in turning.items() if e["section"] in piece["sections"]}
    searched = [(manifest.get("mesh") or pieces["hull"]["mesh"], None)] if not held or set(engines) - set(held) else []
    searched += [(turning[name]["mesh"], name) for name in sorted(set(held.values()))]
    out = {}
    for mesh, piece in ((m, name) for near, name in searched for m in (near, *near.get("lods", []))):
        own = {name: at for name, at in engines.items() if held.get(name) == piece}
        pivot = np.asarray(turning[piece]["pivot"] if piece else (0.0, 0.0, 0.0), float)
        glow = np.asarray(Image.open(folder / next(s["emissive"] for s in mesh["surfaces"] if not s.get("blend"))).convert("RGB")).max(axis=2)
        found: dict[str, list[str]] = {"stuck": [], "drive": []}
        for p in read_glb(folder / mesh["file"]).primitives:
            if p.uv is None or not len(p.indices):
                continue
            corners = np.asarray(p.indices).reshape(-1, 3)
            at, uv = (np.asarray(values, float)[corners].mean(axis=1) for values in (p.positions, p.uv))
            texel = np.clip((uv * glow.shape[::-1]).astype(int), 0, np.array(glow.shape[::-1]) - 1)
            lit = at[glow[texel[:, 1], texel[:, 0]] > limit] + pivot
            if not len(lit):
                continue
            away = {name: np.linalg.norm(lit - place, axis=1) for name, (place, _) in own.items()}
            for name, (_, radius) in own.items():
                if (away[name] <= np.min(list(away.values()), axis=0)).any() if piece else away[name].min() < DRIVE_REACH * radius:
                    found["drive" if p.material.startswith(DRIVE_SURFACE) else "stuck"].append(name)
        out[mesh["file"]] = found
    return out


def rotor_strays(parts: Sequence[tuple[str, str, np.ndarray]], rotor_sections: Sequence[str], depth: Callable[[np.ndarray], np.ndarray],
                 tol_m: float = ROTOR_TOLERANCE_M) -> list[str]:
    """The parts that would not turn as they should: a fixed part's faces inside a rotor's swept volume (they stand still while
    the rotor turns round them), or a rotor part's faces outside it. ``parts`` are (name, section, triangles); ``depth`` gives
    points' depth inside the swept volume (negative outside)."""
    out = []
    for name, section, tris in parts:
        d = depth(np.asarray(tris, dtype=float).reshape(-1, 3, 3).mean(1))
        stray = int((d < -tol_m).sum()) if section in rotor_sections else int((d > tol_m).sum())
        if stray:
            where = "outside" if section in rotor_sections else "inside"
            out.append(f"{name} ({section}): {stray} faces {where} the rotor's swept volume")
    return out


def hall_box(bay: Mapping) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A built bay's hall (its hardpoint in ``hardpoints.json``) as a box: centre, axes (across, up, out of the mouth, as rows) and
    half sizes, as ``capital_bays.hall_of`` lays it out."""
    w, h = (float(v) for v in bay["mouth_m"])
    depth = float(bay["depth_m"])
    out, up = np.asarray(bay["forward"], dtype=float), np.asarray(bay["up"], dtype=float)
    centre = np.asarray(bay["exit"], dtype=float) + up * (h / 6.0) - out * (0.5 * depth)
    return centre, np.array([np.cross(up, out), up, out]), np.array([0.5 * w, 0.5 * h, 0.5 * depth])


def hall_strays(tris: np.ndarray, bay: Mapping, clear_m: float = HALL_CLEAR_M) -> int:
    """How many of the hull's faces drawn outside the interior layer (``tris``; the hall's own faces are on it) stand in a hall's
    open space, short of its walls, deck, roof and back by ``clear_m`` and behind its mouth: a section's skirt across the hall
    read as a striped frame there (M10-T68)."""
    centre, axes, half = hall_box(bay)
    local = (np.asarray(tris, dtype=float).reshape(-1, 3, 3).mean(1) - centre) @ axes.T
    return int(np.all(np.abs(local) < half - clear_m, axis=1).sum())


def _first_front_hit(tris: np.ndarray, origin: np.ndarray, dirs: np.ndarray) -> np.ndarray:
    """The distance along each ray to the nearest face turned toward it (the game culls back faces); inf where none."""
    v0, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    facing = np.cross(e1, e2)
    s = origin - v0
    q = np.cross(s, e1)
    out = np.full(len(dirs), np.inf)
    for k, d in enumerate(dirs):
        p = np.cross(d, e2)
        det = (e1 * p).sum(1)
        ok = (np.abs(det) > 1e-12) & (facing @ d < 0.0)
        inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
        u, v, t = (s * p).sum(1) * inv, (q @ d) * inv, (q * e2).sum(1) * inv
        hit = ok & (u >= -1e-7) & (v >= -1e-7) & (u + v <= 1.0 + 1e-7) & (t > 1e-4)
        if hit.any():
            out[k] = float(t[hit].min())
    return out


def hall_leaks(tris: np.ndarray, bay: Mapping, step_m: float = 15.0, rays: int = HALL_RAYS,
               origins: Sequence[Sequence[float]] = ()) -> list[tuple[list[float], list[float]]]:
    """See-through gaps in a hall's walls: rays cast every way from points through the hall (and from ``origins``, more points
    where a gap is likeliest, such as by a section's cut) that meet no face turned toward them and do not leave by the mouth, as
    (point, direction). Empty for a hall closed but for its mouth."""
    centre, axes, half = hall_box(bay)
    tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
    dirs = np.random.default_rng(1).normal(size=(rays, 3))
    dirs /= np.linalg.norm(dirs, axis=1, keepdims=True)
    reach = float(np.linalg.norm(half)) * 2.0 + 50.0
    local = (tris.mean(1) - centre) @ axes.T
    tris = tris[np.all(np.abs(local) < half + reach, axis=1)]
    margin = min(5.0, 0.5 * half[2])
    grid = [centre + axes.T @ np.array([x, y, z]) for z in np.arange(half[2] - margin, -half[2] + margin - 1e-9, -step_m)
            for x in (-0.75 * half[0], 0.0, 0.75 * half[0]) for y in (-0.6 * half[1], 0.6 * half[1])]
    leaks = []
    for origin in [*grid, *(np.asarray(o, dtype=float) for o in origins)]:
        here = (origin - centre) @ axes.T  # hall frame: the mouth is the face at +half on the out axis
        for k in np.flatnonzero(~np.isfinite(_first_front_hit(tris, origin, dirs))):
            d = axes @ dirs[k]
            if d[2] > 0.0:
                at = here + (half[2] - here[2]) / d[2] * d
                if abs(at[0]) <= half[0] and abs(at[1]) <= half[1]:
                    continue
            leaks.append((origin.round(2).tolist(), dirs[k].round(3).tolist()))
    return leaks


def hall_depth(tris: np.ndarray, bay: Mapping) -> float:
    """How deep the hall is as drawn: from its mouth to the nearest face met going in, the least over a 3 by 3 grid across it."""
    centre, axes, half = hall_box(bay)
    tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
    inward = -axes[2]
    hits = [_first_front_hit(tris, centre + axes.T @ np.array([x * half[0], y * half[1], half[2] - 0.5]), inward[None])[0] + 0.5
            for x in (-0.75, 0.0, 0.75) for y in (-0.6, 0.0, 0.6)]
    return float(min(hits))
