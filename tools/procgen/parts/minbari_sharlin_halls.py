"""The Minbari Sharlin's one docking bay (docs/assets-capital/ships/minbari_sharlin.md, "The bay"): a hexagonal mouth, wider than tall, in
the flat bow plate between the four small prongs, and the hexagonal hall behind it. The model shows no bay; this one is drawn here.

The mouth leads into a throat as wide as itself; from there the hall widens to racks on both sides, where the ship's fifteen Nials wait in
sight, two over one another, with a free lane down the middle. Behind the racks lies a visitor's berth.

The hall stays inside its own box (:data:`BOX_M`) to the last face: the framework puts just those faces in the mesh the sun does not light
(``capital_bays.inside_halls``). The mouth's rim and its jamb lie before the box, in the sun.

Frame: the Sharlin's own (1 600 m; x to starboard, y up, z aft).
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.portable_math import hypot
from . import capital as cp

MID_Y = -202.0  # half way between the upper and the lower pair of prongs
HALF_H = 13.0
MOUTH = (22.0, 12.5)  # half the mouth's width across its points, and half its flat top and floor
HALL = (25.95, 19.5)  # the same of the hall behind the throat
EXIT_Z, FLARE_Z, WIDE_Z, BACK_Z = 318.0, 334.0, 350.0, 482.0  # where the box begins, the throat widens, is as wide as the hall, and ends
BOX_M = (52.0, 2.0 * HALF_H, BACK_Z - EXIT_Z)  # the box round the hall: its width, height and depth
RING_Z = EXIT_Z + 6.0  # where the ring of light behind the door begins
INSET_M = 0.02  # the hall lies this far inside its box

# The bow plate: how far aft its skin lies at a height. A second skin lies PLATE_THICK_M behind it.
PLATE_Z, PLATE_LEAN, PLATE_THICK_M = 254.5, -0.2878, 9.6
RIM_M, RIM_OUT_M, HOLE_M = 2.2, 1.6, 1.0  # the rim's width, how far it stands off the plate, how far under it the plate's hole reaches
BLOCK_Y = (-221.0, -183.6)  # the window block on the plate is left out between these heights; what is left of it ends clear of the rim
EDGE_M = 3.0  # a small piece of the block that ends this near under the cut belongs to a bar that is left out

# The racks: Nials hang beside the lane, their middles this far to each side, over and under the hall's middle, one row behind the other.
RACK_X, RACK_Y, ROWS_Z = 17.0, 5.2, (365.0, 384.0, 403.0, 422.0)
VISITOR_STERN_Z = 478.0
LANE_HALF_M = 13.0  # half the free way between the racks
LANE_X = 6.5  # the Nials' lanes lie this far to each side of the hall's middle, as high as the racks

# What a face is, by its paint.
RIM, JAMB, THROAT, WALL, DECK, FRAME, DOOR, LAMP = "mouth_rim", "hall_jamb", "hall_throat", "hall", "hall_deck", "hall_frame", "hall_door", "hall_lamp"


def plate_z(y: np.ndarray | float) -> np.ndarray | float:
    """How far aft the bow plate's skin lies at a height."""
    return PLATE_Z + PLATE_LEAN * y


def outline(shape: tuple[float, float], out_m: float = 0.0) -> np.ndarray:
    """A hexagon's corners (x, y) round the hall's middle, its sides moved out by ``out_m``; turning from starboard over the top."""
    wide, flat = shape
    way = np.array([HALF_H, wide - flat]) / hypot(HALF_H, wide - flat)  # square to the upper starboard side
    reach = way[0] * wide + out_m
    high = HALF_H + out_m
    x_flat, x_wide = (reach - way[1] * high) / way[0], reach / way[0]
    return np.array([(x_wide, 0.0), (x_flat, high), (-x_flat, high), (-x_wide, 0.0), (-x_flat, -high), (x_flat, -high)]) + (0.0, MID_Y)


