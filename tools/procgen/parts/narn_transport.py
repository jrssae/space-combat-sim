"""The Narn transport's measured parts, 70 m long and 46 m across the crescent (M5-T14, rebuilt in M10-T97;
docs/design-references.md, "Narn transport"; docs/assets-civilian.md, "Narn transport: the rebuild").

Every part is a shell measured off the reference's own (``tools/refview/narn_transport_measure.py`` writes
``narn_transport_data.json``): the crescent, the cockpit in its notch with the canopy hood on its top, the dorsal block, the bar
running aft from it and the two plates beside the bar's end, the cargo box with its two sunk vent grilles, and on each flank a
fin, a tower with its slotted crown and three bent vanes. Each is a stack of slabs (``parts/slabs.py``), as the crew shuttle's
are; the mesh is built from the thinned table (T94, ``slabs.lean``), while the burial volumes, the hit volumes and the masses keep
the whole of it. Faces shut inside another shell stay in the pieces, marked hidden, and the game draws the mesh without them.

The reference has no engines: the main nozzles stand on the towers' aft faces (D59), as T14 built them.

Frame (metres): x to starboard, y up from the reference's box centre (the crescent's centre plane within 3 cm), z aft from the
prong tips. The reference is not mirrored to the centimetre; the table is (the measure script's ``symmetrised``).
"""

from __future__ import annotations

import json
from collections.abc import Sequence
from dataclasses import replace
from functools import cache
from pathlib import Path

import numpy as np

from ..core import bleed
from ..core.civilian import CENTRE, RIGHT, Piece
from ..core.geometry import Mesh
from ..styles import Style
from . import Anchor, Collision, Part, flat_fill, slabs
from .braking_nozzles import BrakingNozzle
from .ea_shuttle import HIDDEN, MIRROR, box_of, charted, drawn, reach, soup
from .propulsion import NozzleSpec, nozzle
from .solids import Solid, union

DATA = Path(__file__).with_name("narn_transport_data.json")
LEAN_TOL_M = 0.01  # the thinned mesh strays this far from the table at most (T94)
LEAN_TOLS = {"fin": 0.004, "vane_in": 0.06, "vane_mid": 0.06, "vane_out": 0.06}  # the fin is thin; the bent vanes keep their bend at 6 cm
SEAM_SNAP_M = 0.002  # a corner this near the centre plane lies on it
BURIED_M = 0.02
HIDDEN_PUSH_M = 0.04  # a face this far out along its normal still inside another shell lies on it, turned into it
SEAM_X = 13.2  # where a crescent half meets the centre body (behind the notch); the halves are the wings' chunks
NOTCH_BACK_Z = 15.0  # ahead of this the crescent is the two prongs, each its wing's
WING_END_Z = 46.65  # where each crescent half ends aft, the far end of its seam with the centre body
# T14's masses (kg) by part, kept: the plates share the dorsal's by skin, the vanes the tower's.
MASSES = {"crescent_centre": 150_000.0, "crescent_r": 80_000.0, "cockpit": 50_000.0, "dorsal": 12_000.0, "fin_r": 12_000.0,
          "tower_r": 49_000.0, "box": 450_000.0}  # fmt: skip
