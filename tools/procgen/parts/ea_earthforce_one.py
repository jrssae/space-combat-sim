"""Earthforce One's hull: the saucer with its hub and window band, the disc behind it, the four columns, the wings, and the forward body.

The round parts and the wings are drawn new and smooth from the source model's measured outlines (the tables below, in the model's units: length
along the ship, then distance from the axis); the machinery between them is the model's own (``parts/ea_earthforce_one_source.py``), which also
says how both are brought to the ship's meters and proportions. Authored frame: x to starboard, y up from the axis, z aft from the bow.
"""

from __future__ import annotations

import math
from collections.abc import Callable, Sequence

import numpy as np

from ..core import collision as col
from ..core.bleed import split_hard_corners
from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import capital_lofts as lofts
from . import ea_earthforce_one_source as source
from .brakiri_avioki_hull import _hull
from .brakiri_avioki_source import clipped
from .solids import Solid

S = source.M_PER_U
UP = (0.0, 1.0, 0.0)
Row = tuple[float, float, str]  # length, distance from the axis, and the paint from here to the next row
SMOOTH_DEG, WORKS_SMOOTH_DEG = 28.0, 18.0

# The saucer, from the hub's middle out over the face, round the rim and back in behind it.
SAUCER: tuple[Row, ...] = (
    (-138.9, 0.0, "machine"), (-138.9, 31.2, "works"), (-145.4, 31.7, "works"), (-146.4, 33.2, "floor"), (-146.4, 66.4, "ring"), (-151.7, 67.2, "ring"),
    (-152.7, 69.1, "ring"), (-151.4, 85.3, "hull"), (-148.3, 126.5, "blue"), (-146.4, 134.7, "blue"), (-143.9, 142.8, "blue"), (-141.4, 149.7, "blue"),
    (-138.3, 155.9, "blue"), (-135.2, 160.3, "blue"), (-132.3, 163.7, "gap"), (-130.4, 164.3, "gap"), (-121.4, 176.4, "gap"), (-121.6, 178.0, "blue"),
    (-120.5, 181.9, "blue"), (-116.8, 186.2, "blue"), (-114.2, 187.5, "blue"), (-112.4, 187.0, "hull"), (-98.0, 158.7, "hull"), (-92.4, 135.3, "hull"),
    (-91.0, 130.1, "hull"), (-92.0, 128.7, "works"), (-111.4, 126.8, "works"), (-113.0, 125.8, "hull_dark"), (-113.0, 85.6, "works"), (-90.1, 84.3, "works"),
    (-89.9, 0.0, ""))  # fmt: skip
BACK_DISC: tuple[Row, ...] = (
    (-90.6, 0.0, "works"), (-90.6, 35.5, "works"), (-85.7, 35.9, "works"), (-84.4, 55.7, "works"), (-82.4, 69.7, "works"), (-79.4, 80.7, "works"), (-75.4, 91.7, "works"),
    (-71.4, 98.8, "ring"), (-68.8, 100.3, "ring"), (-65.8, 100.3, "ring"), (-63.2, 98.9, "hull"), (-59.2, 91.7, "hull"), (-55.2, 80.7, "hull"),
    (-52.8, 72.4, "blue"), (-50.2, 55.7, "blue"), (-49.2, 36.7, "hull"), (-49.0, 0.0, ""))  # fmt: skip
COLUMN_R_U = 48.0  # how far each column's own axis stands from the ship's
COLUMN: tuple[Row, ...] = (
    (-19.4, 0.0, "works"), (-19.4, 16.4, "works"), (-18.0, 21.0, "column"), (-15.8, 23.0, "column"), (-11.0, 23.9, "column_blue"), (-1.0, 24.0, "column"),
    (0.0, 24.0, "pale"), (1.0, 25.4, "pale"), (2.0, 25.5, "column"), (3.0, 25.5, "column_blue"), (20.6, 25.5, "column_blue"), (21.0, 24.0, "column_blue"), (24.0, 24.0, "column"),
    (64.0, 24.0, "column_blue"), (78.0, 24.0, "column"), (79.0, 24.0, "column_blue"), (91.0, 24.0, "pale"), (95.0, 24.0, "column"), (97.0, 24.0, "column_blue"), (97.4, 25.5, "column_blue"),
    (105.0, 25.5, "column"), (117.0, 25.5, "column"), (117.4, 24.0, "column"), (129.8, 23.8, "column"), (134.5, 22.2, "works"), (136.9, 16.4, "works"), (136.9, 0.0, ""))  # fmt: skip
# The forward disc, about its own upright axis: height over the ship's axis, distance from its own.
DISC: tuple[Row, ...] = (
    (11.1, 0.0, "blue"), (11.1, 6.0, "blue"), (11.6, 20.0, "blue"), (12.4, 30.2, "blue"), (14.5, 37.6, "blue"), (16.4, 40.5, "blue"), (17.5, 41.2, "blue"),
    (18.0, 40.6, "works"), (18.3, 37.0, "works"), (21.0, 37.0, "works"), (21.3, 40.6, "blue"), (21.7, 41.2, "blue"), (22.9, 40.5, "blue"), (24.8, 37.6, "hull"), (26.9, 30.2, "hull"), (27.7, 20.0, "hull"),
    (28.1, 6.0, "hull"), (28.1, 0.0, ""))  # fmt: skip
