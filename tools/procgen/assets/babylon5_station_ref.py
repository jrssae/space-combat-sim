"""``babylon5_station_ref``: the Babylon 5 station built from a reference model, the game's only Babylon 5.

The model is Chris Kuhn's "Babylon 5 Station" (CC0), in ``assets/source/babylon5_classic`` under Git LFS. Where the file there is
still an LFS pointer (a clone without ``git lfs``), or without Pillow, which reads its textures, the asset is left out of ``list``
and ``build all``, and only that.

The output follows the contract of the 8 km station it replaced: two pieces, ``drum`` (turning, its node on the long axis) and ``frame``, each
cut into the same named sections and grouped into the same tiers, with a far mesh each. What differs:

* the size: the wide cylinder behind the Cobra arms is 5 miles (``parts/station_ref.WIDE_CYLINDER_M``), about 20.5 km overall;
* the cut planes, at this model's joints, and loose parts that stay whole (``parts/station_ref.py``);
* one atlas per piece, the model's own maps side by side (``parts/station_ref_maps.py``), which all of the piece's tiers draw with,
  the hull's colour maps repainted after the T24 references (``HULL_PAINT``);
* the Cobra bays (``parts/station_ref_cobra.py``): the six launch hatches an arm opened, with sawtooth doors set into them and a
  launch hall behind, as props of the drum's waist section; the docking doors are shut;
* the defense grid's bays (``parts/station_ref_grid_bays.py``): an opening cut in the frame's skin for every mount of
  ``data/station/grid_mounts.json``, the frame's ``grid_bays`` entry saying what each cut did;
* faces the model draws twice in one plane, which would flicker: the hidden one loses the part the other covers, and of a surface
  one part holds twice (the shut Cobra hatch's panel) the later copy goes (``core/hidden_faces``, each piece's ``hidden_faces``
  entry saying how much went);
* the collision shapes (``parts/station_ref_collision.py``) and the hardpoints (``parts/station_ref_points.py``) are measured from the
  model at build time, under the 8 km station's names;
* far away: one far level per piece from 20 km (``FAR_FROM_M``), drawn with the hull's shader and smooth normals so the swap does
  not show, and a far coarser mesh (``mesh.wire``) the HUD's wireframe and the unknown contact's outline are drawn from; the ORM
  maps (occlusion, roughness, metal) at half the color map's size; and each section's shadow cast from a lighter level of its own
  (``mesh.shadow_lod_m``, ``ShadowLod`` in the game).
"""

from __future__ import annotations

import importlib.util
from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any

import numpy as np

from ..core import collision as col
from ..core import wire_mesh
from ..core.color import srgb_to_linear
from ..core.context import REPO_ROOT, AssetOutputs, BuildContext
from ..core.far_backing import with_backs
from ..core.far_levels import FarLevel
from ..core.far_mesh import FarCare, Samples, add_far_meshes, far_from_m, far_shape, far_triangles, piece_shares
from ..core.fbx import FbxMesh, read_meshes
from ..core.glb import write_glb
from ..core.image import write_png
from ..core.manifest import build_manifest, write_manifest
from ..core.near_props import write_props
from ..core.sections import INTERIOR, OPAQUE, SectionCorners, SectionCut, _primitive, cut_corners, cuts_from_planes, write_section
from ..core.silhouette import far_section
from ..core.textured_mesh import MAP_KEYS, import_sidecar, shrink_map
from ..parts import station_ref as ref
from ..parts import station_ref_cargo_doors as cargo_doors
from ..parts import station_ref_cobra as cobra
from ..parts import station_ref_collision as rc
from ..parts import station_ref_docking as docking
from ..parts import station_ref_grid_bays as grid_bays
from ..parts import station_ref_maps as maps_
from ..parts import station_ref_points as rp
from ..parts.station_frames import Frames
from ..parts.station_tiers import DRUM_SECTIONS, DRUM_TIERS, FRAME_SECTIONS, FRAME_TIERS