class _Faces:
    """Faces as they are drawn, with what each is."""

    def __init__(self) -> None:
        self.faces: list[np.ndarray] = []
        self.kinds: list[str] = []

    def put(self, tris: Sequence | np.ndarray, kind: str) -> None:
        tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
        self.faces.append(tris)
        self.kinds.extend([kind] * len(tris))

    def quad(self, corners: Sequence[Sequence[float]], kind: str, towards: Sequence[float]) -> None:
        """A flat face through its corners in order, turned to look towards a point."""
        c = np.asarray(corners, dtype=float)
        tris = np.array([(c[0], c[k], c[k + 1]) for k in range(1, len(c) - 1)])
        n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]).sum(axis=0)
        self.put(tris if n @ (np.asarray(towards, dtype=float) - c.mean(axis=0)) > 0.0 else tris[:, ::-1], kind)

    def tube(self, a: np.ndarray, b: np.ndarray, kinds: Sequence[str], inward: bool) -> None:
        """The six sides between two rings of places."""
        for k in range(6):
            n = (k + 1) % 6
            side = np.array([a[k], a[n], b[n], b[k]])
            axis = np.array([0.0, MID_Y, side[:, 2].mean()])
            self.quad(side, kinds[k], axis if inward else 2.0 * side.mean(axis=0) - axis)

    def band(self, outer: np.ndarray, inner: np.ndarray, kind: str, way_z: float) -> None:
        """The flat ring between two rings of places, looking fore (``way_z`` below 0) or aft."""
        for k in range(6):
            n = (k + 1) % 6
            ring = np.array([outer[k], outer[n], inner[n], inner[k]])
            self.quad(ring, kind, ring.mean(axis=0) + (0.0, 0.0, way_z))

    def box(self, lo: Sequence[float], hi: Sequence[float], kind: str, leave: str = "") -> None:
        """A block seen from outside; ``leave`` names the sides that lie on a wall (``x``, ``Y`` ...; a capital is the high side)."""
        (x0, y0, z0), (x1, y1, z1) = lo, hi
        middle = 0.5 * (np.asarray(lo, dtype=float) + np.asarray(hi, dtype=float))
        sides = {"x": ((x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)), "X": ((x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)),
                 "y": ((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)), "Y": ((x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)),
                 "z": ((x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)), "Z": ((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))}  # fmt: skip
        for key, corners in sides.items():
            if key not in leave:
                self.quad(corners, kind, 2.0 * np.mean(corners, axis=0) - middle)

    def done(self) -> tuple[np.ndarray, list[str]]:
        return np.concatenate(self.faces), self.kinds


def _at(ring: np.ndarray, z: float | np.ndarray) -> np.ndarray:
    """A ring's corners at a place along the ship."""
    return np.column_stack([ring, np.broadcast_to(z, len(ring))])


def mouth() -> tuple[np.ndarray, list[str]]:
    """The rim round the hole in the plate, leaning as the plate does, and the jamb back to where the hall's box begins."""
    out = _Faces()
    lean = lambda off, ahead: _at(outline(MOUTH, off), plate_z(outline(MOUTH, off)[:, 1]) - ahead)  # noqa: E731
    foot, edge, inner, lip = lean(RIM_M, -0.6), lean(RIM_M - 0.7, RIM_OUT_M), lean(0.5, RIM_OUT_M), lean(0.0, RIM_OUT_M - 0.5)
    out.tube(foot, edge, [RIM] * 6, inward=False)
    out.band(edge, inner, RIM, -1.0)
    out.band(inner, lip, FRAME, -1.0)
    out.tube(lip, _ring_at(EXIT_Z), [JAMB] * 6, inward=True)  # to the hall's own first corners: a gap would show the door behind it
    return out.done()


def _ring_at(z: float, in_m: float = 0.0) -> np.ndarray:
    """The hall's cross-section at a place along it, drawn in by ``in_m``."""
    share = float(np.clip((z - FLARE_Z) / (WIDE_Z - FLARE_Z), 0.0, 1.0))
    shape = tuple(a + (b - a) * share for a, b in zip(MOUTH, HALL, strict=True))
    return _at(outline(shape, -in_m - INSET_M), z)


