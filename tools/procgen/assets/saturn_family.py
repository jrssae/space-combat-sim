"""``saturn_family``: the Earth Alliance Saturn freighters, six hulls from one set of parts (docs/assets-civilian.md, Q16).

Every Saturn is one lead ship (antenna, command disc, forward truss with its drum frame, engine section; the same size on
every variant) plus cargo. A cargo section is 100 m: a transport section (a banded hull cylinder with four pods on their
arms) or a tank section (three banded tanks). The Saturn 4s carry one section, the Saturn 8s two with a junction
between them, and the Saturn 3 three of the same pods in a stack behind its drum frame. Each variant record holds only
the layout (which cargo, how many sections, turrets, lights); the length follows from the parts. The sixth, ``saturn_4_bait``, is
the Saturn 4 transport with turret pods for boxes and bigger guns (``parts/saturn_bait.py``).

The pod is the standard cargo box: one object, the same shape and the same painted texels on every Saturn and wherever it hangs
(``core/standard_paint.py``). Each box and each lower tank is a chunk of its own, so it comes off (at the cargo bay or in a
break-up) alone; what holds it, the rails, arms and braces, belongs to the ship's chunks.

Outputs per id, as ``raider_fighter`` and ``starfury_aurora``: the textured mesh (``<id>.glb`` with its maps, levels of
detail built by Godot's importer), the fallback mesh (also the depth proxy), break-up chunks (an OBJ and a cut of the
textured mesh each), the style's turret model, ``hardpoints.json`` with ``turrets[]`` and the manifest. All of it is
derived from the placed pieces, so meshes and hardpoints agree by construction. The body origin is the centroid of the
visible surface (right-hand pieces sampled once and mirrored, centre-line pieces symmetrised, surface buried inside
another piece left out), so it lies on the centre plane.
"""

from __future__ import annotations

import dataclasses
import functools
import json
import re
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

from ..core import civilian as cv
from ..core import collision as col
from ..core.budgets import LOW_SHRINK, low_set_mb, texture_mb
from ..core.context import DEFAULT_SEED, AssetOutputs, BuildContext
from ..core.geometry import Mesh, mirror_matrix
from ..core.manifest import build_manifest, write_manifest
from ..core.sampling import SurfaceSamples, sample_mesh
from ..core.standard_paint import StandardPaint, standard_paint
from ..core.textured_mesh import TexturedPart, phase_steps
from ..parts import Part, mass_centroid, total_mass
from ..parts import layouts, saturn_bridge
from ..parts import saturn as sp
from ..parts import saturn_bait as bait
from ..parts import saturn_lead as sl
from ..parts.mouths import BOTH, mouth
from ..parts.propulsion import pilot_tags
from ..parts.saturn import CENTRE, RIGHT, Piece
from ..parts.turret import TurretSpec, write_turret
from ..styles import Style
from ..styles.ea_civilian import EA_CIVILIAN
from .saturn_bait_turrets import RIGS as BAIT_RIGS

GENERATOR_VERSION = 6  # 2: textured meshes (M5-T27); 3: the manifest's collision pieces (M7-T03); 4: the standard cargo box, its rail the ship's; 5: the bell's mouth; 6: braking nozzles
ATLAS_PX = 4096  # Q129: the Saturns build to the cruiser class's atlas
SHIP_CLASS = "cruiser"  # Q129: the capital-ship recipe's cruiser row (Q38): its low texture set a mip level down
BOX_TEXEL_M = 0.05  # the cargo box's texel on a 4 096 px atlas, the same on every Saturn (finer than any of their hulls')
COLLISION_PIECE = "hull"  # a Saturn is one rigid body
HARDPOINTS_NAME = "hardpoints.json"
JSON_DIGITS = 5
BURIED_MARGIN_M = 0.01

LEAD_FORE_M = 49.3  # the lead ship ahead of the first cargo section
ENGINE_INSET_M = 1.25  # the engine collar starts this far inside the last cylinder's aft dome
NAV_CLEARANCE_M = 0.15
CHASE_UP, CHASE_BACK = 0.3, 1.2  # chase anchor above and behind the centroid, in lengths
CABIN_RANGE = 0.05  # of the length

TURRET = TurretSpec()
TURRET_ARC_DEG = 200.0  # a hemisphere plus 10 degrees below the mount's base
TURRET_PAD_RADIUS = 1.6
UP = (0.0, 1.0, 0.0)
BANDS = ("band_light", "stripe", "band_light", "stripe", "band_light")
TANK_MASS_KG = 6_000_000.0  # a loaded tank; informational, ShipSpec (T16) sets the flight mass
CARGO_BOX, TURRET_POD = "cargo", "turrets"
# The box each kind hangs on its rails: the standard cargo box, or the bait ship's turret pod of the same shape, in its own paint.
BOXES: dict[str, Callable[[Style], list[Piece]]] = {CARGO_BOX: sp.transport_pod, TURRET_POD: lambda _style: bait.turret_pod()}
LAYOUTS = layouts.saturn(sp.CYLINDER_RADIUS, sp.DOME_DEPTH, sp.CYLINDER_Z[1] - sp.CYLINDER_Z[0], sp.POD.length, sp.POD.band, sp.DISC_CENTRE_Z)