EYE = (0.0, 0.7, 12.0)  # on the bridge, behind the canopy hood's front pane
THRUST = (15.0, 5.0)  # the main nozzles' axis on the towers' aft faces (x, y)
CROWN_CENTRE = (14.85, 41.715)  # the middle of the tower's slotted crown (x, z), where the turret sits
NOZZLE = NozzleSpec(throat_r=0.95, exit_r=1.4, length=0.9, wall=0.08, segments=24, profile_steps=3, mass_kg=4_000.0)
NOZZLE_INSET_M = 0.05  # the bell's foot sits this far inside the aft face
# The braking nozzles, on the front of each tower where its three pipes bend.
BRAKE = BrakingNozzle((THRUST[0], THRUST[1], 34.75), 0.8, 3.6, sides=8)
# The canopy hood: its faces turned up or forward are glass, its steep sides the frame.
GLASS_FACING = 0.35
CANOPY_FLOOR_Y = -0.16  # the sunk floor of the cockpit's top the hood stands on
# The grilles: their sunk slots, dark.
GRILLE_X = (6.5, 11.3)
GRILLE_Z = (62.2, 68.0)
GRILLE_FLOOR_Y = 4.7
TOP_Y = 5.0
# Paint kept from T14 (docs/assets-civilian.md): the red band on each crescent half's top, the box's green panel and hazard
# checkers on each side. Painted in the texture, not cut into the mesh.
BAND_Z = (18.5, 22.5)
BAND_X = (14.4, 20.0)
PANEL_Z = (41.0, 61.0)
PANEL_Y = (-6.5, 2.5)
HAZARD_Z = ((35.2, 40.0), (61.4, 66.2))
HAZARD_Y = (-8.3, -7.1)
HAZARD_SQUARE_M = 1.2
BOX_SIDE_X = 12.8  # the box's sides stand this far out (its half-width is 12.84)
# Hit volumes: the crescent in runs along z, each split where the halves meet the centre body.
CRESCENT_RUNS_Z = (0.0, 3.6, 6.3, 9.4, 15.0, 21.0, 27.0, 33.0, 38.8, 45.0, 51.4)
CENTRE_BAND_X = 6.6  # the centre body's middle band, either side of the centre plane
HALF_BANDS_X = (18.0,)  # a half's bands: inboard of this, and out to the rim
BOX_RUNS_Z = (31.2, 34.6, 66.5, 70.0)
COCKPIT_RUNS_Z = (2.7, 6.0, 9.0, 12.0, 15.9)
VANE_RUNS_Y = (0.8, 3.0, 4.8, 6.3)


# --- the measured shells ---------------------------------------------------------------------------------------------------------
@cache
def measured() -> dict:
    """The measured shells (``tools/refview/narn_transport_measure.py``)."""
    return json.loads(DATA.read_text(encoding="utf-8"))


@cache
def shells() -> tuple[tuple[dict, slabs.Shell], ...]:
    """Every measured shell with its entry: ``side`` ``c`` (astride the centre plane, its starboard half measured) or ``r`` (one of
    a mirrored pair, the port one built by the pipeline)."""
    return tuple((entry, slabs.Shell.of(entry)) for entry in measured()["shells"])


def entry_named(name: str) -> tuple[dict, slabs.Shell]:
    return next((entry, shell) for entry, shell in shells() if entry["name"] == name)


def box_of_entry(name: str) -> tuple[np.ndarray, np.ndarray]:
    entry = entry_named(name)[0]
    return np.array(entry["box"][:3]), np.array(entry["box"][3:])


# --- meshes --------------------------------------------------------------------------------------------------------------------
def skin(entry: dict, shell: slabs.Shell, full: bool = False) -> np.ndarray:
    """A shell's triangles: thinned (T94) unless ``full``; a centre shell as its two mirrored halves, without the wall between."""
    if full:
        tris = slabs.triangles(shell)
    else:
        tris = slabs.flat_sides(slabs.triangles(slabs.lean(shell, LEAN_TOLS.get(entry["name"], LEAN_TOL_M))))
        tris = flat_fill.redraw(tris, slabs.facet_charts(tris)[0])
    if entry["side"] != "c":
        return tris
    tris = tris.copy()
    tris[..., 0] = np.where(np.abs(tris[..., 0]) < SEAM_SNAP_M, 0.0, tris[..., 0])
    area = np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    half = tris[(np.abs(tris[:, :, 0]).max(axis=1) > 1e-6) & (area > 1e-9)]
    return np.concatenate([half, (half * MIRROR)[:, ::-1]])