def _frame(out: _Faces, z: float, long_m: float, deep_m: float, kind: str = FRAME) -> None:
    """A hexagonal rib round the hall, open at the deck's middle so that nothing trips over it."""
    a, b = z - 0.5 * long_m, z + 0.5 * long_m
    fore, aft, fore_in, aft_in = _ring_at(a), _ring_at(b), _ring_at(a, deep_m), _ring_at(b, deep_m)
    for k in (0, 1, 2, 3, 5):  # all sides but the deck's, which is side 4
        n = (k + 1) % 6
        axis = (0.0, MID_Y, z)
        ring = [np.array([o[k], o[n], i[n], i[k]]) for o, i in ((fore, fore_in), (aft, aft_in))]
        out.quad(ring[0], kind, ring[0].mean(axis=0) - (0.0, 0.0, 1.0))
        out.quad(ring[1], kind, ring[1].mean(axis=0) + (0.0, 0.0, 1.0))
        out.quad([fore_in[k], fore_in[n], aft_in[n], aft_in[k]], kind, axis)


FRAMES_Z = (355.0, 374.5, 393.5, 412.5, 433.0, 456.0)
FLOOR_LAMPS_X, ROOF_LAMPS_X = 11.0, 8.0


def room() -> tuple[np.ndarray, list[str]]:
    """The hall from the mouth's box to its back wall, and what each of its faces is."""
    out = _Faces()
    walls = (WALL, WALL, WALL, WALL, DECK, WALL)
    throat = (THROAT, THROAT, THROAT, THROAT, DECK, THROAT)
    fore, flare, wide, back = (_ring_at(z) for z in (EXIT_Z, FLARE_Z, WIDE_Z, BACK_Z - INSET_M))
    out.tube(fore, flare, throat, inward=True)
    out.tube(flare, wide, throat, inward=True)
    out.tube(wide, back, walls, inward=True)
    # Ribs, and just behind the door a ring of light that slants to face ahead: the bay shows as a hexagon from afar. Its sill is low.
    for k in range(6):
        n = (k + 1) % 6
        deep = 0.35 if k == 4 else 0.9
        near, far = _ring_at(RING_Z, 0.05), _ring_at(RING_Z + 0.9, deep)
        out.quad([near[k], near[n], far[n], far[k]], LAMP, (0.0, MID_Y, EXIT_Z - 40.0))
        if k == 4:
            foot = _ring_at(RING_Z + 0.9)
            out.quad([far[k], far[n], foot[n], foot[k]], FRAME, (0.0, MID_Y, EXIT_Z + 40.0))
    _frame(out, RING_Z + 1.5, 1.2, 0.9)
    for z in FRAMES_Z:
        _frame(out, z, 1.3, 0.8)
    low, high = MID_Y - HALF_H + INSET_M, MID_Y + HALF_H - INSET_M
    # Lamps: a broken line down each side of the roof, dashes along the lane's edges on the deck.
    for a, b in zip(FRAMES_Z[:-1], FRAMES_Z[1:], strict=True):
        for side in (1.0, -1.0):
            x0, x1 = sorted((side * ROOF_LAMPS_X, side * (ROOF_LAMPS_X + 1.1)))
            out.box((x0, high - 0.25, a + 3.0), (x1, high, b - 3.0), LAMP, "YxXzZ")
    for z in np.arange(EXIT_Z + 10.0, ROWS_Z[-1] + 50.0, 9.5):
        for side in (1.0, -1.0):
            x0, x1 = sorted((side * FLOOR_LAMPS_X, side * (FLOOR_LAMPS_X + 0.5)))
            out.box((x0, low, float(z)), (x1, low + 0.12, float(z) + 3.0), LAMP, "yxXzZ")
    # The racks: under each Nial two arms out from the wall, and a post they stand on.
    for z in ROWS_Z:
        for side in (1.0, -1.0):
            for up in (1.0, -1.0):
                belly = MID_Y + up * RACK_Y - 3.75
                for off in (-3.4, 3.4):
                    x0, x1 = sorted((side * (RACK_X - 2.6), side * min(_wall_x(belly), _wall_x(belly - 0.55))))
                    out.box((x0, belly - 0.55, z + off - 0.45), (x1, belly, z + off + 0.45), FRAME, "X" if side > 0.0 else "x")
    # The back wall: a hexagonal door in a frame of its own, in six leaves with a bar on every seam.
    end = BACK_Z - INSET_M
    door = outline(HALL, -4.6)
    out.band(_at(outline(HALL, -INSET_M), end), _at(door, end - 0.0), WALL, -1.0)
    rim_out, rim_in = _at(door, end - 1.6), _at(outline(HALL, -5.6), end - 1.6)
    out.tube(_at(door, end), rim_out, [FRAME] * 6, inward=False)
    out.band(rim_out, rim_in, FRAME, -1.0)
    out.tube(rim_in, _at(outline(HALL, -5.6), end - 0.3), [FRAME] * 6, inward=True)
    leaf = _at(outline(HALL, -5.6), end - 0.3)
    hub = np.array([0.0, MID_Y, end - 0.3])
    for k in range(6):
        out.quad([leaf[k], leaf[(k + 1) % 6], hub], DOOR, hub - (0.0, 0.0, 1.0))
        way = leaf[k] - hub
        across = np.array([-way[1], way[0], 0.0]) / hypot(way[0], way[1]) * 0.35
        ahead = np.array([0.0, 0.0, -0.35])
        a, b = hub + 0.16 * way, leaf[k]
        out.quad([a - across + ahead, a + across + ahead, b + across + ahead, b - across + ahead], FRAME, hub - (0.0, 0.0, 9.0))
    small = hub + (leaf - hub) * 0.2 + np.array([0.0, 0.0, -0.45])
    out.quad(small, LAMP, hub - (0.0, 0.0, 9.0))
    return out.done()