@dataclass(frozen=True)
class Mount:
    """A turret mount (D61) in the authored frame; ``host`` is the chunk its pad belongs to (None: the disc's hub). A mount with a
    ``rig`` carries that model instead of the hull's own turret; it has a pad when it has a ``pad_radius``, and ``chunk`` is the
    part of the ship it goes with."""

    name: str
    position: tuple[float, float, float]
    up: tuple[float, float, float]
    host: str | None
    rig: str = ""
    pad_radius: float | None = None
    chunk: str = ""
    arc_deg: float = TURRET_ARC_DEG


# Q32 (supersedes Q19 for the command section): a turret on each flank of the command disc, on the rim's widest point,
# facing outboard, standing on a pad sunk into the rim; the cargo sections keep their dorsal mounts.
FLANK_X = round(sp.DISC_RADIUS + 0.3, 2)
LEAD_MOUNTS = (
    Mount("flank_l", (-FLANK_X, 0.0, sp.DISC_CENTRE_Z), (-1.0, 0.0, 0.0), "bow"),
    Mount("flank_r", (FLANK_X, 0.0, sp.DISC_CENTRE_Z), (1.0, 0.0, 0.0), "bow"),
)
FLANK_PAD_SINK_M = 1.2  # how far a flank pad reaches into the rim past the point it meets
FLANK_PAD_RADIUS = 0.8  # a post, not a drum: the rim is 1 m thick, and the turret's base overhangs it


@dataclass(frozen=True)
class Variant:
    """One hull's layout. ``cargo`` is ``transport``, ``tank`` or ``stack`` (the Saturn 3); ``spacing_m`` is the surface
    samples' spacing (they place the body origin and the chunks)."""

    asset_id: str
    cargo: str
    sections: int
    spacing_m: float
    chunks: tuple[str, ...]
    mounts: tuple[Mount, ...]
    starboard_light: tuple[float, float, float]
    top_light_z: float
    top_lamp: tuple[float, float, float]
    top_lamp_range_m: float
    bands: tuple[str, ...] = BANDS
    engine_scale: float = 1.0  # the Saturn 3's slim engine (Q20)
    far_cells: int = 0  # the far mesh's grid along the hull, 0 for the length's (``far_mesh.grid_cells``)
    box: str = CARGO_BOX  # what hangs on the rails (``BOXES``)
    turret: TurretSpec = TURRET  # the hull's own turret model and its paint
    turret_paint: Style = EA_CIVILIAN
    turret_dress: Callable[[str, Mesh], Mesh] | None = None  # repaints its pieces' faces

    def section_start(self, k: int) -> float:
        """Where cargo section ``k`` (from 0) starts."""
        return LEAD_FORE_M + k * sp.SECTION_LENGTH

    @property
    def engine_length(self) -> float:
        return self.engine_scale * sp.ENGINE_LENGTH

    @property
    def engine_front_z(self) -> float:
        if self.cargo == "stack":  # Q20: the bell's exit just behind the pods' aft faces
            return sp.STACK_FRONT_Z + sp.POD.width + sp.STACK_EXHAUST_CLEARANCE - self.engine_length
        return self.section_start(self.sections - 1) + sp.CYLINDER_Z[1] - ENGINE_INSET_M

    @property
    def length(self) -> float:
        return self.engine_front_z + self.engine_length


# The bait ship's guns on their rigs: the interceptor on the spine, its drum as wide as its turntable, and the eight pod turrets.
BAIT_MOUNTS = (Mount("dorsal_aft", (0.0, 9.3, 124.4), UP, "hull", bait.INTERCEPTOR_ID, 3.9, "hull"),
               *(Mount(m.name, m.position, m.up, None, bait.POD_TURRET_ID, None, m.chunk, 180.0) for m in bait.mounts(LEAD_FORE_M)))
