"""The raider strike carrier's hull as capital modules: its source model's own faces (``parts/raider_carrier_source.py``), with
the collision, the docking bay and the hardpoints laid out from the shells measured off it (``parts/raider_carrier_shells.py``;
docs/assets-capital.md, "Raider strike carrier").

Every shell of the table is drawn with the model's faces for it, and the bolt heads too small for the table are drawn as
greebles. The faces are thinned to the cruiser budget where the model is densest (the pipes, the tanks, the cradle arms; never
the engine's bell), and flush faces of touching shells are set apart so they cannot flicker. The big ones (the drum, the rings, the box hulls, the centre slab, the cradle
arms and pads, the tanks, the engine) are modules of their own with collision; the rest (clamp pins, pipes, fins, bow spikes,
plates standing on the rings) are greebles gathered into one module a section and side, which shots pass through.

Paint is by face: a shell's name gives its role, and the few shells that wear more than one paint (the drum with its bore
and window pockets, the box hulls with their lit slats, the cradle pads, the engine's throat) are painted by which way a face
looks and where it lies.

The drum's bore is the docking bay's hall (:func:`bay_point`): one berth on its deck for a visiting craft, the largest a
Brezebel transport. The bridge looks into it through a gallery of windows on the hall's back wall (:func:`gallery`). Each
cradle's pad carries the point a fighter docks on (:func:`cradle_point`).

Authored frame: x to starboard, y up, z aft from the bow spikes' tips; metres.
"""

from __future__ import annotations

import dataclasses
import functools
import math

import numpy as np

from ..core import bleed
from ..core import color
from ..core import coplanar
from ..core import stl_clean
from ..core import collision as col
from ..core.geometry import Material, Mesh
from ..core.portable_math import hypot
from ..styles import Style
from . import Part
from . import capital as cp
from . import capital_bays as bays
from . import raider_carrier_shells as rcs
from . import raider_carrier_source as source
from .raider_carrier import flat

LENGTH_M = 293.2
DRAWN_TRIANGLES = 57_000  # the faces drawn from the model, under the cruiser's 60 000 with room for the deck and the gallery
UNTHINNED = ("engine",)  # shells drawn at the model's own detail: the bell's curve is its silhouette from astern
# The collision and the hardpoints are laid out on the measured shells, rebuilt from the table: a round outline's or a tube's
# sides by shell name, and how far the thinned outline may leave the measured one.
LEAN_M = 0.05
SIDES = {"drum": 48, "ring_mid": 96, "ring_outer": 96, "collar": 64, "drum_cap": 48, "spine": 24, "mount": 32, "engine": 28, "arm": 14,
         "elbow": 14, "feed": 10, "tank": 20}
DEFAULT_SIDES = 16
SPLIT_DEG = (bleed.HARD_CORNER_DEG, 24.0, 18.0, 12.0, 6.0, 2.0)  # the corner angles a mesh is split at, in turn, until it shades clean
# Two blocks in each box hull's flank stand 0.4 m clear of everything on the reference; they are set against the hull (by shell).
SEATED = {37312: (0.0, -0.42, 0.1), 37310: (0.0, 0.42, 0.1)}

# Damage sections by the table's region; the sensor housing over the hangar mouth is the bridge.
SECTION_OF = {"bow": "drum", "drum": "drum", "cradles_drum": "drum", "ring_mid": "ring_mid", "cradles_mid": "ring_mid", "ring_outer": "ring_outer",
              "cradles_outer": "ring_outer", "spine": "spine", "centre": "reactor", "box": "box_r", "fuel": "fuel", "engine": "engine"}
BRIDGE = "housing"

# A shell's paint by its name; the shells without a name by their region. ``None``: painted by face (:func:`roles_of`).
PAINT = {"drum": None, "box": None, "engine": None, "pad": None, "ring_mid": "accent", "ring_outer": "accent", "arm": "accent", "spine": "accent",
         "collar": "hull_dark", "tank": "hull_panel", "housing": "hull_panel", "elbow": "rcs", "feed": "rcs", "petal": "nozzle",
         "mouth_frame": "hull_panel", "drum_cap": "hull_dark", "back_wall": "interior", "slab": "hull_panel", "beam": "hull_dark", "bar": "hull_dark",
         "mount": "hull_dark", "slat_sill": "hull_dark", "fin": "hull_dark", "spike": "barrel"}
UNNAMED_PAINT = {"bow": "hull_dark", "drum": "hull_dark", "ring_mid": "hull_panel", "ring_outer": "hull_panel", "cradles_drum": "rcs",
                 "cradles_mid": "rcs", "cradles_outer": "rcs", "centre": "hull_dark", "box": "hull_panel", "engine": "nozzle"}
# The shells that stop a shot: modules of their own. The others are greebles.
COVERED = ("drum", "ring_mid", "ring_outer", "box", "slab", "spine", "housing", "tank", "engine", "mount", "beam", "bar", "arm", "pad", "back_wall", "mouth_frame")
RING_ARCS = 16  # a ring's or the drum's collision: this many convex sectors, so its hole stays open
POCKET_R = 38.0  # the drum's outward faces nearer the axis than this are its window pockets' floors
SLAT_FLOOR_IN_M = 0.8  # a box hull's outward face set this far in from its flank is a lit slat's floor
RIM_M = 11.8  # the drum's open rim reaches this far aft of its lip
# The engine bell's collision: it flares where its radius passes this share over the stem's; the ring round its mouth has this many
# sectors and is open inside this share of the mouth's radius.
ENGINE_FLARE, ENGINE_ARCS, ENGINE_BORE = 1.12, 8, 0.62

