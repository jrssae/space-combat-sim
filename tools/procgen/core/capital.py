"""The capital ships' build pipeline (M10-T05, D12.1; docs/assets-capital.md, "Capital framework").

A capital generator composes modules of the capital parts library (``parts/capital.py``), names the damage section each
belongs to and hands a :class:`CapitalSpec` to :func:`build`, which writes the whole output contract:

* **pieces**: the hull, and one piece per rotating section (a pivot on its axis and a spin), each a textured mesh on an atlas
  of its own with the high texture set and the low one a mip level down (Q38), through the civilians' writer
  (``core/civilian.py``). All pieces share one
  near-field detail tile laid in their own space by the renderer (D72's two texel tiers), named by every opaque surface's
  ``world_detail``;
* **sections** (``manifest.sections[]``): the damage sections. A section is whole modules: its break-up chunk is cut from
  its piece's mesh along its modules' boundaries (``core/chunks.py``), made whole and closed with torn metal (``core/chunk_pieces.py``), and
  its collision is one entry of ``manifest.collision.pieces`` (M7's builder, ``core/collision.py``), so a chunk keeps its collision;
* **hardpoints** (``hardpoints.json``): the ships' contract plus ``weapons``, ``bays``, ``engines``, ``rotors`` and
  ``lights``, each naming its section.

Frames: modules are placed in the authored frame (x to starboard, y up, z aft from the bow). The body frame is centred on
the visible surface's centroid or the spec's own ``origin`` (``manifest.centroid_offset``); a rotating piece's mesh and collision are in its own frame,
on its pivot. Hardpoints, chunk offsets and section boxes are all in the body frame with the rotating pieces at rest.

Starboard modules (``side`` RIGHT) and sections named ``..._r`` get their port twins here.
"""

from __future__ import annotations

import dataclasses
import json
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

from ..parts import capital as cp
from ..parts import capital_bays as bays
from ..parts import Part, mass_centroid, total_mass
from ..styles.capital import CapitalStyle
from . import civilian as cv
from . import collision as col
from . import chunk_pieces, crossing, far_levels, far_mesh, glyphs, hull_decals
from .budgets import LOW_SHRINK, low_set_mb, texture_mb
from .context import AssetOutputs, BuildContext
from .image import write_png
from .manifest import build_manifest, validate_manifest, validate_mesh_section, write_manifest
from .sections import cuts_from_planes, solid_of
from .silhouette import far_section
from .textured_mesh import import_sidecar
from .textures import FLOOD_GREY, Marking

Vec3 = tuple[float, float, float]

SECTION_KINDS = ("reactor", "magazine", "fuel", "bridge", "hangar", "engine", "habitat", "structure")
EXPLOSIVE_KINDS = ("reactor", "magazine", "fuel")  # a section of these blows the ship up (D12.5)
HULL_PIECE = "hull"
HARDPOINTS_NAME = "hardpoints.json"
DETAIL_KEYS = ("albedo", "normal")
SHARE_TOLERANCE = 1e-6
CHASE_ANCHOR_SHARE = (0.3, 1.2)
CABIN_RANGE_SHARE = 0.05
MIN_SPACING_M, MAX_SPACING_M, SPACING_PER_LENGTH = 0.5, 4.0, 1.0 / 300.0


@dataclass(frozen=True)
class Section:
    """A damage section: its kind, its share of the hull's points, the energy of its blast (explosive kinds only), the piece
    it is part of and where its chunk breaks away (authored frame; by default the point of its box nearest the ship's
    middle)."""

    name: str
    kind: str
    hull_share: float
    blast_energy_j: float = 0.0
    piece: str = HULL_PIECE
    joint: Vec3 | None = None

    def twin(self) -> Section:
        joint = None if self.joint is None else (-self.joint[0], self.joint[1], self.joint[2])
        return dataclasses.replace(self, name=cp.left_name(self.name), joint=joint)