STACK_RIDGE_Z = sp.STACK_FRONT_Z + sp.POD.ridge_u  # the Saturn 3's highest point: the top pod's ridge, short side forward
VARIANTS: dict[str, Variant] = {
    v.asset_id: v
    for v in (
        Variant(
            "saturn_4_transport", "transport", 1, 0.48, ("bow", "hull", "engine", "pod_1l", "pod_1r", "pod_2l", "pod_2r"),
            (*LEAD_MOUNTS, Mount("dorsal_aft", (0.0, 9.3, 124.4), UP, "hull")),
            (53.4, -7.29, 74.3), 75.0, (0.0, 16.6, 99.4), 48.0,
        ),
        Variant(
            "saturn_4_tanker", "tank", 1, 0.50, ("bow", "spine", "engine", "tank_l", "tank_r"),
            (*LEAD_MOUNTS, Mount("dorsal_aft", (0.0, 9.3, 124.4), UP, "spine")),
            (25.6, -13.53, 99.4), 75.0, (0.0, 16.6, 99.4), 48.0,
        ),
        Variant(
            "saturn_8_transport", "transport", 2, 0.52,
            ("bow", "hull_1", "junction", "hull_2", "engine", *(f"pod_{k}{side}" for k in range(1, 5) for side in "lr")),
            (*LEAD_MOUNTS, Mount("dorsal_mid", (0.0, 7.2, 149.4), UP, "junction")),
            (53.4, -7.29, 74.3), 75.0, (0.0, 21.5, 149.4), 78.0,
        ),
        Variant(
            "saturn_8_tanker", "tank", 2, 0.545,
            ("bow", "spine_1", "junction", "spine_2", "engine", "tanks_1l", "tanks_1r", "tanks_2l", "tanks_2r"),
            (*LEAD_MOUNTS, Mount("dorsal_mid", (0.0, 9.0, 149.4), UP, "junction")),
            (25.6, -13.53, 99.4), 75.0, (0.0, 21.5, 149.4), 78.0,
        ),
        Variant(
            "saturn_3_freighter", "stack", 0, 0.54, ("bow", "pod_top", "pod_l", "pod_r", "engine"),
            LEAD_MOUNTS,
            (46.8, -5.46, 79.7), STACK_RIDGE_Z, (0.0, 27.8, 79.7), 36.0,
            engine_scale=sp.SLIM_ENGINE_SCALE, far_cells=288,  # its stacked pods hold the side view under 0.95 on the 192 and 384 grids
        ),
        Variant(
            "saturn_4_bait", "transport", 1, 0.48, ("bow", "hull", "engine", "pod_1l", "pod_1r", "pod_2l", "pod_2r"),
            (*LEAD_MOUNTS, *BAIT_MOUNTS), (53.4, -7.29, 74.3), 75.0, (0.0, 16.6, 99.4), 48.0,
            box=TURRET_POD, turret=bait.FLANK_TURRET, turret_paint=bait.FLANK_PAINT, turret_dress=bait.omega_plates,
        ),
    )
}


# --- assembly (authored frame) -----------------------------------------------------------------------------------------
def _left(name: str) -> str:
    return name[:-2] + "_l" if name.endswith("_r") else name + "_l"


def mirror_group(group: str) -> str:
    """The chunk of a right piece's left twin: ``pod_1r`` -> ``pod_1l``, ``tanks_2r`` -> ``tanks_2l``; centre chunks stay."""
    return group[:-1] + "l" if re.fullmatch(r".*_\d?r", group) else group


def _place(pieces: Sequence[Piece], group: str, offset: Sequence[float] = (0.0, 0.0, 0.0), prefix: str = "",
           rotation: np.ndarray | None = None, side: str | None = None, drawn: dict | None = None) -> list[Piece]:
    """Puts parts' pieces into the ship: moved, named uniquely, assigned to a chunk (and to a side, for a whole
    assembly built on the right)."""
    out = []
    for p in pieces:
        if p.name in (drawn or LAYOUTS):
            p = dataclasses.replace(p, part=p.part.with_seams((drawn or LAYOUTS)[p.name]))
        moved = p.transformed(np.eye(3) if rotation is None else rotation, offset)
        s = side or p.side
        name = f"{prefix}{p.name}"
        if s == RIGHT and not name.endswith("_r"):
            name += "_r"
        out.append(dataclasses.replace(moved, part=moved.part.renamed(name, group=group), side=s))
    return out


def lead_ship(v: Variant, style: Style) -> list[Piece]:
    """The lead ship measured off the reference (the ``bow``: antenna, disc, frames, drum frame; ``parts/saturn_lead.py``) and
    its engine; for the Saturn 3 also the truss through its stack."""
    pieces = _place(sl.lead_pieces(style, aft=v.cargo != "stack"), "bow")
    if v.cargo == "stack":
        # Q16: the Saturn 3 has the shared engine, so a truss runs on through its pod stack to it.
        aft = list(np.linspace(sp.DRUM_FRAME_Z[1] - 0.7, v.engine_front_z - 0.2, 7))
        pieces += _place(sp.truss(aft, style, "truss_aft"), "engine")
        pieces += _place([sp.truss_end_plate(style, v.engine_front_z - 0.2)], "engine")
    pieces += _place(sl.engine_pieces(style, v.engine_scale), "engine", (0.0, 0.0, v.engine_front_z), drawn=layouts.saturn_engine(v.engine_scale))
    return pieces


def _chunk_name(base: str, k: int, sections: int, right: bool = False) -> str:
    """``hull`` / ``hull_1``, ``tank_r`` / ``tanks_1r``."""
    if sections == 1:
        return f"{base}_r" if right else base
    plural = "tanks" if base == "tank" else base
    return f"{plural}_{k + 1}r" if right else f"{base}_{k + 1}"