# The docking bay: the drum's bore from the mouth's frame to the back wall, one berth on its deck.
BAY_NAME = "bay_dock"
BAY_CRAFT = ("centauri_brezebel", "ea_shuttle", "ea_atmo_shuttle", "centauri_shuttle")  # the largest first: the hall is sized for it
# The bridge's gallery: a row of windows across the back wall's upper third.
GALLERY_HALF_M, GALLERY_Y, GALLERY_WINDOWS, GALLERY_POST_M, GALLERY_PROUD_M = 20.0, (11.0, 14.5), 8, 0.7, 0.15
# The landing deck: a floor across the bore this far above the mouth frame's lower lip, so a craft on the berth's lane clears it.
DECK_OVER_SILL_M = 1.5
DECK_STEP_IN_M = 0.05  # the deck's front face stands this far behind the frame's back
# The bay's door: a roll-up shutter across the bore, standing on the deck this far behind the frame's back and winding up into the
# drum's roof. It is three times as tall as a fighter bay's, so it takes this long to roll, s.
DOOR_BEHIND_FRAME_M = 0.6
DOOR_ROLL_S = 8.0
# The hall's lamp: white, dim on the hall's dark steel and soft (little falloff across the hall, no glint on a wall), and lit
# whether the door is open or shut, since the bridge's gallery looks into the hall.
HALL_LIGHT = (1.0, 0.98, 0.94)
HALL_LIGHT_ENERGY = 6.0
HALL_LIGHT_ATTENUATION = 0.8
# With the door open a dim red glow lies in each corner of the hall, at both its ends: patches of light on the walls this far
# round each corner, with no lamp to see. ``GLOW_LEVEL`` is how strongly the patch adds its colour at the corner itself.
GLOW_ROLE = "corner_glow"
GLOW_COLOUR = (1.0, 0.1, 0.06)
GLOW_RADIUS_M = 14.0
GLOW_LEVEL = 0.28
DECK_SHAPE = "drum_deck"  # the collision box under the landing deck: a berthed craft stands on it
CRADLE_APPROACH_M = 60.0  # a returning fighter is handed to its pad this far out
CRADLE_CRAFT = "raider_fighter"  # what docks on a pad


def _drawn(entry: dict) -> np.ndarray:
    """A shell as the model draws it, seated where the model leaves it loose, the drum's bore cut at the landing deck: the
    starboard one of a pair, else the whole shell."""
    tris = source.shell(entry) + np.asarray(SEATED.get(entry["id"], (0.0, 0.0, 0.0)))
    if entry["name"] == "drum":  # the bore's walls end on the landing deck: what lies under it is never seen
        bore = _bore_faces(tris)
        tris = np.concatenate([tris[~bore], _above(tris[bore], deck_y())])
    if entry["name"] == "back_wall":  # one flat face: the slot the left-out rail sat in would lie behind the hall, in the sun
        tris = tris.copy()
        tris[..., 2] = float(tris[..., 2].min())
        tris = tris[np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])[:, 2] < -1e-9]
    return tris


def _counted(entry: dict, tris: np.ndarray) -> int:
    """The faces a shell draws, its port twin's counted."""
    return 2 * len(tris) if entry["side"] == "r" else len(tris)


@functools.lru_cache(maxsize=1)
def _built() -> dict[int, np.ndarray]:
    """Every shell as drawn. The dense shells are thinned by one share so the hull fits ``DRAWN_TRIANGLES`` with the bolt heads;
    the model's shells lie flush on each other in places (a joint block's face in a pad's, the spine's end in the drum's cap): of
    two such faces the smaller shell's is set 3 cm under the other, so they cannot flicker."""
    entries = rcs.entries()
    raw = [_drawn(e) for e in entries]
    thinnable = [len(t) > stl_clean.KEEP_UNDER and e["name"] not in UNTHINNED for e, t in zip(entries, raw, strict=True)]
    total = sum(_counted(e, t) for e, t in zip(entries, raw, strict=True)) + sum(len(t) for t in source.bolts().values())
    dense = sum(_counted(e, t) for e, t, thin in zip(entries, raw, thinnable, strict=True) if thin)
    share = 1.0 if total <= DRAWN_TRIANGLES else max(0.0, 1.0 - (total - DRAWN_TRIANGLES) / max(1, dense))
    pieces = [stl_clean.thinned(t, round(share * len(t))) if thin and share < 1.0 else t for t, thin in zip(raw, thinnable, strict=True)]
    port = [rcs.mirrored(t) for e, t in zip(entries, pieces, strict=True) if e["side"] == "r"]  # the port twins, so a pair meets its neighbours
    apart = coplanar.separate_pieces([*pieces, *port])
    return {e["id"]: t for e, t in zip(entries, apart, strict=False)}