DISH: tuple[Row, ...] = ((0.0, 0.0, "dish"), (-1.0, 4.4, "dish"), (-3.0, 7.0, "dish_black"), (-3.8, 7.6, "dish"), (-5.0, 8.2, "dish_black"), (-5.8, 8.4, "dish"), (-7.6, 8.45, "dish"),
                         (-7.8, 8.0, "dish"), (-5.6, 6.6, "dish"), (-3.6, 4.0, "dish"), (-2.9, 0.0, ""))  # fmt: skip
DISH_Y = -7.4
# Parts of the model by their face counts: pods, round bars, the struts' feet, the necks' shafts and blades, the engines' claws.
POD, BAR, FOOT, SHAFT, BLADES, CLAW, CLAW_STEPS = 476, 164, 978, (960,), (80, 114), 300, 3
SIDES = {"saucer": 96, "back_disc": 72, "column": 32, "disc": 56, "dish": 32}
# --- the window band ---
BLOCKS, WINDOWS_A_BLOCK, WINDOW_ROWS = 15, 8, 3
WINDOW_PITCH_DEG, WINDOW_DEG = 2.5, 1.62
BAND_FROM, BAND_TO = (-130.4, 164.3), (-121.4, 176.4)  # its lower and upper edge
BAND_ROWS, WINDOW_SHARE = (0.2, 0.5, 0.8), 0.155  # where along it the rows stand, and a window's height, both as shares of its width
BLOCK_SHARE = (0.05, 0.95)
BAND_PROUD_M, PANE_PROUD_M = 0.25, 0.045
# --- the hub ---
WORKS_R, WORKS_FACE_U = 50.0, -146.4
SPOKE_END_U = 86.0
# --- a wing, seen from its side: length, then distance from the ship's axis ---
WING = ((0.0, 79.0), (63.0, 79.0), (82.0, 138.5), (44.5, 334.0), (21.5, 334.0), (-18.5, 138.5))
WING_PANEL = ((4.0, 83.0), (62.0, 83.0), (78.0, 139.5), (43.0, 318.0), (23.0, 318.0), (-14.0, 139.5))
FRAME_HALF_U, PANEL_HALF_U = 2.4, 1.0
RED_OUT_U = 235.0  # the red light part way out along a wing's front edge
QUARTERS = ("top", "port", "low", "starboard")  # the four quarters by their turns, counterclockwise from astern
RED = (1.0, 0.05, 0.03)


# --- soups --------------------------------------------------------------------------------------------------------------------------
def lathe(rows: Sequence[Row], sides: int, place: Callable[[np.ndarray, np.ndarray, np.ndarray], np.ndarray], turn_deg: float = 0.0) -> tuple[np.ndarray, list[str]]:
    """The faces of a closed round body through ``rows`` with their paints; ``place`` takes lengths and the two places across."""
    a = math.radians(turn_deg) + 2.0 * math.pi * np.arange(sides) / sides
    cos, sin = np.cos(a), np.sin(a)
    rings = [place(np.full(sides, u), r * cos, r * sin) for u, r, _ in rows]
    tris, roles = [], []
    for (p, q), (_, r0, role), (_, r1, _) in zip(zip(rings, rings[1:], strict=False), rows, rows[1:], strict=False):
        for i in range(sides):
            j = (i + 1) % sides
            if r0 > 0.0:
                tris.append((p[i], p[j], q[j] if r1 > 0.0 else q[0]))
                roles.append(role)
            if r1 > 0.0:
                tris.append((p[i] if r0 > 0.0 else p[0], q[j], q[i]))
                roles.append(role)
    out = np.array(tris)
    volume = float(np.einsum("ij,ij->", out[:, 0], np.cross(out[:, 1], out[:, 2])))
    return (out if volume > 0.0 else out[:, ::-1]), roles


def along(x_u: float = 0.0, y_u: float = 0.0) -> Callable[[np.ndarray, np.ndarray, np.ndarray], np.ndarray]:
    """Places round an axis that runs along the ship ``x_u`` and ``y_u`` beside hers."""
    return lambda u, x, y: source.placed(np.column_stack([x + x_u, y + y_u, u]))


def block(lo: Sequence[float], hi: Sequence[float]) -> np.ndarray:
    """A box's faces between two corners."""
    x, y = (lo[0], hi[0]), (lo[1], hi[1])
    ring = np.array([(x[0], y[0]), (x[1], y[0]), (x[1], y[1]), (x[0], y[1])])
    return source.prism(*(np.column_stack([ring, np.full(4, z)]) for z in (lo[2], hi[2])))


def spun(points: np.ndarray, deg: float) -> np.ndarray:
    """Points turned round the ship's axis, counterclockwise from astern."""
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    out = points.copy()
    out[..., 0], out[..., 1] = c * points[..., 0] - s * points[..., 1], s * points[..., 0] + c * points[..., 1]
    return out


