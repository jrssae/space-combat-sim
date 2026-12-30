"""The textured mesh (M4-T30a): a hull's parts as one ``.glb`` with a UV atlas and four texture maps, the contract M5 builds against
(docs/milestones/m4-performance-and-scale.md, "The contract M5 builds against").

``write_textured_mesh(out_dir, asset_id, parts, style, atlas_px)`` writes ``<asset_id>.glb`` (primitive 0 the opaque hull, primitive 1 the
glass), ``<asset_id>_albedo/_normal/_orm/_emissive.png`` with a Godot ``.import`` sidecar each (VRAM compressed, mipmaps, the normal
map flagged), and returns the manifest's ``mesh`` section. The parts are the hull's meshes with their panel phase and markings: the
same triangles and bounds as the OBJ.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import TYPE_CHECKING, Any

import numpy as np

from ..styles import Style
from .geometry import Material, Mesh
from .mesh import DRIVE_REST
from .glb import GlbJoint, GlbPrimitive, fine_colors, write_glb
from .color import linear_to_srgb, srgb_to_linear
from .open_skin import seen_behind
from .image import resident_sidecar, streamed_sidecar, write_png
from .chunk_walls import TORN_SURFACE
from .chunks import ChunkCut, chunk_mesh_name
from .sections import DriveFaces, SectionCut, write_sections
from .livery import STARFURY, Scheme, digit_atlas, digit_import_sidecar, livery_section
from .raster import continued_in_plane, dilate, fill_gutters, flat_outlines, rasterize, sharp_edges
from .seams import EMPTY, SeamLayout
from .textures import NORMAL_SCALE, Atlas, Marking, bake_maps, plating_for, surface_emissive_strength
from .uv_atlas import Chart, Packed, charts_of, pack

if TYPE_CHECKING:
    from .standard_paint import StandardPaint

DEFAULT_ATLAS_PX = 2048
DEFAULT_TEXEL_M = 0.01
GUTTER_PX = 4  # texels of the coarsest map between charts (Q34)
MAP_KEYS = ("albedo", "normal", "orm", "emissive")
DETAIL_KEYS = ("albedo", "normal", "orm")  # the maps a texture detail set replaces (the glow is the same in every set, but smaller in a shrunk one)
COLOUR_KEYS = ("albedo", "emissive")  # the maps stored in sRGB
DIGITS_KEY = "digits"
OPAQUE_SURFACE = "hull"
GLASS_SURFACE = "glass"
LAMP_SURFACE = "lamps"  # the running lamps painted on the hull (M10-T97), present only on a hull that has some
DOOR_SURFACE = "door"  # the skin over a bay that is part of its shut door, present only on a hull that has some (its bare metal: ``door_lamps``)
DRIVE_SURFACE = "drive"  # the faces that hold the light of a drive with no plume, present only on a hull that has some
PHASE_STEPS = 97


def phase_steps(name: str, base_only: bool) -> tuple[int, int, int]:
    """A part's panel phase in 97ths of the panel size, so each part's panels are offset from its neighbours'. With ``base_only``
    a part shares its kind's phase (``pod_ur`` and ``pod_ll`` are both ``pod``)."""
    key = name.split("_")[0] if base_only else name
    h = sum((i + 1) * ord(c) for i, c in enumerate(key))
    return tuple((h * k) % PHASE_STEPS for k in (7, 11, 13))


def phase_of(steps: Sequence[int], style: Style) -> tuple[float, float, float]:
    """The panel phase in metres: ``steps`` 97ths of the style's panel size."""
    return tuple(int(s) / float(PHASE_STEPS) * style.panel_size_m for s in steps)


@dataclass(frozen=True)
class TexturedPart:
    """A hull part's mesh, its panel phase (in 97ths, ``phase_steps``) and the markings painted on it."""

    mesh: Mesh
    phase: tuple[int, int, int]
    markings: tuple[Marking, ...] = ()
    name: str = ""
    zone: int = 0  # the livery zone its vertices carry (``core/livery.py``; 0: never painted)
    seams: SeamLayout = EMPTY  # its drawn surface layout, in the mesh's frame (M5-T40)
    joint: int = 0  # the skin joint the whole part follows, when the mesh is skinned (M7-T33)
    standard: str = ""  # the part of a standard piece this one is a copy of: drawn on that piece's paint (``core/standard_paint.py``)


@dataclass
class PackedParts:
    """Every part's faces in one atlas: the merged mesh, per-face ids and the 0..1 UVs."""

    mesh: Mesh  # every part concatenated (the material table shared)
    face_part: np.ndarray
    face_uv01: np.ndarray
    face_chart: np.ndarray
    packed: Packed
    vertex_zone: np.ndarray  # per merged-mesh vertex
    face_own: np.ndarray  # whether the atlas's paint is baked from the face (False: a copy of a standard piece)