@functools.lru_cache(maxsize=None)
def _measured(entry_id: int) -> np.ndarray:
    """A shell rebuilt from the table, which its collision and its hardpoints are laid out on: the starboard one of a pair, else
    the whole shell."""
    entry = next(e for e in rcs.entries() if e["id"] == entry_id)
    tris = rcs.triangles(entry, SIDES.get(entry["name"], DEFAULT_SIDES), LEAN_M) + np.asarray(SEATED.get(entry["id"], (0.0, 0.0, 0.0)))
    return tris if entry["side"] == "r" else rcs.both_sides(entry, tris)


def measured_triangles(entry: dict) -> np.ndarray:
    """A shell as the table measures it (:func:`_measured`)."""
    return _measured(entry["id"]).copy()


def shell_triangles(entry: dict) -> np.ndarray:
    """A shell as drawn: the starboard one of a pair, else the whole shell."""
    return _built()[entry["id"]].copy()


def drawn_triangles() -> int:
    """The faces the hull draws from the model, both sides and the bolt heads counted."""
    return sum(_counted(e, shell_triangles(e)) for e in rcs.entries()) + sum(len(t) for t in source.bolts().values())


def section_of(entry: dict) -> str:
    return "bridge" if entry["name"] == BRIDGE else SECTION_OF[entry["region"]]


def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-12)


def roles_of(entry: dict, tris: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell."""
    name = entry["name"]
    plain = PAINT.get(name, "") if name else UNNAMED_PAINT[entry["region"]]
    if plain:
        return np.full(len(tris), plain, dtype=object)
    n, c = _normals(tris), tris.mean(axis=1)
    radius = hypot(c[:, 0], c[:, 1])
    outward = (n[:, 0] * c[:, 0] + n[:, 1] * c[:, 1]) / np.maximum(radius, 1e-9)  # how far a face looks away from the ship's axis
    if name == "drum":  # plated outside and on its bow face, its window pockets and the hall inside dark
        role = np.where((outward > 0.5) | (n[:, 2] < -0.7), "hull", "hull_dark").astype(object)
        role[(outward > 0.5) & (radius < POCKET_R)] = "hazard_dark"
        role[_bore_faces(tris)] = "interior"
        return role
    if name == "pad":  # the face a fighter rests on, the one that looks away from the ship, in its own paint
        centre = tris.reshape(-1, 3).mean(axis=0)
        out = centre[:2] / np.linalg.norm(centre[:2])
        return np.where(n[:, :2] @ out > 0.7, "stripe", "hull_dark").astype(object)
    if name == "engine":  # the bell, its inside glowing
        return np.where(outward < -0.3, "nozzle_throat", "nozzle").astype(object)
    if name == "box":
        flank = float(tris[..., 0].max())
        role = np.where(np.abs(n[:, 1]) > 0.3, "hull_panel", "hull").astype(object)  # grey decks above and below, green flanks and ends
        role[n[:, 0] < -0.7] = "hull_dark"  # the flank that faces the centre section
        floor = (n[:, 0] > 0.7) & (c[:, 0] < flank - SLAT_FLOOR_IN_M)
        role[floor] = "hazard"  # a slat's lit floor
        if floor.any():  # and its walls: the faces between the floor and the flank that stand over the floors' field
            lo, hi = tris[floor].reshape(-1, 3).min(axis=0) - 0.05, tris[floor].reshape(-1, 3).max(axis=0) + 0.05
            walls = (np.abs(n[:, 0]) < 0.7) & (tris[..., 0].min(axis=1) >= lo[0]) & np.all((c[:, 1:] > lo[1:]) & (c[:, 1:] < hi[1:]), axis=1)
            role[walls] = "hull_dark"
        return role
    raise KeyError(f"no paint for the shell {name!r}")


def _mesh(tris: np.ndarray, role: np.ndarray, s: Style) -> Mesh:
    """A triangle soup as a mesh in its faces' paints: corners shared between faces are one vertex (so neighbours unwrap into
    one chart), split again across hard corners so a box shades flat and a curve smooth."""
    names = sorted(set(role))
    index = {r: k for k, r in enumerate(names)}
    vertices, faces = np.unique(np.round(tris.reshape(-1, 3), 4), axis=0, return_inverse=True)
    faces = faces.reshape(-1, 3)
    corners = vertices[faces]
    keep = np.linalg.norm(np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0]), axis=1) > 1e-7  # no face without area
    mesh = Mesh(vertices, faces[keep], np.array([index[r] for r in role])[keep], tuple(s.material(r) for r in names))
    # A curve that bends two ways at once (a bell's lip, a ring's chamfer) can still shade round a corner after the first split:
    # split it at a smaller angle until none does.
    for angle in SPLIT_DEG:
        if not bleed.smoothed_corners(mesh).any():
            break
        mesh = bleed.split_hard_corners(mesh, angle)
    return mesh


def _ring_shapes(name: str, tris: np.ndarray) -> list[col.Shape]:
    """A shell round the ship's axis as convex sectors between its inner and outer radius."""
    p = tris.reshape(-1, 3)
    r = hypot(p[:, 0], p[:, 1])
    return col.ring_sectors(name, (0.0, 0.0, 0.0), (0.0, 0.0, 1.0), float(r.min()), float(r.max()), float(p[:, 2].min()), float(p[:, 2].max()), RING_ARCS)


