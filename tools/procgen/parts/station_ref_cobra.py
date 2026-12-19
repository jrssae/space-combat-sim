"""The reference Babylon 5's Cobra bays (M10-T140): the model's six launch hatches an arm opened, sawtooth doors set into them and a
launch bay behind them, as the maintainer asked after the show (2026-12-15).

The model's hatches stand shut on the arm's face: a panel 1.4 m proud of the red plate, a rounded frame round it, combs at its ends.
Here the six launch hatches (the seventh, under the arm's neck, stays shut) lose their panels and the plate under them, and a door
sits 1 m down in each opening, inside the frame: two toothed leaves meeting on a sawtooth seam that slide apart across the arm into
a slot in the structure, as on the 8 km station (``station_props.door_leaf``), their faces the model's own hatch texture. Under the
doors one cramped bay an arm runs the whole row (``station_ref_cobra_hall``): a track down the ceiling whose truss towers hold each
Starfury by its cockpit over its door, the second wave waiting between the doors on the same track.

Everything new is a prop (``core/near_props``) of the drum's waist section: the leaves (one kind a door and side, an instance an arm,
so the game slides them), the bays, their carriages, arms and jaws (an instance an arm, one of each a track slot). Frames: the
station frame (x starboard, y up, z aft from the bow tip), and an arm's frame as it stands on top (x across, y out from the axis, z
aft), turned to its angle by ``station_hardpoints._arm_turn``.
"""

from __future__ import annotations

import math
from collections.abc import Sequence
from pathlib import Path

import numpy as np

from ..core.coplanar import separate_meshes
from ..core.hidden_faces import trim_mesh
from ..core.geometry import Material, Mesh
from ..core.near_props import PropGroup, PropKind
from ..core.portable_math import tanh
from ..styles.earth_alliance_station import BAY_GLOW, lin
from . import station_props as sp
from . import station_ref as ref
from .station_hardpoints import _arm_turn

ARMS = (90.0, 0.0, 270.0, 180.0)  # the arms' angles about the axis: top, starboard, bottom, port (``station_ref_collision.ARMS``)

# Measured on the model (station frame): the hatches' middles along the arm and their pitch, the panels' half size (across, along),
# the red plate under them, the panels' tops and the frames' tops, all as radii from the drum's axis.
HATCHES, FIRST_HATCH = 7, 1  # the foremost, under the arm's neck, stays shut: the six aft of it are the launch doors
FIRST_CENTRE_Z, PITCH_M = 2827.11, 33.5
OPEN_HALF = (20.1, 12.06)
PLATE_R, PANEL_TOP_R, FRAME_TOP_R = 658.03, 659.46, 660.06
PANEL_R = (657.9, 659.6)  # the panels' and their sides' radii: what is cut away inside an opening
PLATE_BAND = (657.95, 658.25)  # the plate's two levels under the panels

# The doors and the bay, as radii: the doors' plane 1 m under the plate, the deck (the bay's floor: the spin's down is out), where a
# fighter hangs in its carriage (the turn's axis) and the ceiling. Measured for a Starfury and LaunchFit's 1 m: the turn 1.8 m inside
# the doors' plane and 1.3 m under the carriage's bridge, which runs 0.5 m under the ceiling's beams.
DOOR_R = 657.0
DECK_R = 656.5
HANG_R = 649.5
CEILING_R = 639.5
HALL_HALF_X = 16.0  # the bay's half width under the deck
WELL_HALF = (11.0, 12.06)  # the deck's opening under each door: 3.3 m beside a Starfury's wings, the hatch's length along the arm
SLOT_HALF_X = 43.0  # the leaves' slot between the deck and the plate: an open leaf ends 0.7 m short of its end
TRACK_SLOT_M = 16.75  # the carriages' spacing on the track: half the doors' pitch, so the second wave waits between the doors
HALL_FORE_M, HALL_AFT_M = TRACK_SLOT_M + 5.0, TRACK_SLOT_M + 7.0  # the bay past the first and last doors' middles
RELEASE_R = 666.5  # where a launch lets go: 23 m of rail from the hang point with the profile's 6 m, the 8 km station's launch speed
LEAF_FACE = (-0.1, 0.4)  # a leaf's underside and face, about the doors' plane

