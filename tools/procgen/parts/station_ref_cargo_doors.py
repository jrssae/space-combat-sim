"""The reference Babylon 5's cargo bay doors: two toothed leaves across the bay's room, the docking bay's inner doors
(``station_ref_docking``) at the cargo bay's size.

The model's cargo bay is a throat from its mouth (z 1043) to z 1131, then a wider room to the back wall (z 1420.5): x within
145.4 m of the axis, y 767.2 to 887.9, its corners chamfered by the floor and the roof (``station_ref_collision`` measures the
bay; these are the room's own faces). The doors stand across the room at ``DOORS_Z``: the throat and 119 m of the room ahead of
them read as the bay from the mouth, and the 170.5 m behind them hold the longest cargo block (a Saturn transport's 94.8 m pod
block) with its two cargo pods, lit red as the docking tunnel is behind its doors.

Leaves sliding up and down would stand past the roof's skin when open (it lies only 90 to 106 m over the axis there), so the
leaves meet on a vertical seam and slide sideways into the room's side walls, which are solid out to x 337 m: each leaf runs
10 m into the floor and the roof and 8 m into its wall, and slides ``OPEN_M`` until its teeth are inside the wall. The back
wall's panelling is two flat maps mirrored about x = 0, so each leaf wears its own half's (``wall_tiles``).

Frames: the station frame (x starboard, y up, z aft from the bow tip), and the leaves' own frame (x along the seam, downward;
y out from the seam, to starboard; z aft), which ``station_ref_docking``'s leaf builder uses.
"""

from __future__ import annotations

import numpy as np

from ..core.near_props import PropGroup, PropKind
from . import station_ref_docking as dock

DOORS_Z = 1250.0  # the doors' plane across the room
ROOM_Z = (1131.0, 1420.5)  # the room behind the throat: its front and the back wall
ROOM_HALF_X = 145.4  # the room's side walls
ROOM_Y = (767.2, 887.9)  # its floor and roof
SEAM_Y = 0.5 * (ROOM_Y[0] + ROOM_Y[1])  # the seam's middle, half way up the room
INTO_WALLS_M = 10.0  # how far each leaf runs into the floor and the roof
INTO_SIDE_M = 8.0  # and into its side wall, shut
OPEN_M = ROOM_HALF_X + 0.5 * dock.TOOTH_DEPTH + 1.0  # how far each leaf slides: its teeth end inside the side wall
SIDE_HULL_X = 337.0  # the side hull's outer skin beside the room: open leaves stay inside it
LEAF_RANGE_M = 60_000.0  # the leaves are the doors: drawn as far as the hull
# The plates' rows out from the seam, past the lip, to the side wall (about square plates, as on the docking bay's leaves).
PANEL_ROWS = tuple(float(v) for v in np.linspace(11.5, ROOM_HALF_X + 6.0, 13))
SPEC = dock.LeafSpec(
    half_x=0.5 * (ROOM_Y[1] - ROOM_Y[0]) + INTO_WALLS_M, far=ROOM_HALF_X + INTO_SIDE_M, half_z=dock.LEAF_HALF_Z,
    tooth_period=dock.TOOTH_PERIOD, tooth_depth=dock.TOOTH_DEPTH, tooth_flat=dock.TOOTH_FLAT, groove=dock.GROOVE_M,
    lip_w=dock.LIP_W, lip_rise=dock.LIP_RISE, panel_cols=12, panel_rows=PANEL_ROWS, panel_gap=dock.PANEL_GAP,
    panel_rises=dock.PANEL_RISES)
BACK_WALL_Z = ROOM_Z[1]
# A bulkhead of the model under the room, 24 m before the back wall: its top edge stands 6.9 m above the room's floor, a dark
# strip across the room's back. The build lowers that edge to just under the floor (``sunk``).
BULKHEAD_Z = (1396.2, 1397.2)  # the bulkhead's plane, z
BULKHEAD_TOP_Y = 774.1  # its top edge
BULKHEAD_HALF_X = 300.0  # its top corners, inside the side walls (the band past them runs out to the hull's skin)
UNDER_FLOOR_M = 0.5  # where its top edge goes: this far under the floor