def _arc_sectors(name: str, r_inner: float, r_outer: float, z0: float, z1: float, a0: float, a1: float, count: int) -> list[col.Shape]:
    """Part of a ring round the ship's axis as convex sectors, from one angle to another (radians from +x towards +y); each
    sector as ``col.ring_sectors`` makes it: its outer flats touch the outer radius, its inner face is the inner radius' chord."""
    step = (a1 - a0) / count
    reach = r_outer / math.cos(0.25 * step)
    out = []
    for k in range(count):
        a = a0 + k * step
        rim = [(r_inner, a), (r_inner, a + step), (reach, a), (reach, a + 0.5 * step), (reach, a + step)]
        out.append(col.hull(f"{name}_{k:02d}", np.array([(r * math.cos(b), r * math.sin(b), z) for z in (z0, z1) for r, b in rim])))
    return out


def _radii(outline: list | dict) -> np.ndarray:
    """How far a section's corners stand from the ship's axis, at its slab's start and end."""
    if isinstance(outline, dict):
        return np.asarray(outline["round"][2:], dtype=float)
    corners = np.asarray(outline, dtype=float)
    return np.concatenate([hypot(corners[:, 0], corners[:, 1]), hypot(corners[:, 2], corners[:, 3])])


def _drum_shapes(entry: dict, name: str) -> list[col.Shape]:
    """The drum's collision, from its sections: the open rim and the body's wall as arcs above and below the channels down its
    sides, which stay open, the wall's arcs clear of the hall's corners; a box closing the hall above, below and at each side
    (between the hall and the channel's floor) and a wedge behind each of its slanted corners, so the hall stays open to a craft."""
    slabs = entry["slabs"]
    (rim_z0, rim_z1), (z0, z1) = slabs[0][:2], (slabs[1][0], slabs[-1][1])
    rim, wall = _radii(slabs[0][2][0]), _radii(max(slabs[1][2], key=lambda outline: float(_radii(outline).max())))
    channel = float(np.abs(np.asarray(slabs[0][2][0], dtype=float)[:, 1]).min())  # the channels' half width: the rim's halves end on it
    corners = bore_corners()
    half_w, half_h = hall_half()
    corner = float(hypot(corners[:, 0], corners[:, 1]).max())
    out = []
    for tag, turn in (("top", 0.0), ("keel", math.pi)):
        gap_rim, gap = math.asin(channel / float(rim.max())), math.asin(channel / float(wall.max()))
        out += _arc_sectors(f"{name}_rim_{tag}", float(rim.min()), float(rim.max()), rim_z0, rim_z1, turn + gap_rim, turn + math.pi - gap_rim, RING_ARCS // 2)
        out += _arc_sectors(f"{name}_wall_{tag}", corner, float(wall.max()), z0, z1, turn + gap, turn + math.pi - gap, RING_ARCS // 2)
    mid_z, floor = 0.5 * (z0 + z1), math.sqrt(float(wall.min()) ** 2 - channel**2)  # a channel's floor ends on the wall's corners nearest the axis
    roof = 0.5 * (math.sqrt(float(wall.max()) ** 2 - half_w**2) + half_h)
    side_h = float(np.abs(corners[np.abs(corners[:, 0]) > half_w - 1e-3, 1]).max())  # the hall's upright walls reach this high
    out.append(col.box(f"{name}_roof", (0.0, roof, mid_z), (2.0 * half_w, 2.0 * (roof - half_h), z1 - z0)))
    keel, deck = -(2.0 * roof - half_h), deck_y()  # the deck's box reaches up to the landing deck
    out.append(col.box(DECK_SHAPE, (0.0, 0.5 * (keel + deck), mid_z), (2.0 * half_w, deck - keel, z1 - z0)))
    for tag, sign in (("starboard", 1.0), ("port", -1.0)):
        out.append(col.box(f"{name}_side_{tag}", (sign * 0.5 * (half_w + floor), 0.0, mid_z), (floor - half_w, 2.0 * side_h, z1 - z0)))
    top_w = float(np.abs(corners[np.abs(corners[:, 1]) > half_h - 1e-3, 0]).max())  # the hall's roof and deck reach this far out
    for k, (sx, sy) in enumerate(((1.0, 1.0), (1.0, -1.0), (-1.0, -1.0), (-1.0, 1.0))):  # the hall's four slanted corners, behind their faces
        wedge = [(sx * top_w, sy * half_h), (sx * half_w, sy * half_h), (sx * half_w, sy * side_h)]
        out.append(col.hull(f"{name}_corner_{k}", np.array([(x, y, z) for z in (z0, z1) for x, y in wedge])))
    return out


def _box_shapes(entry: dict, name: str, tris: np.ndarray) -> list[col.Shape]:
    """A box hull's collision. Its nose is narrower than the hull behind it, so a hull over both would bridge the shoulder: the
    two are apart. Its outer flank holds the lit slats, recesses as deep as the flank's own slab: that slab is the blocks ahead
    of and behind the slats and the ribs between and outside them, so the slats stay open."""
    p = tris.reshape(-1, 3)
    shoulder = float(np.unique(np.round(p[:, 2], 2))[1])
    floor = float(entry["slabs"][1][0])  # the flank's slab starts at the slats' floors
    body, flank = p[p[:, 0] <= floor + 0.02], p[p[:, 0] >= floor - 0.02]
    slats = sorted((np.asarray(o, dtype=float)[:, :2] for o in entry["slabs"][1][2] if len(o) == 4), key=lambda q: float(q[:, 1].min()))
    z0, z1 = float(slats[0][:, 0].min()), float(slats[0][:, 0].max())
    out = [col.hull(f"{name}_nose", body[body[:, 2] <= shoulder + 0.02]), col.hull(name, body[body[:, 2] >= shoulder - 0.02]),
           col.hull(f"{name}_flank_nose", flank[flank[:, 2] <= shoulder + 0.02]),
           col.hull(f"{name}_flank_fore", flank[(flank[:, 2] >= shoulder - 0.02) & (flank[:, 2] <= z0 + 0.02)]),
           col.hull(f"{name}_flank_aft", flank[flank[:, 2] >= z1 - 0.02]),
           col.hull(f"{name}_rib_keel", flank[flank[:, 1] <= float(slats[0][:, 1].min()) + 0.02]),
           col.hull(f"{name}_rib_top", flank[flank[:, 1] >= float(slats[-1][:, 1].max()) - 0.02])]
    for k, (low, high) in enumerate(zip(slats[:-1], slats[1:], strict=True)):
        y0, y1 = float(low[:, 1].max()), float(high[:, 1].min())
        out.append(col.box(f"{name}_rib_{k}", (0.5 * (floor + float(p[:, 0].max())), 0.5 * (y0 + y1), 0.5 * (z0 + z1)), (float(p[:, 0].max()) - floor, y1 - y0, z1 - z0)))
    return out


def _engine_shapes(entry: dict, name: str, tris: np.ndarray) -> list[col.Shape]:
    """The engine bell's collision: its stem solid, its flare and mouth a ring, so nothing closes the open mouth."""
    stem = float(_radii(entry["slabs"][0][2][-1]).max())
    neck = next(float(t1) for _, t1, outlines in entry["slabs"] if float(max(_radii(o).max() for o in outlines)) > ENGINE_FLARE * stem)
    p = tris.reshape(-1, 3)
    mouth = float(hypot(p[:, 0], p[:, 1]).max())
    return [col.hull(f"{name}_stem", p[p[:, 2] <= neck + 1e-3]),
            *col.ring_sectors(f"{name}_bell", (0.0, 0.0, 0.0), (0.0, 0.0, 1.0), ENGINE_BORE * mouth, mouth, neck, float(p[:, 2].max()), ENGINE_ARCS)]


def _frame_shapes(entry: dict, name: str) -> list[col.Shape]:
    """The mouth frame's collision: a bar above and below the mouth, an upright each side and the four slanted corners between,
    so the mouth stays open to a craft and the frame's lip stops one that strays."""
    z0, (_, z1, outlines) = entry["slabs"][0][0], entry["slabs"][-1]  # its last slab is the plain frame, behind the pockets
    rings = sorted((np.asarray(o, dtype=float)[:, :2] for o in outlines), key=lambda o: -float(np.abs(o).max()))
    outer, inner = ([c for c in sorted(ring.tolist(), key=lambda c: math.atan2(c[1], c[0])) if c[0] > 1e-3] for ring in (rings[0], rings[1]))
    assert len(outer) == len(inner) == 4, "the frame's starboard half: four corners outside, four inside"
    flip = np.array([-1.0, 1.0])
    quads = {"keel": [np.array(outer[0]) * flip, outer[0], inner[0], np.array(inner[0]) * flip],
             "top": [np.array(outer[3]) * flip, outer[3], inner[3], np.array(inner[3]) * flip]}
    for k, tag in enumerate(("low", "side", "high")):
        quad = np.array([outer[k], outer[k + 1], inner[k + 1], inner[k]])
        quads[f"{tag}_r"], quads[f"{tag}_l"] = quad, quad * flip
    return [col.hull(f"{name}_{tag}", np.array([(x, y, z) for z in (float(z0), float(z1)) for x, y in quad])) for tag, quad in quads.items()]


def _shapes(entry: dict, name: str, tris: np.ndarray) -> list[col.Shape]:
    """A covered shell's collision: sectors for the hollow round ones, the box hulls in their blocks, else its convex hull."""
    if entry["name"] == "drum":
        return _drum_shapes(entry, name)
    if entry["name"] == "mouth_frame":
        return _frame_shapes(entry, name)
    if entry["name"] in ("ring_mid", "ring_outer"):
        return _ring_shapes(name, tris)
    if entry["name"] == "engine":
        return _engine_shapes(entry, name, tris)
    if entry["name"] == "box":
        return _box_shapes(entry, name, tris)
    return [col.hull(name, tris.reshape(-1, 3))]


# --- the docking bay, the bridge's gallery and the cradles ------------------------------------------------------------------------
def _shell(name: str) -> dict:
    return next(e for e in rcs.entries() if e["name"] == name)


def bore_corners() -> np.ndarray:
    """The corners (x, y) of the eight-sided bore through the drum's body: the hole in its section."""
    hole = min(_shell("drum")["slabs"][1][2], key=lambda outline: float(np.abs(np.asarray(outline, dtype=float)[:, :2]).max()))
    return np.asarray(hole, dtype=float)[:, :2]


def hall_half() -> tuple[float, float]:
    """The bore's half width and half height."""
    corners = bore_corners()
    return float(np.abs(corners[:, 0]).max()), float(np.abs(corners[:, 1]).max())


def hall_z() -> tuple[float, float]:
    """The hall from the mouth's frame to the back wall's face."""
    return float(rcs.box_of(_shell("mouth_frame"))[1][2]), float(rcs.box_of(_shell("back_wall"))[0][2])


def deck_y() -> float:
    """The landing deck's height: over the mouth frame's lower lip."""
    clear = np.asarray(_shell("mouth_frame")["slabs"][-1][2][0], dtype=float)  # the frame's inner outline
    return float(clear[:, 1].min()) + DECK_OVER_SILL_M


def _bore_half_at(y: float) -> float:
    """The bore's half width at the height ``y`` (its slanted corners narrow it near the roof and the bottom)."""
    c = bore_corners()
    full_w, full_h = hall_half()
    flat_w = float(np.abs(c[np.abs(c[:, 1]) > full_h - 1e-3, 0]).max())  # the roof and the bottom reach this far out
    wall_h = float(np.abs(c[np.abs(c[:, 0]) > full_w - 1e-3, 1]).max())  # the upright walls this high
    return full_w if abs(y) <= wall_h else flat_w + (full_h - abs(y)) / (full_h - wall_h) * (full_w - flat_w)


def _above(tris: np.ndarray, y: float) -> np.ndarray:
    """The parts of the triangles above the height ``y``."""
    out = []
    for tri in tris:
        poly = []
        for a, b in zip(tri, np.roll(tri, -1, axis=0), strict=True):
            da, db = a[1] - y, b[1] - y
            if da >= 0.0:
                poly.append(a)
            if (da > 0.0 > db) or (da < 0.0 < db):
                poly.append(a + (b - a) * (da / (da - db)))
        out += [np.array([poly[0], poly[k], poly[k + 1]]) for k in range(1, len(poly) - 1)]
    return np.array(out).reshape(-1, 3, 3)


def _bore_faces(tris: np.ndarray) -> np.ndarray:
    """Which of the drum's faces are the bore's walls: they look at the ship's axis from inside the window pockets' radius, aft
    of the open rim."""
    n, c = _normals(tris), tris.mean(axis=1)
    radius = hypot(c[:, 0], c[:, 1])
    outward = (n[:, 0] * c[:, 0] + n[:, 1] * c[:, 1]) / np.maximum(radius, 1e-9)
    return (outward < -0.5) & (radius < POCKET_R) & (c[:, 2] > float(tris[..., 2].min()) + RIM_M)


def bay_deck(s: Style, shape: col.Shape) -> cp.Module:
    """The landing deck: a floor across the bore from behind the mouth's frame to the back wall, with the step up to it.
    ``shape`` is the drum's box under it, which ends on it."""
    y, (z0, z1), bottom = deck_y(), hall_z(), -hall_half()[1]
    half, low = _bore_half_at(y), _bore_half_at(bottom)
    z0 += DECK_STEP_IN_M
    paint = s.material("interior")
    top = flat([(-half, y, z0), (half, y, z0), (half, y, z1), (-half, y, z1)], paint, (0.0, y - 1.0, 0.5 * (z0 + z1)))
    step = flat([(-low, bottom, z0), (low, bottom, z0), (half, y, z0), (-half, y, z0)], paint, (0.0, 0.5 * (y + bottom), z0 + 1.0))
    mesh = Mesh.concatenate([top, step])
    part = Part("bay_deck", mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return cp.Module(part, (shape,), (), None, cp.LONE, 1.0, "drum", cp.SKIN_FITTING)


def bay_point() -> cp.Hardpoint:
    """The docking bay as the framework's bay: the hall's box from the landing deck to the bore's roof (which keeps its faces
    out of the sun's light) and one berth at its middle, which takes any one of ``BAY_CRAFT`` at a time, nose out. No craft of
    the carrier's own lives here."""
    half_w, half_h = hall_half()
    z0, z1 = hall_z()
    w, h, depth = 2.0 * half_w, half_h - deck_y(), z1 - z0
    mid_y = 0.5 * (half_h + deck_y())
    frame = _shell("mouth_frame")
    clear = np.asarray(frame["slabs"][-1][2][0], dtype=float)  # the frame's inner outline, on its starboard half
    params = {bays.EXIT: (0.0, mid_y - h / 6.0, z0), "mouth_m": [round(w, 3), round(h, 3)], "depth_m": round(depth, 3), "craft": BAY_CRAFT[0], "capacity": 1,
              "berths": 1, "berth_craft": list(BAY_CRAFT), "aperture_m": [round(2.0 * float(clear[:, 0].max()), 3), round(float(clear[:, 1].max()) - deck_y(), 3)],
              "visitors": True, "visitors_only": True}
    return cp.Hardpoint(BAY_NAME, cp.BAY, (0.0, mid_y - h / 6.0, 0.5 * (z0 + z1)), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), params)


def bay_door_point(s: Style) -> cp.Hardpoint:
    """The bay's door: a shutter from the landing deck to the bore's roof, as wide as the bore (its corners stand inside the
    drum's wall, behind the bore's slanted corners), in the hull's plating colour (sRGB, as the game's materials take it)."""
    half_w, half_h = hall_half()
    h = half_h - deck_y()
    paint = [round(float(c), 4) for c in color.linear_to_srgb(np.asarray(s.material("hull_panel").albedo, dtype=float))]
    return cp.Hardpoint(f"{BAY_NAME}_door", cp.DOOR, (0.0, 0.5 * (half_h + deck_y()), hall_z()[0] + DOOR_BEHIND_FRAME_M), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0),
                        {"size_m": [round(2.0 * half_w, 3), round(h, 3), bays.DOOR_THICK_M], "slats": round(h / bays.SLAT_M), "roll_s": DOOR_ROLL_S,
                         "colour": paint})


def bay_light_point() -> cp.Hardpoint:
    """The hall's lamp, at the hall's middle so its walls are lit evenly."""
    half_w, half_h = hall_half()
    z0, z1 = hall_z()
    return cp.Hardpoint(f"{BAY_NAME}_light", cp.LIGHT, (0.0, 0.5 * (half_h + deck_y()), 0.5 * (z0 + z1)), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0),
                        {"role": bays.BAY_LIGHT_ROLE, "colour": list(HALL_LIGHT), "range_m": round(2.0 * (2.0 * half_w + 2.0 * half_h), 2),
                         "energy": HALL_LIGHT_ENERGY, "attenuation": HALL_LIGHT_ATTENUATION, "specular": 0.0, "steady": True})