ASSET_ID = "babylon5_station_ref"
GENERATOR_VERSION = 12
SOURCE = {"model": "Babylon 5 Station", "author": "Chris Kuhn", "license": "CC0"}
MODEL_DIR = REPO_ROOT / "assets" / "source" / "babylon5_classic"
MODEL_FILE = MODEL_DIR / "Babylon5FBX.fbx"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
LENGTH_M = ref.LENGTH_M
ORIGIN = np.array([0.0, 0.0, 0.5 * LENGTH_M])  # the asset's origin in the station frame: on the axis, half way along
DRUM_CENTRE = np.array([0.0, 0.0, ref.DRUM_MIDDLE_Z])  # the drum's pivot: on the axis, half way along the drum

# Where each section ends and the next begins, at the model's joints, with the plane the 8 km station has there. Both are on an 8 km
# long station, z aft from the bow tip, so they compare; ``planes_m`` scales them to this one.
PLANES_LENGTH_M = 8000.0
DRUM_PLANES_8K = {  # the section that ends there: (this model, the 8 km station)
    "aperture": (650.0, 560.0), "sphere_fore": (750.0, 750.0), "sphere_aft": (1053.0, 945.0), "waist": (1310.0, 1340.0),
    "fwd_body": (1692.0, 1692.0), "fwd_band": (2140.0, 2348.0), "green_1": (2490.0, 2840.0), "green_2": (2840.0, 3340.0),
    "green_band": (3340.0, 3800.0), "green_3": (3710.0, 4290.0), "green_4": (4050.0, 4782.0),
}
FRAME_PLANES_8K = {
    "bow": (400.0, 420.0), "bow_ring": (620.0, 700.0), "spine_sphere": (1300.0, 1300.0), "ramp": (1650.0, 1725.0),
    "radiators": (2580.0, 2340.0), "cargo_1": (2925.0, 3068.0), "cargo_2": (3245.0, 3577.0), "cargo_3": (3590.0, 4087.0),
    "vanes_1": (4110.0, 4585.0), "vanes_2": (4450.0, 5030.0), "vanes_3": (4760.0, 5460.0), "hub": (4975.0, 5735.0),
    "cone": (5560.0, 6360.0), "truss": (6653.0, 7110.0), "torus_shaft": (7680.0, 7704.0),
}

# The hull's paint, from the T24 references: the model's grey three times as bright and its blue a violet blue, which reads blue
# in the shade and violet in the warm sun, as the references do. The Cobra bays' map, lit white by its floods, brightens less;
# their doors' panelling takes the same paint. The solar panels keep their own colours.
# In the show a broad white glint slides over the blue bands and breaks up plate by plate, over the plates the map draws: about half
# of them are lacquered, their neighbours dull. The grey is matte.
BAND_GLOSS = maps_.Gloss(spec=(0.19, 0.34), rough=(0.85, 0.42))
HULL_PAINT = maps_.Paint(gain=3.0, hue=246.0, sat=0.38, blue_share=0.8, gloss=BAND_GLOSS)
BAY_PAINT = maps_.Paint(gain=1.5, hue=246.0, sat=0.38, blue_share=0.8)