# The sawtooth seam (the 8 km station's, M8-T02, grown with the door): trapezoid teeth, three a leaf.
TOOTH_PERIOD, TOOTH_DEPTH, TOOTH_FLAT = 8.0, 4.4, 2.2
LEAF_OUTER, LEAF_HALF = OPEN_HALF[0] - 0.3, OPEN_HALF[1] - 0.3
LEAF_TRAVEL = OPEN_HALF[0] + 0.5 * TOOTH_DEPTH + 0.2  # its teeth end inside the plate's edge: an open door shows none of it
LEAF_REACH = 0.5 * TOOTH_DEPTH  # how far a closed leaf's teeth reach past the door's middle

NEAR_M, MARGIN_M = 4000.0, 800.0  # the hall's draw range: about the 8 km station's, grown with the station
LEAF_RANGE_M = 60_000.0  # the leaves are the doors: drawn as far as the hull

# The props' atlas: the door's face (the model's hatch panel, ``door_cell``), then the swatches.
ATLAS_W, CELL_H = 1024, 512
ATLAS_H = 2 * CELL_H
SWATCH_CELL = 1
GLOW = lin(BAY_GLOW)
# The show's bay (references/cobra bay interior references): grey metal throughout, the rust red of the stills is the red light's;
# point lamps red with some white with the doors shut, red while they are open; yellow and black hazard stripes, orange canisters
# and blue and green panel lights as small details.
WHITE_GLOW, RED_GLOW, DIM_RED = (0.9, 0.88, 1.0), (1.0, 0.07, 0.03), (0.45, 0.03, 0.015)
PAINTS = (  # the swatch cell's columns
    sp.Swatch((0.19, 0.195, 0.20), 0.5, 0.6),  # grey metal: the girders, the track
    sp.Swatch((0.16, 0.163, 0.167), 0.6, 0.5),  # darker grey: the walls, the ceiling, the slot
    sp.Swatch((0.15, 0.15, 0.15), 0.65, 0.3),  # the deck
    sp.Swatch((0.55, 0.40, 0.04), 0.5, 0.2),  # hazard yellow
    sp.Swatch((0.2, 0.2, 0.22), 0.4, 0.0, WHITE_GLOW),  # a white lamp (the stills' white is faintly violet)
    sp.Swatch((0.6, 0.05, 0.03), 0.4, 0.0, RED_GLOW),  # a red lamp
    sp.Swatch((0.4, 0.04, 0.02), 0.4, 0.0, DIM_RED),  # a red marker, always lit
    sp.Swatch((0.03, 0.03, 0.03), 0.6, 0.2),  # hazard black
    sp.Swatch((0.75, 0.22, 0.02), 0.5, 0.1),  # a canister's orange
    sp.Swatch((0.05, 0.12, 0.40), 0.4, 0.0, (0.04, 0.14, 0.5)),  # a blue panel light
    sp.Swatch((0.10, 0.45, 0.08), 0.4, 0.0, (0.08, 0.4, 0.05)),  # a green panel light
    sp.Swatch((0.24, 0.245, 0.25), 0.35, 0.8),  # worn steel: the bearings, knuckles and axles
    sp.Swatch((0.12, 0.124, 0.128), 0.55, 0.6),  # dark grey metal: the launch carriages, arms and jaws, as in the stills
    sp.Swatch((0.14, 0.144, 0.15), 0.45, 0.7),  # their steel
)
(MACHINERY, STEEL, DECK, HAZARD, WHITE, RED, MARKER, BLACK, ORANGE, BLUE, GREEN, BRIGHT, LAUNCHER,
 LAUNCHER_STEEL) = range(len(PAINTS))
EMISSIVE_STRENGTH = sp.EMISSIVE_STRENGTH


def door_centres() -> list[float]:
    """The six launch doors' middles along the arm (station z), the one nearest the bow first."""
    return [FIRST_CENTRE_Z + PITCH_M * k for k in range(FIRST_HATCH, HATCHES)]