def hall_outline() -> np.ndarray:
    """The hall's cross-section above the landing deck, counter-clockwise seen from the bow, from the deck's port edge: the deck,
    the starboard wall, the roof with its slanted corners, the port wall."""
    half_w, half_h = hall_half()
    deck, edge = deck_y(), _bore_half_at(deck_y())
    upper = [p for p in bore_corners() if p[1] > deck]
    upper.sort(key=lambda p: (math.atan2(p[1], p[0]) + 0.5 * math.pi) % math.tau)  # from the starboard wall's foot over the roof to the port wall's
    return np.array([(-edge, deck), (edge, deck), *[(float(x), float(y)) for x, y in upper]])


def bay_glow_point() -> cp.Hardpoint:
    """The hall's corner glow: its outline and the four corners the glow lies in (the deck's two edges and the middle of each
    slanted roof corner), relative to the hall's middle, where the point stands; the game lays the patches on the walls."""
    half_w, half_h = hall_half()
    z0, z1 = hall_z()
    mid_y = 0.5 * (half_h + deck_y())
    outline = hall_outline() - np.array([0.0, mid_y])
    edges = zip(outline, np.roll(outline, -1, axis=0), strict=True)
    slants = [0.5 * (a + b) for a, b in edges if abs(a[0] - b[0]) > 1e-6 and abs(a[1] - b[1]) > 1e-6 and a[1] + b[1] > 0.0]  # the roof's two
    corners = [outline[0], outline[1], *slants]
    grid = lambda points: [[round(float(x), 3), round(float(y), 3)] for x, y in points]  # noqa: E731
    return cp.Hardpoint(f"{BAY_NAME}_glow", cp.LIGHT, (0.0, mid_y, 0.5 * (z0 + z1)), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0),
                        {"role": GLOW_ROLE, "colour": list(GLOW_COLOUR), "radius_m": GLOW_RADIUS_M, "level": GLOW_LEVEL, "outline": grid(outline),
                         "corners": grid(corners), "half_depth_m": round(0.5 * (z1 - z0), 3)})