# The atlases: the model's maps at their own size. The widest cell is padded to a multiple of 2 048 so every mip level stays whole.
DRUM_ATLAS = maps_.AtlasPlan((10240, 8192), {
    "Main_Cylinder_Material": maps_.Source("Main_Cylinder_Color.JPG", "Main_Cylinder_Spec.JPG", (0, 0), (6000, 6000), paint=HULL_PAINT),
    "Main_Cylinder_Accessory_Material": maps_.Source("Cylinder_Acc_Color.jpg", "Cylinder_Acc_Spec.jpg", (6144, 0), (4096, 4096), paint=HULL_PAINT),
    "Cobra_Bays_Material": maps_.Source("Cobra_Bay_Color.jpg", "Cobra_Bay_Spec.jpg", (6144, 4096), (4096, 4096), paint=BAY_PAINT),
}, {
    "*YellowEmit": maps_.Lamp((1024, 7168), (255, 214, 140)),  # windows
    "emitredbaylight": maps_.Lamp((3072, 7168), (255, 40, 24)),  # the docking tunnel's lamps
})
FRAME_ATLAS = maps_.AtlasPlan((8192, 8192), {
    "Main_Chassis_Material": maps_.Source("Chassis_Color.jpg", "Chassis_Spec.jpg", (0, 0), (4096, 4096), paint=HULL_PAINT),
    "Base_Assembly_Material": maps_.Source("Base_Assembly_Color.jpg", "Base_Assembly_Spec.jpg", (4096, 0), (4096, 4096), paint=HULL_PAINT),
    "Reactor_Section_Material": maps_.Source("Reactor_Color.jpg", "Reactor_Spec.jpg", (0, 4096), (4096, 4096), paint=HULL_PAINT),
    "Solar_Panel_Material": maps_.Source("SolarPanelColor.png", "SolarPanelSpec.png", (4096, 4096), (4096, 1024), "SolarPanelGlassMask.png"),
}, {})
LOW_SHRINK = 2  # the low texture set is a mip level down, as the capitals' is
ORM_SHRINK = 2  # the ORM map (occlusion, roughness, metal) is a mip level below the color map in both sets: it changes slowly
LAMP_STRENGTH = 3.0
# The hull draws with the station's hull shader, which sums the station's floods, its detail tiles off: the atlas holds the plating.
STATION_SHADER = {"shader": "station", "tiles": False, "lacquer": True}
MAP_BUDGET_MB = 320.0  # one texture set as imported, as the 8 km station's
# Far away: one level a piece, from ``FAR_FROM_M`` out to the far dot. The station is still several hundred pixels long there, so
# the level is smooth and wears the hull's own shader: about 40 000 triangles a piece, up to twice that while its outline misses.
FAR_FROM_M = 20000.0
FAR_LEVEL_TRIANGLES = 80000
FAR_LEVEL_CELLS = 768  # 27 m a cell
# By area, else the lit windows, tiny faces, glow over the wall round them; and the drum is one thin sheet, open at its ends.
SHELL_R, SHELL_Z = 1100.0, (1500.0, 3800.0)  # the frame's cone and rings round the drum's stern: their reach from the axis and along it


def _shells_backed(corners: np.ndarray, samples: Samples, cell_m: float) -> Samples:
    """``with_backs`` for the frame's cone and rings alone, which are thin sheets with open ends: its solar blades would grow thick with a
    plate behind them."""
    out = with_backs(corners, samples, cell_m)
    x, y, z = out.position.T
    shell = (x * x + y * y < SHELL_R**2) & (z > SHELL_Z[0]) & (z < SHELL_Z[1])
    return out.where(shell | (np.arange(len(z)) < len(samples.position)))  # the backs come after the samples


# What an eye outside still sees from behind is drawn on both sides.
FAR_CARE = {"frame": FarCare(smooth=True, by_area=True, hollow=True, prepare=_shells_backed, backs=True),
            "drum": FarCare(smooth=True, by_area=True, hollow=True, prepare=with_backs, backs=True)}
FAR_LEVEL_ATLAS_PX = 2048
# Each section's shadow is cast from its coarsest import level whose error is under this, m (the importer counts shading as well as shape,
# so the shape is off by far less). The docking mouth's machinery shades itself in plain sight, so that section stays fine.
SHADOW_LOD_M = 100.0
SHADOW_LOD_OF = {"aperture": 8.0}
PIECES = {
    "drum": (ref.DRUM_OBJECTS, DRUM_SECTIONS, DRUM_PLANES_8K, DRUM_CENTRE, DRUM_TIERS, DRUM_ATLAS),
    "frame": (ref.FRAME_OBJECTS, FRAME_SECTIONS, FRAME_PLANES_8K, ORIGIN, FRAME_TIERS, FRAME_ATLAS),
}


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    textures = sorted((MODEL_DIR / "Textures").glob("*"))
    for path in (MODEL_FILE, *textures):
        where = f"{path.name} in {MODEL_DIR.relative_to(REPO_ROOT).as_posix()}"
        if not path.is_file():
            return f"its reference model is not on this machine ({where})"
        with path.open("rb") as file:
            if file.read(len(LFS_POINTER)) == LFS_POINTER:
                return f"its reference model has not been fetched ({where} is a Git LFS pointer; run `git lfs pull`)"
    if importlib.util.find_spec("PIL") is None:
        return "Pillow, which reads its textures, is not installed"
    return ""