@dataclass(frozen=True)
class PieceSpec:
    """A render piece: its atlas, and for a rotating one its pivot (authored frame, on its axis), axis and spin. A part with two poses
    has a swing in place of a spin, done in ``move_s`` seconds: modeled open, it closes round its axis by ``closed_deg``; modeled closed, it
    opens by sliding ``open_m`` along its axis. One that turns may draw in as it closes, to ``closed_width`` of what it measures along its
    axis (a Vorlon petal, wide when open). A piece that ``runs_open`` spins only while its ship stands open. A ``fixed`` one never moves:
    it is apart for an atlas of its own, and so it can break off a ship that flies on."""

    name: str = HULL_PIECE
    atlas_px: int = 2048
    pivot: Vec3 = (0.0, 0.0, 0.0)
    axis: Vec3 = (0.0, 0.0, 1.0)
    spin_rad_s: float = 0.0
    closed_deg: float = 0.0
    move_s: float = 0.0
    closed_width: float = 1.0
    open_m: float = 0.0
    runs_open: bool = False
    fixed: bool = False
    high_quality_color: bool = False  # its color and glow maps imported with the better compression: dark grays and dim light keep an even hue
    high_quality_finish: bool = False  # and its roughness and metal: on a coarse atlas the edge between skin and paint shows no blocks
    fine_color: bool = False  # the full set's color map alone in the better compression, counted in the budget: no blotches of false color up close
    band_shrink: int = 1  # its crease band map this many times smaller than its atlas (1 or 2; M10-T68, Q121)
    normal_shrink: int = 1  # its normal map this many times smaller than its atlas: a hull whose shape is all in its faces has next to nothing in it
    # An enormous piece is drawn in render sections, each its own LOD chain (docs/howto-capital-ship.md, "Slicing an enormous
    # hull"): their names bow to stern, and the cut planes between them as authored z (one fewer, ascending).
    slices: tuple[str, ...] = ()
    slice_z: tuple[float, ...] = ()
    # The walls that hide the joints end where the hull does (``core/sections.solid_of``): for a hull whose cuts cross bars, webs or
    # blades thinner than a wall is deep. Its modules must be closed shells there.
    walls_inside: bool = False
    backs: bool = False  # faces an eye outside sees from behind are drawn from both sides: for a source model with single sheets or parts that stand open

    def motion(self) -> dict[str, Any]:
        """How the piece moves, as the game reads it: its spin, and its swing when it has one."""
        way = {"closed_deg": float(self.closed_deg)} if self.closed_deg != 0.0 else {"open_m": float(self.open_m)}
        narrow = {"closed_width": float(self.closed_width)} if self.closed_width != 1.0 else {}
        swing = {"swing": {**way, **narrow, "move_s": float(self.move_s)}} if self.swings else {}
        return {"spin_rad_s": float(self.spin_rad_s), **swing, **({"runs_open": True} if self.runs_open else {}), **({"fixed": True} if self.fixed else {})}

    @property
    def swings(self) -> bool:
        return self.closed_deg != 0.0 or self.open_m != 0.0


@dataclass(frozen=True)
class MeetingPoint:
    """Where the beams of the hull's emitters (hardpoints of kind ``emitter``) meet, in the authored frame."""

    name: str
    position: Vec3


@dataclass(frozen=True)
class Pose:
    position: Vec3
    forward: Vec3 = (0.0, 0.0, -1.0)
    up: Vec3 = (0.0, 1.0, 0.0)


@dataclass(frozen=True)
class JumpPoint:
    """Where the ship opens its own jump point: this far ahead of its bow on the axis. The game sizes the mouth by the hull."""

    ahead_m: float


@dataclass(frozen=True)
class CapitalSpec:
    """What a capital generator hands the framework. ``ship_class`` names its budget class (``core/budgets.py``);
    ``bridge`` is the view from its bridge (the cockpit camera); ``collision`` what one section's body part may carry;
    ``cover_*`` how close the collision must sit to the skin; ``notes`` are written into the manifest (what is not final)."""

    asset_id: str
    generator_version: int
    ship_class: str
    modules: tuple[cp.Module, ...]
    sections: tuple[Section, ...]
    style: CapitalStyle
    bridge: Pose
    pieces: tuple[PieceSpec, ...] = (PieceSpec(),)
    jump_point: JumpPoint | None = None
    meeting_point: MeetingPoint | None = None
    collision: col.Budget = col.Budget(max_shapes=64)
    cover_tolerance_m: float = 1.0
    cover_reach_m: float = 2.5
    detail_px: int = 1024
    notes: tuple[str, ...] = ()
    markings: tuple[tuple[str, Marking], ...] = ()  # painted or lit decals baked into the hull's maps, by the module they belong to
    indoors: Mapping[str, Callable[[np.ndarray], np.ndarray]] = dataclasses.field(default_factory=dict)  # by piece: which points (authored frame) lie in a hold the sun never lights, beside the bays' halls
    piece_surface: Mapping[str, Mapping[str, Any]] = dataclasses.field(default_factory=dict)  # more keys for one piece's opaque surface entries
    # By piece: a finer mesh (authored frame) whose shape its normal map carries, and how far each of that mesh's vertices reaches, m.
    fine_meshes: Mapping[str, tuple[Mesh, float]] = dataclasses.field(default_factory=dict)
    piece_tiles: Mapping[str, Any] = dataclasses.field(default_factory=dict)  # by piece: a near tile of its own in place of the skin's (``name``, ``px``, ``tile_m``, ``maps(seed)``)
    far_care: far_mesh.FarCare = far_mesh.FarCare()  # what its far meshes are cut with
    far_levels: tuple[far_levels.FarLevel, ...] = far_levels.STANDARD  # the lighter meshes that stand in for it, nearest first
    mass_off_axis: bool = False  # its mass lies well above or below y = 0: the ship turns about where that is, not about the axis
    shells: Callable[[], np.ndarray] | None = None  # every closed solid's triangles (authored frame), for a hull whose modules leave out faces shut inside others
    origin: tuple[float, float] | None = None  # the body origin's (y, z), kept through a change of what is visible; None: the visible surface's centroid


# --- the section model (pure) ------------------------------------------------------------------------------------------
def all_sections(spec: CapitalSpec) -> list[Section]:
    """The sections with the port twin of every ``..._r`` one, twin after original."""
    out: list[Section] = []
    for s in spec.sections:
        out.append(s)
        if s.name.endswith("_r"):
            out.append(s.twin())
    return out