def _box_chunk(k: int, i: int) -> str:
    """The right-hand cargo box ``i`` of section ``k``: ``pod_1r`` the foremost, two a section."""
    return f"pod_{len(sp.POD_Z) * k + i + 1}r"


def cargo(v: Variant, style: Style) -> list[Piece]:
    """The cargo sections (or the Saturn 3's stack) and, between two sections, the junction."""
    pieces: list[Piece] = []
    if v.cargo == "stack":
        pieces += _place(sp.stack_mounts(style), "bow")
        rot = sp.stack_pod_rotation()
        pods, rail = sp.transport_pod(style), [sp.pod_rail(style)]
        for chunk, centre_xy, prefix, side in (("pod_top", sp.TOP_POD_CENTRE, "top_", CENTRE), ("pod_r", sp.LOWER_POD_CENTRE, "low_", RIGHT)):
            at = sp.stack_pod_origin(*centre_xy)
            pieces += _place(pods, chunk, at, prefix, rot, side)
            pieces += _place(rail, "bow", at, prefix, rot, side)
        return pieces
    n = v.sections
    for k in range(n):
        s0 = v.section_start(k)
        tag = f"s{k + 1}_"
        cyl_z = s0 + sp.CYLINDER_Z[0]
        if v.cargo == "transport":
            hull = _chunk_name("hull", k, n)
            pieces += _place([sp.hull_cylinder(v.bands, style)], hull, (0.0, 0.0, cyl_z), tag)
            for i, (z0, z1) in enumerate(sp.ARM_Z):
                pieces += _place(sp.cargo_arm(style, z0, z1), hull, (0.0, 0.0, s0), f"{tag}{i + 1}")
            for i, (z0, _z1) in enumerate(sp.POD_Z):
                at = (sp.POD_INBOARD_X, sp.POD_CENTRE_Y, s0 + z0)
                pieces += _place(BOXES[v.box](style), _box_chunk(k, i), at, f"{tag}{i + 1}", side=RIGHT)
                pieces += _place([sp.pod_rail(style)], hull, at, f"{tag}{i + 1}", side=RIGHT)
        else:
            hull = _chunk_name("spine", k, n)
            pieces += _place([sp.hull_cylinder(v.bands, style, "tank", TANK_MASS_KG)], hull, (0.0, 0.0, cyl_z), tag)
            tanks = _chunk_name("tank", k, n, right=True)
            pieces += _place([sp.hull_cylinder(v.bands, style, "tank", TANK_MASS_KG)], tanks, (*sp.LOWER_TANK, cyl_z), tag, side=RIGHT)
            braces = Piece(Part("braces", sp.tank_braces(style), collision=sp.tank_brace_collision(), mass_kg=20_000.0), None, RIGHT)
            pieces += _place([braces], hull, (0.0, 0.0, s0), tag)
        if k == 0 or v.cargo == "transport":
            pieces += _place([sp.dome_brackets(style)], hull, (0.0, 0.0, cyl_z), f"{tag}front_")
        if k < n - 1 and v.cargo == "transport":
            aft_tip = s0 + sp.CYLINDER_Z[1]
            pieces += _place([sp.dome_brackets(style)], hull, (0.0, 0.0, aft_tip), f"{tag}aft_", mirror_matrix("z"))
    if n == 2:
        aft_tip, front_tip = v.section_start(0) + sp.CYLINDER_Z[1], v.section_start(1) + sp.CYLINDER_Z[0]
        build = sp.transport_junction if v.cargo == "transport" else sp.tanker_junction
        pieces += _place(build(style, 0.5 * (aft_tip + front_tip), aft_tip, front_tip), "junction")
    return pieces


def turret_pads(v: Variant, pieces: Sequence[Piece], style: Style) -> list[Piece]:
    """A pad under every turret, reaching down into whatever it is mounted on. A flank pair is one right pad and its
    mirrored twin; a flank pad on the thin disc rim sinks in from where its axis meets the rim."""
    solids = [p.solid for p in with_twins(pieces) if p.solid is not None]
    pads = []
    for m in v.mounts:
        if m.host is None or m.position[0] < 0.0:
            continue
        radius = m.pad_radius or TURRET_PAD_RADIUS
        position, up = np.array(m.position), np.array(m.up)
        flank = abs(up[1]) < 0.5
        if flank:
            depth = _seat_depth(position, up, solids, rim=False) + FLANK_PAD_SINK_M
        else:
            depth = _seat_depth(position, up, solids, radius=radius) + 0.3
        mesh, solid = sp.turret_pad(m.position, m.up, depth, style, FLANK_PAD_RADIUS if flank else radius)
        side = RIGHT if m.position[0] > 0.0 else CENTRE
        name = f"pad_{m.name}"
        pads.append(Piece(Part(name, mesh, mass_kg=5_000.0, group=m.host), solid, side))
    return pads


