"""The Falkosi's cabin, seen only from the pilot's eye: one seat under the nose's single large pane in a thin frame.

The window is the hull's own: the frame follows the pane's rim as measured (``brakiri_falkosi_data``), so the pilot looks out where the
glass is. Below it a light green deck runs from the rim to the console's brow, and on back as a ledge along both sides; the console and its
screens are the uniform ones (``parts/cockpit.py``: the ship's panel, the radar, the target's panel and the row of lamps), in dark
green surrounds. Plain broad faces, few seams, nothing that glows: a boardroom rather than a warship. Original geometry; no show
reference exists. Frame: the eye's position plus Godot axes (-Z forward).
"""

from __future__ import annotations

import numpy as np

from ..core.curved_refine import skinned
from ..core.geometry import Mesh
from ..styles import Style
from .brakiri_falkosi import EYE
from .brakiri_falkosi_source import table
from .cockpit import CockpitSpec, _at_floor, _console, _console_plane, _on, _Shell, _wing_plane, cockpit_screens

FALKOSI_COCKPIT = CockpitSpec(floor_y=-1.0, wall_x=0.88)
RIM_STEPS = 34  # the rim's points after it is evened out
FRAME_M, LIP_M = 0.032, 0.009  # how wide the frame round the pane is, and the dark lip along the glass
INSIDE = 0.985  # the frame stands this share of the way to the glass, inside the hull's skin
# The brow over the console on a 1080p screen, from the middle out: along the round screen's top, then the side screens'.
BROW_PX = ((0.0, -136.0), (190.0, -140.0), (260.0, -168.0), (480.0, -178.0), (705.0, -190.0))
LEDGE = (0.88, -0.285)  # the side ledge's outer edge: x and y
REST = (0.60, -0.545)  # the arm rest's inner edge and height
AFT_Z = 0.55
CREASE_DEG = 24.0  # faces that meet flatter than this are shaded as one bent sheet
Point = np.ndarray


def falkosi_screens(eye: tuple[float, float, float] | np.ndarray) -> dict[str, dict]:
    """The console's screens in the hardpoints' rounding, where the mesh expects them."""
    out = {}
    for name, screen in cockpit_screens(FALKOSI_COCKPIT, eye).items():
        out[name] = {key: [round(float(v), 5) + 0.0 for v in screen[key]] for key in ("center", "size", "normal", "up")} | {"corner": round(float(screen["corner"]), 5)}
    return out


def rim() -> np.ndarray:
    """The starboard half of the pane's rim from the eye, from its fore middle to its aft one, at even steps and smoothed."""
    points = np.array(table()["pane"]) - np.array(EYE)
    keep = [points[0]]
    for p in points[1:]:
        if np.sqrt(((p - keep[-1]) ** 2).sum()) > 0.06:
            keep.append(p)
    keep[-1] = points[-1]
    line = np.array(keep)
    run = np.concatenate([[0.0], np.cumsum(np.sqrt((np.diff(line, axis=0) ** 2).sum(axis=1)))])
    even = np.linspace(0.0, run[-1], RIM_STEPS)
    out = np.column_stack([np.interp(even, run, line[:, k]) for k in range(3)])
    for _ in range(3):
        out[1:-1] = 0.25 * out[:-2] + 0.5 * out[1:-1] + 0.25 * out[2:]
    return out


def _framed(line: np.ndarray, wide_m: float) -> np.ndarray:
    """The rim moved ``wide_m`` outward from the pane's middle, as the eye sees it."""
    out = line - np.array([0.0, 0.25, -0.8])
    ray = line / np.sqrt((line * line).sum(axis=1, keepdims=True))
    out = out - (out * ray).sum(axis=1, keepdims=True) * ray
    out[:, 0] *= (line[:, 0] > 1e-6)
    return line + wide_m * out / np.maximum(np.sqrt((out * out).sum(axis=1, keepdims=True)), 1e-9)


def _strip(s: _Shell, a: np.ndarray, b: np.ndarray, material) -> None:  # noqa: ANN001
    for k in range(len(a) - 1):
        s.both([a[k], a[k + 1], b[k + 1]], material)
        s.both([a[k], b[k + 1], b[k]], material)


def _seen_at(line: np.ndarray, x_px: np.ndarray) -> np.ndarray:
    """The points of a line ahead of the eye where it crosses the given screen columns."""
    ahead = line[line[:, 2] < -0.2]
    px = FALKOSI_COCKPIT.focal_px * ahead[:, 0] / -ahead[:, 2]
    return np.column_stack([np.interp(x_px, px, ahead[:, k]) for k in range(3)])