def part(name: str, soup: np.ndarray, roles: Sequence[str] | str, s: Style, shapes: Sequence[col.Shape] = (), solid: Solid | None = None,
         hardpoints: Sequence[cp.Hardpoint] = (), skin: str = cp.SKIN_HULL, smooth_deg: float = SMOOTH_DEG) -> cp.Module:
    """Faces as a module; one with no shapes is a greeble shots pass through."""
    area = np.linalg.norm(np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0]), axis=1)
    keep = area > 2e-4
    paints = [roles] * len(soup) if isinstance(roles, str) else list(roles)
    mesh = split_hard_corners(lofts.shaded(soup[keep], [r for r, k in zip(paints, keep, strict=True) if k], s, smooth_deg))
    made = cp.module(name, mesh, shapes or [col.box(name, soup.reshape(-1, 3).mean(axis=0), (1.0, 1.0, 1.0))], hardpoints, solid, skin)
    return made if shapes else lofts.greeble(made)


def round_solid(rows: Sequence[tuple[float, float]], x_u: float = 0.0, y_u: float = 0.0) -> Solid:
    """The inside of a round body whose outline never turns back."""
    z = np.array([source.z_of(u) for u, _ in rows])
    r = np.array([v for _, v in rows]) * S
    x, y, most = x_u * S, y_u * S, float(r.max())

    def inside(p: np.ndarray, margin: float) -> np.ndarray:
        return (p[:, 2] > z[0] + margin) & (p[:, 2] < z[-1] - margin) & (hypot(p[:, 0] - x, p[:, 1] - y) < np.interp(p[:, 2], z, r) - margin)

    return Solid(inside, (np.array([x - most, y - most, z[0]]), np.array([x + most, y + most, z[-1]])))


def wedges(name: str, outline: Sequence[tuple[float, float]], count: int, fine: bool = True) -> list[col.Shape]:
    """The collision of a round body's cross section (length and distance from the axis, convex) in ``count`` wedges round the axis, each with
    a corner in its middle when ``fine``."""
    step = 2.0 * math.pi / count
    out = []
    for k in range(count):
        points = []
        for u, r in outline:
            reach = r / math.cos(0.25 * step if fine else 0.35 * step)
            points += [(reach * math.cos(a), reach * math.sin(a), u) for a in (((k - 0.5) * step, k * step, (k + 0.5) * step) if fine else ((k - 0.5) * step, (k + 0.5) * step))] if r > 0.0 else [(0.0, 0.0, u)]
        out.append(col.hull(f"{name}_{k:02d}", source.placed(np.array(points)), strict=False))
    return out


# --- the saucer ---------------------------------------------------------------------------------------------------------------------
def saucer(s: Style) -> cp.Module:
    soup, roles = lathe(SAUCER, SIDES["saucer"], along())
    ring = round_solid([(-151.0, 90.0), (-148.3, 126.5), (-141.4, 149.7), (-132.3, 163.7), (-121.6, 177.0), (-113.5, 187.0), (-113.0, 187.0)])
    shapes = [*wedges("saucer_face", ((-151.6, 85.0), (-148.3, 127.0), (-113.0, 127.0), (-113.0, 85.0)), 12),
              *wedges("saucer_rim", ((-148.3, 123.0), (-141.4, 149.7), (-132.3, 163.7), (-121.6, 177.6), (-114.2, 187.5), (-98.0, 158.7), (-91.0, 129.5), (-113.0, 123.0)), 20),
              *wedges("saucer_ring", ((-146.4, 33.0), (-146.4, 66.4), (-152.7, 69.1), (-151.4, 85.4), (-113.0, 85.4), (-90.0, 84.3), (-90.0, 33.0)), 12),
              col.hull("saucer_core", source.placed(col.prism_points((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), [(-138.9, 31.4), (-137.0, 35.5), (-87.0, 35.5)], 10)), strict=False)]
    return part("saucer", soup, roles, s, shapes, ring)


def _on_band(share: float, deg: float, proud_m: float) -> np.ndarray:
    """A place on the window band: how far up its slope, how far round from the top, and how far off it."""
    u0, r0 = BAND_FROM
    u1, r1 = BAND_TO
    slope = np.array([r1 - r0, u1 - u0]) / math.sqrt((r1 - r0) ** 2 + (u1 - u0) ** 2)  # along the band: outward and aft
    out, u = r0 + share * (r1 - r0), u0 + share * (u1 - u0)
    r_m, z_m = out * S + proud_m * slope[1], source.z_of(u) - proud_m * slope[0]
    a = math.radians(deg)
    return np.array([r_m * math.sin(a), r_m * math.cos(a), z_m])