def _seat_depth(position: np.ndarray, up: np.ndarray, solids: Sequence[Any], rim: bool = True,
                radius: float = TURRET_PAD_RADIUS) -> float:
    """How far below a mount (along -up) the hull starts under every point of the pad's rim (``rim`` off: under its
    centre alone)."""
    side = np.array([1.0, 0.0, 0.0]) if abs(up[0]) < 0.9 else np.array([0.0, 0.0, 1.0])
    side = side - (side @ up) * up
    side /= np.linalg.norm(side)
    fwd = np.cross(up, side)
    deepest = 0.0
    offsets = (np.zeros(3), side, -side, fwd, -fwd) if rim else (np.zeros(3),)
    for offset in offsets:
        start = position + 0.9 * radius * offset
        for t in np.arange(0.0, 6.0, 0.02):
            p = (start - t * up)[None, :]
            if any(s.contains(p, 0.0)[0] for s in solids):
                deepest = max(deepest, float(t))
                break
        else:
            raise ValueError(f"nothing under the turret mount at {position}")
    return deepest


def assemble(v: Variant, style: Style) -> list[Piece]:
    """Every centre and right piece of the hull, authored frame (left twins come from :func:`with_twins`)."""
    pieces = lead_ship(v, style) + cargo(v, style)
    pieces += turret_pads(v, pieces, style)
    names = [p.name for p in pieces]
    if len(names) != len(set(names)):
        raise ValueError(f"{v.asset_id}: piece names repeat")
    unknown = {p.group for p in with_twins(pieces)} - set(v.chunks)
    if unknown:
        raise ValueError(f"{v.asset_id}: pieces in unlisted chunks {sorted(unknown)}")
    return pieces


def with_twins(pieces: Sequence[Piece]) -> list[Piece]:
    """The pieces plus each right piece's mirrored left twin, twin after original."""
    out = []
    for p in pieces:
        out.append(p)
        if p.side == RIGHT:
            out.append(p.mirrored(_left(p.name), mirror_group(p.group)))
    return out


def chunk_joints(v: Variant) -> dict[str, np.ndarray]:
    """Where each chunk breaks away from the rest (authored frame): the drum frame's back or the first dome, a cylinder's
    middle, a pod's inboard face, a lower tank's top under its saddles, a Saturn 3 pod's front face, the
    engine collar."""
    joints: dict[str, np.ndarray] = {"engine": np.array([0.0, 0.0, v.engine_front_z])}
    if v.cargo == "stack":
        joints["bow"] = np.array([0.0, 0.0, sp.DRUM_FRAME_Z[1]])
        joints["pod_top"] = np.array([0.0, sp.TOP_POD_CENTRE[1], sp.STACK_FRONT_Z])
        joints["pod_r"] = np.array([sp.LOWER_POD_CENTRE[0], sp.LOWER_POD_CENTRE[1], sp.STACK_FRONT_Z])
    else:
        joints["bow"] = np.array([0.0, 0.0, v.section_start(0) + sp.CYLINDER_Z[0]])
        n = v.sections
        for k in range(n):
            mid = v.section_start(k) + 0.5 * sp.SECTION_LENGTH
            if v.cargo == "transport":
                joints[_chunk_name("hull", k, n)] = np.array([0.0, 0.0, mid])
                for i, pod_z in enumerate(sp.POD_Z):  # on the pod's inboard face, by its arm
                    joints[_box_chunk(k, i)] = np.array([sp.POD_INBOARD_X, sp.POD_CENTRE_Y, v.section_start(k) + 0.5 * sum(pod_z)])
            else:
                joints[_chunk_name("spine", k, n)] = np.array([0.0, 0.0, mid])
                joints[_chunk_name("tank", k, n, True)] = np.array([*sp.tank_seat(), mid])
        if n == 2:
            joints["junction"] = np.array([0.0, 0.0, 0.5 * (v.section_start(0) + sp.CYLINDER_Z[1] + v.section_start(1) + sp.CYLINDER_Z[0])])
    for name in list(joints):
        twin = mirror_group(name)
        if twin != name:
            joints[twin] = joints[name] * np.array([-1.0, 1.0, 1.0])
    return joints


# --- the visible surface ------------------------------------------------------------------------------------------------
@dataclass
class Sampled:
    piece: Piece
    samples: SurfaceSamples
    spacing: float
    paint_name: str  # the right twin's name: both twins get the same panel phase


def _right_half_first(mesh: Mesh) -> Mesh:
    """The same faces with the right half's first: systematic rounding then gives the half a centre piece keeps (and
    mirrors) its exact share of samples."""
    right = mesh.face_centroids()[:, 0] > 0.0
    order = np.concatenate([np.flatnonzero(right), np.flatnonzero(~right)])
    return Mesh(mesh.vertices, mesh.faces[order], mesh.face_material[order], mesh.materials)