def planes_m(piece: str) -> tuple[float, ...]:
    """A piece's cut planes in the station frame, m from the bow tip."""
    return tuple(z * LENGTH_M / PLANES_LENGTH_M for z, _ in PIECES[piece][2].values())


def section_cuts(piece: str) -> tuple[SectionCut, ...]:
    """A piece's sections in its own frame."""
    _, names, _, shift, _, _ = PIECES[piece]
    return cuts_from_planes(names, [z - float(shift[2]) for z in planes_m(piece)])


def drum_pivot() -> list[float]:
    """Where the drum's frame sits in the asset's frame."""
    return [float(v) for v in DRUM_CENTRE - ORIGIN]


def map_mb(sizes: Mapping[str, Sequence[int]]) -> float:
    """What the maps of these sizes take as imported: a better-compressed colour map and a normal map a byte a texel, the others
    half, and a third more for the mip levels."""
    per_texel = {"albedo": 1.0, "normal": 1.0, "orm": 0.5, "emissive": 0.5}
    return sum(per_texel[key] * w * h for key, (w, h) in sizes.items()) * 4.0 / 3.0 / 2**20


def boxes(pieces: Mapping[str, Mapping[str, Any]]) -> dict[str, dict[str, tuple[list[float], list[float]]]]:
    """Each piece's written sections' boxes by name, in the piece's frame."""
    return {name: {s["name"]: ([o + a for o, a in zip(s["origin"], s["aabb_min"], strict=True)],
                               [o + a for o, a in zip(s["origin"], s["aabb_max"], strict=True)])
                   for s in entry["mesh"]["sections"]} for name, entry in pieces.items()}


def station_triangles(model: Mapping[str, FbxMesh]) -> dict[str, np.ndarray]:
    """Each of the model's objects' triangles in the station frame."""
    return {name: ref.to_station(model[name].positions) for objects, *_ in PIECES.values() for name in objects}


def collision_section(clouds: Mapping[str, np.ndarray]) -> dict[str, Any]:
    """The manifest's ``collision``, from points on the model (``station_ref_collision.clouds``): each piece's convex shapes, named and
    listed by section (``sections``: first, count)."""
    shapes, spans = {}, {}
    for piece, pieces_of in (("drum", rc.drum_pieces), ("frame", rc.frame_pieces)):
        shapes[piece], spans[piece] = rc.section_shapes(pieces_of(clouds, planes_m(piece)), section_cuts(piece), PIECES[piece][3])
    out = col.section(shapes, col.Budget(max_shapes=rc.MAX_SHAPES))
    for entry in out["pieces"]:
        entry["sections"] = spans[entry["name"]]
    return out


def hardpoints(pieces: Mapping[str, Mapping[str, Any]], triangles: Mapping[str, np.ndarray], clouds: Mapping[str, np.ndarray],
               collision: Mapping[str, Any]) -> dict[str, Any]:
    """The manifest's ``hardpoints``: on the model's skin, clear of the ``collision`` section's shapes."""
    shapes = {p["name"]: [shape.translated(PIECES[p["name"]][3]) for shape in col.shapes_from_entry(p)] for p in collision["pieces"]}
    of_piece = {piece: PIECES[piece][0] for piece in PIECES}
    return rp.section(Frames(DRUM_CENTRE, ORIGIN), {"drum": tuple(DRUM_PLANES_8K.values()), "frame": tuple(FRAME_PLANES_8K.values())},
                      {piece: np.concatenate([triangles[o] for o in objects]) for piece, objects in of_piece.items()},
                      {piece: np.concatenate([clouds[o] for o in objects]) for piece, objects in of_piece.items()}, shapes, boxes(pieces))