def all_modules(spec: CapitalSpec) -> list[cp.Module]:
    return cp.with_twins(spec.modules)


def problems(spec: CapitalSpec) -> list[str]:
    """Everything wrong with the spec's section model, in words; empty when it holds together."""
    out: list[str] = []
    sections = all_sections(spec)
    names = [s.name for s in sections]
    pieces = {p.name: p for p in spec.pieces}
    if len(pieces) != len(spec.pieces) or HULL_PIECE not in pieces:
        out.append(f"pieces must have unique names and include {HULL_PIECE!r}")
    if any(p.normal_shrink != 1 for p in spec.pieces[1:]):
        out.append("only the first piece may take a smaller normal map: the budget counts no other")
    if len(set(names)) != len(names):
        out.append("section names must be unique")
    for s in sections:
        if s.kind not in SECTION_KINDS:
            out.append(f"section {s.name!r}: unknown kind {s.kind!r}")
        if s.hull_share <= 0.0:
            out.append(f"section {s.name!r}: its hull share must be above zero")
        if s.piece not in pieces:
            out.append(f"section {s.name!r}: unknown piece {s.piece!r}")
        if s.kind in EXPLOSIVE_KINDS and s.blast_energy_j <= 0.0:
            out.append(f"section {s.name!r}: a {s.kind} section needs a blast energy")
        if s.kind not in EXPLOSIVE_KINDS and s.blast_energy_j != 0.0:
            out.append(f"section {s.name!r}: only reactor, magazine and fuel sections have a blast energy")
    total = sum(s.hull_share for s in sections)
    if abs(total - 1.0) > SHARE_TOLERANCE:
        out.append(f"the sections' hull shares add up to {total:.6f}, not 1")
    modules = all_modules(spec)
    module_names = [m.name for m in modules]
    if len(set(module_names)) != len(module_names):
        out.append("module names must be unique")
    held = {m.section for m in modules}
    for m in spec.modules:
        if m.side == cp.RIGHT and not m.name.endswith("_r"):
            out.append(f"module {m.name!r}: a starboard module's name ends in _r")
    for m in modules:
        if m.section not in names:
            out.append(f"module {m.name!r}: unknown section {m.section!r}")
    for s in sections:
        if s.name not in held:
            out.append(f"section {s.name!r} has no module")
    points = [h for m in modules for h in m.hardpoints]
    point_names = [h.name for h in points]
    if len(set(point_names)) != len(point_names):
        out.append("hardpoint names must be unique")
    engines = [h for h in points if h.kind == cp.ENGINE]
    thrust = sum(float(h.params.get("share", 0.0)) for h in engines)
    if engines and abs(thrust - 1.0) > SHARE_TOLERANCE:
        out.append(f"the engines' thrust shares add up to {thrust:.6f}, not 1")
    for p in spec.pieces:
        ways = (p.spin_rad_s != 0.0) + (p.closed_deg != 0.0) + (p.open_m != 0.0) + p.fixed
        if ways != (p.name != HULL_PIECE):
            out.append(f"piece {p.name!r}: a piece beside the hull needs a spin, a closed pose or a slide, not both, or is fixed; the hull does not spin or swing")
        if abs(p.closed_deg) > 180.0 or (p.swings and p.move_s <= 0.0):
            out.append(f"piece {p.name!r}: it closes by up to 180 degrees either way, in some time")
        if not 0.1 <= p.closed_width <= 1.0 or (p.closed_width != 1.0 and p.closed_deg == 0.0):
            out.append(f"piece {p.name!r}: only a piece that turns closed draws in, to a tenth of its width at most")
        if p.runs_open and (p.spin_rad_s == 0.0 or not any(q.open_m != 0.0 for q in spec.pieces)):
            out.append(f"piece {p.name!r}: only a spin runs while the ship stands open, and only in a ship that opens")
    turning = {s.name for s in sections if s.piece != HULL_PIECE}
    emitters = [(m.section, h.name) for m in modules for h in m.hardpoints if h.kind == cp.EMITTER]
    if (len(emitters) >= 2) != (spec.meeting_point is not None) or len(emitters) == 1:
        out.append("two or more emitters and a meeting point go together")
    out += [f"emitter {name!r} stands on a piece that moves" for section, name in emitters if section in turning]
    if spec.meeting_point is not None and spec.meeting_point.name in point_names:
        out.append(f"meeting point {spec.meeting_point.name!r} has a hardpoint's name")
    return out + crossing.not_crossing(spec.asset_id, hardpoint_lists(modules, np.zeros(3))["weapons"])


def dressed(spec: CapitalSpec, seed: int) -> list[cp.Module]:
    """The spec's modules (twins not yet made) wearing the style's skin: a layout per module in its own box."""
    skin = spec.style.skin
    out = []
    for k, m in enumerate(spec.modules):
        lo, hi = (tuple(float(c) for c in v) for v in m.part.mesh.bounds())
        if m.skin == cp.SKIN_HULL:
            layout = skin.hull_layout(lo, hi, seed + 131 * (k + 1))
        elif m.skin == cp.SKIN_FITTING:
            layout = skin.fitting_layout(lo, hi, seed + 131 * (k + 1))
        else:
            layout = m.part.seams
        out.append(dataclasses.replace(m, part=m.part.with_seams(layout)))
    return out