def hall_z() -> tuple[float, float]:
    """Where the bay begins and ends along the arm (station z): room for the first carriage moved a slot forward and for the
    second wave's last fighter aft of the last door."""
    centres = door_centres()
    return centres[0] - HALL_FORE_M, centres[-1] + HALL_AFT_M


# --- the model's skin: the openings -----------------------------------------------------------------------------------------------


def _split(poly: np.ndarray, axis: int, at: float) -> tuple[np.ndarray | None, np.ndarray | None]:
    """A convex polygon (rows: position..., barycentric...) cut by the plane ``coordinate axis = at``: the parts below and above."""
    d = poly[:, axis] - at
    if np.all(d <= 1e-9):
        return poly, None
    if np.all(d >= -1e-9):
        return None, poly
    below, above = [], []
    for i in range(len(poly)):
        a, b, da, db = poly[i], poly[(i + 1) % len(poly)], d[i], d[(i + 1) % len(poly)]
        (below if da <= 0.0 else above).append(a)
        if (da < 0.0 < db) or (db < 0.0 < da):
            cut = a + (b - a) * (da / (da - db))
            below.append(cut)
            above.append(cut)
    return np.array(below), np.array(above)


def _minus_rects(tri2d: np.ndarray, rects: Sequence[tuple[float, float, float, float]]) -> list[np.ndarray]:
    """A triangle (3 x 2: across, along) less the rectangles (x0, x1, z0, z1): the kept pieces as convex polygons whose rows are the
    2-D point and its barycentric weights on the triangle."""
    pieces = [np.column_stack([tri2d, np.eye(3)])]
    for x0, x1, z0, z1 in rects:
        kept = []
        for poly in pieces:
            lo, hi = poly[:, :2].min(axis=0), poly[:, :2].max(axis=0)
            if hi[0] <= x0 or lo[0] >= x1 or hi[1] <= z0 or lo[1] >= z1:
                kept.append(poly)
                continue
            rest = poly
            for axis, at, keep_below in ((0, x0, True), (0, x1, False), (1, z0, True), (1, z1, False)):
                if rest is None:
                    break
                below, above = _split(rest, axis, at)
                out, rest = (below, above) if keep_below else (above, below)
                if out is not None and len(out) >= 3:
                    kept.append(out)
            # what is left in ``rest`` lies inside the rectangle: dropped
        pieces = kept
    return pieces


def openings() -> list[tuple[np.ndarray, tuple[float, float, float, float]]]:
    """Each arm's turn and each launch door's opening in that arm's frame (x0, x1, z0, z1)."""
    hx, hz = OPEN_HALF
    return [(_arm_turn(angle), (-hx, hx, z - hz, z + hz)) for angle in ARMS for z in door_centres()]