def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def _split(tris: np.ndarray, faces: np.ndarray, axis: int, at: float) -> tuple[np.ndarray, np.ndarray]:
    """The skin with the chosen faces cut where the plane across ``axis`` at ``at`` crosses them (no new corners elsewhere), and
    which faces are those chosen ones' pieces: a painted edge drawn as an edge."""
    d = tris[:, :, axis] - at
    crossing = faces & (d.min(axis=1) < -1e-6) & (d.max(axis=1) > 1e-6)
    out, chosen = [tris[~crossing]], [faces[~crossing]]
    for tri, dist in zip(tris[crossing], d[crossing], strict=True):
        for side in (1.0, -1.0):
            ring = []
            for i in range(3):
                j = (i + 1) % 3
                if dist[i] * side >= 0.0:
                    ring.append(tri[i])
                if dist[i] * dist[j] < 0.0:
                    ring.append(tri[i] + dist[i] / (dist[i] - dist[j]) * (tri[j] - tri[i]))
            out.append(np.array([[ring[0], ring[k], ring[k + 1]] for k in range(1, len(ring) - 1)]))
            chosen.append(np.ones(len(ring) - 2, dtype=bool))
    return np.concatenate(out), np.concatenate(chosen)


def painted(name: str, tris: np.ndarray) -> np.ndarray:
    """T14's painted regions cut into the skin at their edges, so each is its own faces: the red band on a crescent half's top,
    the box's green panel and hazard checkers on its sides."""
    if name == "crescent_r":
        faces = _normals(tris)[:, 1] > 0.5
        for axis, values in ((2, BAND_Z), (0, BAND_X)):
            for at in values:
                tris, faces = _split(tris, faces, axis, at)
        tris = _redrawn(name, tris)
    elif name == "box":  # cut on the starboard half and mirrored, so the two sides match exactly
        right = tris[tris.mean(axis=1)[:, 0] > 0.0]
        assert 2 * len(right) == len(tris), "the box is its starboard half and that half's mirror image"
        tris = right
        faces = np.abs(_normals(tris)[:, 0]) > 0.7
        cuts = [*PANEL_Z, *(z for z0, z1 in HAZARD_Z for z in np.arange(z0, z1 + 1e-6, HAZARD_SQUARE_M))]
        for axis, values in ((2, cuts), (1, (*PANEL_Y, *HAZARD_Y))):
            for at in values:
                tris, faces = _split(tris, faces, axis, float(at))
        tris = _redrawn(name, tris)
        tris = np.concatenate([tris, (tris * MIRROR)[:, ::-1]])
    return tris


def _redrawn(name: str, tris: np.ndarray) -> np.ndarray:
    """Each flat side filled again region by painted region, so the cuts that draw the paint's edges leave no strips across
    the rest of the side."""
    roles = _paint(name, tris)
    region = {role: k for k, role in enumerate(dict.fromkeys(roles))}
    side = slabs.facet_charts(tris)[0]
    return flat_fill.redraw(tris, side * len(region) + np.array([region[role] for role in roles]))