FINER_SHARE = 0.3  # the share of a chart's area that must ask for finer texels before the whole chart gets them


def finer_charts(charts: Sequence[Chart], mesh: Mesh, face_part: np.ndarray, parts: Sequence[TexturedPart]) -> tuple[list[Chart], bool]:
    """The charts, those a picture asks finer texels for enlarged (``Marking.picture``), and whether any is."""
    want = np.ones(mesh.face_count)
    centres, normals = mesh.face_centroids(), mesh.face_normals()
    for k, part in enumerate(parts):
        for asks in (m.params for m in part.markings if "finer" in m.params):
            on = np.flatnonzero(face_part == k)
            want[on] = np.maximum(want[on], asks["finer"](centres[on] - np.asarray(asks["origin"]), normals[on]))
    if not (want > 1.0).any():
        return list(charts), False
    corners = mesh.vertices[mesh.faces]
    area = np.linalg.norm(np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0]), axis=1)
    out = [c.finer(float(want[c.faces].max())) if area[c.faces][want[c.faces] > 1.0].sum() > FINER_SHARE * area[c.faces].sum() else c for c in charts]
    return out, True


def pack_parts(parts: Sequence[TexturedPart], atlas_px: int, texel_m: float, gutter_px: int = GUTTER_PX,
               standard: StandardPaint | None = None, fill_rows: bool = False) -> PackedParts:
    """The parts merged and their charts packed. With ``standard`` the copies of that piece take its UVs and the other charts pack
    below its rows; without it every part has charts of its own. A hull some of whose charts are finer packs tight, to make room for them."""
    used = [p for p in parts if p.mesh.face_count > 0]
    if not used:
        raise ValueError("a textured mesh needs at least one face")
    merged = Mesh.concatenate([p.mesh for p in used])
    face_part = np.concatenate([np.full(p.mesh.face_count, k, dtype=np.int64) for k, p in enumerate(parts) if p.mesh.face_count > 0])
    charts = charts_of(merged)
    copies = [k for k, p in enumerate(parts) if p.standard and p.mesh.face_count > 0] if standard is not None else []
    face_own = ~np.isin(face_part, copies)
    if copies:
        charts = [c for c in charts if face_own[c.faces[0]]]
    charts, finer = finer_charts(charts, merged, face_part, parts)
    packed = pack(charts, texel_m, atlas_px, gutter_px, standard.rows if standard is not None else 0, fill_rows or finer)
    vertex_zone = np.concatenate([np.full(len(p.mesh.vertices), p.zone, dtype=np.int64) for p in used])
    face_uv01 = packed.face_uv01(merged.face_count)
    for k in copies:
        uv = standard.face_uv01(parts[k].standard)
        if len(uv) != parts[k].mesh.face_count:
            raise ValueError(f"{parts[k].name!r} is not a copy of the standard piece's {parts[k].standard!r}")
        face_uv01[face_part == k] = uv
    return PackedParts(merged, face_part, face_uv01, packed.face_chart(merged.face_count), packed, vertex_zone, face_own)


def band_edges(mesh: Mesh, face_part: np.ndarray, style: Style) -> np.ndarray | None:
    """The edges a style's crease band follows (M10-T68, Q109): the creases and rims, every join between two parts and the outline
    of every big flat face (``crease_band_face_m`` across), so a band rings each plate even where its bevel or neighbour meets it
    at a shallow angle; none when the style has no band."""
    if not float(style.extra.get("crease_band_m", 0.0)):
        return None
    creases = sharp_edges(mesh)
    rims = sharp_edges(mesh, 180.0)  # the edges with no partner face: true rims, and cuts that left T-junctions
    candidates = rims | (sharp_edges(mesh, 180.0, face_part) & ~rims) | flat_outlines(mesh, float(style.extra.get("crease_band_face_m", 4.0)))
    return (creases & ~rims) | (candidates & ~continued_in_plane(mesh, candidates))