def sample_hull(pieces: Sequence[Piece], ctx: BuildContext, spacing: float, suffix: tuple[str, ...] = ()) -> list[Sampled]:
    """Samples every centre and right piece's visible surface, drops what other pieces hide, symmetrises the centre ones
    and mirrors the right ones; returns every piece of the hull with its samples, in assembly order."""
    everything = with_twins(pieces)
    solids = [(p.name, p.solid, p.solid.bounds()) for p in everything if p.solid is not None]
    out: list[Sampled] = []
    for p in pieces:
        step = spacing * p.fine
        mesh = p.part.mesh if p.side == RIGHT else _right_half_first(p.part.mesh)
        s = sample_mesh(mesh, step, ctx.rng("surface", p.name, *suffix), systematic=True)
        if len(s):
            lo, hi = s.positions.min(axis=0), s.positions.max(axis=0)
            hidden = np.zeros(len(s), dtype=bool)
            for name, solid, (slo, shi) in solids:
                if name == p.name or np.any(shi < lo) or np.any(slo > hi):
                    continue
                hidden |= solid.contains(s.positions, BURIED_MARGIN_M)
            s = s.subset(~hidden)
        if p.side == CENTRE:
            out.append(Sampled(p, s.symmetrized("x"), step, p.name))
        else:
            out.append(Sampled(p, s, step, p.name))
            out.append(Sampled(p.mirrored(_left(p.name), mirror_group(p.group)), s.mirrored("x"), step, p.name))
    return out


def open_ended(drum: Mesh, front_z: float) -> Mesh:
    """A lower drum without the plate over its front, where its braking nozzle opens. The hull is weighed with the plate, so nothing moves."""
    return drum.face_subset(np.abs(drum.vertices[drum.faces][:, :, 2] - front_z).max(axis=1) > 0.01)


def box_centres(sampled: Sequence[Sampled], offset: np.ndarray) -> dict[str, np.ndarray]:
    """Each cargo box's middle in the body frame, by chunk: the boxes' chunk meshes are then one mesh, turned."""
    places = {s.piece.group: s.piece.box for s in sampled if s.piece.box is not None}
    return {group: place.rotation @ sp.POD.middle + place.origin - offset for group, place in places.items()}


@functools.lru_cache(maxsize=len(BOXES))
def box_paint(atlas_px: int, kind: str = CARGO_BOX) -> StandardPaint:
    """A box's paint for a hull atlas of ``atlas_px``: the same for every Saturn that carries the kind, whatever its seed."""
    texel = BOX_TEXEL_M * ATLAS_PX / atlas_px
    pieces = _place(BOXES[kind](EA_CIVILIAN), "box")
    parts = [TexturedPart(p.part.mesh, phase_steps(p.name, False), (), p.name, seams=p.part.seams) for p in pieces]
    return standard_paint(parts, cv.at_texel(EA_CIVILIAN, texel), atlas_px, texel, DEFAULT_SEED, cv.DETAIL_LEVELS)


def centre(sampled: list[Sampled]) -> np.ndarray:
    """The visible surface's centroid (x is zero by symmetry): the authored position of the body origin."""
    total = sum(len(s.samples) for s in sampled)
    mean = sum(s.samples.positions.sum(axis=0) for s in sampled) / total
    return np.array([0.0, float(mean[1]), float(mean[2])])


# --- hardpoints -------------------------------------------------------------------------------------------------------------
def _r(v: Any) -> list[float]:
    return [round(float(x), JSON_DIGITS) + 0.0 for x in np.asarray(v, dtype=float).reshape(-1)]


def rcs_ports(v: Variant) -> list[tuple[str, np.ndarray, np.ndarray]]:
    """Cosmetic RCS (authored frame): the three drums' aft ends (the lower drums' fronts are the reverse thrusters, Q131; the top
    drum's is behind the crossed plates), the disc's flanks, four on the engine collar."""
    z1 = sp.DRUM_FRAME_Z[1]
    ports = []
    for name, (x, y) in (("drum_top", sp.TOP_DRUM), ("drum_low_r", sp.LOWER_DRUM), ("drum_low_l", (-sp.LOWER_DRUM[0], sp.LOWER_DRUM[1]))):
        ports.append((f"{name}_aft", np.array([x, y, z1]), np.array([0.0, 0.0, 1.0])))
    for name, sx in (("disc_r", 1.0), ("disc_l", -1.0)):
        ports.append((name, np.array([sx * sp.DISC_RADIUS, 0.0, 19.06]), np.array([sx, 0.0, 0.0])))
    z = v.engine_front_z + v.engine_scale * sp.ENGINE_RCS_Z
    r = v.engine_scale * sp.ENGINE_RCS_RADIUS
    for name, d in (("collar_r", (1.0, 0.0)), ("collar_l", (-1.0, 0.0)), ("collar_top", (0.0, 1.0)), ("collar_bottom", (0.0, -1.0))):
        ports.append((name, np.array([r * d[0], r * d[1], z]), np.array([d[0], d[1], 0.0])))
    return ports