def open_hatches(faces: ref.Faces, shift: np.ndarray) -> ref.Faces:
    """The drum's triangles (its frame: the station frame less ``shift``) with the six launch hatches an arm opened: their panels
    gone, the red plate under them cut round each opening, and nothing left inside the halls."""
    station = faces.positions + shift
    keep = np.ones(len(faces), dtype=bool)
    added: list[tuple[np.ndarray, np.ndarray, np.ndarray, int]] = []
    z0, z1 = hall_z()
    for angle in ARMS:
        turn = _arm_turn(angle)
        local = station @ turn  # each corner in the arm's frame (x across, y out, z aft)
        middle = local.mean(axis=1)
        normal = (faces.normals @ turn).mean(axis=1)
        in_row = (middle[:, 2] > z0 - 40.0) & (middle[:, 2] < z1 + 40.0) & (np.abs(middle[:, 0]) < SLOT_HALF_X + 10.0)
        rects = [(-OPEN_HALF[0], OPEN_HALF[0], z - OPEN_HALF[1], z + OPEN_HALF[1]) for z in door_centres()]
        inside = np.zeros(len(faces), dtype=bool)
        for x0, x1, a, b in rects:
            inside |= (middle[:, 0] > x0 - 0.05) & (middle[:, 0] < x1 + 0.05) & (middle[:, 2] > a - 0.05) & (middle[:, 2] < b + 0.05)
        plate = in_row & (middle[:, 1] > PLATE_BAND[0]) & (middle[:, 1] < PLATE_BAND[1]) & (normal[:, 1] > 0.95)
        panel = in_row & inside & ~plate & (middle[:, 1] > PANEL_R[0]) & (middle[:, 1] < PANEL_R[1])
        hall = in_row & (middle[:, 1] > CEILING_R) & (middle[:, 1] < DECK_R) & (np.abs(middle[:, 0]) < HALL_HALF_X) \
            & (middle[:, 2] > z0) & (middle[:, 2] < z1)
        keep &= ~(panel | hall)
        for i in np.flatnonzero(plate & keep):
            tri = local[i][:, [0, 2]]
            pieces = _minus_rects(tri, rects)
            if len(pieces) == 1 and len(pieces[0]) == 3 and np.allclose(pieces[0][:, 2:], np.eye(3)):
                continue  # untouched
            keep[i] = False
            for poly in pieces:
                for k in range(1, len(poly) - 1):
                    w = poly[[0, k, k + 1], 2:]  # barycentric weights of the new corners
                    added.append((w @ faces.positions[i], w @ faces.normals[i], w @ faces.uvs[i], int(faces.home[i])))
    out = [faces.positions[keep], faces.normals[keep], faces.uvs[keep], faces.home[keep]]
    if added:
        out = [np.concatenate([out[0], np.array([a[0] for a in added])]), np.concatenate([out[1], np.array([a[1] for a in added])]),
               np.concatenate([out[2], np.array([a[2] for a in added])]),
               np.concatenate([out[3], np.array([a[3] for a in added], dtype=faces.home.dtype)])]
    return ref.Faces(*out)


# --- the props' atlas -----------------------------------------------------------------------------------------------------------


def door_cell(panel_positions: np.ndarray, panel_uvs: np.ndarray, texture: np.ndarray) -> np.ndarray:
    """The door's face (``CELL_H`` rows by ``ATLAS_W``, linear RGB): the model's hatch panel as its own UVs paint it, ``panel_positions``
    the panel's top triangles (n x 3 x 2: across, along about its middle), ``texture`` the model's map (sRGB, 8 bit)."""
    from ..core.color import srgb_to_linear  # noqa: PLC0415

    hx, hz = OPEN_HALF
    cols, rows = np.meshgrid(np.arange(ATLAS_W), np.arange(CELL_H))
    px = (cols + 0.5) / ATLAS_W * 2.0 * hx - hx
    pz = (rows + 0.5) / CELL_H * 2.0 * hz - hz
    th, tw = texture.shape[:2]
    out = np.zeros((CELL_H, ATLAS_W, 3))
    filled = np.zeros((CELL_H, ATLAS_W), dtype=bool)
    for tri, uv in zip(panel_positions, panel_uvs, strict=True):
        (ax, az), (bx, bz), (cx, cz) = tri
        det = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz)
        if abs(det) < 1e-9:
            continue
        w0 = ((bz - cz) * (px - cx) + (cx - bx) * (pz - cz)) / det
        w1 = ((cz - az) * (px - cx) + (ax - cx) * (pz - cz)) / det
        w2 = 1.0 - w0 - w1
        hit = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6) & ~filled
        if not hit.any():
            continue
        u = w0[hit] * uv[0, 0] + w1[hit] * uv[1, 0] + w2[hit] * uv[2, 0]
        v = w0[hit] * uv[0, 1] + w1[hit] * uv[1, 1] + w2[hit] * uv[2, 1]
        x = np.clip((u % 1.0) * tw, 0, tw - 1).astype(np.int64)
        y = np.clip((1.0 - v % 1.0) * th, 0, th - 1).astype(np.int64)
        out[hit] = srgb_to_linear(texture[y, x, :3] / 255.0)
        filled |= hit
    if not filled.all():  # a gap between the panel's triangles: the mean of the rest
        out[~filled] = out[filled].mean(axis=0) if filled.any() else (0.3, 0.12, 0.08)
    return out


def _cell(albedo: np.ndarray) -> dict[str, np.ndarray]:
    shape = albedo.shape[:2]
    return {"albedo": albedo, "height": np.zeros(shape), "rough": np.full(shape, 0.6), "metal": np.full(shape, 0.3),
            "ao": np.ones(shape), "glow": np.zeros((*shape, 3))}