def sunk(points: np.ndarray) -> np.ndarray:
    """``points`` (station frame, any shape ending in 3) with the bulkhead's top corners lowered under the room's floor. Every
    copy of a corner moves, so the faces beside it (inside the side walls) stretch to meet it and no gap opens."""
    out = np.array(points, dtype=float, copy=True)
    flat = out.reshape(-1, 3)
    edge = ((np.abs(flat[:, 1] - BULKHEAD_TOP_Y) < 0.2) & (flat[:, 2] > BULKHEAD_Z[0]) & (flat[:, 2] < BULKHEAD_Z[1])
            & (np.abs(flat[:, 0]) < BULKHEAD_HALF_X))
    flat[edge, 1] = ROOM_Y[0] - UNDER_FLOOR_M
    return out


def kind(starboard: bool) -> str:
    """The leaves' prop names, which the game's ``StationCargoDoors`` finds."""
    return f"cargo_door_leaf_{'starboard' if starboard else 'port'}"


def turn() -> np.ndarray:
    """The leaves' frame in the station's: its x down the seam, its y to starboard, its z aft."""
    return np.column_stack([[0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 1.0]])


def placed(shift: np.ndarray) -> np.ndarray:
    """The leaves' own frame in the frame of their section (the station frame moved by ``shift``): on the doors' plane, the seam
    half way up the room (3 x 4)."""
    return np.column_stack([turn(), np.array([0.0, SEAM_Y, DOORS_Z]) - shift])


def to_leaves(points: np.ndarray) -> np.ndarray:
    """Station-frame points (n x 3) in the leaves' frame: along the seam and out from it (n x 2)."""
    rel = np.asarray(points, dtype=float) - np.array([0.0, SEAM_Y, DOORS_Z])
    return rel @ turn()[:, :2]


def wall_tiles(positions: np.ndarray, atlas_uvs: np.ndarray) -> tuple[dock.WallTile, dock.WallTile]:
    """The back wall's panelling, starboard half and port half, in the leaves' frame: ``positions`` (n x 3 x 3, station frame) the
    frame's faces, ``atlas_uvs`` (n x 3 x 2) their place in the frame's atlas. The model maps each half flat."""
    c = positions.mean(axis=1)
    n = np.cross(positions[:, 1] - positions[:, 0], positions[:, 2] - positions[:, 0])
    length = np.maximum(np.linalg.norm(n, axis=1), 1e-9)
    wall = ((np.abs(c[:, 2] - BACK_WALL_Z) < 1.0) & (n[:, 2] / length < -0.99) & (np.abs(c[:, 0]) < ROOM_HALF_X + 1.0)
            & (c[:, 1] > ROOM_Y[0] - 1.0) & (c[:, 1] < ROOM_Y[1] + 1.0))
    tiles = []
    for side in (1.0, -1.0):
        pick = wall & (c[:, 0] * side > 0.0)
        if not pick.any():
            raise ValueError("no back wall in the cargo bay")
        tiles.append(dock.flat_tile(to_leaves(positions[pick].reshape(-1, 3)), atlas_uvs[pick].reshape(-1, 2)))
    return tiles[0], tiles[1]


def kinds(tiles: tuple[dock.WallTile, dock.WallTile], shift: np.ndarray) -> list[PropKind]:
    """The two leaves, built in their section's frame (``shift``), each wearing its half of the back wall. Inside the bay, out of the
    sun, drawn with the hull's material; they are the doors, drawn as far as the hull."""
    return [PropKind(kind(starboard), dock.leaf(starboard, tile, placed(shift), SPEC), LEAF_RANGE_M, interior=True,
                     hull_surface=True) for starboard, tile in ((True, tiles[0]), (False, tiles[1]))]


def groups(section: str) -> list[PropGroup]:
    """The two leaves, one instance each, shut: built in ``section``'s frame already, so placed with no turn and no move."""
    return [PropGroup(kind(starboard), section, (np.column_stack([np.eye(3), np.zeros(3)]),)) for starboard in (True, False)]


__all__ = ["BACK_WALL_Z", "BULKHEAD_TOP_Y", "BULKHEAD_Z", "DOORS_Z", "groups", "INTO_SIDE_M", "INTO_WALLS_M", "kind", "kinds",
           "LEAF_RANGE_M", "OPEN_M", "placed", "ROOM_HALF_X", "ROOM_Y", "ROOM_Z", "SEAM_Y", "SIDE_HULL_X", "SPEC", "sunk", "to_leaves",
           "turn", "UNDER_FLOOR_M", "wall_tiles"]