def _brow(x_px: np.ndarray, down_px: float = 0.0, proud_m: float = 0.0) -> np.ndarray:
    """The brow's points at screen columns, on the console's planes, ``proud_m`` nearer the eye."""
    xs, ys = zip(*BROW_PX, strict=True)
    console, wing = _console_plane(FALKOSI_COCKPIT), _wing_plane(FALKOSI_COCKPIT)
    out = []
    for x in x_px:
        plane = console if x < 222.0 else wing
        p = _on(FALKOSI_COCKPIT, float(x), float(np.interp(x, xs, ys)) - down_px, plane)
        out.append(p * (1.0 - proud_m / float(np.sqrt(p @ p))))
    return np.array(out)


def _deck(s: _Shell, frame: np.ndarray, style: Style) -> None:
    """The deck between the frame's foot and the console's brow, with one dark inlay along it, and the brow itself."""
    green, dim, trim = (style.material(m) for m in ("cockpit_red", "cockpit_red_dim", "cockpit_metal"))
    columns = np.array([0.0, 70.0, 140.0, 190.0, 222.0, 260.0, 310.0, 380.0, 480.0, 560.0, 640.0, 705.0])
    far, near = _seen_at(frame, columns), _brow(columns, 0.0, 0.02)
    share = lambda t: far + t * (near - far)  # noqa: E731
    _strip(s, far, share(0.55), green)
    _strip(s, share(0.55), share(0.62), trim)
    _strip(s, share(0.62), near, green)
    _strip(s, near, _brow(columns, 9.0, 0.03), green)
    _strip(s, _brow(columns, 9.0, 0.03), _brow(columns, 22.0, 0.012), dim)


def _panel(s: _Shell, style: Style) -> None:
    """The panel behind the side screens, from the brow down to the floor."""
    spec, wing = FALKOSI_COCKPIT, _wing_plane(FALKOSI_COCKPIT)
    inner, outer = _on(spec, 185.0, -172.0, wing), _on(spec, 705.0, -190.0, wing)
    corner = np.array([LEDGE[0], LEDGE[1], outer[2]])
    foot = np.array([LEDGE[0], spec.floor_y, outer[2]])
    # Behind the round screen, a little farther off than its own panel.
    top, low = _on(spec, 0.0, -140.0, wing) * 1.03, _on(spec, 0.0, -420.0, wing) * 1.03
    s.both([top, _on(spec, 230.0, -150.0, wing) * 1.03, _on(spec, 230.0, -420.0, wing) * 1.03, low], style.material("cockpit_dark"))
    s.both([inner, outer, _at_floor(wing, float(outer[0]), spec.floor_y), _at_floor(wing, float(inner[0]), spec.floor_y)], style.material("cockpit_red_dim"))
    s.both([outer, corner, foot, _at_floor(wing, float(outer[0]), spec.floor_y)], style.material("cockpit_red_dim"))


def _sides(s: _Shell, frame: np.ndarray, style: Style) -> None:
    """Each side from the frame down: the ledge, the wall with its inlay, the arm rest and the tub under it."""
    green, dim, dark, trim, sill = (style.material(m) for m in ("cockpit_red", "cockpit_red_dim", "cockpit_dark", "cockpit_metal", "cockpit_sill"))
    front = float(_on(FALKOSI_COCKPIT, 705.0, -190.0, _wing_plane(FALKOSI_COCKPIT))[2])
    start = _seen_at(frame, np.array([705.0]))[0]
    line = frame[(frame[:, 2] > start[2]) & (frame[:, 1] < 0.2) & (frame[:, 0] > 0.5)]
    line = np.vstack([start, line, [line[-1, 0], line[-1, 1], AFT_Z]])
    zs = np.maximum(line[:, 2], front)
    edge = np.column_stack([np.full(len(line), LEDGE[0]), np.full(len(line), LEDGE[1]), zs])
    brow = _on(FALKOSI_COCKPIT, 705.0, -190.0, _wing_plane(FALKOSI_COCKPIT))
    s.both([start, edge[0], brow], green)
    _strip(s, line, line + 0.72 * (edge - line), green)
    _strip(s, line + 0.72 * (edge - line), line + 0.80 * (edge - line), trim)
    _strip(s, line + 0.80 * (edge - line), edge, green)
    x, y = REST
    rails = [(LEDGE[0], LEDGE[1]), (LEDGE[0], -0.36), (LEDGE[0], -0.48), (LEDGE[0], y), (x, y), (x, FALKOSI_COCKPIT.floor_y)]
    for (xa, ya), (xb, yb), material in zip(rails[:-1], rails[1:], (dim, dark, dim, sill, dark), strict=True):
        s.both([np.array([xa, ya, front]), np.array([xb, yb, front]), np.array([xb, yb, AFT_Z]), np.array([xa, ya, AFT_Z])], material)
    lift = np.array([0.0, 0.003, 0.0])  # a dark pad let into the arm rest
    s.both([np.array([x + 0.05, y, -0.42]) + lift, np.array([LEDGE[0] - 0.06, y, -0.42]) + lift, np.array([LEDGE[0] - 0.06, y, 0.3]) + lift, np.array([x + 0.05, y, 0.3]) + lift], dark)