def section_shapes(modules: Sequence[cp.Module], sections: Sequence[Section], budget: col.Budget) -> dict[str, list[col.Shape]]:
    """Each section's convex shapes (authored frame), its modules' own, merged down to the budget."""
    out: dict[str, list[col.Shape]] = {s.name: [] for s in sections}
    for m in modules:
        out[m.section] += list(m.shapes)
    return {name: col.merge_to_budget(shapes, budget) for name, shapes in out.items()}


def default_spacing(length_m: float) -> float:
    """The surface samples' spacing for a hull this long: a three-hundredth of it, within half a metre and four."""
    return float(min(MAX_SPACING_M, max(MIN_SPACING_M, length_m * SPACING_PER_LENGTH)))


# --- hardpoints ----------------------------------------------------------------------------------------------------------
def _json_params(params: dict[str, Any], offset: np.ndarray) -> dict[str, Any]:
    moved = lambda p: cv.r(np.asarray(p, dtype=float) - offset)  # noqa: E731
    return {k: moved(v) if k in cp.POINT_PARAMS else [moved(p) for p in v] if k in cp.POINT_LIST_PARAMS else v for k, v in params.items()}


def hardpoint_lists(modules: Sequence[cp.Module], offset: np.ndarray) -> dict[str, list[dict[str, Any]]]:
    """The capital hardpoints by list (body frame): ``weapons``, ``bays``, ``engines``, ``lights``, ``marks`` (painted
    lettering, ``core/glyphs.py``) and, when the hull has any, ``doors`` (a bay's roll-up door), ``docking_ports`` (collars, in
    the small craft's form: ``position``, ``out``, ``up``), ``seats`` (the guns the model shows, M10-T68), ``cradles`` (the
    pads fighters dock on outside the hull, in the form ``CarrierCradles`` reads), ``emitters`` (whose beams meet at the spec's
    ``meeting_point``), ``jets`` (its maneuvering jets), ``retros`` (its braking engines) and ``gun_houses`` (what weapons that name it in ``rides`` turn with), in
    module order."""
    out: dict[str, list[dict[str, Any]]] = {"weapons": [], "bays": [], "engines": [], "lights": [], "marks": [], "doors": [], "docking_ports": [],
                                            "seats": [], "cradles": [], "emitters": [], "jets": [], "retros": [], "gun_houses": []}
    for m in modules:
        for h in m.hardpoints:
            base = {"name": h.name, "section": m.section, "position": cv.r(h.position - offset)}
            params = _json_params(dict(h.params), offset)
            if h.kind in cp.WEAPON_KINDS:
                out["weapons"].append({**base, "kind": h.kind, "forward": cv.r(h.forward), "up": cv.r(h.up), **params})
            elif h.kind in cp.LAUNCH_KINDS:
                out["bays"].append({**base, "kind": h.kind, "forward": cv.r(h.forward), "up": cv.r(h.up), **params})
            elif h.kind == cp.ENGINE:
                out["engines"].append({**base, "thrust": cv.r(h.forward), "exhaust": cv.r(-h.forward), **params})
            elif h.kind == cp.RETRO:
                out["retros"].append({**base, "thrust": cv.r(h.forward), "exhaust": cv.r(-h.forward), **params})
            elif h.kind == cp.JET:
                out["jets"].append({**base, "thrust": cv.r(h.forward), "exhaust": cv.r(-h.forward), **params})
            elif h.kind == cp.MARK:
                out["marks"].append({**base, "normal": cv.r(h.forward), "up": cv.r(h.up), **params})
            elif h.kind == cp.DOOR:
                out["doors"].append({**base, "forward": cv.r(h.forward), "up": cv.r(h.up), **params})
            elif h.kind == cp.DOCK:
                out["docking_ports"].append({**base, "out": cv.r(h.forward), "up": cv.r(h.up), **params})
            elif h.kind == cp.SEAT:
                out["seats"].append({**base, "forward": cv.r(h.forward), "up": cv.r(h.up), **params})
            elif h.kind == cp.CRADLE:
                reach = float(params.pop("approach_m"))
                out["cradles"].append({**base, **params, "forward": cv.r(h.forward), "up": cv.r(h.up), "approach_from": cv.r(h.position + reach * h.up - offset),
                                       "approach": cv.r(-h.up), "release": cv.r(h.up)})
            elif h.kind == cp.GUN_HOUSE:
                out["gun_houses"].append({**base, "forward": cv.r(h.forward), "up": cv.r(h.up), **params})
            elif h.kind == cp.EMITTER:
                out["emitters"].append({**base, "forward": cv.r(h.forward), "up": cv.r(h.up), **params})
            else:
                out["lights"].append({**base, "direction": cv.r(h.forward), **params})
    for optional in ("doors", "docking_ports", "seats", "cradles", "emitters", "jets", "retros", "gun_houses"):
        if not out[optional]:
            del out[optional]  # a hull without them writes what it always did
    return out


def _legacy_pods(engines: Sequence[dict[str, Any]]) -> list[dict[str, Any]]:
    """The engines in the ships' ``pods[]`` form, which the game's plumes read."""
    side = lambda x: "centre" if abs(x) < 1e-6 else ("right" if x > 0.0 else "left")  # noqa: E731
    return [{"name": e["name"], "side": side(e["position"][0]), "center": e["position"],
             "main": {"position": e["position"], "exhaust": e["exhaust"], "radius": e["radius_m"]}} for e in engines]