def atlas_of(parts: Sequence[TexturedPart], atlas_px: int = DEFAULT_ATLAS_PX, texel_m: float = DEFAULT_TEXEL_M,
             style_phase_m: float | None = None, style: Style | None = None, grid: bool = True) -> Atlas:
    """Pack ``parts`` and rasterise the atlas buffers: what ``bake_maps`` paints from (each part's plating in ``style``, the
    Earthforce one by default; ``grid`` off for a hull with drawn layouts alone)."""
    if style is None:
        from ..styles.earthforce import EARTHFORCE as style
    packed = pack_parts(parts, atlas_px, texel_m)
    mesh = packed.mesh
    corners = mesh.vertices[mesh.faces]
    normals = mesh.vertex_normals()[mesh.faces]
    buffers = rasterize(atlas_px, packed.face_uv01, corners, normals, packed.face_part, mesh.face_material, packed.face_chart,
                        sharp_edges(mesh), band_edges(mesh, packed.face_part, style), nearest=bool(style.extra.get("clean_edges")))
    dilate(buffers, GUTTER_PX)
    panel = style_phase_m if style_phase_m is not None else 0.6
    phases = tuple(tuple(int(s) / float(PHASE_STEPS) * panel for s in p.phase) for p in parts)
    markings = tuple(m for p in parts for m in p.markings)
    platings = tuple(plating_for(p.name, p.mesh, style) for p in parts) if grid else ()
    return Atlas(buffers, mesh.materials, tuple(p.name for p in parts), phases, markings, packed.packed.texel_m, mesh, platings, None,
                 tuple(p.seams for p in parts), grid)


def _primitives(parts: Sequence[TexturedPart], packed: PackedParts, zones: bool = False, face_mask: np.ndarray | None = None,
                offset: Sequence[float] = (0.0, 0.0, 0.0), suffix: str = "", skinned: bool = False,
                fine: np.ndarray | None = None) -> list[GlbPrimitive]:
    """The opaque and glass primitives, then the lamps' when any kept face is a running lamp (M10-T97), a shut door's and a drive's light when it has one: a glb vertex per (mesh
    vertex, UV), normals the parts' smooth vertex normals; with ``zones`` each vertex's livery zone in COLOR_0's red (zone / 255).
    ``face_mask`` keeps only some faces (a chunk's) and ``offset`` is subtracted from the positions; ``suffix`` follows the surfaces'
    names (a tier of a big piece, M7-T24); ``skinned`` gives each vertex its part's joint. ``fine`` is each vertex's color where
    the hull has fine lines (``glb.fine_colors``; one with livery zones has none)."""
    mesh = packed.mesh
    vertex_joint = np.zeros(mesh.vertex_count, dtype=np.int64)
    if skinned:
        part_joint = np.array([p.joint for p in parts], dtype=np.int64)
        vertex_joint[mesh.faces.reshape(-1)] = np.repeat(part_joint[packed.face_part], 3)
    normals = mesh.vertex_normals()
    transmittance = np.array([m.transmittance for m in mesh.materials], dtype=float)[mesh.face_material]
    glass_face = transmittance > 0.0
    lamp_face = np.array([m.lamp for m in mesh.materials], dtype=bool)[mesh.face_material] & ~glass_face
    door_face = np.array([m.door for m in mesh.materials], dtype=bool)[mesh.face_material] & ~glass_face
    drive_face = _drive_faces(mesh)
    keep = np.ones(mesh.face_count, dtype=bool) if face_mask is None else face_mask
    # The lamps get a surface of their own so the game can put them out with the running lights, and a shut door so it can be left out
    # while the door stands open, and a drive's light so it can follow the thrust; the opaque hull keeps the rest.
    kinds = [(OPAQUE_SURFACE, ~glass_face & ~lamp_face & ~door_face & ~drive_face, False), (GLASS_SURFACE, glass_face, True)]
    extra = ((LAMP_SURFACE, lamp_face & ~door_face), (DOOR_SURFACE, door_face & ~lamp_face), (f"{DOOR_SURFACE}_{LAMP_SURFACE}", door_face & lamp_face),
             (DRIVE_SURFACE, drive_face))
    kinds += [(name, faces, False) for name, faces in extra if (faces & keep).any()]
    out = []
    for name, chosen, glass in kinds:
        faces = np.flatnonzero(chosen & keep)
        base = (0.0, 0.0, 0.0, 0.3) if glass else (1.0, 1.0, 1.0, 1.0)
        if len(faces) == 0:
            out.append(GlbPrimitive(np.zeros((0, 3)), np.zeros((0, 3)), np.zeros((0, 2)), [], name + suffix, base, glass,
                                    joints=np.zeros(0) if skinned else None))
            continue
        corner_vertex = mesh.faces[faces].reshape(-1)
        corner_uv = np.round(packed.face_uv01[faces].reshape(-1, 2).astype(np.float32), 7)
        keys = np.concatenate([corner_vertex[:, None].astype(np.float64), corner_uv.astype(np.float64)], axis=1)
        unique, inverse = np.unique(keys, axis=0, return_inverse=True)
        source = unique[:, 0].astype(np.int64)
        colors = None
        if zones:
            colors = np.zeros((len(source), 4))
            colors[:, 0] = packed.vertex_zone[source] / 255.0
            colors[:, 3] = 1.0
        elif fine is not None:
            colors = fine[source]
        out.append(GlbPrimitive(mesh.vertices[source] - np.asarray(offset, dtype=float), normals[source], unique[:, 1:3], inverse.reshape(-1),
                                name + suffix, base, glass, colors=colors, joints=vertex_joint[source] if skinned else None))
    return out


