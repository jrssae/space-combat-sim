"""What a pilot sees from a built ship's cabin, measured for the cockpit list (``test_cockpit_views.py``): rays from the eye against the
interior and the hull round it, and the screens and lamps as points on a 1080p screen. Every measure takes a ``CabinView``, so a test can
break one part of a good cabin and see the check fail."""

from __future__ import annotations

import json
import math
from dataclasses import dataclass, replace
from pathlib import Path

import numpy as np

from tools.procgen.core.cockpit_hull import CLEARED
from tools.procgen.core.obj import read_obj
from tools.procgen.parts.cockpit import INDICATORS

FOCAL_PX = 540.0 / math.tan(math.radians(37.5))  # the cockpit camera's 75 degrees, at 1080p
TEXELS_PER_M = 1200.0  # a screen that names no texels of its own (src/hud/cockpit_screens.gd)
LAMP = "ef_cockpit_ind_"
HULL_NEAR_M = 15.0  # farther parts of a hull can neither glaze a cabin nor stand in it
WIDE_RAD = math.radians(80.0)
BUNDLE = 0.15  # how far apart, on the unit sphere, rays may run that are looked up together


@dataclass(frozen=True)
class CabinView:
    """A cabin with the eye at the origin: its triangles, the hull's near it, each one's material, and the hardpoints' screens."""

    room: np.ndarray
    room_names: np.ndarray
    hull: np.ndarray
    hull_names: np.ndarray
    screens: dict[str, dict]

    def moved(self, by: tuple[float, float, float]) -> CabinView:
        """The same cabin with the eye moved by ``by``."""
        step = np.array(by)
        screens = {name: {**s, "center": np.array(s["center"]) - step} for name, s in self.screens.items()}
        return replace(self, room=self.room - step, hull=self.hull - step, screens=screens)

    def with_plate(self, material: str, half_m: float, away_m: float, x_m: float = 0.0, y_m: float = 0.0) -> CabinView:
        """The same cabin with one square of ``material`` standing before the eye."""
        a, b, c, d = (np.array([x_m + x * half_m, y_m + y * half_m, -away_m]) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1)))
        return replace(self, room=np.concatenate([self.room, [[a, b, c], [a, c, d]]]), room_names=np.append(self.room_names, [material] * 2))


def load(folder: Path) -> CabinView:
    asset = folder.name
    points = json.loads((folder / "hardpoints.json").read_text(encoding="utf-8"))
    eye = np.array(points["cockpit_camera"]["position"])

    def mesh(name: str) -> tuple[np.ndarray, np.ndarray]:
        obj = read_obj(folder / name)
        return np.asarray(obj.vertices)[np.asarray(obj.faces)] - eye, np.asarray(obj.face_materials).astype(str)

    room, room_names = mesh("cockpit_interior.obj")
    hull, hull_names = mesh(f"{asset}.obj")
    near = np.linalg.norm(np.maximum(np.maximum(hull.min(axis=1), -hull.max(axis=1)), 0.0), axis=1) < HULL_NEAR_M
    screens = {name: {**s, "center": np.array(s["center"]) - eye} for name, s in points.get("screens", {}).items()}
    return CabinView(room, room_names, hull[near], hull_names[near], screens)


