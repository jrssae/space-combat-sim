"""The reference Babylon 5's Cobra bays (M10-T140): the model's six launch hatches an arm opened, sawtooth doors set into them and a
launch hall behind them, as the maintainer asked after the show (2026-12-15).

The model's hatches stand shut on the arm's face: a panel 1.4 m proud of the red plate, a rounded frame round it, combs at its ends.
Here the six launch hatches (the seventh, under the arm's neck, stays shut) lose their panels and the plate under them, and a door
sits 1 m down in each opening, inside the frame: two toothed leaves meeting on a sawtooth seam that slide apart across the arm into
the structure, as on the 8 km station (``station_props.door_leaf``), their faces the model's own hatch texture. Behind the doors one
hall an arm runs under the whole row: a rack over each door whose clamp arms hold a Starfury and turn it nose out, and behind it,
deeper toward the axis, the second row stored on a crane, ready to slide forward onto the rack once the first has gone. The hall is
lit a warm orange, as the open doors in the show ("cobra bay doors lit").

Everything new is a prop (``core/near_props``) of the drum's waist section: the leaves (one kind a door and side, an instance an arm,
so the game slides them), the wells and the hall (an instance an arm). Frames: the station frame (x starboard, y up, z aft from the
bow tip), and an arm's frame as it stands on top (x across, y out from the axis, z aft), turned to its angle by
``station_hardpoints._arm_turn``.
"""

from __future__ import annotations

import math
from collections.abc import Sequence
from pathlib import Path

import numpy as np

from ..core.geometry import Material, Mesh
from ..core.near_props import PropGroup, PropKind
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

# The doors and the hall, as radii: the doors' plane 1 m under the plate, the deck's underside, where the first row hangs on its
# rack, where the second row is stored, where the upper hall (the racks') gives onto the lower (the stored row's) and the ceiling.
DOOR_R = 657.0
DECK_R = 656.5
HANG_R = 647.0
STAGE_R = 627.0
UPPER_CEILING_R = 632.0
CEILING_R = 615.0
HALL_HALF_X = 43.0  # the hall's half width; an open leaf ends 0.7 m short of its wall
HALL_END_M = 16.0  # the hall runs this far past the first and last doors' middles
RELEASE_R = 664.0  # where a launch lets go, 4 m out past the frames' tops: 23 m of rail from the rack, the 8 km station's launch speed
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
# The show's hall (references/cobra bay interior references): grey metal girders and racks, lit white and red with the doors shut
# and red while they are open; hazard yellow on the cradles' edges.
WHITE_GLOW, RED_GLOW, DIM_RED = (1.0, 0.96, 0.88), (1.0, 0.07, 0.03), (0.45, 0.03, 0.015)
PAINTS = (  # the swatch cell's columns
    sp.Swatch((0.30, 0.31, 0.32), 0.5, 0.6),  # grey metal: the girders, the cradles, the arms
    sp.Swatch((0.13, 0.135, 0.14), 0.6, 0.5),  # dark steel: the walls behind the girders, the ceiling
    sp.Swatch((0.20, 0.20, 0.20), 0.65, 0.3),  # the deck
    sp.Swatch((0.55, 0.40, 0.04), 0.5, 0.2),  # hazard yellow
    sp.Swatch((0.9, 0.88, 0.82), 0.4, 0.0, WHITE_GLOW),  # a white lamp
    sp.Swatch((0.6, 0.05, 0.03), 0.4, 0.0, RED_GLOW),  # a red lamp
    sp.Swatch((0.4, 0.04, 0.02), 0.4, 0.0, DIM_RED),  # a red marker, always lit
)
MACHINERY, STEEL, DECK, HAZARD, WHITE, RED, MARKER = range(len(PAINTS))
EMISSIVE_STRENGTH = sp.EMISSIVE_STRENGTH


def door_centres() -> list[float]:
    """The six launch doors' middles along the arm (station z), the one nearest the bow first."""
    return [FIRST_CENTRE_Z + PITCH_M * k for k in range(FIRST_HATCH, HATCHES)]