def _write_maps(out_dir: Path, stem: str, maps: Mapping[str, np.ndarray]) -> tuple[list[Path], dict[str, Any]]:
    """Both texture sets; the files, and the map entries every surface of the piece carries. The low set shares the normal and the
    glow map, which have nothing finer to leave out."""
    strip = 512 * LOW_SHRINK  # rows shrunk at a time, to bound the memory
    low = {key: np.concatenate([shrink_map(maps[key][y : y + strip], LOW_SHRINK, key) for y in range(0, len(maps[key]), strip)])
           for key in ("albedo", "orm")}
    names = {key: f"{stem}_{key}.png" for key in MAP_KEYS}
    low_names = {**names, **{key: f"{stem}_{key}_low.png" for key in low}}
    files = []
    for key, name, image in [(k, names[k], maps[k]) for k in MAP_KEYS] + [(k, low_names[k], low[k]) for k in low]:
        files.append(write_png(out_dir / name, image))
        sidecar = out_dir / f"{name}.import"
        sidecar.write_text(import_sidecar(key, high_quality=key == "albedo"), encoding="utf-8", newline="\n")
        files.append(sidecar)
    return files, {**names, "detail": {"low": low_names}}


def _corners(faces: ref.Faces, chosen: np.ndarray, kind: np.ndarray | None = None) -> SectionCorners:
    kinds = np.full(len(faces), OPAQUE, dtype=np.int8) if kind is None else kind
    return SectionCorners(faces.positions[chosen], faces.normals[chosen], faces.uvs[chosen], kinds[chosen])


def _areas(corners: np.ndarray, scale: np.ndarray | float = 1.0) -> np.ndarray:
    """Each triangle's area; flat ones (UVs) times ``scale`` first."""
    a, b = (corners[:, 1] - corners[:, 0]) * scale, (corners[:, 2] - corners[:, 0]) * scale
    if corners.shape[2] == 2:
        return 0.5 * np.abs(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0])
    return 0.5 * np.linalg.norm(np.cross(a, b), axis=1)


def _tier_entry(tier: Any, faces: ref.Faces, cuts: Sequence[SectionCut], albedo: np.ndarray, vertices: int, file: str) -> dict[str, Any]:
    """What the manifest says of one tier: its sections, its triangles and the texel and colour they are painted with."""
    size = np.array([albedo.shape[1], albedo.shape[0]])
    area, texels = _areas(faces.positions), _areas(faces.uvs, size)
    x, y = np.clip(faces.uvs.mean(axis=1) * size, 0, size - 1).astype(np.int64).T
    mine = [c for c in cuts if c.name in tier.sections]
    return {
        "name": tier.name, "sections": list(tier.sections), "area_m2": round(float(area.sum()), 1),
        "z0": mine[0].z0 if np.isfinite(mine[0].z0) else None, "z1": mine[-1].z1 if np.isfinite(mine[-1].z1) else None,
        "file": file, "triangles": len(faces), "vertices": vertices,
        "texel_m": round(float(np.sqrt(area.sum() / max(float(texels.sum()), 1e-9))), 6), "atlas_px": int(size.max()),
        "mean_albedo": [round(float(c), 6) for c in np.average(srgb_to_linear(albedo[y, x] / 255.0), axis=0, weights=area)],
    }