def _pane(shares: tuple[float, float], degs: Sequence[float], proud_m: float) -> list[np.ndarray]:
    """A thin plate on the band between two heights and the first and last of ``degs``, in as many steps."""
    out = []
    for a, b in zip(degs, degs[1:], strict=False):
        p = [_on_band(shares[0], a, proud_m), _on_band(shares[0], b, proud_m), _on_band(shares[1], b, proud_m), _on_band(shares[1], a, proud_m)]
        out += [np.array([p[0], p[2], p[1]]), np.array([p[0], p[3], p[2]])]
    return out


def window_band(s: Style) -> cp.Module:
    """The fifteen window blocks: a dark plate each, raised a hand's breadth, with eight by three lit panes."""
    soup: list[np.ndarray] = []
    roles: list[str] = []
    pitch = 360.0 / BLOCKS
    half = 0.5 * WINDOWS_A_BLOCK * WINDOW_PITCH_DEG
    for k in range(BLOCKS):
        middle = k * pitch + 0.5 * pitch
        degs = [middle - half + i * WINDOW_PITCH_DEG for i in range(WINDOWS_A_BLOCK + 1)]  # a flat for each window's column
        plate = _pane(BLOCK_SHARE, degs, BAND_PROUD_M)
        lo, hi = BLOCK_SHARE
        for a, b, shares in ((degs, degs, (lo, lo)), (degs, degs, (hi, hi))):  # its upper and lower edge
            for d0, d1 in zip(a, b[1:], strict=False):
                q = [_on_band(shares[0], d0, -0.1), _on_band(shares[0], d1, -0.1), _on_band(shares[0], d1, BAND_PROUD_M), _on_band(shares[0], d0, BAND_PROUD_M)]
                q = q if shares[0] == hi else q[::-1]
                plate += [np.array([q[0], q[1], q[2]]), np.array([q[0], q[2], q[3]])]
        for d, out in ((degs[0], 1), (degs[-1], -1)):
            q = [_on_band(lo, d, -0.1), _on_band(hi, d, -0.1), _on_band(hi, d, BAND_PROUD_M), _on_band(lo, d, BAND_PROUD_M)][::out]
            plate += [np.array([q[0], q[1], q[2]]), np.array([q[0], q[2], q[3]])]
        soup += plate
        roles += ["between"] * len(plate)
        for row in BAND_ROWS:
            for i in range(WINDOWS_A_BLOCK):
                d = middle + (i - 0.5 * (WINDOWS_A_BLOCK - 1)) * WINDOW_PITCH_DEG
                pane = _pane((row - 0.5 * WINDOW_SHARE, row + 0.5 * WINDOW_SHARE), (d - 0.5 * WINDOW_DEG, d + 0.5 * WINDOW_DEG), BAND_PROUD_M + PANE_PROUD_M)
                soup += pane
                roles += ["pane"] * len(pane)
    return part("window_band", np.array(soup), roles, s, skin=cp.SKIN_NONE)


def hub(s: Style) -> cp.Module:
    """What stands in the hub: the model's eight spokes, and one dark machine in each field between them."""
    spoke = source.joined(source.picked(lambda q: 100 if q.count == BAR and q.lo[2] < -154.0 and q.hi[2] > -146.0 and abs(q.middle[0]) < 1.0 and q.middle[1] > 0.0 else None))
    spoke[..., 1] = np.minimum(spoke[..., 1], SPOKE_END_U)  # they end with the hub's ring
    spokes = np.concatenate([spun(source.placed(spoke), 45.0 * k) for k in range(8)])
    soup, roles = [spokes], ["hull"] * len(spokes)
    z = lambda u: source.z_of(u)  # noqa: E731
    boxes = (((-6.0, -4.5), (4.5, 5.0), -151.5), ((-3.0, 3.0), (6.5, 11.0), -150.0), ((-9.0, -8.5), (-4.0, 1.0), -149.0), ((1.5, -9.5), (7.5, -3.0), -149.6), ((-2.0, -2.0), (2.0, 2.5), -153.4))
    for k in range(8):
        for i, ((x0, y0), (x1, y1), top) in enumerate(boxes):
            sx = 1.0 if k % 2 == 0 else -1.0
            box = block((min(sx * x0, sx * x1) * S, (WORKS_R + y0) * S, z(top)), (max(sx * x0, sx * x1) * S, (WORKS_R + y1) * S, z(WORKS_FACE_U + 1.0 + 0.1 * i)))
            soup.append(spun(box, 22.5 + 45.0 * k))
            roles += ["machine"] * len(box)
    return part("hub_works", np.concatenate(soup), roles, s, skin=cp.SKIN_FITTING)


# --- the back disc and its struts ---------------------------------------------------------------------------------------------------
def back_disc(s: Style) -> cp.Module:
    soup, roles = lathe(BACK_DISC, SIDES["back_disc"], along())
    outline = [(u, r) for u, r, _ in BACK_DISC if u > -90.0]
    shapes = wedges("back_disc", ((-90.6, 0.0), (-90.6, 35.5), (-84.4, 55.7), (-82.4, 69.7), (-79.4, 80.7), (-75.4, 91.7), (-71.0, 99.0), (-65.0, 100.3), (-59.2, 91.7), (-55.2, 80.7), (-50.2, 55.7),
                                   (-49.0, 36.0), (-49.0, 0.0)), 20, fine=False)
    return part("back_disc", soup, roles, s, shapes, round_solid([(u, max(r, 0.1)) for u, r in outline]))