def _behind(s: _Shell, frame: np.ndarray, style: Style) -> None:
    """The roof behind the pane, the bulkhead with its plain panels, the floor and the seat's head rest."""
    green, dim, dark, sill = (style.material(m) for m in ("cockpit_red", "cockpit_red_dim", "cockpit_dark", "cockpit_sill"))
    floor = FALKOSI_COCKPIT.floor_y
    roof = frame[int(np.argmax(frame[:, 2])):]
    back = np.column_stack([roof[:, 0], roof[:, 1], np.full(len(roof), AFT_Z)])
    _strip(s, roof, back, green)
    middle = np.array([0.0, floor, AFT_Z])
    for a, b in zip(back[:-1], back[1:], strict=True):
        s.both([a, b, np.array([0.0, -0.2, AFT_Z])], sill)
    side = [back[0], np.array([back[0, 0], back[0, 1], AFT_Z]), np.array([LEDGE[0], LEDGE[1], AFT_Z]), np.array([LEDGE[0], floor, AFT_Z]), middle, np.array([0.0, -0.2, AFT_Z])]
    s.both([side[5], side[1], side[2]], sill)
    s.both([side[5], side[2], side[3]], dim)
    s.both([side[5], side[3], side[4]], dim)
    plate = AFT_Z - 0.004
    s.both([np.array([0.24, 0.12, plate]), np.array([0.62, 0.12, plate]), np.array([0.62, -0.18, plate]), np.array([0.24, -0.18, plate])], dim)
    front = _at_floor(_console_plane(FALKOSI_COCKPIT), 0.0, floor)[2]
    w = LEDGE[0]
    s.poly([np.array([-w, floor, front]), np.array([w, floor, front]), np.array([w, floor, AFT_Z]), np.array([-w, floor, AFT_Z])], dark)
    seat = style.material("cockpit_lamp")
    for x, y0, y1, z in ((0.15, -0.10, 0.16, 0.24), (0.26, -0.85, -0.12, 0.27)):
        s.poly([np.array([-x, y0, z]), np.array([x, y0, z]), np.array([x, y1, z]), np.array([-x, y1, z])], seat)
        s.both([np.array([x, y0, z]), np.array([x, y1, z]), np.array([x, y1, z + 0.1]), np.array([x, y0, z + 0.1])], seat)
        s.poly([np.array([-x, y1, z]), np.array([x, y1, z]), np.array([x, y1, z + 0.1]), np.array([-x, y1, z + 0.1])], seat)


def falkosi_cabin(eye: tuple[float, float, float] | np.ndarray, style: Style) -> Mesh:
    """The cabin's mesh at ``eye``: mirrored in x but for the lamps, its bent walls shaded as one."""
    s = _Shell()
    glass = INSIDE * rim()
    lip, frame = _framed(glass, LIP_M), _framed(glass, FRAME_M)
    _strip(s, glass, lip, style.material("cockpit_dark"))
    _strip(s, lip, frame, style.material("cockpit_red_dim"))
    _deck(s, frame, style)
    _console(s, FALKOSI_COCKPIT, style)
    _panel(s, style)
    _sides(s, frame, style)
    _behind(s, frame, style)
    flat = s.mesh()
    skin = skinned(flat.vertices[flat.faces], CREASE_DEG)
    whole = Mesh(skin.points, skin.faces, flat.face_material, flat.materials, vertex_normal=skin.normals)
    return whole.translated(np.asarray(eye, dtype=float))


__all__ = ["FALKOSI_COCKPIT", "falkosi_cabin", "falkosi_screens", "rim"]