def prop_maps(door_albedo: np.ndarray) -> dict[str, np.ndarray]:
    """The props' atlas: the door's face, then the swatches."""
    return sp._maps([_cell(door_albedo), sp._swatch_cell(list(PAINTS), CELL_H)], np.asarray(GLOW))


def panel_texture(model_mesh, texture_path: Path) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """One launch hatch's panel top (the starboard arm's first launch door) from the model's ``Cobra_Bays``: its triangles across and
    along about its middle, their UVs, and the model's map."""
    from PIL import Image  # noqa: PLC0415 - the converter's optional reader, as station_ref_maps

    p = ref.to_station(model_mesh.positions)
    n = ref.turned(model_mesh.normals).mean(axis=1)
    c = p.mean(axis=1)
    z = door_centres()[0]
    top = (np.abs(c[:, 2] - z) < OPEN_HALF[1]) & (np.abs(c[:, 1]) < OPEN_HALF[0]) & (np.abs(c[:, 0] - 0.5 * (PANEL_TOP_R + 659.3)) < 0.2) \
        & (n[:, 0] > 0.95)
    tris = np.stack([p[top][:, :, 1], p[top][:, :, 2] - z], axis=-1)
    with Image.open(texture_path) as im:
        texture = np.asarray(im.convert("RGB"))
    return tris, model_mesh.uvs[top], texture


# --- the props' meshes --------------------------------------------------------------------------------------------------------


def _mesh(verts: list, faces: list, uvs: list) -> Mesh:
    return Mesh(np.array(verts, dtype=float), np.array(faces), np.zeros(len(faces), dtype=np.int64), (Material("prop", (0.5, 0.5, 0.5)),),
                np.zeros(len(faces), dtype=np.int64), np.array(uvs, dtype=float))


def _swatch_uv(column: int) -> tuple[float, float, float, float]:
    w = 1.0 / sp.SWATCH_COLUMNS
    return (column * w + 0.15 * w, (SWATCH_CELL * CELL_H + 16.0) / ATLAS_H, (column + 1) * w - 0.15 * w,
            ((SWATCH_CELL + 1) * CELL_H - 16.0) / ATLAS_H)


def _flat(column: int):
    u0, v0, u1, v1 = _swatch_uv(column)

    def uv(axis: int, side: int, p: np.ndarray) -> list[float]:
        a, b = [i for i in range(3) if i != axis]
        return [u0 + (u1 - u0) * (0.5 + 0.5 * tanh(0.02 * p[a])), v0 + (v1 - v0) * (0.5 + 0.5 * tanh(0.02 * p[b]))]

    return uv


class _Builder:
    """Quads and boxes into one prop mesh."""

    def __init__(self) -> None:
        self.verts: list = []
        self.faces: list = []
        self.uvs: list = []

    def quad(self, pts: Sequence[Sequence[float]], normal: Sequence[float], column: int | None = None, uv: list | None = None) -> None:
        p = np.asarray(pts, dtype=float)
        n = np.asarray(normal, dtype=float)
        flip = float(np.cross(p[1] - p[0], p[2] - p[0]) @ n) < 0.0
        if uv is None:
            axis = int(np.argmax(np.abs(n)))
            uv = [_flat(column if column is not None else STEEL)(axis, 0, q) for q in p]
        if flip:
            p, uv = p[::-1], uv[::-1]
        base = len(self.verts)
        self.verts.extend(p)
        self.faces.extend([[base, base + 1, base + 2], [base, base + 2, base + 3]])
        self.uvs.extend([[uv[0], uv[1], uv[2]], [uv[0], uv[2], uv[3]]])

    def bar(self, a: Sequence[float], c: Sequence[float], width: float, column: int) -> None:
        """A square beam ``width`` thick from ``a`` to ``c``."""
        p0, p1 = np.asarray(a, dtype=float), np.asarray(c, dtype=float)
        d = (p1 - p0) / np.linalg.norm(p1 - p0)
        u = np.cross(d, [0.0, 1.0, 0.0] if abs(d[1]) < 0.9 else [1.0, 0.0, 0.0])
        u = u / np.linalg.norm(u) * 0.5 * width
        v = np.cross(d, u)
        ring = [u + v, -u + v, -u - v, u - v]
        for k in range(4):
            e, f = ring[k], ring[(k + 1) % 4]
            self.quad([p0 + e, p1 + e, p1 + f, p0 + f], (e + f), column)
        self.quad([p0 + q for q in ring], -d, column)
        self.quad([p1 + q for q in ring], d, column)

    def box(self, lo: Sequence[float], hi: Sequence[float], column: int) -> None:
        sp._box(np.asarray(lo, dtype=float), np.asarray(hi, dtype=float), _flat(column), self.verts, self.faces, self.uvs)

    def mesh(self) -> Mesh:
        return _mesh(self.verts, self.faces, self.uvs)