def _legacy_nav_lights(lights: Sequence[dict[str, Any]], bridge: list[float], length: float) -> dict[str, Any]:
    """The lamps in the ships' ``nav_lights`` form, which the game's light rig reads: the first port, starboard and top lamp,
    the first beacon as the top lamp and the bridge as the cabin's glow. Empty unless the hull has all four lamps (the
    game's parser takes the whole set or none)."""
    first: dict[str, dict[str, Any]] = {}
    for light in lights:
        first.setdefault(light["role"], light)
    if any(role not in first for role in ("port", "starboard", "top", "beacon")):
        return {}
    return {"port": first["port"]["position"], "starboard": first["starboard"]["position"], "top": first["top"]["position"],
            "top_lamp": first["beacon"]["position"], "top_lamp_range_m": first["beacon"]["range_m"],
            "cabin": bridge, "cabin_range_m": round(CABIN_RANGE_SHARE * length, 2)}


# --- the build -----------------------------------------------------------------------------------------------------------
@dataclass
class _Piece:
    spec: PieceSpec
    stem: str  # the file stem: the asset id for the hull, ``<id>_<piece>`` for the others
    frame: np.ndarray  # the piece's origin in the authored frame
    sections: list[str]
    hull: cv.HullFiles | None = None


def _write_detail(out_dir: Path, spec: CapitalSpec, seed: int, px: int) -> tuple[list[Path], dict[str, Any]]:
    """The shared near-field tile's maps and the entry every opaque surface names them by; none for a seamless skin."""
    maps = spec.style.skin.detail_tile(px, seed)
    if maps is None:
        return [], {}
    return _write_tile(out_dir, f"{spec.asset_id}_detail", maps, getattr(spec.style.skin, "tile", None), float(spec.style.skin.tile_m), px)


def _write_tile(out_dir: Path, stem: str, maps: Mapping[str, np.ndarray], tile: Any, tile_m: float, px: int) -> tuple[list[Path], dict[str, Any]]:
    files: list[Path] = []
    names: dict[str, Any] = {}
    for key in DETAIL_KEYS:
        name = f"{stem}_{key}.png"
        png = write_png(out_dir / name, maps[key])
        sidecar = Path(str(png) + ".import")
        sidecar.write_text(import_sidecar(key), encoding="utf-8", newline="\n")
        files += [png, sidecar]
        names[key] = name
    # A tile made to turn is turned cell by cell in the game; one that darkens by a known mean has it baked into the far maps.
    turns = {"turns": True} if getattr(tile, "turnable", False) else {}
    mean = {"mean": round(float(tile.mean()), 4)} if callable(getattr(tile, "mean", None)) else {}
    return files, {**names, "tile_m": tile_m, "px": int(px), **turns, **mean}


def _joint(section: Section, shapes: Sequence[col.Shape], centre: np.ndarray) -> np.ndarray:
    if section.joint is not None:
        return np.asarray(section.joint, dtype=float)
    lo = np.min([s.bounds()[0] for s in shapes], axis=0)
    hi = np.max([s.bounds()[1] for s in shapes], axis=0)
    return np.clip(centre, lo, hi)


def _hall_faces(halls: Sequence[bays.Hall], frame: np.ndarray, hold: Callable[[np.ndarray], np.ndarray] | None) -> Callable[[np.ndarray, np.ndarray], np.ndarray] | None:
    """Which of a piece's faces (its own frame) lie in its bays' halls or its ``hold``, kept out of the sun's light (M10-T72); None with neither."""
    if not halls and hold is None:
        return None
    return lambda points, _normals: bays.inside_halls(halls, points + frame) | (hold(points + frame) if hold is not None else False)


def _hall_space(halls: Sequence[bays.Hall], frame: np.ndarray) -> Callable[[np.ndarray], np.ndarray] | None:
    """Which points (a piece's own frame) lie in the open space of its bays' halls, where no section skirt may stand (M10-T68)."""
    if not halls:
        return None
    return lambda points: bays.inside_halls(halls, points + frame)


def _solid(modules: Sequence[cp.Module], frame: np.ndarray) -> Callable[[np.ndarray], np.ndarray]:
    """Which points (a piece's own frame) of a plane across the hull lie inside one of its modules."""
    return solid_of(np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in modules]) - frame)


def _set_crossings(weapons: list[dict[str, Any]], pieces: Sequence[_Piece], offset: np.ndarray) -> None:
    """The nearest safe crossing of the guns and beams locked ahead, swept against the drawn hull and its rotating pieces."""
    if not any(w.get(crossing.OPT_IN) for w in weapons):
        return
    drawn = [(p.spec, (p.hull.mesh.vertices + (p.frame - offset))[p.hull.mesh.faces], p.frame - offset) for p in pieces]
    hull = np.concatenate([tris for spec, tris, _ in drawn if spec.name == HULL_PIECE])
    crossing.fill(weapons, hull, [(tris, pivot, spec.axis) for spec, tris, pivot in drawn if spec.name != HULL_PIECE])