def struts(s: Style) -> list[cp.Module]:
    """The eight pairs of struts between the saucer and the disc behind it: their feet, and the rods between them with a light bar in a bracket
    between each two pairs."""
    feet = [source.placed(source.turned(q, k)) for k in range(4) for n, q in source.pieces("struts") if n == FOOT]
    shapes = [_hull(f"strut_{k}", q) for k, q in enumerate(feet)]
    soup = [source.placed(source.turned(q, k)) for k in range(4) for n, q in source.pieces("struts") if n != FOOT]
    roles = ["works"] * sum(len(q) for q in soup)
    floor = source.z_of(-113.0)
    for k in range(8):
        for x0, x1, r0, r1 in ((-7.0, 7.0, 108.6, 110.0), (-7.0, -5.8, 110.0, 117.0), (5.8, 7.0, 110.0, 117.0)):
            bar = spun(block((x0 * S, r0 * S, floor - 0.4), (x1 * S, r1 * S, floor + 0.9)), 45.0 * k)
            soup.append(bar)
            roles += ["strip"] * len(bar)
    return [part("strut_feet", np.concatenate(feet), "works", s, shapes, skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG),
            part("struts", np.concatenate(soup), roles, s, skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG)]


# --- the four columns, their gear and their engines ---------------------------------------------------------------------------------
def _own(name: str, turn: int, keep: Sequence[int] = (), drop: Sequence[int] = ()) -> list[np.ndarray]:
    """A quarter's shells of one group on the ship: those of the face counts in ``keep``, or all but those in ``drop``."""
    return [source.placed(source.turned(q, turn)) for n, q in source.pieces(name) if (n in keep if keep else n not in drop)]


def _axis_of(turn: int) -> tuple[float, float]:
    cos, sin = source.TURNS[turn]
    return -sin * COLUMN_R_U, cos * COLUMN_R_U


def column(turn: int, s: Style) -> cp.Module:
    x, y = _axis_of(turn)
    name = f"column_{QUARTERS[turn]}"
    soup, roles = lathe(COLUMN, SIDES["column"], along(x, y))
    outline = [(u, max(r, 0.1)) for u, r, _ in COLUMN]
    drum = source.placed(col.prism_points((x, y, 0.0), (0.0, 0.0, 1.0), [(-19.4, 18.5), (-14.5, 24.6), (136.0, 24.0)], 10))
    return part(name, soup, roles, s, [col.hull(name, drum, strict=False)], round_solid(outline, x, y))


def machinery(turn: int, s: Style) -> list[cp.Module]:
    """A quarter's gear: the neck ahead of its column and the like behind it, each a shaft with three blades among thinner works, and the links to the
    columns beside it."""
    q = QUARTERS[turn]
    x, y = _axis_of(turn)
    out = []
    for tag, ends in (("neck", (-54.0, -19.0)), ("gear", (135.5, 170.5))):
        blades = _own(tag, turn, BLADES)
        shaft = source.placed(col.prism_points((x, y, 0.0), (0.0, 0.0, 1.0), [(u, 5.2) for u in ends], 10))
        shapes = [col.hull(f"{tag}_{q}", shaft, strict=False), *(_hull(f"{tag}_{q}_{k}", b) for k, b in enumerate(blades))]
        out.append(part(f"{tag}_{q}", np.concatenate([*_own(tag, turn, SHAFT), *blades]), "works", s, shapes, skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG))
        out.append(part(f"{tag}_works_{q}", np.concatenate(_own(tag, turn, drop=(*SHAFT, *BLADES))), "works", s, skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG))
    for tag in ("links_fore", "links_aft"):
        links = np.concatenate(_own(tag, turn))
        side = source.turned(links, -turn % 4)[..., 0].mean(axis=1)
        shapes = [_hull(f"{tag}_{q}_{k}", links[side * sign > 8.0 * S]) for k, sign in enumerate((-1.0, 1.0))]
        out.append(part(f"{tag}_{q}", links, "works", s, shapes, skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG))
    return out


def wing_root(turn: int, s: Style) -> cp.Module:
    root = np.concatenate(_own("root", turn))
    name = f"wing_root_{QUARTERS[turn]}"
    return part(name, root, "wing_frame", s, [_hull(name, root)], skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG)


INNER_MOUTH_U, INNER_R_U = 214.0, 7.4  # an engine's own bell, inside its cowl
COWL_U, COWL_WALL_R_U, COWL_WALLS = 203.0, 11.5, 6  # its cowl is open to one side aft of here, and its wall stands this far out