def seam_line() -> list[tuple[float, float]]:
    """The seam's corners (z along the arm, x across it) from the leaf's fore end to its aft end (``station_props.seam_line``'s rule)."""
    amp, flank = 0.5 * TOOTH_DEPTH, 0.5 * (TOOTH_PERIOD - 2.0 * TOOTH_FLAT)
    if flank <= 0.0:
        raise ValueError("the teeth's flats leave no room for their flanks")
    corners: list[tuple[float, float]] = []
    count = int(math.ceil(LEAF_HALF / TOOTH_PERIOD)) + 1
    for k in range(-count, count + 1):
        c = k * TOOTH_PERIOD
        corners += [(c - 0.5 * TOOTH_FLAT, -amp), (c + 0.5 * TOOTH_FLAT, -amp),
                    (c + 0.5 * TOOTH_PERIOD - 0.5 * TOOTH_FLAT, amp), (c + 0.5 * TOOTH_PERIOD + 0.5 * TOOTH_FLAT, amp)]
    zs, xs = [c[0] for c in corners], [c[1] for c in corners]
    ends = [(z, float(np.interp(z, zs, xs))) for z in (-LEAF_HALF, LEAF_HALF)]
    return [ends[0]] + [c for c in corners if -LEAF_HALF + 1e-9 < c[0] < LEAF_HALF - 1e-9] + [ends[1]]


def door_leaf(side: float) -> Mesh:
    """One toothed leaf, closed, in the arm's frame at the door's middle on its plane: from the seam out to its far edge, ``side``
    +1 (+x) or -1. Its face is its part of the model's hatch; its edges and back dark steel."""
    y0, y1 = LEAF_FACE
    far = side * LEAF_OUTER
    hx, hz = OPEN_HALF
    b = _Builder()

    def face_uv(q: np.ndarray) -> list[float]:
        return [min(max((q[0] + hx) / (2.0 * hx), 0.002), 0.998), min(max((q[2] + hz) / (2.0 * hz), 0.004), 0.996) * CELL_H / ATLAS_H]

    line = seam_line()
    for (a, xa), (c, xc) in zip(line[:-1], line[1:], strict=True):
        top = [[xa, y1, a], [xc, y1, c], [far, y1, c], [far, y1, a]]
        b.quad(top, (0.0, 1.0, 0.0), uv=[face_uv(np.asarray(q)) for q in top])
        b.quad([[xa, y0, a], [xc, y0, c], [far, y0, c], [far, y0, a]], (0.0, -1.0, 0.0))
        b.quad([[xa, y0, a], [xc, y0, c], [xc, y1, c], [xa, y1, a]], (-side * (c - a), 0.0, side * (xc - xa)), MACHINERY)
    b.quad([[far, y0, -LEAF_HALF], [far, y0, LEAF_HALF], [far, y1, LEAF_HALF], [far, y1, -LEAF_HALF]], (side, 0.0, 0.0))
    for (z, x), facing in ((line[0], -1.0), (line[-1], 1.0)):
        b.quad([[x, y0, z], [far, y0, z], [far, y1, z], [x, y1, z]], (0.0, 0.0, facing))
    return b.mesh()