def _wall_x(y: float) -> float:
    """Half the hall's width at a height, behind the throat."""
    wide, flat = HALL
    return wide - (wide - flat) * abs(y - MID_Y) / HALF_H - INSET_M


# --- the hull round it ----------------------------------------------------------------------------------------------------------------
def _outside(tris: np.ndarray, corners: np.ndarray) -> np.ndarray:
    """Faces with a convex hole, seen from ahead, cut through them: ``corners`` (x, y) go round it as :func:`outline`'s do."""
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    far, left, out = 1.0e4, tris, []
    for a, b in zip(corners, np.roll(corners, -1, axis=0), strict=True):
        way = np.array([b[1] - a[1], a[0] - b[0]]) / hypot(*(b - a))  # out of the hole, for corners that turn over the top to port
        turn = np.array([[way[0], way[1], 0.0], [-way[1], way[0], 0.0], [0.0, 0.0, 1.0]])
        at = float(way @ a)
        q = left @ turn.T
        out.append(clip_slab(q, 0, at, far) @ turn)
        left = clip_slab(q, 0, -far, at) @ turn
        if not len(left):
            break
    return np.concatenate([p for p in out if len(p)] or [tris[:0]])


def _sound(tris: np.ndarray) -> np.ndarray:
    """The faces that have any area left."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return tris[np.sqrt((n * n).sum(axis=1)) > 1e-3]


def opened(faces: np.ndarray) -> np.ndarray:
    """The hull's shell with the mouth cut in the bow plate, and a way through the plate's second skin for the hall behind it."""
    off = faces[..., 2] - plate_z(faces[..., 1])
    low, high = faces.min(axis=1), faces.max(axis=1)
    out = []
    left = np.ones(len(faces), dtype=bool)
    for corners, near, last in ((outline(MOUTH, HOLE_M), np.abs(off).max(axis=1) < 2.0, EXIT_Z + 6.0), (outline(HALL, 0.6), off.min(axis=1) > 2.0, BACK_Z + 1.0)):
        lo, hi = corners.min(axis=0), corners.max(axis=0)
        mine = near & (low[:, 2] < last) & (high[:, 2] > 280.0) & (low[:, :2] < hi).all(axis=1) & (high[:, :2] > lo).all(axis=1)
        out.append(_sound(_outside(faces[mine], corners)))
        left &= ~mine
    return np.concatenate([faces[left], *out])


def clear_of_mouth(outlines: np.ndarray, off_m: float) -> np.ndarray:
    """Which flat shapes, (n, k, 2) corners seen from ahead, lie wholly ``off_m`` or more outside the rim."""
    corners = outline(MOUTH, RIM_M + off_m)
    free = np.zeros(len(outlines), dtype=bool)
    for a, b in zip(corners, np.roll(corners, -1, axis=0), strict=True):
        way = np.array([b[1] - a[1], a[0] - b[0]])
        free |= ((outlines - a) @ way > 0.0).all(axis=1)
    return free


def before_plate(faces: np.ndarray, deep_m: float = 1.5) -> np.ndarray:
    """A prong's faces without its root behind the plate, which nobody sees and which would stand in the hall."""
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    flat = faces.copy()
    flat[..., 2] -= plate_z(faces[..., 1])
    flat = clip_slab(flat, 2, -1.0e4, deep_m)
    flat[..., 2] += plate_z(flat[..., 1])
    return _sound(flat)