def _paint(name: str, tris: np.ndarray) -> list[str | None]:
    """The paint's role for each face of a painted region, else None."""
    n, mid = _normals(tris), tris.mean(axis=1)
    x, y, z = np.abs(mid[:, 0]), mid[:, 1], mid[:, 2]
    if name == "crescent_r":
        band = (n[:, 1] > 0.5) & _within(z, BAND_Z) & _within(x, BAND_X)
        return ["stripe" if b else None for b in band]
    side = (np.abs(n[:, 0]) > 0.7) & (x > BOX_SIDE_X)
    out: list[str | None] = ["cargo_panel" if s and _within(zz, PANEL_Z) and _within(yy, PANEL_Y) else None
                             for s, yy, zz in zip(side, y, z, strict=True)]  # fmt: skip
    for k, (s, yy, zz) in enumerate(zip(side, y, z, strict=True)):
        for z0, z1 in HAZARD_Z:
            if s and _within(yy, HAZARD_Y) and _within(zz, (z0, z1)):
                out[k] = "hazard" if int((zz - z0) // HAZARD_SQUARE_M) % 2 == 0 else "hazard_dark"
    return out


def _within(v, span: tuple[float, float]):
    return (v > span[0]) & (v < span[1])


def roles(name: str, tris: np.ndarray) -> list[str]:
    """Each triangle's surface role, as T14 painted the parts: green plating, the dark vanes, the canopy's glass in its frame, the
    grey box with its dark grille slots."""
    n, mid = _normals(tris), tris.mean(axis=1)
    if name == "canopy":
        return ["canopy_glass" if up > GLASS_FACING or fwd < -GLASS_FACING else "canopy_frame" for up, fwd in zip(n[:, 1], n[:, 2], strict=True)]
    if name == "cockpit":  # the sunk floor round the hood, where it shows, is the canopy's frame
        frame = (n[:, 1] > 0.99) & (np.abs(mid[:, 1] - CANOPY_FLOOR_Y) < 0.02)
        return ["canopy_frame" if f else "hull" for f in frame]
    if name.startswith("vane"):
        return ["hull_dark"] * len(tris)
    if name == "box":
        x, y, z = np.abs(mid[:, 0]), mid[:, 1], mid[:, 2]
        slot = (x > GRILLE_X[0]) & (x < GRILLE_X[1]) & (z > GRILLE_Z[0]) & (z < GRILLE_Z[1]) & (y > GRILLE_FLOOR_Y) & (y < TOP_Y)
        paint = _paint("box", tris)
        return ["hull_dark" if s else p or "hull_panel" for s, p in zip(slot, paint, strict=True)]
    if name == "crescent_r":
        return [p or "hull" for p in _paint(name, tris)]
    return ["hull"] * len(tris)


# --- what buries what ----------------------------------------------------------------------------------------------------------
def solid_of(entry: dict, shell: slabs.Shell) -> Solid:
    """A shell's burial volume, from its whole table."""
    lo, hi = shell.bounds()
    if entry["side"] != "c":
        return Solid(lambda p, margin: slabs.contains(shell, p, margin), (lo, hi))
    return Solid(lambda p, margin: slabs.contains(shell, np.abs(p) * np.array([1.0, 0.0, 0.0]) + p * np.array([0.0, 1.0, 1.0]), margin),
                 (lo * np.array([0.0, 1.0, 1.0]) - np.array([hi[0], 0.0, 0.0]), hi))  # fmt: skip


@cache
def _hiding() -> tuple[tuple[dict, Solid], ...]:
    return tuple((entry, solid_of(entry, shell)) for entry, shell in shells())


def shut_in(entry: dict, tris: np.ndarray, margin: float = BURIED_M, push: float = 0.0) -> np.ndarray:
    """Which of a shell's triangles lie wholly inside another shell, ``margin`` deep: never seen. With ``push``, whether they would,
    moved that far out along their own normal: a face lying on another shell and turned into it."""
    points = np.concatenate([tris, tris.mean(axis=1, keepdims=True), 0.5 * (tris + np.roll(tris, -1, axis=1))], axis=1)
    if push:
        points = points + push * _normals(tris)[:, None, :]
    flat = points.reshape(-1, 3)
    starboard = np.abs(flat) * np.array([1.0, 0.0, 0.0]) + flat * np.array([0.0, 1.0, 1.0])
    inside = np.zeros(len(flat), dtype=bool)
    for other, solid in _hiding():
        if other is not entry:
            inside |= solid.contains(starboard if other["side"] == "r" else flat, margin)
    return inside.reshape(len(tris), -1).all(axis=1)


def hidden(entry: dict, tris: np.ndarray) -> np.ndarray:
    """Faces the drawn mesh leaves out (Q125): buried deeper in another shell than the thinning may move its skin, or lying on
    another shell turned into it."""
    return shut_in(entry, tris, max(LEAN_TOL_M, *LEAN_TOLS.values())) | shut_in(entry, tris, 0.0, HIDDEN_PUSH_M)


@cache
def whole() -> np.ndarray:
    """Every shell as built, both sides of the ship: what the hardpoints are placed against."""
    out = []
    for entry, shell in shells():
        tris = skin(entry, shell)
        out.append(tris)
        if entry["side"] == "r":
            out.append((tris * MIRROR)[:, ::-1])
    return np.concatenate(out)


def on_skin(at: Sequence[float], way: Sequence[float]) -> np.ndarray:
    """The outermost point of the ship on the line through ``at`` along ``way``."""
    return np.asarray(at, dtype=float) + reach(whole(), at, way) * np.asarray(way, dtype=float)


# --- the crescent's pieces -----------------------------------------------------------------------------------------------------
def _crescent_parts(tris: np.ndarray) -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """The crescent cut into its centre body (behind the notch, inside the seams) and its starboard half (the prong and the plate
    outboard of the seam), each closed where it was cut, with the faces the cuts made."""
    middle, new_m = slabs.cut(tris, 2, NOTCH_BACK_Z, np.inf)
    half, new_h = slabs.cut(middle, 0, 0.0, SEAM_X)  # the starboard half, mirrored: the centre body's halves match exactly
    new_h |= _carried(middle, new_m, half)
    centre, new_c = np.concatenate([half, (half * MIRROR)[:, ::-1]]), np.concatenate([new_h, new_h])
    outboard, new_o = slabs.cut(tris, 0, SEAM_X, np.inf)
    prong_all, new_p = slabs.cut(tris, 2, -np.inf, NOTCH_BACK_Z)
    prong, new_q = slabs.cut(prong_all, 0, 0.0, SEAM_X)
    new_q |= _carried(prong_all, new_p, prong)
    return {"crescent_centre": (centre, new_c), "crescent_r": (np.concatenate([outboard, prong]), np.concatenate([new_o, new_q]))}


def _carried(before: np.ndarray, new: np.ndarray, after: np.ndarray) -> np.ndarray:
    """Which of ``after``'s faces lie in the plane of an earlier cut's faces (``before[new]``): still cut faces."""
    if not new.any():
        return np.zeros(len(after), dtype=bool)
    caps = before[new]
    n = _normals(caps)
    planes = np.unique(np.round(np.column_stack([n, (caps[:, 0] * n).sum(axis=1)]), 5), axis=0)
    mid, an = after.mean(axis=1), _normals(after)
    out = np.zeros(len(after), dtype=bool)
    for p in planes:
        out |= (np.abs(an @ p[:3] - 1.0) < 1e-4) & (np.abs(mid @ p[:3] - p[3]) < 1e-4)
    return out


# --- hit volumes ---------------------------------------------------------------------------------------------------------------
def _runs(tris: np.ndarray, axis: int, cuts: Sequence[float]) -> list[np.ndarray]:
    return [run for lo, hi in zip(cuts[:-1], cuts[1:], strict=True) if len(run := slabs.cut(tris, axis, lo, hi)[0])]


def crescent_boxes(tris: np.ndarray, centre: bool) -> list[Collision]:
    """The crescent's centre body or its starboard half as hit volumes: runs along z, each in bands across, so the boxes follow
    the plate's thinning towards the rim; the centre body's outer bands mirrored."""
    out: list[Collision] = []
    for k, run in enumerate(_runs(tris, 2, CRESCENT_RUNS_Z)):
        if not centre:
            out += [box_of(band, f"run{k}{j}") for j, band in enumerate(_bands(run, (0.0, *HALF_BANDS_X, np.inf)))]
            continue
        middle = _bands(run, (-CENTRE_BAND_X, CENTRE_BAND_X))
        out += [box_of(band, f"run{k}") for band in middle]
        for band in _bands(run, (CENTRE_BAND_X, np.inf)):
            box = box_of(band, f"run{k}_r")
            out += [box, Collision("box", box.center * MIRROR, basis=box.basis, size=box.size, name=f"run{k}_l")]
    return out


def _bands(tris: np.ndarray, cuts: Sequence[float]) -> list[np.ndarray]:
    return [band for lo, hi in zip(cuts[:-1], cuts[1:], strict=True) if len(band := slabs.cut(tris, 0, lo, hi)[0])]


def piece_boxes(name: str, members: Sequence[tuple[dict, np.ndarray]]) -> list[Collision]:
    """A piece's hit volumes from its shells' whole tables: runs along the long shells, one box round each small one."""
    out: list[Collision] = []
    for entry, tris in members:
        kind = entry["name"]
        if kind == "cockpit":
            out += [box_of(run, f"run{k}") for k, run in enumerate(_runs(tris, 2, COCKPIT_RUNS_Z))]
        elif kind == "box":
            out += [box_of(run, f"run{k}") for k, run in enumerate(_runs(tris, 2, BOX_RUNS_Z))]
        elif kind.startswith("vane"):
            out += [box_of(run, f"{kind}{k}") for k, run in enumerate(_runs(tris, 1, VANE_RUNS_Y))]
        elif kind == "plate":
            out.append(box_of(tris, "plate"))
        else:
            out.append(box_of(tris, kind))
    return out


# --- the engines -------------------------------------------------------------------------------------------------------------------
def aft_face_z() -> float:
    """Where the starboard tower's aft face crosses the thrust line."""
    return float(on_skin((THRUST[0], THRUST[1], 30.0), (0.0, 0.0, 1.0))[2])


def retro() -> np.ndarray:
    """The braking port: on the middle vane's front, on the thrust line."""
    return on_skin((THRUST[0], THRUST[1], 50.0), (0.0, 0.0, -1.0))


def _glow_apart(mesh: Mesh) -> Mesh:
    """The bell's glowing throat on its own atlas chart, so the packer's padding keeps its glow off the dark lip."""
    throat = np.array([mesh.materials[m].name.endswith("nozzle_throat") for m in mesh.face_material])
    chart = mesh.face_chart.copy()
    chart[throat] = chart.max() + 1
    return replace(mesh, face_chart=chart)


def _shaded(mesh: Mesh) -> Mesh:
    """The bell's hard edges shade flat, not rounded across, and so does the point its throat plate's fan meets at."""
    mesh = bleed.split_hard_corners(mesh)
    bad = bleed.smoothed_corners(mesh)
    if not bad.any():
        return mesh
    faces, vertices, seen = mesh.faces.copy(), list(mesh.vertices), set()
    for f, k in zip(*np.nonzero(bad[mesh.faces]), strict=True):
        v = int(faces[f, k])
        if v in seen:
            vertices.append(mesh.vertices[v])
            faces[f, k] = len(vertices) - 1
        seen.add(v)
    return replace(mesh, vertices=np.asarray(vertices), faces=faces)


# --- the pieces ----------------------------------------------------------------------------------------------------------------
def _area(tris: np.ndarray) -> float:
    return float(0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1).sum())