def _door_faces(mesh: Mesh) -> np.ndarray:
    """Which faces are a shut door's (``Material.door``), its lamps aside."""
    return np.array([m.door and not (m.lamp or m.transmittance > 0.0) for m in mesh.materials], dtype=bool)[mesh.face_material]


def _drive_faces(mesh: Mesh) -> np.ndarray:
    """Which faces hold a drive's light (``Material.drive``); a lamp, a door or glass is that first."""
    return np.array([m.drive and not (m.lamp or m.door or m.transmittance > 0.0) for m in mesh.materials], dtype=bool)[mesh.face_material]


def fine_lines(mesh: Mesh, materials: Sequence[str], axis: int) -> np.ndarray | None:
    """The vertices' colors (``glb.fine_colors``) where faces in one of the paints named are lines finer than a pixel from afar; ``None``
    without any."""
    chosen = np.array([m.name in materials for m in mesh.materials], dtype=bool)[mesh.face_material]
    if not chosen.any():
        return None
    fine = np.zeros(mesh.vertex_count, dtype=bool)
    fine[mesh.faces[chosen]] = True
    return fine_colors(mesh.vertices, mesh.vertex_normals(), fine, axis)


def shrink_map(image: np.ndarray, factor: int, key: str) -> np.ndarray:
    """An 8-bit map ``factor`` times smaller, each texel the mean of the block it covers (the colour in linear light, a normal
    renormalised): what the full map's mipmap would show at that size."""
    if factor <= 1:
        return image
    h, w = image.shape[0] // factor, image.shape[1] // factor
    values = image[: h * factor, : w * factor].astype(np.float64) / 255.0
    if key in COLOUR_KEYS:
        values[..., :3] = srgb_to_linear(values[..., :3])
    blocks = values.reshape(h, factor, w, factor, -1).mean(axis=(1, 3))
    if key in COLOUR_KEYS:
        blocks[..., :3] = linear_to_srgb(blocks[..., :3])
    elif key == "normal":
        n = blocks[..., :3] * 2.0 - 1.0
        n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-9)
        blocks[..., :3] = n * 0.5 + 0.5
    return np.clip(np.rint(blocks * 255.0), 0, 255).astype(np.uint8).reshape(h, w, *image.shape[2:])


def import_sidecar(kind: str, high_quality: bool = False, streamed: bool = True) -> str:
    """Godot's ``.import`` for one map: a streamed texture, so the card holds only the mip levels the view needs. The streamed
    importer always VRAM compresses with mipmaps; the normal map is flagged, the linear maps packed as data. ``high_quality``
    asks for the better (twice the size) compression, without the colour noise of the usual one. A map that is not ``streamed`` stays on the card whole."""
    normal_map = {"albedo": 2, "emissive": 2, "normal": 1, "orm": 2, "band": 2}[kind]
    channel_pack = {"albedo": 0, "emissive": 0, "normal": 1, "orm": 1, "band": 1}[kind]  # the band's one channel: BC4, 8 bits
    return (streamed_sidecar if streamed else resident_sidecar)(high_quality, normal_map, channel_pack)


# Godot's post-import script that makes a hull's levels of detail by shape alone (``tools/import/seamless_lods.gd``).
SEAMLESS_LODS_SCRIPT = "res://tools/import/seamless_lods.gd"


def seamless_lods_sidecar() -> str:
    """Godot's ``.import`` for a hull glb cut into many small atlas charts: Godot 4.8's simplifier will not move a vertex on a
    texture seam, so its levels of detail stop early unless they are made by shape alone. Godot does not watch the post-import
    script. After editing it, rebuild the assets that name it (``python3 -m tools.procgen build ea_shuttle --out
    assets/generated`` under the write lock), then import: a rebuild replaces Godot's ``.import`` file and forces a reimport; an
    import alone keeps the old levels. It takes the place of the glb's own settings, so it keeps the points exact as well."""
    return f"{exact_points_sidecar()}import_script/path=\"{SEAMLESS_LODS_SCRIPT}\"\n"


def exact_points_sidecar() -> str:
    """Godot's ``.import`` for a hull glb with a shut door, a drive's light or torn edges in it. As it comes, Godot packs each surface's points into that surface's own box, so
    two surfaces that share an edge end up to 4 mm apart on a capital, and light shows through the cut as a row of dots. This keeps the points
    as they are written."""
    return "[remap]\n\nimporter=\"scene\"\n\n[params]\n\nmeshes/force_disable_compression=true\n"