# The model leaves slits in the skin of the two upper prongs, wider towards the plate: each one's middle, and from where to where round it, deg.
SLITS = (((26.2, -192.6), (297.0, 416.0)), ((-24.65, -192.6), (333.0, 416.0)))
SLIT_Z, SLIT_R = (-68.0, 1.5), (2.55, 4.5)  # how far before the plate they begin and end, and a lining's radius there, just inside the skin
SLIT_STEP_DEG = 8.0


def lining() -> np.ndarray:
    """What closes those slits: a strip of a cone just inside the skin of each upper prong."""
    out = _Faces()
    for (x, y), (a, b) in SLITS:
        turn = np.radians(np.linspace(a, b, int(np.ceil((b - a) / SLIT_STEP_DEG)) + 1))
        near, far = (np.column_stack([x + r * np.cos(turn), y + r * np.sin(turn), z + plate_z(y + r * np.sin(turn))]) for z, r in zip(SLIT_Z, SLIT_R, strict=True))
        for k in range(len(turn) - 1):
            side = np.array([near[k], near[k + 1], far[k + 1], far[k]])
            out.quad(side, RIM, 2.0 * side.mean(axis=0) - (x, y, side[:, 2].mean()))
    return out.done()[0]


def parted(faces: np.ndarray, piece: np.ndarray) -> np.ndarray:
    """The bow plate's window block in two, over and under the mouth, each with a flat end; its small panels and bars that stood between are
    left out whole. ``piece`` numbers the model's pieces the faces belong to."""
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    lo_y, hi_y = BLOCK_Y
    out = []
    for k in np.unique(piece):
        own = faces[piece == k]
        p = own.reshape(-1, 3)
        beside = np.abs(p[:, 0]).max() > 30.0 or p[:, 1].min() >= hi_y or p[:, 1].max() <= lo_y - EDGE_M  # the lowest bar's underside goes with it
        if beside:
            out.append(own)
        elif np.ptp(p[:, 1]) > 60.0:
            for a, b, end, way in ((hi_y, 1.0e4, hi_y, -1.0), (-1.0e4, lo_y, lo_y, 1.0)):
                part = clip_slab(own, 1, a, b)
                out += [_sound(part), _lid(part, end, way)]
    return np.concatenate(out)


def _turn(a: np.ndarray, b: np.ndarray) -> float:
    return float(a[0] * b[1] - a[1] * b[0])


def _lid(part: np.ndarray, y: float, way: float) -> np.ndarray:
    """The flat end of a block cut level at a height, looking up (``way`` above 0) or down."""
    p = part.reshape(-1, 3)
    p = np.unique(np.round(p[np.abs(p[:, 1] - y) < 1e-6][:, [0, 2]], 3), axis=0)
    ring: list[np.ndarray] = []
    for sign in (1.0, -1.0):  # the round of the cut, a monotone chain each way
        chain: list[np.ndarray] = []
        for q in p[:: int(sign)]:
            while len(chain) > 1 and _turn(chain[-1] - chain[-2], q - chain[-1]) <= 1e-9:
                chain.pop()
            chain.append(q)
        ring += chain[:-1]
    out = _Faces()
    out.quad([(x, y, z) for x, z in ring], WALL, (ring[0][0], y + 100.0 * way, ring[0][1]))
    return out.done()[0]


# --- what the game reads ----------------------------------------------------------------------------------------------------------------
NAME, NIAL, CAPACITY = "bay_fore", "minbari_nial", 15
# The Nials' lanes: how far along the hall, to the side and up. Fifteen, each with one place beside it, the nearest row first.
LANES = [(z - EXIT_Z, side * LANE_X, up * RACK_Y) for z in ROWS_Z for side, up in ((1.0, -1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, 1.0))][:CAPACITY]
# Two lamps, steady, for there is no door: one over the racks, and a smaller one in the throat, which the first leaves dark.
LAMP_LIGHT = {"role": "bay", "colour": [0.70, 0.82, 1.0], "range_m": 130.0, "energy": 3.0, "attenuation": 0.8, "specular": 0.3, "steady": True}
THROAT_LIGHT = {**LAMP_LIGHT, "bay": NAME, "range_m": 60.0, "energy": 1.8}