def hall_z() -> tuple[float, float]:
    """Where the hall begins and ends along the arm (station z)."""
    centres = door_centres()
    return centres[0] - HALL_END_M, centres[-1] + HALL_END_M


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
        in_row = (middle[:, 2] > z0 - 40.0) & (middle[:, 2] < z1 + 40.0) & (np.abs(middle[:, 0]) < HALL_HALF_X + 10.0)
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
        return [u0 + (u1 - u0) * (0.5 + 0.5 * math.tanh(0.02 * p[a])), v0 + (v1 - v0) * (0.5 + 0.5 * math.tanh(0.02 * p[b]))]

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


# The launch arm and its cradle, after the show's launch-mechanism render: a braced tower standing on the deck beside the door, its
# bearing on the turn's axis, and a lattice boom from the bearing in under the fighter's belly to a fork that cups the fuselage.
CRADLE_X = (-29.0, -21.5)  # the tower's outer and inner faces, across the arm (clear of the 20.1 m opening and the leaves' slot)
HUB_X = (-21.5, -18.5)  # the arm's bearing on the axis
BOOM_Y = (4.6, 5.6)  # the boom under the fighter's belly (its belly 3.64 m out from the axis), about the turn's axis
FORK_Y = 3.7  # the fork's pads, against the belly


def launch_arm() -> Mesh:
    """One door's launch arm turned up (holding its fighter stored), in the arm's frame with its origin on the turn's axis (the
    rack's hang point): the bearing, the lattice boom out along x under the belly, and the fork. It turns about +x."""
    b = _Builder()
    h0, h1 = HUB_X
    y0, y1 = BOOM_Y
    b.box((h0, -1.2, -1.2), (h1, 1.2, 1.2), MACHINERY)  # the bearing
    b.bar((h1 - 0.5, 0.0, 0.0), (h1 + 1.5, y1, 0.0), 0.9, MACHINERY)  # out from the axis to the boom
    for z in (-0.8, 0.8):
        b.box((h1 + 0.5, y0, z - 0.2), (-1.0, y0 + 0.3, z + 0.2), MACHINERY)  # the boom's chords
        b.box((h1 + 0.5, y1 - 0.3, z - 0.2), (-1.0, y1, z + 0.2), MACHINERY)
        xs = np.linspace(h1 + 0.5, -1.0, 9)
        for k, (xa, xb) in enumerate(zip(xs[:-1], xs[1:], strict=True)):
            ya, yb = (y0 + 0.15, y1 - 0.15) if k % 2 == 0 else (y1 - 0.15, y0 + 0.15)
            b.bar((xa, ya, z), (xb, yb, z), 0.18, MACHINERY)  # the web
    b.box((h1 + 0.5, y1 - 0.05, -0.85), (-1.0, y1 + 0.05, 0.85), HAZARD)  # the boom's back, striped yellow as the render's cradle
    b.box((-2.6, FORK_Y + 0.3, -3.2), (2.6, y0, 3.2), MACHINERY)  # the fork's saddle
    for x in (-1.6, 1.6):
        b.box((x - 0.5, FORK_Y, -2.6), (x + 0.5, FORK_Y + 0.3, 2.6), STEEL)  # its pads on the belly
    b.box((-2.7, FORK_Y + 0.4, 3.2), (-2.2, FORK_Y + 0.9, 3.6), MARKER)
    return b.mesh()


def _truss(b: _Builder, a: Sequence[float], c: Sequence[float], z: float, panels: int, w: float = 0.25) -> None:
    """Zigzag bracing in the plane z = ``z`` between the corners ``a`` (x, y) and ``c`` (x, y)."""
    ys = np.linspace(a[1], c[1], panels + 1)
    for k, (ya, yb) in enumerate(zip(ys[:-1], ys[1:], strict=True)):
        xa, xb = (a[0], c[0]) if k % 2 == 0 else (c[0], a[0])
        b.bar((xa, ya, z), (xb, yb, z), w, MACHINERY)