def gallery_view() -> tuple[float, float, float]:
    """Where the bridge looks out from: the middle of the gallery's windows, just ahead of their glass."""
    return (0.0, 0.5 * (GALLERY_Y[0] + GALLERY_Y[1]), hall_z()[1] - 1.0)


def gallery(s: Style) -> cp.Module:
    """The bridge's gallery: a row of lit windows across the back wall, in one frame that stands a little proud of it and is
    seated on it (the panes and the frame's bars share its front, side by side)."""
    back = hall_z()[1]
    z = back - GALLERY_PROUD_M
    pitch = 2.0 * GALLERY_HALF_M / GALLERY_WINDOWS
    glass, frame = s.material("hazard"), s.material("hull_dark")
    (y0, y1), post = GALLERY_Y, 0.5 * GALLERY_POST_M
    x0, x1 = -GALLERY_HALF_M - post, GALLERY_HALF_M + post
    away = (0.0, 0.5 * (y0 + y1), back)

    def front(xa: float, xb: float, ya: float, yb: float, material: Material) -> Mesh:
        return flat([(xa, ya, z), (xb, ya, z), (xb, yb, z), (xa, yb, z)], material, away)

    faces = [front(x0, x1, y0 - post, y0, frame), front(x0, x1, y1, y1 + post, frame)]
    edges = [-GALLERY_HALF_M + k * pitch for k in range(GALLERY_WINDOWS + 1)]
    for k, left in enumerate(edges[:-1]):
        faces.append(front(left + post, left + pitch - post, y0, y1, glass))
        faces.append(front(x0 if k == 0 else left - post, left + post, y0, y1, frame))
    faces.append(front(edges[-1] - post, x1, y0, y1, frame))
    rim = [(x0, y0 - post), (x1, y0 - post), (x1, y1 + post), (x0, y1 + post)]
    for (xa, ya), (xb, yb) in zip(rim, rim[1:] + rim[:1], strict=True):
        faces.append(flat([(xa, ya, z), (xb, yb, z), (xb, yb, back), (xa, ya, back)], frame, away))
    return _greeble("bridge_gallery", Mesh.concatenate(faces), "bridge", cp.LONE)