def build(spec: CapitalSpec, ctx: BuildContext) -> AssetOutputs:
    """Generate the capital hull into ``ctx.out_dir``. Options: ``spacing`` (m, the surface samples'), ``atlas_px`` (every
    piece's atlas, for small test builds), ``detail_px`` (the shared tile), ``far_mesh`` (false: no far meshes), ``torn_metal`` (false: the chunks stay
    open and ungrouped, for a test build that does not look at them),
    ``cover_spacing`` (m: the skin samples the collision's cover is measured on are thinned to this, for a hull whose skin
    has millions of them; default the surface samples' own)."""
    outputs = _build_ship(spec, ctx)
    if ctx.option("torn_metal", True) and chunk_pieces.torn_metal(spec.asset_id):
        out_dir, known = Path(ctx.out_dir), set(outputs.files)
        chunk_pieces.redo(out_dir)
        made = [out_dir / f"{name}{end}" for name in chunk_pieces.files(json.loads((out_dir / HARDPOINTS_NAME).read_text(encoding="utf-8"))["chunks"])
                for end in ("", ".import")]
        outputs = dataclasses.replace(outputs, files=(*outputs.files, *(p for p in made if p.is_file() and p not in known)))
    if not ctx.option("far_mesh", True):
        return outputs
    # Made from the finished pieces once the build's working data is gone: the far meshes read them back from disk (M10-T89).
    manifest = outputs.manifest
    files = far_mesh.add_far_meshes(Path(ctx.out_dir), manifest, spec.ship_class, care=spec.far_care, levels=spec.far_levels)
    files = far_mesh.without_heavier(Path(ctx.out_dir), manifest, files)
    validate_manifest(manifest)
    for piece in manifest["pieces"].values():
        validate_mesh_section(piece["mesh"])
    write_manifest(Path(ctx.out_dir), manifest)
    return dataclasses.replace(outputs, files=(*outputs.files, *files))


def mass_center(spec: CapitalSpec, parts: Sequence[Part]) -> np.ndarray:
    """Where the ship turns about: its parts' middle along the hull, on the axis unless ``mass_off_axis`` (built frame)."""
    _x, y, z = mass_centroid(parts)
    return np.array([0.0, float(y) if spec.mass_off_axis else 0.0, float(z)])