def hall() -> Mesh:
    """One arm's hall in its frame at the row's middle on the doors' plane (y out from the axis, so the hall lies at -y): its walls,
    the deck under the plate with the six openings and their wells, a girder frame down both walls and across the ceiling, catwalks
    at the racks, each door's cradle (its arm is a prop of its own), a crane over each stored fighter of the second row, and the red
    markers that stay lit (the white and red lamps are ``lamps``)."""
    z0, z1 = hall_z()
    mid = 0.5 * (z0 + z1)
    za, zb = z0 - mid, z1 - mid
    x = HALL_HALF_X
    deck, plate, ceiling = DECK_R - DOOR_R, PLATE_R - DOOR_R - 0.05, CEILING_R - DOOR_R
    hang, stage, upper = HANG_R - DOOR_R, STAGE_R - DOOR_R, UPPER_CEILING_R - DOOR_R
    hx, hz = OPEN_HALF
    doors = [z - mid for z in door_centres()]
    posts = _posts(doors, za, zb)
    b = _Builder()
    # The box, facing in: the ceiling, the side walls (up into the leaves' slot), the end walls.
    b.quad([[-x, ceiling, za], [x, ceiling, za], [x, ceiling, zb], [-x, ceiling, zb]], (0.0, 1.0, 0.0), STEEL)
    for s in (-1.0, 1.0):
        b.quad([[s * x, ceiling, za], [s * x, plate, za], [s * x, plate, zb], [s * x, ceiling, zb]], (-s, 0.0, 0.0), STEEL)
    for z, s in ((za, 1.0), (zb, -1.0)):
        b.quad([[-x, ceiling, z], [x, ceiling, z], [x, plate, z], [-x, plate, z]], (0.0, 0.0, s), STEEL)
    # The deck's underside and the plate's (the slot's roof), each with the openings: strips between them along the arm, and the
    # bands beside them across it.
    for level, facing in ((deck, -1.0), (plate, -1.0)):
        cuts = [za] + [v for d in doors for v in (d - hz, d + hz)] + [zb]
        for a, c in zip(cuts[0::2], cuts[1::2], strict=True):
            b.quad([[-x, level, a], [x, level, a], [x, level, c], [-x, level, c]], (0.0, facing, 0.0), DECK)
        for d in doors:
            for s in (-1.0, 1.0):
                b.quad([[s * hx, level, d - hz], [s * x, level, d - hz], [s * x, level, d + hz], [s * hx, level, d + hz]], (0.0, facing, 0.0), DECK)
    # The deck's top, toward the plate (seen in the slot through an open door), each well's fore and aft walls, and a hazard band
    # round each opening on the deck.
    for d in doors:
        for s in (-1.0, 1.0):
            b.quad([[s * hx, deck + 0.01, d - hz], [s * x, deck + 0.01, d - hz], [s * x, deck + 0.01, d + hz], [s * hx, deck + 0.01, d + hz]],
                   (0.0, 1.0, 0.0), STEEL)
            b.box((min(s * hx, s * (hx + 0.8)), deck - 0.06, d - hz - 0.8), (max(s * hx, s * (hx + 0.8)), deck, d + hz + 0.8), HAZARD)
        for z, s in ((d - hz, 1.0), (d + hz, -1.0)):
            b.quad([[-hx, deck, z], [hx, deck, z], [hx, plate + 0.05, z], [-hx, plate + 0.05, z]], (0.0, 0.0, s), MACHINERY)
            b.box((-hx, deck - 0.06, min(z, z - s * 0.8)), (hx, deck, max(z, z - s * 0.8)), HAZARD)
    # The girder frame: a post against each wall between the doors, deck to ceiling, braced between the posts in the upper hall;
    # beams along the walls at the rack and the halls' join; a beam across the ceiling over each post.
    for s in (-1.0, 1.0):
        wall, face = s * x, s * (x - 1.4)
        lo, hi = min(wall, face), max(wall, face)
        for z in posts:
            b.box((lo, ceiling, z - 0.8), (hi, deck, z + 0.8), MACHINERY)
        for y in (hang - 2.0, upper):
            b.box((lo, y - 0.6, za), (hi, y + 0.6, zb), MACHINERY)
        for za_, zb_ in zip(posts[:-1], posts[1:], strict=True):
            for k in range(2):
                ya, yb = (deck - 1.0, hang - 1.4) if k == 0 else (hang - 2.6, upper + 0.6)
                b.bar((s * (x - 0.7), ya, za_ + 0.8), (s * (x - 0.7), yb, zb_ - 0.8), 0.35, MACHINERY)
                b.bar((s * (x - 0.7), ya, zb_ - 0.8), (s * (x - 0.7), yb, za_ + 0.8), 0.35, MACHINERY)
        # The catwalk at the racks, its rail striped yellow, a red marker on each post.
        b.box((min(s * (x - 1.4), s * (x - 5.0)), hang + 0.8, za), (max(s * (x - 1.4), s * (x - 5.0)), hang + 1.1, zb), STEEL)
        b.box((min(s * (x - 4.9), s * (x - 5.0)), hang - 0.3, za), (max(s * (x - 4.9), s * (x - 5.0)), hang - 0.1, zb), HAZARD)
        for z in posts:
            b.box((min(s * (x - 1.4), s * (x - 1.7)), hang - 3.0, z - 0.3), (max(s * (x - 1.4), s * (x - 1.7)), hang - 2.6, z + 0.3), MARKER)
    for z in posts:
        b.box((-x, ceiling, z - 0.9), (x, ceiling + 1.8, z + 0.9), MACHINERY)
    for d in doors:
        # The cradle: a tower tapering from the deck to the arm's bearing on the turn's axis, braced on its faces.
        c0, c1 = CRADLE_X
        top = hang - 1.4
        for zs in (-1.0, 1.0):
            b.box((c0, top, d + zs * 2.0 - 0.4), (c1, deck, d + zs * 2.0 + 0.4), MACHINERY)
            _truss(b, (c0 + 0.4, deck), (c1 - 0.4, top), d + zs * 2.0, 4)
        b.box((c0, top - 0.6, d - 2.6), (c1, top, d + 2.6), MACHINERY)
        b.box((c0 - 1.5, deck - 0.8, d - 4.2), (c1 + 0.3, deck, d + 4.2), STEEL)  # its foot on the deck
        b.box((c1, deck - 0.85, d - 4.2), (c1 + 0.3, deck - 0.8, d + 4.2), HAZARD)
        b.box((c0 + 0.5, top - 1.0, d - 0.4), (c0 + 1.3, top - 0.6, d + 0.4), MARKER)
        # The crane over the stored fighter: a beam across the ceiling, a post down to its clamp head on the fighter's back.
        b.box((-x, ceiling, d - 1.0), (x, ceiling + 1.6, d + 1.0), MACHINERY)
        b.box((-0.8, ceiling + 1.6, d - 0.8), (0.8, stage - 5.8, d + 0.8), MACHINERY)
        b.box((-3.0, stage - 5.8, d - 2.0), (3.0, stage - 4.2, d + 2.0), STEEL)
        b.box((-3.1, stage - 5.0, d - 0.3), (-3.0, stage - 4.6, d + 0.3), MARKER)
    return b.mesh()