def _write_geometry(out_dir: Path, stem: str, faces: ref.Faces, cuts: Sequence[SectionCut], tiers: Sequence[Any], albedo: np.ndarray,
                    inside: np.ndarray) -> tuple[list[Path], list[dict[str, Any]], list[dict[str, Any]], int]:
    """The whole piece's glb (a primitive per tier) and its sections': the files, the sections' and the tiers' entries, and the
    whole piece's vertices. Every triangle is drawn by the surface of the tier its section is in; the sections' triangles ``inside``
    a bay go to files of their own, out of the sun's light."""
    kind = np.where(inside, INTERIOR, OPAQUE).astype(np.int8)
    white, middle = (1.0, 1.0, 1.0, 1.0), faces.positions[:, :, 2].mean(axis=1)
    by_middle = np.searchsorted(np.array([c.z0 for c in cuts[1:]]), middle, side="right")
    section_of = np.where(faces.home == ref.CUT, by_middle, faces.home)
    cut = faces.home == ref.CUT
    slabs = cut_corners(*(a[cut] for a in (faces.positions, faces.normals, faces.uvs, kind)), cuts)
    files, entries, tier_entries, primitives = [], [], [], []
    for tier in tiers:
        surface = f"hull_{tier.name}"
        members = [k for k, c in enumerate(cuts) if c.name in tier.sections]
        for k in members:
            written, entry = write_section(out_dir, stem, cuts[k], slabs[k], (surface, surface), (white, white),
                                           uncut=_corners(faces, faces.home == k, kind), skirts_apart=True)
            files += written
            entries.append(entry)
        mine = np.isin(section_of, members)
        primitives.append(_primitive(_corners(faces, mine), OPAQUE, np.zeros(3), surface, white))
        of_tier = ref.Faces(faces.positions[mine], faces.normals[mine], faces.uvs[mine], faces.home[mine])
        tier_entries.append(_tier_entry(tier, of_tier, cuts, albedo, len(primitives[-1].positions), f"{stem}.glb"))
    files.append(write_glb(out_dir / f"{stem}.glb", primitives, stem))
    return files, entries, tier_entries, sum(len(p.positions) for p in primitives)


def piece_faces(piece: str, model: Mapping[str, FbxMesh]) -> ref.Faces:
    """A piece's triangles in its own frame, each with the section it stays whole in."""
    objects, _, _, shift, _, atlas = PIECES[piece]
    cuts = section_cuts(piece)
    faces = ref.joined([ref.faces_of(model[o], maps_.atlas_uvs(atlas, model[o]), shift, cuts) for o in objects])
    if piece == "frame":
        faces.positions = cargo_doors.sunk(faces.positions + shift) - shift
    return faces


def interior(piece: str, faces: ref.Faces) -> np.ndarray:
    """Which of a piece's triangles line its bay: the sun does not reach them."""
    return (rc.in_tunnel if piece == "drum" else rc.in_cargo_bay)(faces.positions.mean(axis=1) + PIECES[piece][3])


def _write_piece(out_dir: Path, piece: str, model: Mapping[str, FbxMesh], faces: ref.Faces, shrink: int) -> tuple[list[Path], dict[str, Any]]:
    """One piece's maps, sections and whole mesh; the files and its manifest entry."""
    objects, _, _, _, tiers, atlas = PIECES[piece]
    stem = f"{ASSET_ID}_{piece}"
    maps = maps_.build_maps(atlas, MODEL_DIR / "Textures", [model[o] for o in objects], shrink)
    strip = 512 * ORM_SHRINK  # rows shrunk at a time, to bound the memory
    maps["orm"] = np.concatenate([shrink_map(maps["orm"][y : y + strip], ORM_SHRINK, "orm") for y in range(0, len(maps["orm"]), strip)])
    files, shared = _write_maps(out_dir, stem, maps)
    written, sections, tier_entries, vertices = _write_geometry(out_dir, stem, faces, section_cuts(piece), tiers, maps["albedo"],
                                                              interior(piece, faces))
    corners = faces.positions.reshape(-1, 3)
    bounds = {"aabb_min": [round(float(x), 5) for x in corners.min(axis=0)], "aabb_max": [round(float(x), 5) for x in corners.max(axis=0)]}
    surfaces = [{"name": f"hull_{t.name}", "blend": False, **shared, "transmittance": 0.0,
                 "emissive_strength": LAMP_STRENGTH if atlas.lamps else 0.0, "world_detail": dict(STATION_SHADER)} for t in tiers]
    areas = [t["area_m2"] for t in tier_entries]
    return files + written, {**bounds, "mesh": {
        "file": f"{stem}.glb", "triangles": len(faces), "vertices": vertices, "atlas_px": int(max(maps["albedo"].shape)), **bounds,
        "texel_m": min(t["texel_m"] for t in tier_entries),
        "mean_albedo": [round(float(c), 6) for c in np.average([t["mean_albedo"] for t in tier_entries], axis=0, weights=areas)],
        "map_size": {key: [int(maps[key].shape[1]), int(maps[key].shape[0])] for key in MAP_KEYS},
        "surfaces": surfaces, "sections": sections, "tiers": tier_entries, "lods": [],
        "shadow_lod_m": {s["name"]: SHADOW_LOD_OF.get(s["name"], SHADOW_LOD_M) for s in sections},
    }}