def first_hit(tris: np.ndarray, rays: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Per ray from the origin, how far the first triangle is, seen from either side, and which one (inf and -1 for none)."""
    far, which = np.full(len(rays), np.inf), np.full(len(rays), -1)
    if len(tris) == 0 or len(rays) == 0:
        return far, which
    corners = tris / np.maximum(np.linalg.norm(tris, axis=2, keepdims=True), 1e-12)
    middle = corners.sum(axis=1)
    middle /= np.maximum(np.linalg.norm(middle, axis=1, keepdims=True), 1e-12)
    spread = np.arccos(np.clip(np.einsum("tcj,tj->tc", corners, middle).min(axis=1), -1.0, 1.0)) + 1e-4
    spread[spread > WIDE_RAD] = np.pi  # it stands so wide round the eye that every ray has to be tried
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    q = np.cross(-a, e1)
    top = np.einsum("ij,ij->i", e2, q)
    # Rays that run close together share the triangles that stand their way.
    _, bundle = np.unique(np.floor(rays / BUNDLE), axis=0, return_inverse=True)
    for own in np.split(np.argsort(bundle, kind="stable"), np.cumsum(np.bincount(bundle.ravel()))[:-1]):
        axis = rays[own].sum(axis=0)
        axis /= np.linalg.norm(axis)
        width = math.acos(min(1.0, float((rays[own] @ axis).min())))
        way = np.flatnonzero(middle @ axis >= np.cos(np.minimum(spread + width, np.pi)))
        ray, tri = np.nonzero(rays[own] @ middle[way].T >= np.cos(spread[way]))
        ray, tri = own[ray], way[tri]
        d = rays[ray]
        p = np.cross(d, e2[tri])
        with np.errstate(divide="ignore", invalid="ignore"):
            det = np.einsum("ij,ij->i", e1[tri], p)
            u, v, t = -np.einsum("ij,ij->i", a[tri], p) / det, np.einsum("ij,ij->i", d, q[tri]) / det, top[tri] / det
            met = (np.abs(det) > 1e-14) & (u >= -1e-9) & (v >= -1e-9) & (u + v <= 1.0 + 1e-9) & (t > 1e-6)
        ray, tri, t = ray[met], tri[met], t[met]
        order = np.argsort(-t, kind="stable")  # the nearest is written last
        far[ray[order]], which[ray[order]] = t[order], tri[order]
    return far, which


def sphere(count: int) -> np.ndarray:
    """Directions spread evenly all round the eye."""
    k = np.arange(count) + 0.5
    y, turn = 1.0 - 2.0 * k / count, k * np.pi * (3.0 - 5.0**0.5)
    r = np.sqrt(1.0 - y * y)
    return np.stack([r * np.cos(turn), y, r * np.sin(turn)], axis=1)


def through(points_px: np.ndarray) -> np.ndarray:
    """Unit rays through points on a 1080p screen, from its middle with Y up."""
    points = np.asarray(points_px, dtype=float).reshape(-1, 2)
    rays = np.column_stack([points / FOCAL_PX, -np.ones(len(points))])
    return rays / np.linalg.norm(rays, axis=1, keepdims=True)


def on_screen(points: np.ndarray) -> np.ndarray:
    return FOCAL_PX * points[..., :2] / -points[..., 2:]


def grid_px(half_x: float, half_y: float, step: float) -> np.ndarray:
    """Points over the middle ``half_x`` by ``half_y`` pixels of the screen."""
    xs, ys = np.arange(-half_x + 0.5 * step, half_x, step), np.arange(-half_y + 0.5 * step, half_y, step)
    return np.stack(np.meshgrid(xs, ys), axis=-1).reshape(-1, 2)


def is_cleared(names: np.ndarray) -> np.ndarray:
    """Which hull materials the cockpit view leaves out (``core/cockpit_hull.py``)."""
    return np.char.find(names, CLEARED) >= 0


@dataclass(frozen=True)
class Screen:
    """A screen as the pilot sees it."""

    at_px: tuple[float, float]
    size_px: tuple[float, float]  # as it would stand square to the eye
    texels_per_px: float
    facing: float  # the cosine between its face and the line to the eye


def screens_seen(view: CabinView) -> dict[str, Screen]:
    out = {}
    for name, s in view.screens.items():
        away = float(np.linalg.norm(s["center"]))
        at = on_screen(np.asarray(s["center"]))
        size = FOCAL_PX * np.array(s["size"]) / away
        texels = float(s.get("texels_per_m", TEXELS_PER_M)) * away / FOCAL_PX
        out[name] = Screen((float(at[0]), float(at[1])), (float(size[0]), float(size[1])), texels, float(-np.dot(s["normal"], s["center"]) / away))
    return out


def lamps_seen(view: CabinView) -> dict[str, tuple[float, float]]:
    """Where each state lamp's middle stands on the screen, of those that are in plain sight."""
    out = {}
    for lamp in INDICATORS:
        own = view.room_names == LAMP + lamp
        if not own.any():
            continue
        faces = view.room[own]
        middles = faces.mean(axis=1)
        which = first_hit(view.room, middles / np.linalg.norm(middles, axis=1, keepdims=True))[1]
        if (own[which] & (which >= 0)).mean() > 0.5:  # a lamp may have a back
            at = on_screen(faces.reshape(-1, 3))
            middle = 0.5 * (at.min(axis=0) + at.max(axis=0))
            out[lamp] = (float(middle[0]), float(middle[1]))
    return out


# --- the list ----------------------------------------------------------------------------------------
# One function per point: what is wrong with the cabin there, nothing for a good one. The limits come from the Starfury's cockpit, the bar.

ALL_ROUND = 3000  # looks all round the eye
IN_FACE_M = 0.08  # nothing nearer the pilot's eye than this
OPEN_ALL_ROUND = (0.03, 0.35)  # the share of all looks that leave through the windows
GLASSHOUSE_OPEN = 0.55  # the most in a cabin glazed overhead and behind the pilot too
HULL_CLEAR_M = 0.5  # no other part of the hull this near in a window
MIDDLE_PX = (150.0, 100.0)  # half the box round the crosshair that every cabin leaves open
OPEN_AHEAD = 0.18  # the least share of the whole screen that looks out


@dataclass(frozen=True)
class Layout:
    """Where the screens and the state lamps stand on the pilot's screen, and how large each screen is there."""

    at_px: dict[str, tuple[float, float]]
    size_px: dict[str, tuple[float, float]]
    lamps_px: dict[str, tuple[float, float]]


# The Starfury's row: the ship's own panel left, the radar in the middle, the target's right, the lamps along the radar's upper rim.
ROW = Layout({"left": (-468.6, -347.2), "octagon": (0.0, -335.2), "right": (468.6, -347.2)},
             {"left": (309.0, 225.0), "octagon": (341.0, 259.0), "right": (309.0, 225.0)},
             {"assist": (-59.0, -174.3), "guns": (-19.7, -174.3), "lights": (19.6, -174.3), "track": (58.9, -174.3)})
# The same order set into the ring of a Minbari window, the lamps four of the ring's light segments.
RING = Layout({"left": (-592.0, -328.0), "octagon": (0.0, -392.0), "right": (592.0, -328.0)},
              {"left": (274.0, 199.0), "octagon": (288.0, 218.0), "right": (274.0, 199.0)},
              {"assist": (-274.8, -244.7), "guns": (-225.3, -283.8), "lights": (225.3, -283.8), "track": (274.8, -244.7)})
LAYOUT_PX = 3.0
SHARP = 1.2  # a screen's texels for each pixel it covers: under one, its text blurs
DASH_BEHIND_M = 0.03
LAMP_BRIGHT = 0.89  # a lit white state lamp's luminance: nothing else in the cabin outshines it
GLOWS = ("glow", "lamp", "light", "throat", "nozzle")  # hull surfaces that shine, by their material's name


def eye_faults(view: CabinView, glasshouse: bool = False) -> list[str]:
    """Point 1: the eye sits in a closed cabin and looks out through the ship's own windows only. ``glasshouse``: glazed all round over the sills."""
    out, rays = [], sphere(ALL_ROUND)
    wall, _ = first_hit(view.room, rays)
    out_of = np.isinf(wall)
    low, high = OPEN_ALL_ROUND[0], GLASSHOUSE_OPEN if glasshouse else OPEN_ALL_ROUND[1]
    if not low <= out_of.mean() <= high:
        out.append(f"{out_of.mean():.0%} of the looks all round leave the cabin")
    if wall.min() < IN_FACE_M:
        out.append(f"a part of the cabin {wall.min():.2f} m from the eye")
    cleared = is_cleared(view.hull_names)
    drawn, _ = first_hit(view.hull[~cleared], rays)
    if (through_wall := int((~out_of & (drawn < wall)).sum())) > 0:
        out.append(f"the hull stands before the cabin's walls in {through_wall} looks")
    if out_of.any():
        if cleared.any():
            missed = int(np.isinf(first_hit(view.hull[cleared], rays[out_of])[0]).sum())
            if missed:
                out.append(f"{missed} looks out pass none of the hull's windows")
        elif np.isinf(drawn[~out_of]).mean() > 0.05:  # a hull whose file leaves its glass out: the window is the hole in it
            out.append("the hull does not close round the cabin")
        if drawn[out_of].min() < HULL_CLEAR_M:
            out.append(f"a part of the hull {drawn[out_of].min():.2f} m off in a window")
    return out


def window_faults(view: CabinView, open_above: bool = False) -> list[str]:
    """Point 2: the middle of the view is open, much of the rest looks out, and the cabin's own frame stands round it
    (``open_above``: its pane runs on over the pilot's head)."""
    out = []
    middle = grid_px(*MIDDLE_PX, 20.0)
    blocked = int(np.isfinite(first_hit(view.room, through(middle))[0]).sum())
    if blocked:
        out.append(f"the cabin hides {blocked} of {len(middle)} looks at the middle")
    points = grid_px(960.0, 540.0, 40.0)
    seen = np.isfinite(first_hit(view.room, through(points))[0])
    if (~seen).mean() < OPEN_AHEAD:
        out.append(f"only {(~seen).mean():.0%} of the screen looks out")
    x, y = points.T
    for name, edge in (("top", y > 500.0), ("left", x < -920.0), ("right", x > 920.0)):
        if not seen[edge].any() and not (name == "top" and open_above):
            out.append(f"no frame at the {name} of the view")
    return out


def dash_faults(view: CabinView, layout: Layout = ROW) -> list[str]:
    """Points 3 and 4: a dash below holds the three screens and the lamp row in the uniform places, sharp and facing the pilot."""
    out, screens = [], screens_seen(view)
    if set(screens) != set(layout.at_px):
        return [f"screens {sorted(screens)}"]
    for name, screen in screens.items():
        off = math.dist(screen.at_px, layout.at_px[name])
        if off > LAYOUT_PX:
            out.append(f"{name} screen {off:.0f} px from its place")
        if max(abs(a - b) for a, b in zip(screen.size_px, layout.size_px[name], strict=True)) > LAYOUT_PX:
            out.append(f"{name} screen {screen.size_px[0]:.0f} by {screen.size_px[1]:.0f} px, so its text is not the uniform size")
        if screen.texels_per_px < SHARP:
            out.append(f"{name} screen {screen.texels_per_px:.2f} texels a pixel")
        if screen.facing < 0.7:
            out.append(f"{name} screen turned away from the pilot")
        center = np.asarray(view.screens[name]["center"])
        away = float(np.linalg.norm(center))
        behind = float(first_hit(view.room, center[None] / away)[0][0]) - away
        if behind < 0.0:
            out.append(f"the cabin hides the {name} screen")
        elif behind > DASH_BEHIND_M:
            out.append(f"no dash behind the {name} screen")
    lamps = lamps_seen(view)
    for name, place in layout.lamps_px.items():
        if name not in lamps:
            out.append(f"no {name} lamp in sight")
        elif math.dist(lamps[name], place) > LAYOUT_PX:
            out.append(f"{name} lamp {math.dist(lamps[name], place):.0f} px from its place")
    return out


def glow_faults(view: CabinView, brightness: dict[str, float]) -> list[str]:
    """Point 5: ahead of the pilot no part of the cabin outshines a lit state lamp, and no part of the hull seen through a window glows.
    ``brightness`` is what a cabin's materials shine with of their own."""
    rays = through(grid_px(960.0, 540.0, 10.0))
    wall, which = first_hit(view.room, rays)
    seen = np.unique(view.room_names[which[which >= 0]])
    out = [f"{name} outshines the state lamps ({brightness[name]:.2f})" for name in seen if brightness.get(name, 0.0) > LAMP_BRIGHT]
    drawn = ~is_cleared(view.hull_names)
    _, hull = first_hit(view.hull[drawn], rays[np.isinf(wall)])
    names = np.unique(view.hull_names[drawn][hull[hull >= 0]])
    return out + [f"{name} of the hull in the window" for name in names if any(word in name for word in GLOWS)]