def engine(turn: int, s: Style) -> list[cp.Module]:
    """A column's engine: its bell in a cowl half open to the side, and the long claws round it."""
    q = QUARTERS[turn]
    x, y = _axis_of(turn)
    bell = np.concatenate(_own("nozzle", turn))
    middle = bell.mean(axis=1)
    n = np.cross(bell[:, 1] - bell[:, 0], bell[:, 2] - bell[:, 0])
    away = np.stack([middle[:, 0] - x * S, middle[:, 1] - y * S], axis=1)
    inward = (n[:, :2] * away).sum(axis=1) < 0.0
    r = hypot(away[:, 0], away[:, 1])
    deep = inward & (r < 1.15 * INNER_R_U * S)
    roles = ["nozzle_throat" if d else "nozzle" if i else "column" for d, i in zip(deep, inward, strict=True)]
    mouth = np.array([x * S, y * S, source.z_of(INNER_MOUTH_U)])
    burn = cp.Hardpoint(f"main_{q}", cp.ENGINE, mouth, (0.0, 0.0, -1.0), UP, {"share": 0.25, "radius_m": round(INNER_R_U * S, 3),
                        "throat": cp.throat(round(INNER_R_U * S, 3), round(INNER_R_U * S, 3), 0.6, round(6.0 * S, 3))})
    body = source.placed(col.prism_points((x, y, 0.0), (0.0, 0.0, 1.0), [(168.0, 12.6), (188.0, 13.6), (COWL_U, 14.6)], 10))
    shapes = [col.hull(f"main_{q}", body, strict=False)]
    sector = np.floor(np.arctan2(away[:, 1], away[:, 0]) / (2.0 * math.pi) * COWL_WALLS + 0.25).astype(int) % COWL_WALLS
    for k in range(COWL_WALLS):
        wall = bell[(sector == k) & (r > COWL_WALL_R_U * S) & (bell[..., 2].max(axis=1) > source.z_of(COWL_U + 2.0))].reshape(-1, 3).copy()
        if len(wall) > 8:
            wall[:, 2] = np.maximum(wall[:, 2], source.z_of(COWL_U))
            shapes.append(_hull(f"main_{q}_{k}", wall[None]))
    out = [part(f"main_{q}", bell, roles, s, shapes, hardpoints=[burn], skin=cp.SKIN_FITTING)]
    claws = _own("claws", turn, (CLAW,))
    shapes = [_hull(f"claw_{q}_{k}_{i}", step) for k, claw in enumerate(claws) for i, step in enumerate(_steps(claw, CLAW_STEPS))]
    out.append(part(f"claws_{q}", np.concatenate(claws), "works", s, shapes, skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG))
    out.append(part(f"claw_works_{q}", np.concatenate(_own("claws", turn, drop=(CLAW,))), "works", s, skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG))
    return out


def _steps(soup: np.ndarray, count: int) -> list[np.ndarray]:
    """A long part cut across the ship into as many lengths."""
    z = np.linspace(soup[..., 2].min(), soup[..., 2].max(), count + 1)
    return [clipped(clipped(soup, 2, a, True), 2, b, False) for a, b in zip(z, z[1:], strict=False)]


# --- the wings ----------------------------------------------------------------------------------------------------------------------
def _ring_plate(outer: np.ndarray, inner: np.ndarray, half: float) -> np.ndarray:
    """A flat frame between two outlines of as many corners, ``half`` thick to either side of its plane, its outer edge beveled."""
    n = len(outer)
    middle = outer.mean(axis=0)
    crest = outer + 0.03 * (middle - outer) * (4.0 / np.maximum(np.linalg.norm(outer - middle, axis=1, keepdims=True), 1.0)) * 10.0
    out = []
    for side in (1.0, -1.0):
        at = lambda p, h: np.array([side * h, p[1], p[0]])  # noqa: E731, B023
        for i in range(n):
            j = (i + 1) % n
            quads = ((at(crest[i], half), at(crest[j], half), at(inner[j], half), at(inner[i], half)), (at(outer[i], 0.0), at(outer[j], 0.0), at(crest[j], half), at(crest[i], half)),
                     (at(inner[i], half), at(inner[j], half), at(inner[j], 0.0), at(inner[i], 0.0)))
            for a, b, c, d in quads:
                faces = [(a, b, c), (a, c, d)]
                out += faces if side < 0.0 else [f[::-1] for f in faces]
    return np.array(out)