def write_hull_glb(path: Path, primitives: Sequence[GlbPrimitive], name: str, joints: Sequence[GlbJoint] = ()) -> list[Path]:
    """The glb, and its import settings when it has a shut door, a drive's light or a chunk's torn edges in it."""
    paths = [write_glb(path, primitives, name, joints)]
    if any(p.material.startswith((DOOR_SURFACE, DRIVE_SURFACE, TORN_SURFACE)) and len(p.indices) for p in primitives):
        paths.append(Path(f"{path}.import"))
        paths[-1].write_text(exact_points_sidecar(), encoding="utf-8", newline="\n")
    return paths


def manifest_section(asset_id: str, parts: Sequence[TexturedPart], packed: PackedParts, primitives: Sequence[GlbPrimitive],
                     maps: dict[str, np.ndarray], atlas: Atlas, standard: StandardPaint | None = None) -> dict[str, Any]:
    mesh = packed.mesh
    fill = packed.packed.fill + (standard.packed.packed.fill if standard is not None else 0.0)  # the standard piece's rows count
    lo, hi = mesh.bounds()
    files = {key: f"{asset_id}_{key}.png" for key in MAP_KEYS}
    surfaces = []
    for primitive in primitives:
        glass = bool(primitive.blend)
        if len(primitive.indices) == 0:
            continue
        transmittance = max((m.transmittance for m in mesh.materials if (m.transmittance > 0.0) == glass), default=0.0)
        surfaces.append({
            "name": primitive.material,
            "blend": bool(glass),
            **files,
            "transmittance": round(float(transmittance), 6),
            "emissive_strength": round(float(surface_emissive_strength(mesh.materials, glass, atlas.markings)), 6),
        })
        rest = min((m.drive_rest for m in mesh.materials if m.drive), default=DRIVE_REST)
        if primitive.material.startswith(DRIVE_SURFACE) and rest != DRIVE_REST:
            surfaces[-1]["rest"] = rest
    return {
        "file": f"{asset_id}.glb",
        "triangles": int(mesh.face_count),
        "vertices": int(sum(len(p.positions) for p in primitives)),
        "aabb_min": [round(float(x), 5) for x in lo],
        "aabb_max": [round(float(x), 5) for x in hi],
        "texel_m": round(float(atlas.texel_m), 6),
        "atlas_px": int(atlas.buffers.size),
        "atlas_fill": round(float(fill), 4),
        "map_px": {key: int(maps[key].shape[0]) for key in MAP_KEYS},
        "mean_albedo": [round(float(c), 6) for c in maps["mean_albedo"]],
        "surfaces": surfaces,
        "lods": [],
    }


def _with_backs(packed: PackedParts) -> PackedParts:
    """The parts with a back on every face an eye outside sees from behind (``core/open_skin``), for a source model whose sheets are
    single or whose hollow parts stand open. A back wears its face's own texels, so the maps stay as they are."""
    mesh = packed.mesh
    glass = np.array([m.transmittance for m in mesh.materials], dtype=float)[mesh.face_material] > 0.0
    behind = np.flatnonzero(seen_behind(mesh.vertices[mesh.faces], glass) & ~glass)
    if not len(behind):
        return packed
    corner, new = np.unique(mesh.faces[behind], return_inverse=True)
    normals = mesh.vertex_normals()
    again = lambda values: np.concatenate([values, values[behind]])  # noqa: E731
    turned = lambda values, own: np.concatenate([values, own[:, ::-1]])  # noqa: E731
    whole = dataclasses.replace(
        mesh, vertices=np.concatenate([mesh.vertices, mesh.vertices[corner]]), vertex_normal=np.concatenate([normals, -normals[corner]]),
        faces=turned(mesh.faces, len(mesh.vertices) + new.reshape(-1, 3)), face_material=again(mesh.face_material), face_chart=again(mesh.face_chart),
        face_uv=turned(mesh.face_uv, mesh.face_uv[behind]))
    return dataclasses.replace(
        packed, mesh=whole, face_part=again(packed.face_part), face_uv01=turned(packed.face_uv01, packed.face_uv01[behind]), face_chart=again(packed.face_chart),
        vertex_zone=np.concatenate([packed.vertex_zone, packed.vertex_zone[corner]]), face_own=again(packed.face_own))


def _drawn_mean(packed: PackedParts, own: np.ndarray, copies: np.ndarray) -> np.ndarray:
    """The drawn surface's mean color: the hull's own and its standard pieces' by their areas."""
    areas = packed.mesh.face_areas()
    share = float(areas[~packed.face_own].sum() / areas.sum())
    return np.asarray(own, dtype=float) * (1.0 - share) + copies * share