def hull_top(everything: Sequence[Piece], z: float) -> float:
    """The highest point of the hull on the centre line at ``z`` (authored frame)."""
    ys = np.arange(40.0, -40.0, -0.005)
    probe = np.column_stack([np.zeros_like(ys), ys, np.full_like(ys, z)])
    inside = np.zeros(len(ys), dtype=bool)
    for p in everything:
        if p.solid is not None:
            inside |= p.solid.contains(probe, 0.0)
    if not inside.any():
        raise ValueError(f"no hull on the centre line at z {z}")
    return float(ys[np.argmax(inside)])


def nav_lights(v: Variant, everything: Sequence[Piece], offset: np.ndarray) -> dict[str, Any]:
    """Running lights: red and green at the widest points, white on the highest point at ``top_light_z`` with the lamp
    standing over it, the cabin glow on the bridge."""
    starboard = np.array(v.starboard_light)
    top_y = hull_top(everything, v.top_light_z) + NAV_CLEARANCE_M
    return {
        "port": _r(starboard * np.array([-1.0, 1.0, 1.0]) - offset),
        "starboard": _r(starboard - offset),
        "top": _r(np.array([0.0, top_y, v.top_light_z]) - offset),
        "top_lamp": _r(np.array(v.top_lamp) - offset),
        "top_lamp_range_m": v.top_lamp_range_m,
        "cabin": _r(np.array(saturn_bridge.EYE) - offset),
        "cabin_range_m": round(CABIN_RANGE * v.length, 3),
    }