def _posts(doors: Sequence[float], za: float, zb: float) -> list[float]:
    """Where the wall posts stand along the hall: at its ends and between the doors."""
    return [za + 0.9] + [d + 0.5 * PITCH_M for d in doors[:-1]] + [zb - 0.9]


def lamps(open_doors: bool) -> Mesh:
    """One hall's lamps, in ``hall``'s frame: with the doors shut white strip lamps on the ceiling beams and floods on the wall posts
    (the red markers stay lit in the hall); with them open red lamps in the same places and a red glow round each opening."""
    z0, z1 = hall_z()
    mid = 0.5 * (z0 + z1)
    x = HALL_HALF_X
    deck, ceiling, hang = DECK_R - DOOR_R, CEILING_R - DOOR_R, HANG_R - DOOR_R
    hx, hz = OPEN_HALF
    doors = [z - mid for z in door_centres()]
    posts = _posts(doors, z0 - mid, z1 - mid)
    paint = RED if open_doors else WHITE
    b = _Builder()
    for z in posts:
        for xa in (-30.0, -8.0, 14.0):
            b.box((xa, ceiling + 1.8, z - 0.35), (xa + 16.0, ceiling + 2.0, z + 0.35), paint)  # under the ceiling beams
        for s in (-1.0, 1.0):
            lo, hi = sorted((s * (x - 1.4), s * (x - 1.8)))
            for y in (hang - 8.0, deck - 3.0):
                b.box((lo, y - 0.6, z - 0.8), (hi, y + 0.6, z + 0.8), paint)  # floods on the wall posts
    if open_doors:
        for d in doors:
            for s in (-1.0, 1.0):
                lo, hi = sorted((s * (hx + 1.0), s * (hx + 1.4)))
                b.box((lo, deck - 0.35, d - hz), (hi, deck - 0.05, d + hz), RED)  # beside each opening
    return b.mesh()