PROP_SECTION = "waist"  # the drum section the Cobra doors lie in
DOORS_SECTION = "aperture"  # and the one the docking bay's inner doors lie in
WALL_OBJECT = "Main_Cylinder_Accessories"  # the model's object with the docking tunnel's back wall, whose panelling the doors take
CARGO_WALL_OBJECT = "Main_Chassis"  # and the one with the cargo bay's side walls, whose panelling its doors take


def cobra_props(out_dir: Path, drum: Mapping[str, Any], model: Mapping[str, FbxMesh]) -> tuple[list[Path], dict[str, Any]]:
    """The Cobra bays' doors and halls (``station_ref_cobra``) and the docking bay's inner doors (``station_ref_docking``) as the
    drum's props: the files and the piece's ``props`` entry."""

    def shift(section: str) -> np.ndarray:
        return DRUM_CENTRE + np.asarray(next(e for e in drum["mesh"]["sections"] if e["name"] == section)["origin"])

    tris, uvs, texture = cobra.panel_texture(model["Cobra_Bays"], MODEL_DIR / "Textures" / "Cobra_Bay_Color.jpg")
    maps = cobra.prop_maps(cobra.door_cell(tris, uvs, maps_.repaint(texture, BAY_PAINT)))
    walls = model[WALL_OBJECT]
    tile = docking.back_wall_tile(ref.to_station(walls.positions), maps_.atlas_uvs(DRUM_ATLAS, walls))
    groups = cobra.groups(PROP_SECTION, shift(PROP_SECTION)) + docking.groups(DOORS_SECTION)
    return write_props(out_dir, ASSET_ID, cobra.kinds() + docking.kinds(tile, shift(DOORS_SECTION)), groups, maps,
                       cobra.EMISSIVE_STRENGTH, cobra.NEAR_M, cobra.MARGIN_M)


def section_at(piece: str, z: float) -> str:
    """The section of ``piece`` holding station z ``z``."""
    local = z - float(PIECES[piece][3][2])
    return next(c.name for c in section_cuts(piece) if c.z0 <= local < c.z1)


def cargo_door_props(out_dir: Path, frame: Mapping[str, Any], model: Mapping[str, FbxMesh]) -> tuple[list[Path], dict[str, Any]]:
    """The cargo bay's doors (``station_ref_cargo_doors``) as the frame's props: the files and the piece's ``props`` entry. They
    share the drum's prop atlas (the same maps, written again), though, drawn with their section's hull, they never sample it."""
    section = section_at("frame", cargo_doors.DOORS_Z)
    origin = next(e for e in frame["mesh"]["sections"] if e["name"] == section)["origin"]
    shift = ORIGIN + np.asarray(origin)
    walls = model[CARGO_WALL_OBJECT]
    tile = cargo_doors.side_wall_tile(ref.to_station(walls.positions), maps_.atlas_uvs(FRAME_ATLAS, walls))
    tris, uvs, texture = cobra.panel_texture(model["Cobra_Bays"], MODEL_DIR / "Textures" / "Cobra_Bay_Color.jpg")
    maps = cobra.prop_maps(cobra.door_cell(tris, uvs, maps_.repaint(texture, BAY_PAINT)))
    return write_props(out_dir, ASSET_ID, cargo_doors.kinds(tile, shift), cargo_doors.groups(section), maps,
                       cobra.EMISSIVE_STRENGTH, cobra.NEAR_M, cobra.MARGIN_M)