def placing(name: str) -> tuple[str, str, str]:
    """Where a shell goes: its piece, the piece's chunk and side."""
    return {"crescent": ("crescent_centre", "cockpit", CENTRE), "cockpit": ("cockpit", "cockpit", CENTRE), "canopy": ("cockpit", "cockpit", CENTRE),
            "dorsal": ("dorsal", "cockpit", CENTRE), "bar": ("dorsal", "cockpit", CENTRE), "plate": ("plate_r", "cockpit", RIGHT),
            "box": ("box", "box", CENTRE), "fin": ("fin_r", "wing_r", RIGHT)}.get(name, ("tower_r", "wing_r", RIGHT))  # fmt: skip


def _batch(entry: dict, name: str, tris: np.ndarray, full: bool, cut: np.ndarray | None = None) -> tuple[np.ndarray, list[str], np.ndarray]:
    """A shell's (or a cut of it's) triangles, its paint cut in, with their roles and which are never seen. ``name`` is the
    piece's (a crescent half paints its band), ``cut`` the faces a chunk cut made."""
    cut = np.zeros(len(tris), dtype=bool) if cut is None else cut
    skin_ = painted(name if entry["name"] == "crescent" else entry["name"], tris[~cut])
    tris, cut = np.concatenate([skin_, tris[cut]]), np.concatenate([np.zeros(len(skin_), dtype=bool), np.ones(int(cut.sum()), dtype=bool)])
    kinds = roles(name if entry["name"] == "crescent" else entry["name"], tris)
    gone = cut | (np.zeros(len(tris), dtype=bool) if full else hidden(entry, tris))
    kinds = [HIDDEN + k if g else k for k, g in zip(kinds, gone, strict=True)]
    return tris, kinds, gone | shut_in(entry, tris)