def wing(turn: int, s: Style) -> cp.Module:
    """A wing: a gray frame round thin panels, blue on both sides when it lies level and on the port side alone when it stands upright."""
    frame = _ring_plate(np.array(WING), np.array(WING_PANEL), FRAME_HALF_U)
    ring = np.array(WING_PANEL)
    panel = []
    for side in (1.0, -1.0):
        p = [np.array([side * PANEL_HALF_U, r, u]) for u, r in ring]
        faces = [(p[0], p[1], p[2]), (p[0], p[2], p[5]), (p[5], p[2], p[3]), (p[5], p[3], p[4])]
        panel += faces if side < 0.0 else [f[::-1] for f in faces]
    plates = np.array(panel)
    ribs = []
    for r in (139.5, 199.0, 258.5):  # thin ribs across the panels
        u0, u1 = _edge_u(r, True), _edge_u(r, False)
        ribs.append(block((-PANEL_HALF_U - 0.35, r - 0.8, u0), (PANEL_HALF_U + 0.35, r + 0.8, u1)))
    tip = [block((-3.4, 324.0, 26.0), (3.4, 334.6, 40.0)), block((-1.2, 312.0, 24.5), (1.2, 326.0, 28.5)), block((-1.2, 312.0, 37.5), (1.2, 326.0, 41.5))]
    soup = source.turned(np.concatenate([frame, plates, *ribs, *tip]), turn)
    n = np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0])
    level = turn % 2 == 1
    blue = np.zeros(len(soup), dtype=bool)
    own = slice(len(frame), len(soup) - sum(len(t) for t in tip))  # the panels, and the ribs in their color
    blue[own] = True if level else n[own, 0] < 0.0
    roles = np.where(blue, "wing_blue", "wing_frame").astype(object)
    roles[own] = np.where(blue[own], "wing_blue", "wing_gray")
    # ``crest`` and the rest turn as they are authored, so each face still looks outward.
    placed = source.placed(soup)
    name = f"wing_{QUARTERS[turn]}"
    corners = np.array([[(h, r, u) for h in (-FRAME_HALF_U, FRAME_HALF_U)] for u, r in WING]).reshape(-1, 3)
    shape = col.hull(name, source.placed(source.turned(corners, turn)), strict=False)
    return part(name, placed, list(roles), s, [shape], smooth_deg=15.0)


def _edge_u(r: float, ahead: bool) -> float:
    """Where a wing's panel begins (or ends) at a distance from the axis."""
    pts = [WING_PANEL[k] for k in ((0, 5, 4) if ahead else (1, 2, 3))]
    return float(np.interp(r, [p[1] for p in pts], [p[0] for p in pts]))


def red_lights(turn: int) -> list[tuple[str, np.ndarray, np.ndarray]]:
    """Where a wing's two red lights stand and which way they shine: its tip, and part way out just ahead of its front edge."""
    q = QUARTERS[turn]
    out = source.turned(np.array([0.0, 1.0, 0.0]), turn)
    edge = float(np.interp(RED_OUT_U, [138.5, 334.0], [-18.5, 21.5]))
    return [(f"light_tip_{q}", source.placed(source.turned(np.array([0.0, 334.6, 33.0]), turn)), out),
            (f"light_edge_{q}", source.placed(source.turned(np.array([0.0, RED_OUT_U, edge]), turn)), np.array([0.0, 0.0, -1.0]))]


# --- the forward body ---------------------------------------------------------------------------------------------------------------
BOOM: dict[int, source.Drawn] = {16: 0, 30: 0, 212: 0, 54: 0, 160: 60, 266: 72, 46: 0, 50: 0, 304: 110, 24: 0, 28: 0, 444: ("plate", 12), 100: ("bar", 8), 694: 64, 886: 40, 598: 40}
BEAM, DISH_ROD = 16, 304
BOOM_SOLID = (BEAM, 30, 212, DISH_ROD, 24, 28, POD)
STAR_ARMS = 12


def _scaled(points: np.ndarray, scale: float) -> np.ndarray:
    """Points of the forward disc's group as large as the television ship's, about its middle and its underside, in the model's units."""
    return (points - (0.0, 11.0, source.DISC_AT)) * scale + (0.0, 11.0, source.DISC_AT)


def _forward(points: np.ndarray) -> np.ndarray:
    """The scaled disc's points in the ship's meters: the disc moves as one, it is not drawn out."""
    out = _scaled(points, source.DISC_SCALE)
    out[..., 2] += -source.FORE_U - source.BOW_U
    return out * S