def _add_far(out_dir: Path, manifest: dict[str, Any]) -> list[Path]:
    """Each piece's far level, and its wire mesh: a capital's far mesh, whose few large faces give the HUD clean lines."""
    pieces: dict[str, Any] = manifest["pieces"]
    length = float(manifest["dimensions_m"]["length"])
    level = FarLevel(lengths=FAR_FROM_M / length, triangles=FAR_LEVEL_TRIANGLES, cells=FAR_LEVEL_CELLS)
    files = add_far_meshes(out_dir, manifest, "capital", FAR_LEVEL_ATLAS_PX, care=FAR_CARE, levels=(level,))
    for name, share in piece_shares(pieces, far_triangles("capital")).items():
        shape = far_shape(out_dir, pieces[name]["mesh"], share, far_from_m(length), length)
        files += wire_mesh.add_wire(out_dir, manifest, name, shape.vertices, shape.faces)
    return files


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate both pieces into ``ctx.out_dir``. Option: ``far_mesh`` (false: no far meshes and no ``far`` section, most of the
    build's time)."""
    return build_at(ctx, 1)


def build_at(ctx: BuildContext, shrink: int) -> AssetOutputs:
    """The build with every map ``shrink`` times smaller: the tests bake small ones, since the geometry does not change."""
    reason = missing()
    if reason:
        raise FileNotFoundError(f"{ASSET_ID} cannot be built: {reason}")
    out_dir = Path(ctx.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    model = read_meshes(MODEL_FILE)
    faces = {piece: piece_faces(piece, model) for piece in PIECES}
    faces["drum"] = cobra.open_hatches(faces["drum"], PIECES["drum"][3])
    faces["frame"], bays = grid_bays.open_bays(faces["frame"])
    hidden = {}
    for piece in PIECES:  # the model's faces drawn twice in one plane would flicker: the hidden ones go
        faces[piece], hidden[piece] = ref.without_hidden(faces[piece])
    files: list[Path] = []
    pieces: dict[str, dict[str, Any]] = {}
    for piece in PIECES:
        written, pieces[piece] = _write_piece(out_dir, piece, model, faces[piece], shrink)
        files += written
    pieces["drum"].update(pivot=drum_pivot(), axis=[0.0, 0.0, 1.0], spin_rad_s=ref.DRUM_SPIN_RAD_S)
    pieces["frame"]["grid_bays"] = bays
    for piece in PIECES:
        pieces[piece]["hidden_faces"] = hidden[piece]
    prop_files, pieces["drum"]["props"] = cobra_props(out_dir, pieces["drum"], model)
    files += prop_files
    prop_files, pieces["frame"]["props"] = cargo_door_props(out_dir, pieces["frame"], model)
    files += [f for f in prop_files if f not in files]
    whole = np.concatenate([faces["drum"].positions + np.array(drum_pivot()), faces["frame"].positions]).reshape(-1, 3)
    lo, hi = whole.min(axis=0), whole.max(axis=0)
    span, height, length = (round(float(v), 3) for v in hi - lo)
    with_far = bool(ctx.option("far_mesh", True))
    triangles = station_triangles(model)
    clouds = rc.clouds(triangles)
    collision = collision_section(clouds)
    manifest = build_manifest(
        asset_id=ASSET_ID, generator_version=GENERATOR_VERSION, seed=ctx.seed, aabb_min=lo, aabb_max=hi, centroid_offset=ORIGIN,
        files={f"{piece}_mesh": entry["mesh"]["file"] for piece, entry in pieces.items()},
        extra={
            "source": dict(SOURCE),
            "length_m": round(LENGTH_M, 3),
            "dimensions_m": {"length": length, "span": span, "height": height},
            "pieces": pieces,
            **({"far": far_section(whole, np.arange(len(whole)).reshape(-1, 3))} if with_far else {}),
            "collision": collision,
            "hardpoints": hardpoints(pieces, triangles, clouds, collision),
        },
    )
    if with_far:
        files += _add_far(out_dir, manifest)
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(ASSET_ID, out_dir, manifest, tuple(files), ())