def leaf_kind(number: int, side: float) -> str:
    return sp.leaf_kind(number, side)


def arm_kind(number: int) -> str:
    return f"launch_arm_{number}"


def kinds() -> list[PropKind]:
    # The leaves and the hall stand inside the arm, out of the sun. The arms are a kind a door so the game turns each on its own;
    # the lamps two kinds an arm's hall, one drawn at a time.
    doors = range(1, HATCHES - FIRST_HATCH + 1)
    out = [PropKind(leaf_kind(n, side), door_leaf(side), LEAF_RANGE_M, interior=True) for n in doors for side in (1.0, -1.0)]
    out += [PropKind(arm_kind(n), launch_arm(), NEAR_M, interior=True) for n in doors]
    return out + [PropKind("cobra_hall", hall(), NEAR_M, interior=True), PropKind("cobra_hall_white", lamps(False), NEAR_M, interior=True),
                  PropKind("cobra_hall_red", lamps(True), NEAR_M, interior=True)]


def _place(turn: np.ndarray, at: Sequence[float], shift: np.ndarray) -> np.ndarray:
    return np.column_stack([turn, turn @ np.asarray(at, dtype=float) - shift])


def groups(section: str, shift: np.ndarray) -> list[PropGroup]:
    """The leaves (a group a leaf of each door: an instance an arm) and the halls (one an arm), in the frame of ``section``: the
    station frame moved by ``shift``."""
    turns = [_arm_turn(a) for a in ARMS]
    centres = door_centres()
    z0, z1 = hall_z()
    out = [PropGroup(leaf_kind(n, side), section, tuple(_place(t, (0.0, DOOR_R, centres[n - 1]), shift) for t in turns))
           for n in range(1, len(centres) + 1) for side in (1.0, -1.0)]
    out += [PropGroup(arm_kind(n), section, tuple(_place(t, (0.0, HANG_R, centres[n - 1]), shift) for t in turns))
            for n in range(1, len(centres) + 1)]
    for kind in ("cobra_hall", "cobra_hall_white", "cobra_hall_red"):
        out.append(PropGroup(kind, section, tuple(_place(t, (0.0, DOOR_R, 0.5 * (z0 + z1)), shift) for t in turns)))
    return out


__all__ = ["ARMS", "BOOM_Y", "CRADLE_X", "FORK_Y", "HUB_X", "arm_kind", "lamps", "launch_arm", "CEILING_R", "DECK_R", "DOOR_R", "FIRST_CENTRE_Z", "FRAME_TOP_R", "HALL_HALF_X", "HANG_R", "LEAF_REACH", "LEAF_TRAVEL",
           "OPEN_HALF", "PITCH_M", "PLATE_R", "RELEASE_R", "STAGE_R", "UPPER_CEILING_R", "door_centres", "door_leaf", "groups", "hall",
           "hall_z", "kinds", "open_hatches", "openings", "panel_texture", "prop_maps"]