def disc(s: Style) -> cp.Module:
    """The forward disc with its hub and eight bars on top, and the star-shaped gear below."""
    soup, roles = lathe(DISC, SIDES["disc"], lambda h, x, u: _forward(np.column_stack([x, h, u + source.DISC_AT])))
    top = _forward(source.joined(source.picked(lambda q: 28 if q.count == BAR and q.hi[2] < -200.0 and q.middle[1] > 20.0 else 72 if q.count == POD and q.middle[1] > 24.0 else None)))
    gear, paints = [], []

    def add(low: np.ndarray, high: np.ndarray, role: str) -> None:
        tris = source.prism(low, high)
        volume = float(np.einsum("ij,ij->", tris[:, 0] - tris[0, 0], np.cross(tris[:, 1] - tris[0, 0], tris[:, 2] - tris[0, 0])))
        gear.append(tris if volume > 0.0 else tris[:, ::-1])
        paints.extend([role] * len(tris))

    a = 2.0 * np.pi * np.arange(16) / 16
    ring = lambda h, r: np.column_stack([r * np.cos(a), np.full(16, h), source.DISC_AT + r * np.sin(a)])  # noqa: E731
    add(ring(6.6, 7.6), ring(11.6, 8.6), "hull_panel")
    for k in range(STAR_ARMS):
        w = 2.0 * math.pi * (k + 0.5) / STAR_ARMS
        out, across = np.array([math.cos(w), 0.0, math.sin(w)]), np.array([-math.sin(w), 0.0, math.cos(w)])
        base = np.array([0.0, 0.0, source.DISC_AT])
        arm = lambda h, r0, r1, half: np.array([base + (0.0, h, 0.0) + r * out + d * half * across for r, d in ((r0, -1.0), (r1, -0.62), (r1, 0.62), (r0, 1.0))])  # noqa: E731, B023
        add(arm(7.6, 6.5, 15.5, 1.5), arm(11.7, 6.5, 16.5, 1.7), "machine")
    lower = _forward(np.concatenate(gear))
    place = lambda pts: _forward(np.array(pts, dtype=float))  # noqa: E731
    shapes = []
    for k in range(6):
        w = [2.0 * math.pi * (k + d) / 6 for d in (0.0, 0.25, 0.5, 0.75, 1.0)]
        reach = 1.0 / math.cos(math.pi / 24)
        shapes.append(col.hull(f"disc_{k}", place([(r * reach * math.cos(v), h, source.DISC_AT + r * reach * math.sin(v)) for h, r in ((11.3, 22.0), (13.4, 35.0), (17.3, 41.0), (22.0, 41.0), (27.9, 22.0)) for v in w]
                                                  + [(0.0, 11.1, source.DISC_AT), (0.0, 28.1, source.DISC_AT)]), strict=False))
    shapes.append(col.hull("disc_gear", place([(r * math.cos(v), h, source.DISC_AT + r * math.sin(v)) for h, r in ((6.6, 7.8), (7.6, 15.6), (11.6, 16.6)) for v in 2.0 * np.pi * np.arange(10) / 10]), strict=False))
    solid = lofts.hull_solid(place([(r * math.cos(v), h, source.DISC_AT + r * math.sin(v)) for h, r in ((11.6, 20.0), (17.3, 40.0), (22.0, 40.0), (27.7, 20.0)) for v in 2.0 * np.pi * np.arange(24) / 24]))
    return part("disc", np.concatenate([soup, top, lower]), [*roles, *(["hull_panel"] * len(top)), *paints], s, shapes, solid)


def boom(s: Style) -> list[cp.Module]:
    """The dark works that carry the forward disc and the dish: the model's beams, boxes, tanks and pods, and its aerials."""
    def pick(q: source.Shell) -> source.Drawn | None:
        u, y = q.middle[2], q.middle[1]
        if q.radius > 60.0 or u > -136.0 or q.hi[2] > -120.0:
            return None
        if q.count == POD:
            return 88 if y < 24.0 else None
        return BOOM.get(q.count) if u < -141.0 else None

    found = [(n, source.placed(q)) for n, q in source.picked(pick)]
    solid = [(n, q) for n, q in found if n in BOOM_SOLID]
    shapes = []
    for n, q in solid:
        size = q.reshape(-1, 3).max(axis=0) - q.reshape(-1, 3).min(axis=0)
        if n == BEAM and size[1] < 1.6:
            continue  # beams run in threes: the thick middle one stands for them
        for step in _steps(q, 3) if n == DISH_ROD else (q,):
            shapes.append(_hull(f"boom_{len(shapes)}", step))
    return [part("boom", source.joined(solid), "works", s, shapes, skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG),
            part("boom_works", source.joined([(n, q) for n, q in found if n not in BOOM_SOLID]), "works", s, skin=cp.SKIN_FITTING, smooth_deg=WORKS_SMOOTH_DEG)]


def dish(s: Style) -> cp.Module:
    """The dish on its two rods, with its needle."""
    k = source.DISH_SCALE

    def at(points: np.ndarray) -> np.ndarray:
        return source.placed(points * (k, k, k) + (0.0, DISH_Y, source.DISH_AT))

    soup, roles = lathe(DISH, SIDES["dish"], lambda u, x, y: at(np.column_stack([x, y, u])))
    a = 2.0 * np.pi * np.arange(8) / 8
    needle = source.prism(*(np.column_stack([r * np.cos(a), r * np.sin(a), np.full(8, u)]) for u, r in ((-14.92, 0.08), (-2.0, 0.5))))
    soup = np.concatenate([soup, at(needle)])
    shape = _hull("dish", soup[: len(roles)])
    return part("dish", soup, [*roles, *(["machine"] * len(needle))], s, [shape])


def modules(s: Style) -> dict[str, list[cp.Module]]:
    """Every part by the damage section it belongs to."""
    out = {"saucer": [saucer(s), window_band(s), hub(s)], "back_disc": [back_disc(s), *struts(s)], "forward_body": [disc(s), *boom(s), dish(s)]}
    for turn, q in enumerate(QUARTERS):
        out[f"column_{q}"] = [column(turn, s), *machinery(turn, s), *engine(turn, s)]
        out[f"wing_{q}"] = [wing(turn, s), wing_root(turn, s)]
    return out


def triangles(mods: Sequence[cp.Module]) -> np.ndarray:
    return np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in mods])


__all__ = ["BLOCKS", "QUARTERS", "RED", "RED_OUT_U", "SAUCER", "S", "modules", "red_lights", "triangles"]