def points() -> list[cp.Hardpoint]:
    """The bay and its lamps. Everything goes out and comes home through the one mouth: the Nials along four lanes, two by two over one
    another, from beside which they wait in sight, and a visitor down the middle, alone."""
    w, h, depth = BOX_M
    out, up = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
    own = len(LANES)
    stands = [[[float(np.sign(x)) * (RACK_X - LANE_X), 0.0, 0.0]] for _, x, _ in LANES]
    # The narrowest section a craft passes: the mouth, and the lane between the parked Nials. Up from the deck.
    slope = HALF_H / (MOUTH[0] - MOUTH[1])
    side, tall = LANE_HALF_M, HALF_H - (LANE_HALF_M - MOUTH[1]) * slope
    open_ = [(side, HALF_H - tall), (side, HALF_H + tall), (MOUTH[1], 2.0 * HALF_H), (-MOUTH[1], 2.0 * HALF_H), (-side, HALF_H + tall), (-side, HALF_H - tall), (-MOUTH[1], 0.0), (MOUTH[1], 0.0)]
    params = {"exit": (0.0, MID_Y - h / 6.0, EXIT_Z), "mouth_m": [w, h], "depth_m": depth, "craft": NIAL, "capacity": CAPACITY, "berths": own + 1,
              "berth_use": ["own"] * own + ["visitor"], "berth_craft": [NIAL] * own + [""], "berth_across_m": [*(x for _, x, _ in LANES), 0.0],
              "berth_run_m": [*(run for run, _, _ in LANES), VISITOR_STERN_Z - EXIT_Z], "berth_height_m": [*(high for _, _, high in LANES), -HALF_H],
              "berth_alone": [False] * own + [True], "berth_stands": [*stands, []], "break_up": -1,
              "aperture_outline": [[round(x, 3), round(y, 3)] for x, y in open_], "visitors": True}  # fmt: skip
    return [cp.Hardpoint(NAME, cp.BAY, (0.0, MID_Y - h / 6.0, EXIT_Z + 0.5 * depth), out, up, params),
            cp.Hardpoint(f"{NAME}_light", cp.LIGHT, (0.0, MID_Y + 0.6 * HALF_H, EXIT_Z + 0.42 * depth), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0), dict(LAMP_LIGHT)),
            cp.Hardpoint(f"{NAME}_throat_light", cp.LIGHT, (0.0, MID_Y + 0.6 * HALF_H, EXIT_Z + 18.0), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0), dict(THROAT_LIGHT))]  # fmt: skip


def walls() -> list[np.ndarray]:
    """The corners of each collision hull round the open hall: a slab outside every side of the throat, the flare and the hall, and one behind it."""
    thick = 1.6
    out = []
    lean = _at(outline(MOUTH, 0.0), plate_z(outline(MOUTH, 0.0)[:, 1]) - 1.0)
    lean_out = _at(outline(MOUTH, thick), plate_z(outline(MOUTH, thick)[:, 1]) - 1.0)
    stops = [(lean, lean_out), *((_ring_at(z), _ring_at(z, -thick)) for z in (FLARE_Z, WIDE_Z, BACK_Z - INSET_M))]
    for (a, a_out), (b, b_out) in zip(stops[:-1], stops[1:], strict=True):
        for k in range(6):
            n = (k + 1) % 6
            out.append(np.array([ring[j] for ring in (a, a_out, b, b_out) for j in (k, n)]))
    out.append(np.concatenate([_at(outline(HALL, thick), z) for z in (BACK_Z - 0.3, BACK_Z + thick)]))
    return out


__all__ = ["BACK_Z", "BLOCK_Y", "BOX_M", "DECK", "DOOR", "EXIT_Z", "FRAME", "HALF_H", "HALL", "JAMB", "LAMP", "LANE_HALF_M", "MID_Y", "MOUTH", "NAME", "RACK_X", "RACK_Y", "RIM", "ROWS_Z", "THROAT",
           "VISITOR_STERN_Z", "WALL", "before_plate", "clear_of_mouth", "lining", "mouth", "opened", "outline", "parted", "plate_z", "points", "room", "walls"]  # fmt: skip