def cradle_point(entry: dict, tris: np.ndarray) -> cp.Hardpoint:
    """Where a fighter docks on a cradle's pad: the middle of the face that looks away from the ship, its nose to the bow and its
    back away from the hull. Named by its ring and its clock angle (degrees from up, towards starboard)."""
    lo, hi = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
    centre = 0.5 * (lo + hi)
    out = np.array([centre[0], centre[1], 0.0]) / float(hypot(centre[0], centre[1]))
    face = float((tris.reshape(-1, 3) @ out).max())
    ring = _ring_tag(entry["region"])
    clock = round(math.degrees(math.atan2(out[0], out[1])))
    name = f"{ring}_{abs(clock):03d}" + ("_r" if entry["side"] == "r" else "")
    return cp.Hardpoint(name, cp.CRADLE, face * out + np.array([0.0, 0.0, centre[2]]), (0.0, 0.0, -1.0), out, {"ring": ring, "craft": CRADLE_CRAFT, "approach_m": CRADLE_APPROACH_M})


def _greeble(name: str, mesh: Mesh, section: str, side: str) -> cp.Module:
    part = Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return cp.Module(part, (), (), None, side, 1.0, section, cp.SKIN_FITTING, False)


def _ring_tag(region: str) -> str:
    return region.split("_", 1)[1] if region.startswith("cradles_") else ""