def assemble(style: Style, full: bool = False) -> list[Piece]:
    """Every centre piece and the starboard of each pair; ``full``: built from the whole table, the skin the thinned build is
    checked against. The towers carry the main nozzles."""
    members: dict[str, list[tuple[dict, np.ndarray, np.ndarray | None]]] = {}
    tables: dict[str, list[tuple[dict, np.ndarray]]] = {}
    for entry, shell in shells():
        if entry["name"] == "crescent":
            whole_cut = _crescent_parts(skin(entry, shell, full=True))
            for name, (tris, cut) in _crescent_parts(skin(entry, shell, full)).items():
                members.setdefault(name, []).append((entry, tris, cut))
                tables.setdefault(name, []).append((entry, whole_cut[name][0]))
            continue
        name = placing(entry["name"])[0]
        members.setdefault(name, []).append((entry, skin(entry, shell, full), None))
        tables.setdefault(name, []).append((entry, skin(entry, shell, full=True)))
    skins = {name: sum(_area(t) for _, t in group) for name, group in tables.items()}
    out = []
    for name, group in members.items():
        if name in ("crescent_centre", "crescent_r"):
            chunk, side = ("cockpit", CENTRE) if name == "crescent_centre" else ("wing_r", RIGHT)
        else:
            chunk, side = placing(group[0][0]["name"])[1:]
        mesh = soup(style, [_batch(entry, name, tris, full, cut) for entry, tris, cut in group], charted)
        anchors: dict[str, Anchor] = {}
        extra: list[Mesh] = []
        if name == "tower_r":
            exit_z = aft_face_z() - NOZZLE_INSET_M + NOZZLE.length
            bell = nozzle(NOZZLE, style).translated((THRUST[0], THRUST[1], exit_z - NOZZLE.length))
            extra.append(_glow_apart(_shaded(bell.mesh)))
            crown = box_of_entry("tower")[1]
            back = retro()
            anchors = {"main": bell.anchor("exit"), "retro": Anchor(back, (0.0, 0.0, -1.0)),
                       "centre": Anchor(0.5 * (back + bell.anchor("exit").position)),
                       "turret": Anchor((CROWN_CENTRE[0], float(crown[1]), CROWN_CENTRE[1]), (0.0, 1.0, 0.0))}  # fmt: skip
        if name == "cockpit":
            anchors = {"windscreen": Anchor(EYE, (0.0, 0.0, -1.0))}
        if name in ("dorsal", "plate_r"):
            total = skins["dorsal"] + 2.0 * skins["plate_r"]
            mass = MASSES["dorsal"] * (skins[name] / total)
        else:
            mass = MASSES[name]
        hiding = [solid_of(e, s) for e, s in shells() if placing(e["name"])[0] == name or (e["name"] == "crescent" and name.startswith("crescent"))]
        solid = hiding[0] if len(hiding) == 1 else union(*hiding)
        boxes = crescent_boxes(tables[name][0][1], name == "crescent_centre") if name.startswith("crescent") else piece_boxes(name, tables[name])
        boxes += [box_of(m.vertices, "nozzle") for m in extra]
        part = Part(name, Mesh.concatenate([mesh, *extra]), anchors, boxes, mass, chunk)
        out.append(Piece(part, solid, side, 1.0 if name in ("crescent_centre", "crescent_r", "box") else 0.7))
    return out


__all__ = ["BRAKE", "CROWN_CENTRE", "EYE", "MASSES", "NOTCH_BACK_Z", "NOZZLE", "SEAM_X", "THRUST", "WING_END_Z", "assemble", "drawn",
           "measured", "on_skin", "retro", "shells", "whole"]