def _apart(mesh: Mesh) -> Mesh:
    """``mesh`` with no two of its pieces' faces close enough to flicker: those in the scan's gap set apart, and what still lies
    hidden just behind another face (faces about the gap apart, which single precision can bring inside it) taken out."""
    return trim_mesh(separate_meshes([mesh])[0])


def leaf_kind(number: int, side: float) -> str:
    return sp.leaf_kind(number, side)


def kinds() -> list[PropKind]:
    # The leaves' faces are the hull's, in the sun and the floods as the hatches round them; the bays stand inside the arm, out of
    # the sun. A leaf is a kind a door so the game slides each on its own; the carriages, arms and each side's jaws one kind
    # each, an instance a track slot; the lamps two kinds an arm's bay, one drawn at a time.
    from . import station_ref_cobra_hall as hall  # noqa: PLC0415 - it builds on this module

    # The hall, the carriages and the arms are boxes laid on boxes: their pieces' faces are kept apart so none can flicker.
    doors = range(1, HATCHES - FIRST_HATCH + 1)
    out = [PropKind(leaf_kind(n, side), door_leaf(side), LEAF_RANGE_M) for n in doors for side in (1.0, -1.0)]
    return out + [PropKind(hall.CARRIAGE_KIND, _apart(hall.carriage()), NEAR_M, interior=True),
                  PropKind(hall.ARM_KIND, _apart(hall.launch_arm()), NEAR_M, interior=True),
                  *[PropKind(kind, hall.jaw(side), NEAR_M, interior=True) for side, kind in hall.JAW_KINDS.items()],
                  PropKind("cobra_hall", _apart(hall.hall()), NEAR_M, interior=True),
                  PropKind("cobra_hall_white", hall.lamps(False), NEAR_M, interior=True),
                  PropKind("cobra_hall_red", hall.lamps(True), NEAR_M, interior=True)]


def _place(turn: np.ndarray, at: Sequence[float], shift: np.ndarray) -> np.ndarray:
    return np.column_stack([turn, turn @ np.asarray(at, dtype=float) - shift])


def groups(section: str, shift: np.ndarray) -> list[PropGroup]:
    """The leaves (a group a leaf of each door: an instance an arm), the carriages, arms and jaws (an instance a slot of each
    arm's track, arm by arm) and the bays (one an arm), in the frame of ``section``: the station frame moved by ``shift``."""
    from . import station_ref_cobra_hall as hall  # noqa: PLC0415

    turns = [_arm_turn(a) for a in ARMS]
    centres = door_centres()
    z0, z1 = hall_z()
    out = [PropGroup(leaf_kind(n, side), section, tuple(_place(t, (0.0, DOOR_R, centres[n - 1]), shift) for t in turns))
           for n in range(1, len(centres) + 1) for side in (1.0, -1.0)]
    for kind in (hall.CARRIAGE_KIND, hall.ARM_KIND):
        out.append(PropGroup(kind, section, tuple(_place(t, (0.0, HANG_R, z), shift) for t in turns for z in hall.slot_z())))
    hx, hy, hz = hall.JAW_HINGE
    for side, kind in hall.JAW_KINDS.items():  # a jaw on its hinge at its bar's fore end
        out.append(PropGroup(kind, section, tuple(_place(t, (side * hx, HANG_R + hy, z + hz), shift) for t in turns
                                                  for z in hall.slot_z())))
    for kind in ("cobra_hall", "cobra_hall_white", "cobra_hall_red"):
        out.append(PropGroup(kind, section, tuple(_place(t, (0.0, DOOR_R, 0.5 * (z0 + z1)), shift) for t in turns)))
    return out


__all__ = ["ARMS", "CEILING_R", "DECK_R", "DOOR_R", "FIRST_CENTRE_Z", "FRAME_TOP_R", "HALL_HALF_X", "HANG_R", "LEAF_REACH",
           "LEAF_TRAVEL", "OPEN_HALF", "PITCH_M", "PLATE_R", "RELEASE_R", "SLOT_HALF_X", "TRACK_SLOT_M", "WELL_HALF", "door_centres",
           "door_leaf", "groups", "hall_z", "kinds", "open_hatches", "openings", "panel_texture", "prop_maps"]