def interior_mesh_name(asset_id: str) -> str:
    """The glb of a whole-drawn hull's interior faces (its bays' halls)."""
    return f"{asset_id}_interior.glb"


def write_textured_mesh(out_dir: Path, asset_id: str, parts: Sequence[TexturedPart], style: Style, atlas_px: int = DEFAULT_ATLAS_PX,
                        texel_m: float = DEFAULT_TEXEL_M, seed: int = 0, occlusion: bool = True,
                        paintable: Sequence[str] = (), fine_mesh: Mesh | None = None, normal_scale: int = NORMAL_SCALE,
                        chunks: Sequence[ChunkCut] = (), grid: bool = True,
                        detail_levels: Mapping[str, int] | None = None,
                        sections: Sequence[SectionCut] = (),
                        interior: Callable[[np.ndarray, np.ndarray], np.ndarray] | None = None,
                        surface_suffix: str = "", detail_shrink: Mapping[str, int] | None = None,
                        high_quality_keys: Sequence[str] = (), joints: Sequence[GlbJoint] = (),
                        livery_scheme: Scheme = STARFURY, whole_interior: bool = False, standard: StandardPaint | None = None,
                        open_volume: Callable[[np.ndarray], np.ndarray] | None = None, solid: Callable[[np.ndarray], np.ndarray] | None = None,
                        livery_stripe: Sequence[float] | None = None,
                        streamed: bool = True, backs: bool = False, fill_rows: bool = False, fine_color: bool = False,
                        normal_shrink: int = 1) -> tuple[list[Path], dict[str, Any]]:
    """Write the textured mesh of ``parts`` into ``out_dir`` and return its files and the manifest's ``mesh`` section. With
    ``paintable`` material names the hull takes wing liveries (M4-T30b): the vertices carry their parts' zones, the albedo's alpha
    says where paint may go, and the digit atlas and the ``livery`` section (``livery_scheme``'s table) are written too. With ``fine_mesh`` the parts are a
    coarse render mesh (``render_triangles``) and the normal map carries the fine mesh's shape. ``normal_scale`` is the normal map's
    size over the atlas's (big hulls take 1). Each of ``chunks`` (M4-T30d) is written as ``<asset_id>_chunk_<name>.glb``: its parts'
    faces on the same atlas, so it draws with these maps. ``grid`` off leaves the generic staggered plating out (a hull whose parts
    carry drawn layouts, M5-T40). Each of ``detail_levels`` (a name and a layout level) is one more set of the albedo, normal and
    ORM maps with the layouts drawn up to that level only, ``<asset_id>_<map>_<name>.png``, named in every surface's ``detail``:
    the game picks a set by ``settings.texture_detail``; the maps without a suffix are the full layouts. ``sections`` (M7-T19) cut
    the mesh across z into ``<asset_id>_sec_<name>.glb`` on the same maps, listed in the section's ``sections``; ``interior``
    (face centroids, face normals -> a flag per face) says which faces lie inside a hall or a bay, written apart in each section
    (or, with no sections or with ``whole_interior``, taken out of ``<asset_id>.glb`` into ``interior_file``, M10-T72) so the game keeps
    the sun off them (no
    light casts shadows); ``open_volume`` (points -> inside a hall) keeps the sections' skirts out of the halls,
    ``solid`` inside the hull. ``surface_suffix`` follows the surfaces' names, so the tiers of one
    big piece (M7-T24, each its own atlas) draw with their own materials; ``detail_shrink`` writes a detail set's maps that many
    times smaller (a lighter set; above 1 the set names a glow map of its own, shrunk too); ``high_quality_keys`` are the maps imported with the better compression. With ``joints`` (M7-T33)
    the hull's glb is skinned, each part following its ``joint``, so the game can move parts without another draw call; chunks and
    sections stay unskinned. ``standard`` is the paint of a standard piece some of the parts are copies of. Without
    ``streamed`` the maps are on the card whole from the start, for a mesh that must be sharp in the first frame it shows.
    ``livery_stripe`` is the color (linear) of the hull's ``livery`` coats: the albedo's alpha is then their mask, and a wing
    recolors them instead of painting over the hull. ``backs`` draws the faces an eye outside sees from behind from both sides. ``fine_color`` imports the
    full set's color map with the better compression, not the smaller sets'. ``normal_shrink`` writes every set's normal map that many
    times smaller than the set's other maps."""
    out_dir = Path(out_dir)
    if standard is not None and (standard.atlas_px != atlas_px or occlusion or normal_scale != 1 or paintable or style.extra.get("crease_band_m")):
        raise ValueError(f"{asset_id}: a standard piece's paint fits a plain hull's maps on an atlas of its own size only")
    packed = pack_parts(parts, atlas_px, texel_m, standard=standard, fill_rows=fill_rows)
    mesh = packed.mesh
    bands = band_edges(mesh, packed.face_part, style)
    own = slice(None) if packed.face_own.all() else packed.face_own
    buffers = rasterize(atlas_px, packed.face_uv01[own], mesh.vertices[mesh.faces[own]], mesh.vertex_normals()[mesh.faces[own]],
                        packed.face_part[own], mesh.face_material[own], packed.face_chart[own], sharp_edges(mesh)[own], bands,
                        nearest=bool(style.extra.get("clean_edges")))
    dilate(buffers, GUTTER_PX)
    phases = tuple(phase_of(p.phase, style) for p in parts)
    atlas = Atlas(buffers, mesh.materials, tuple(p.name for p in parts), phases, tuple(m for p in parts for m in p.markings),
                  packed.packed.texel_m, mesh, tuple(plating_for(p.name, p.mesh, style) for p in parts) if grid else (), fine_mesh,
                  tuple(p.seams for p in parts), grid)
    if livery_stripe is not None and not paintable:
        raise ValueError(f"{asset_id}: only a hull that takes liveries has a stripe they recolor")
    maps = bake_maps(atlas, style, seed, occlusion, paintable, normal_scale, livery_stripe is not None)
    for key in ("albedo", "orm"):
        maps[key] = fill_gutters(maps[key], buffers.filled)
    if standard is not None:
        maps = standard.stamp(maps)
        maps["mean_albedo"] = _drawn_mean(packed, maps["mean_albedo"], standard.mean_albedo)
    maps["normal"] = shrink_map(maps["normal"], normal_shrink, "normal")
    fronts = mesh.face_count
    if backs:
        packed = _with_backs(packed)
        mesh = packed.mesh
    if any(not 0 <= p.joint < max(len(joints), 1) for p in parts):
        raise ValueError(f"{asset_id}: a part names a joint the skin does not have")
    inside = None if interior is None else np.asarray(interior(mesh.face_centroids(), mesh.face_normals()), dtype=bool)
    # A hull drawn whole keeps its interior faces out of its own glb, in one of their own (M10-T72); so does a sliced one whose
    # whole mesh is still drawn somewhere (``whole_interior``: a capital's far proxy and its viewers, M10-T68).
    whole_inside = None
    if inside is not None and (not sections or whole_interior):
        glass_face = np.array([m.transmittance for m in mesh.materials], dtype=float)[mesh.face_material] > 0.0
        whole_inside = inside & ~glass_face
        if not whole_inside.any():
            whole_inside = None
    fine = fine_lines(mesh, style.extra.get("fine_line_materials", ()), style.extra.get("fine_line_axis", 0))
    if fine is not None and paintable:
        raise ValueError(f"{asset_id}: a hull with livery zones cannot have fine lines")
    primitives = _primitives(parts, packed, zones=bool(paintable), suffix=surface_suffix, skinned=bool(joints), fine=fine,
                             face_mask=None if whole_inside is None else ~whole_inside)
    paths = write_hull_glb(out_dir / f"{asset_id}.glb", primitives, asset_id, joints)
    inner_doors: list[GlbPrimitive] = []
    if whole_inside is not None:
        inner = _primitives(parts, packed, zones=bool(paintable), face_mask=whole_inside, suffix=surface_suffix, skinned=bool(joints), fine=fine)
        inner_doors = [p for p in inner if p.material == DOOR_SURFACE + surface_suffix]  # a shut door under a roof
        paths.append(write_glb(out_dir / interior_mesh_name(asset_id), [inner[0], *inner_doors], f"{asset_id}_interior", joints))
    names = [p.name for p in parts if p.mesh.face_count > 0]
    for cut in chunks:
        unknown = [name for name in cut.parts if name not in names]
        if unknown:
            raise ValueError(f"chunk {cut.name!r} names parts that are not in the mesh: {unknown}")
        members = np.array([k for k, p in enumerate(parts) if p.name in cut.parts], dtype=np.int64)
        mask = np.isin(packed.face_part, members)
        if not mask.any():
            raise ValueError(f"chunk {cut.name!r} has no faces")
        piece = _primitives(parts, packed, zones=bool(paintable), face_mask=mask, offset=cut.offset, suffix=surface_suffix, fine=fine)
        paths += write_hull_glb(out_dir / chunk_mesh_name(asset_id, cut.name), list(piece), f"{asset_id}_chunk_{cut.name}")
    for key in MAP_KEYS:
        png = out_dir / f"{asset_id}_{key}.png"
        paths.append(write_png(png, maps[key]))
        sidecar = Path(str(png) + ".import")
        sidecar.write_text(import_sidecar(key, key in high_quality_keys or (fine_color and key == "albedo"), streamed), encoding="utf-8", newline="\n")
        paths.append(sidecar)
    section = manifest_section(asset_id, parts, packed, [*primitives, *inner_doors], maps, atlas, standard)
    if mesh.face_count > fronts:
        section["backs"] = int(mesh.face_count - fronts)  # how many of the triangles are a sheet's other side; a far mesh is cut without them
    if "band" in maps:  # the crease band's field (M10-T68's v5.1): the hull shader cuts the band from it, so its opaque surface names it
        band = out_dir / f"{asset_id}_band.png"
        paths.append(write_png(band, np.repeat(maps["band"][..., None], 3, axis=-1) * np.array([1, 0, 0], dtype=np.uint8)))
        sidecar = Path(str(band) + ".import")
        sidecar.write_text(import_sidecar("band"), encoding="utf-8", newline="\n")
        paths.append(sidecar)
        for surface in section["surfaces"]:
            if not surface["blend"]:
                surface["band"] = band.name
    if whole_inside is not None:
        section["interior_file"] = interior_mesh_name(asset_id)
        section["interior_triangles"] = int(whole_inside.sum())
    if sections:
        glass_face = np.array([m.transmittance for m in mesh.materials], dtype=float)[mesh.face_material] > 0.0
        drive_face = _drive_faces(mesh)
        drive = DriveFaces(DRIVE_SURFACE + surface_suffix, drive_face, exact_points_sidecar()) if drive_face.any() else None
        cut_files, section["sections"] = write_sections(
            out_dir, asset_id, mesh.vertices[mesh.faces], mesh.vertex_normals()[mesh.faces],
            packed.face_uv01 if fine is None else np.concatenate([packed.face_uv01, fine[mesh.faces]], axis=2), glass_face, sections,
            (OPAQUE_SURFACE + surface_suffix, GLASS_SURFACE + surface_suffix), ((1.0, 1.0, 1.0, 1.0), (0.0, 0.0, 0.0, 0.3)),
            inside, open_volume, drive, solid, (inner_doors[0].material, _door_faces(mesh)) if inner_doors else None)
        paths += cut_files
    drawn = any(p.seams for p in parts)
    for name, level in (detail_levels or {}).items():
        # A hull with no drawn layout (a seamless organic skin, M10-T06) has a second set only where it is written smaller.
        if not drawn and int((detail_shrink or {}).get(name, 1)) <= 1:
            continue
        lesser = maps if not drawn else bake_maps(dataclasses.replace(atlas, part_seams=tuple(p.seams.up_to(level) for p in parts)), style,
                                                  seed, occlusion, paintable, normal_scale, livery_stripe is not None)
        if lesser is not maps:
            lesser["normal"] = shrink_map(lesser["normal"], normal_shrink, "normal")
        if standard is not None and lesser is not maps:
            lesser = standard.stamp(lesser, name)
        files = {key: f"{asset_id}_{key}_{name}.png" for key in DETAIL_KEYS}
        shrink = int((detail_shrink or {}).get(name, 1))
        if shrink > 1:  # a lighter set shrinks the glow map with the others (M10-T05: a low set a mip level down)
            files["emissive"] = f"{asset_id}_emissive_{name}.png"
            lesser = {**lesser, "emissive": maps["emissive"]}
        for key, file in files.items():
            paths.append(write_png(out_dir / file, shrink_map(lesser[key], shrink, key)))
            sidecar = out_dir / (file + ".import")
            sidecar.write_text(import_sidecar(key, key in high_quality_keys, streamed), encoding="utf-8", newline="\n")
            paths.append(sidecar)
        for surface in section["surfaces"]:
            surface.setdefault("detail", {})[name] = dict(files)
    if paintable:
        digits = out_dir / f"{asset_id}_{DIGITS_KEY}.png"
        paths.append(write_png(digits, digit_atlas()))
        sidecar = Path(str(digits) + ".import")
        sidecar.write_text(digit_import_sidecar(), encoding="utf-8", newline="\n")
        paths.append(sidecar)
        hull = style.materials.get("hull")
        section["livery"] = livery_section(digits.name, hull.albedo if hull is not None else (0.35, 0.35, 0.35), livery_scheme)
        if livery_stripe is not None:
            section["livery"]["stripe_paint"] = [round(float(c), 5) for c in livery_stripe]
    return paths, section


__all__ = ["DEFAULT_ATLAS_PX", "DEFAULT_TEXEL_M", "DOOR_SURFACE", "DRIVE_SURFACE", "LAMP_SURFACE", "ChunkCut", "PackedParts", "SectionCut", "TexturedPart", "atlas_of", "band_edges", "exact_points_sidecar", "import_sidecar", "interior_mesh_name",
           "pack_parts", "seamless_lods_sidecar", "write_textured_mesh"]