def _build_ship(spec: CapitalSpec, ctx: BuildContext) -> AssetOutputs:
    wrong = problems(spec)
    if wrong:
        raise ValueError(f"{spec.asset_id}: " + "; ".join(wrong))
    out_dir = Path(ctx.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    comments = (f"{spec.asset_id} generator v{spec.generator_version} seed {ctx.seed}",)
    sections = all_sections(spec)
    by_name = {s.name: s for s in sections}
    originals = dressed(spec, ctx.seed)
    modules = cp.with_twins(originals)

    whole_lo, whole_hi = np.min([m.part.mesh.bounds()[0] for m in modules], axis=0), np.max([m.part.mesh.bounds()[1] for m in modules], axis=0)
    length = float(whole_hi[2] - whole_lo[2])
    spacing = float(ctx.option("spacing", default_spacing(length)))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")

    pieces_in = [cv.Piece(m.part.renamed(m.name, group=m.section), m.solid, m.side, m.fine) for m in originals]
    sampled = cv.sample_pieces(pieces_in, ctx, spacing)
    offset = cv.centroid(sampled) if spec.origin is None else np.array([0.0, *spec.origin])

    detail_files, detail = _write_detail(out_dir, spec, ctx.seed, int(ctx.option("detail_px", spec.detail_px)))
    files: list[Path] = list(detail_files)
    own_tiles: dict[str, dict[str, Any]] = {}
    for tile in {t.name: t for t in spec.piece_tiles.values()}.values():
        tile_files, own_tiles[tile.name] = _write_tile(out_dir, f"{spec.asset_id}_{tile.name}", tile.maps(ctx.seed), tile, float(tile.tile_m), int(tile.px))
        files += tile_files
    pieces: list[_Piece] = []
    chunks: list[dict[str, Any]] = []
    shapes = section_shapes(modules, sections, spec.collision)
    marks: dict[str, tuple[Marking, ...]] = {}
    for module_name, marking in spec.markings:
        marks[module_name] = (*marks.get(module_name, ()), marking)
    halls = bays.halls_of(modules)
    for p in spec.pieces:
        hull_piece = p.name == HULL_PIECE
        piece = _Piece(p, spec.asset_id if hull_piece else f"{spec.asset_id}_{p.name}", offset if hull_piece else np.asarray(p.pivot, dtype=float),
                       [s.name for s in sections if s.piece == p.name])
        mine = [s for s in sampled if by_name[s.piece.group].piece == p.name]
        piece_ctx = dataclasses.replace(ctx, options={"atlas_px": p.atlas_px, **ctx.options})
        style = spec.style.style if p.band_shrink == 1 else dataclasses.replace(
            spec.style.style, extra={**spec.style.style.extra, "crease_band_map_shrink": p.band_shrink})
        fine = None
        if p.name in spec.fine_meshes:
            shape, reach_m = spec.fine_meshes[p.name]
            fine = shape.transformed(np.eye(3), tuple(-piece.frame))
            style = dataclasses.replace(style, extra={**style.extra, "fine_reach_m": reach_m})
        cuts = cuts_from_planes(p.slices, [z - float(piece.frame[2]) for z in p.slice_z]) if p.slices else ()
        own = [h for section, h in halls if by_name[section].piece == p.name]
        solid = None
        if p.walls_inside:
            solid = solid_of(spec.shells() - piece.frame) if spec.shells is not None else _solid([m for m in modules if by_name[m.section].piece == p.name], piece.frame)
        piece.hull = cv.write_hull(out_dir, piece.stem, cv.hull_parts(mine, piece.frame, marks), piece.sections, style, piece_ctx, comments,
                                   low_shrink=LOW_SHRINK, high_quality_color=p.high_quality_color, high_quality_finish=p.high_quality_finish, fine_color=p.fine_color, normal_shrink=p.normal_shrink, interior=_hall_faces(own, piece.frame, spec.indoors.get(p.name)), sections=cuts,
                                   open_volume=_hall_space(own, piece.frame), solid=solid, backs=p.backs, fine_mesh=fine)
        near = own_tiles[spec.piece_tiles[p.name].name] if p.name in spec.piece_tiles else detail
        files += piece.hull.files
        for surface in piece.hull.mesh_section["surfaces"]:
            if not surface["blend"]:
                if near:
                    surface["world_detail"] = dict(near)
                surface.update(spec.style.surface)
                surface.update(spec.piece_surface.get(p.name, {}))
        at = piece.frame - offset  # the piece's origin in the body frame
        for chunk in piece.hull.chunks:
            joint = _joint(by_name[chunk["name"]], shapes[chunk["name"]], offset)
            chunks.append({**chunk, "offset": cv.r(np.asarray(chunk["offset"]) + at), "piece": p.name, "joint": cv.r(joint - offset)})
        pieces.append(piece)
    piece_of = {name: piece for piece in pieces for name in piece.sections}

    greebles = {m.name for m in originals if not m.covered}  # shots pass through them: no shapes need cover their surface
    skin = np.concatenate([s.samples.positions for s in sampled if s.piece.part.name not in greebles and s.paint_name not in greebles])
    cover_spacing = float(ctx.option("cover_spacing", spacing))
    if cover_spacing > spacing:  # one sample a cell of that size: the cover's tolerance is many times it
        skin = skin[np.unique(np.floor(skin / cover_spacing).astype(np.int64), axis=0, return_index=True)[1]]
    cover = col.skin_coverage([s for group in shapes.values() for s in group], skin, spec.cover_tolerance_m, spec.cover_reach_m, max(spacing, cover_spacing))
    collision = col.section({name: [s.translated(-piece_of[name].frame) for s in group] for name, group in shapes.items()}, spec.collision)
    for entry in collision["pieces"]:
        entry["piece"] = by_name[entry["name"]].piece
    collision["coverage"] = cover.to_json()

    lists = hardpoint_lists(modules, offset)
    _set_crossings(lists["weapons"], pieces, offset)
    parts = [m.part for m in modules]
    com = mass_center(spec, parts)
    bridge = cv.r(np.asarray(spec.bridge.position, dtype=float) - offset)
    rotors = [{"name": p.spec.name, "piece": p.spec.name, "pivot": cv.r(p.frame - offset), "axis": cv.r(p.spec.axis),
               **p.spec.motion(), "sections": list(p.sections)} for p in pieces if p.spec.name != HULL_PIECE]
    hp: dict[str, Any] = {
        "asset_id": spec.asset_id,
        "generator_version": spec.generator_version,
        "frame": "godot",
        "units": "m",
        "length_m": round(length, 3),
        "span_m": round(float(whole_hi[0] - whole_lo[0]), 3),
        "height_m": round(float(whole_hi[1] - whole_lo[1]), 3),
        "mass_kg": round(total_mass(parts), 1),
        "inertia_estimate_kg_m2": cv.r(cv.inertia_estimate(parts, com)),
        "center_of_mass": cv.r(com - offset),
        "cockpit_camera": {"position": bridge, "forward": cv.r(spec.bridge.forward),
                           "up": cv.r(spec.bridge.up)},
        "chase_anchor": {"position": cv.r((0.0, CHASE_ANCHOR_SHARE[0] * length, CHASE_ANCHOR_SHARE[1] * length))},
        "muzzles": [],
        "pods": _legacy_pods(lists["engines"]),
        "rcs": [],
        "collision": [],
        "nav_lights": _legacy_nav_lights(lists["lights"], bridge, length),
        "turrets": [],
        **lists,
        "rotors": rotors,
        "chunks": chunks,
    }
    if spec.jump_point is not None:
        hp["jump_point"] = {"position": cv.r(np.array([0.0, 0.0, float(whole_lo[2]) - spec.jump_point.ahead_m]) - offset),
                            "forward": [0.0, 0.0, -1.0]}
    if spec.meeting_point is not None:
        hp["meeting_point"] = {"name": spec.meeting_point.name, "position": cv.r(np.asarray(spec.meeting_point.position, dtype=float) - offset)}
    if lists["marks"]:
        mark_files, hp["mark_atlas"] = glyphs.write_atlas(out_dir, spec.asset_id, glyphs.line_of(lists["marks"]))
        files += mark_files
        pictures = [m for m in lists["marks"] if "image" in m]
        if pictures:
            files += hull_decals.write_images(out_dir, spec.asset_id, pictures, glyphs.import_sidecar(), FLOOD_GREY)
    hp_path = out_dir / HARDPOINTS_NAME
    hp_path.write_text(json.dumps(hp, indent=2) + "\n", encoding="utf-8", newline="\n")
    files.append(hp_path)

    held: dict[str, list[str]] = {s.name: [] for s in sections}
    for group in lists.values():
        for entry in group:
            held[entry["section"]].append(entry["name"])
    collision_by_name = {entry["name"]: entry for entry in collision["pieces"]}
    section_entries = []
    for s in sections:
        box = shapes[s.name]
        lo = np.min([q.bounds()[0] for q in box], axis=0) - offset
        hi = np.max([q.bounds()[1] for q in box], axis=0) - offset
        entry: dict[str, Any] = {
            "name": s.name,
            "kind": s.kind,
            "hull_share": round(float(s.hull_share), 6),
            "piece": s.piece,
            "chunk": s.name,
            "collision": s.name,
            "shapes": len(collision_by_name[s.name]["shapes"]),
            "hit_volumes": len(collision_by_name[s.name]["hit_volumes"]),
            "hardpoints": held[s.name],
            "modules": [m.name for m in modules if m.section == s.name],
            "aabb_min": cv.r(lo),
            "aabb_max": cv.r(hi),
        }
        if s.kind in EXPLOSIVE_KINDS:
            entry["blast_energy_j"] = float(s.blast_energy_j)
        section_entries.append(entry)

    piece_entries: dict[str, Any] = {}
    triangles = 0
    for piece in pieces:
        mesh = piece.hull.mesh_section
        entry = {"mesh": mesh, "aabb_min": cv.r(piece.hull.aabb_min), "aabb_max": cv.r(piece.hull.aabb_max), "sections": list(piece.sections)}
        if piece.spec.name != HULL_PIECE:
            entry.update({"pivot": cv.r(piece.frame - offset), "axis": cv.r(piece.spec.axis), **piece.spec.motion()})
        piece_entries[piece.spec.name] = entry
        triangles += int(mesh["triangles"])
    hull = next(p for p in pieces if p.spec.name == HULL_PIECE)
    at_rest = np.concatenate([p.hull.mesh.vertices + (p.frame - offset) for p in pieces])
    faces, base = [], 0
    for p in pieces:
        faces.append(p.hull.mesh.faces + base)
        base += len(p.hull.mesh.vertices)
    atlases, tile_px = [int(p.hull.mesh_section["atlas_px"]) for p in pieces], int(detail.get("px", 0))
    bands = [int(p.hull.mesh_section["atlas_px"]) // p.spec.band_shrink for p in pieces
             if any(s.get("band") for s in p.hull.mesh_section.get("surfaces", []))]
    normal_px = atlases[0] // spec.pieces[0].normal_shrink if spec.pieces[0].normal_shrink > 1 else 0
    fine = [px for px, p in zip(atlases, pieces, strict=True) if p.spec.fine_color]
    more_tiles = [t["px"] for t in own_tiles.values()]
    manifest = build_manifest(
        asset_id=spec.asset_id,
        generator_version=spec.generator_version,
        seed=ctx.seed,
        aabb_min=at_rest.min(axis=0),
        aabb_max=at_rest.max(axis=0),
        centroid_offset=offset,
        files={"obj": f"{spec.asset_id}.obj", "mesh": hull.hull.mesh_section["file"], "hardpoints": HARDPOINTS_NAME,
               **({f"detail_{k}": detail[k] for k in DETAIL_KEYS} if detail else {})},
        extra={
            "mesh": hull.hull.mesh_section,
            "pieces": piece_entries,
            "sections": section_entries,
            "chunks": [c["name"] for c in chunks],
            "surface_spacing_m": spacing,
            "dimensions_m": {"length": hp["length_m"], "span": hp["span_m"], "height": hp["height_m"]},
            "budget": {"class": spec.ship_class, "triangles": triangles, "texture_mb": round(texture_mb(atlases, tile_px, normal_px, bands, fine, more_tiles), 2),
                       "texture_mb_low": round(low_set_mb(atlases, tile_px, normal_px, bands, fine, more_tiles), 2)},
            "skin": spec.style.skin.name,
            **({"notes": list(spec.notes)} if spec.notes else {}),
            "far": far_section(at_rest, np.concatenate(faces)),
            "collision": collision,
        },
    )
    files.append(write_manifest(out_dir, manifest))
    warnings = () if cover.ok else (f"collision coverage: {cover.to_json()}",)
    return AssetOutputs(spec.asset_id, out_dir, manifest, tuple(files), warnings)


__all__ = ["EXPLOSIVE_KINDS", "HULL_PIECE", "SECTION_KINDS", "CapitalSpec", "JumpPoint", "MeetingPoint", "PieceSpec", "Pose", "Section", "all_modules",
           "all_sections", "build", "default_spacing", "dressed", "hardpoint_lists", "problems", "section_shapes"]