def modules(s: Style) -> list[cp.Module]:
    """Every shell in its place and section: the centre line's and the starboard one of each pair (its port twin follows)."""
    out: list[cp.Module] = []
    fittings: dict[tuple[str, str], list[tuple[np.ndarray, np.ndarray]]] = {}
    counts: dict[str, int] = {}
    total: dict[str, int] = {}
    for e in rcs.entries():
        if e["name"] in COVERED:
            key = "_".join(t for t in (e["name"], _ring_tag(e["region"])) if t)
            total[key] = total.get(key, 0) + 1
    for e in rcs.entries():
        starboard = e["side"] == "r"
        tris = shell_triangles(e)
        role = roles_of(e, tris)
        section = section_of(e)
        if e["name"] not in COVERED:
            fittings.setdefault((section, "r" if starboard else "a"), []).append((tris, role))
            continue
        key = "_".join(t for t in (e["name"], _ring_tag(e["region"])) if t)
        counts[key] = counts.get(key, 0) + 1
        name = (key if total[key] == 1 else f"{key}_{counts[key]}") + ("_r" if starboard else "")
        skin = cp.SKIN_HULL if e["name"] in ("drum", "ring_mid", "ring_outer", "box", "slab", "tank", "housing") else cp.SKIN_FITTING
        laid = measured_triangles(e)  # the collision and the pads' points stand on the measured shell
        points = [bay_point(), bay_door_point(s), bay_light_point(), bay_glow_point()] if e["name"] == "drum" else [cradle_point(e, laid)] if e["name"] == "pad" else []
        m = cp.module(name, _mesh(tris, role, s), _shapes(e, name, laid), points, skin=skin)
        out.append(m.in_section(section).on_side(cp.RIGHT if starboard else cp.LONE))
    for (section, side), parts in fittings.items():
        tris, role = np.concatenate([t for t, _ in parts]), np.concatenate([r for _, r in parts])
        base = section[:-2] if section.endswith("_r") else section
        name = f"{base}_fittings" + ("_r" if side == "r" else "")
        out.append(_greeble(name, _mesh(tris, role, s), section, cp.RIGHT if side == "r" else cp.LONE))
    # The landing deck takes the drum's deck box as its own: the box ends on the deck, not on the bore's bottom.
    bolts: dict[str, list[np.ndarray]] = {}
    for region, tris in source.bolts().items():  # the bolt heads on the cradles' joint blocks, one greeble a section
        bolts.setdefault(SECTION_OF[region], []).append(tris)
    for section, parts in bolts.items():
        tris = np.concatenate(parts)
        out.append(_greeble(f"{section}_bolts", _mesh(tris, np.full(len(tris), "hull_dark", dtype=object), s), section, cp.LONE))
    k = next(k for k, m in enumerate(out) if m.name == "drum")
    under = next(shape for shape in out[k].shapes if shape.name == DECK_SHAPE)
    out[k] = dataclasses.replace(out[k], shapes=tuple(shape for shape in out[k].shapes if shape is not under))
    return [*out, bay_deck(s, under), gallery(s)]


__all__ = ["BAY_CRAFT", "BAY_NAME", "BRIDGE", "COVERED", "CRADLE_APPROACH_M", "CRADLE_CRAFT", "DECK_OVER_SILL_M", "DRAWN_TRIANGLES", "LEAN_M", "LENGTH_M", "PAINT",
           "SECTION_OF", "SIDES", "UNTHINNED", "bay_deck", "bay_door_point", "bay_glow_point", "bay_light_point", "bay_point", "bore_corners", "cradle_point", "deck_y", "drawn_triangles", "gallery", "gallery_view", "hall_half", "hall_z", "measured_triangles", "modules", "roles_of", "section_of", "shell_triangles"]