def hardpoints(v: Variant, everything: list[Piece], chunks: list[dict[str, Any]], offset: np.ndarray) -> dict[str, Any]:
    """The hardpoints document in the centred frame (authored positions minus ``offset``)."""
    parts = [p.part for p in everything]
    hull_mesh = Mesh.concatenate(p.mesh for p in parts)
    lo, hi = hull_mesh.bounds()
    com = np.array([0.0, 0.0, float(mass_centroid(parts)[2])])  # trimmed onto the spine axis: the thrust line
    mass = total_mass(parts)
    inertia = np.zeros(3)
    for part in parts:
        d = part.area_centroid() - com
        inertia += part.mass_kg * np.array([d[1] ** 2 + d[2] ** 2, d[0] ** 2 + d[2] ** 2, d[0] ** 2 + d[1] ** 2])
    com_c = com - offset
    length = v.length

    pods = []
    for name, side, sx in (("l", "left", -1.0), ("r", "right", 1.0)):
        main = np.array([sx * 0.95 * v.engine_scale, 0.0, length])
        retro = np.array([sx * sp.RETRO_EXIT[0], sp.RETRO_EXIT[1], sp.RETRO_EXIT[2]])
        pods.append({
            "name": name,
            "side": side,
            "center": _r(0.5 * (main + retro) - offset),
            "main": {"position": _r(main - offset), "exhaust": [0.0, 0.0, 1.0], "radius": round(sp.MAIN_RADIUS * v.engine_scale, 5)},
            "retro": sp.BRAKE.hardpoint(sx, offset),
        })
    bell_r = (0.95 + sp.MAIN_RADIUS) * v.engine_scale  # the one round bell the two pods' halves share
    mouths = [mouth("bell", np.array([0.0, 0.0, length]) - offset, (bell_r, bell_r), BOTH)]
    rcs = [
        {"name": name, "pod": "l" if pos[0] < 0.0 else "r", "position": _r(pos - offset), "exhaust": _r(ex),
         "tags": pilot_tags(pos, ex, com)}
        for name, pos, ex in rcs_ports(v)
    ]
    collision = []
    for part in parts:
        for shape in part.collision:
            collision.append({**shape.to_json(offset=offset, digits=JSON_DIGITS), "name": f"{part.name}_{shape.name}" if shape.name else part.name})
    turrets = [
        {"name": m.name, "position": _r(np.array(m.position) - offset), "up": _r(m.up), "arc_deg": m.arc_deg,
         "barrel_m": round(v.turret.barrel_m if not m.rig else BAIT_RIGS[m.rig]().barrel_m(), JSON_DIGITS),
         **({"rig": m.rig, "chunk": m.chunk} if m.rig else {})}
        for m in v.mounts
    ]
    return {
        "asset_id": v.asset_id,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(float(hi[2] - lo[2]), 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": round(mass, 1),
        "inertia_estimate_kg_m2": _r(inertia),
        "center_of_mass": _r(com_c),
        "cockpit_camera": {"position": _r(np.array(saturn_bridge.EYE) - offset), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": _r((0.0, CHASE_UP * length, CHASE_BACK * length))},
        "muzzles": [],
        "pods": pods,
        "rcs": rcs,
        "mouths": mouths,
        "collision": collision,
        "nav_lights": nav_lights(v, everything, offset),
        "turrets": turrets,
        "chunks": chunks,
    }


def collision_section(everything: Sequence[Piece], offset: np.ndarray) -> dict[str, Any]:
    """The manifest's compound collision (D73), body frame: one convex shape per part, twins included, so the physics body
    follows the hull's real outline (the gaps between pods and trusses stay open) where ``hardpoints.json``'s few big
    primitives close them."""
    return col.section({COLLISION_PIECE: [col.shape_for_part(p.part, offset) for p in everything]})


# --- build -----------------------------------------------------------------------------------------------------------------
def build_variant(asset_id: str, ctx: BuildContext) -> AssetOutputs:
    """Generate one Saturn into ``ctx.out_dir``.

    Options: ``spacing`` (m; the surface samples' spacing, the variant's default), ``atlas_px`` (the hull's atlas, default
    4 096, the cruiser class's: Q129), ``model_atlas_px`` (the turret's, default 1 024), ``occlusion`` (default off).
    """
    v = VARIANTS[asset_id]
    ctx = dataclasses.replace(ctx, options={"atlas_px": ATLAS_PX, **ctx.options})
    spacing = float(ctx.option("spacing", v.spacing_m))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    style = EA_CIVILIAN
    out_dir = ctx.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    comments = (f"{asset_id} generator v{GENERATOR_VERSION} seed {ctx.seed}",)

    pieces = assemble(v, style)
    everything = with_twins(pieces)
    sampled = sample_hull(pieces, ctx, spacing)
    offset = centre(sampled)
    parts = [dataclasses.replace(h, standard="" if s.piece.box is None else s.piece.box.part.name)
             for h, s in zip(cv.hull_parts(sampled, offset), sampled, strict=True)]
    boxes = box_centres(sampled, offset)
    parts = [dataclasses.replace(p, mesh=open_ended(p.mesh, sp.RETRO_EXIT[2] - offset[2])) if p.name.startswith("drum_low") else p for p in parts]
    parts += sp.BRAKE.hull_parts(style, "bow", offset)
    hull = cv.write_hull(out_dir, asset_id, parts, v.chunks, style, ctx, comments, low_shrink=LOW_SHRINK,
                         standard=box_paint(int(ctx.option("atlas_px", ATLAS_PX)), v.box) if boxes else None, chunk_centres=boxes, backs=True)
    atlas = [int(hull.mesh_section["atlas_px"])]
    files: list[Path] = list(hull.files)
    joints = chunk_joints(v)
    chunk_entries = [{**c, "joint": _r(joints[c["name"]] - offset)} for c in hull.chunks]

    turret_files, turret_entry = write_turret(out_dir, asset_id, v.turret, v.turret_paint, ctx, comments, v.turret_dress)
    files += turret_files

    hp = hardpoints(v, everything, chunk_entries, offset)
    hp["nav_lights"]["cabin_color"] = list(saturn_bridge.CABIN_LAMP)
    files += cv.write_cabin(out_dir, hp, *saturn_bridge.cabin(np.array(hp["cockpit_camera"]["position"])), comments)
    hp_path = out_dir / HARDPOINTS_NAME
    hp_path.write_text(json.dumps(hp, indent=2) + "\n", encoding="utf-8", newline="\n")
    files.append(hp_path)

    manifest = build_manifest(
        asset_id=asset_id,
        generator_version=GENERATOR_VERSION,
        seed=ctx.seed,
        aabb_min=hull.aabb_min,
        aabb_max=hull.aabb_max,
        centroid_offset=offset,
        files={"obj": f"{asset_id}.obj", "mesh": hull.mesh_section["file"], "hardpoints": HARDPOINTS_NAME},
        extra={
            "mesh": hull.mesh_section,
            "budget": {"class": SHIP_CLASS, "triangles": hull.mesh_section["triangles"], "texture_mb": round(texture_mb(atlas), 2),
                       "texture_mb_low": round(low_set_mb(atlas), 2)},
            "collision": collision_section(everything, offset),
            "chunks": [c["name"] for c in chunk_entries],
            "surface_spacing_m": spacing,
            "dimensions_m": {"length": hp["length_m"], "span": hp["span_m"], "height": hp["height_m"]},
            "turret": turret_entry,
            "variant": {"cargo": v.cargo, "sections": v.sections},
        },
    )
    files += cv.add_far_mesh(ctx, manifest, SHIP_CLASS, v.far_cells)  # what a ship past its swap draws (2 to 4 k of 20 to 34 k triangles)
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(asset_id, out_dir, manifest, tuple(files), ())


BUILDERS: dict[str, Callable[[BuildContext], AssetOutputs]] = {
    asset_id: functools.partial(build_variant, asset_id) for asset_id in VARIANTS
}
