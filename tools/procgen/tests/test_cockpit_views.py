"""Every free-flight ship's cockpit view against its generated hull (M10-T97, after T100 made them all flyable): nothing of the
hull is drawn within the camera's near plane, no part of the hull right by the eye hides the view ahead, and the hull close by
leaves most of the view open. The game draws the hull single-sided, so only faces turned towards the eye are seen; a ray's view is the nearest of those.
A ship with an interior is held to what the game shows there (``core/cockpit_hull.py``): the surfaces named "canopy" left out, the others from both sides, and
none of it where the interior stands before it.
Then the cockpit list for every fighter and small civilian: the points that can be measured, by ``cabin_view.py``. Its sixth point,
the frame's shape and the colors, is judged by eye.
Reads the shared ``assets/generated`` build, as the bay clearance test does."""

from __future__ import annotations

import json
import math
import re
import unittest
from dataclasses import replace
from functools import cache
from pathlib import Path

import numpy as np

from tools.procgen.core.obj import read_obj
from tools.procgen.tests import cabin_view
from tools.procgen.tests.cabin_view import CabinView, first_hit

REPO = Path(__file__).resolve().parents[3]
ROOT = REPO / "assets" / "generated"
SHIPS_GD = REPO / "src" / "game" / "free_flight_ships.gd"
CATALOGUE = REPO / "data" / "ships" / "catalogue.json"
MATERIALS_GD = REPO / "src" / "rendering" / "mesh_materials.gd"
# A civilian as big as a liner (capital ships get no cockpit, Q253), and living ships whose pilot sees out through their own skin.
NO_CABIN = {"ea_panama", "vorlon_fighter", "shadow_fighter"}
# Ships whose cabin is still being built; one that has its cabin is checked whether or not it stands here, so its line can just go.
AWAITED = {
    "drazi_sky_serpent",
}
SPECS = {"raider_fighter": "raider_delta_v"}  # the ships whose spec has a name of its own
RING_LAYOUT = {"minbari_nial", "minbari_flyer"}  # their screens are set into the ring of a round window
OPEN_ABOVE = {"brakiri_falkosi", "ea_thunderbolt"}  # glass from the dash to over the pilot's head
GLASSHOUSES = {"ea_thunderbolt"}  # glazed overhead and behind the pilot too
# Faults of a look that is agreed, left until it changes, by words of their text; a line that is no longer true fails, so it goes with its fault.
KNOWN = {
    # A sliver of the wing's root through the side sill.
    "starfury_aurora": ("the hull stands before the cabin's walls in 5 looks",),
}
NEAR_M = 0.05  # the cockpit camera's near plane (src/camera/camera_rig.tscn)
NEAR_MARGIN_M = 0.1  # nothing seen closer than this, so a free-look turn never clips a face
AHEAD_HALF_DEG = 15.0  # the middle of the view, where the pilot aims
AHEAD_CLEAR_M = 1.0  # no hull this close in the middle of the view: farther off it is the nose, which a pilot does see
NEARBY_M, NEARBY_SHARE = 3.0, 0.5  # the hull within this reach fills at most this share of the view and of its middle
FOV_DEG, ASPECT = 75.0, 16.0 / 9.0  # the cockpit camera's vertical field of view, at the captures' aspect


def free_flight_ships() -> list[str]:
    """The ship types in `FreeFlightShips.SHIPS`, in menu order."""
    return re.findall(r'\{"type": &"(\w+)"', SHIPS_GD.read_text(encoding="utf-8"))


def small_ships() -> list[str]:
    """The fighters and small civilians the player may fly: each gets a cabin."""
    roles = {ship["id"]: ship["role"] for ship in json.loads(CATALOGUE.read_text(encoding="utf-8"))["ships"]}
    return [ship for ship in free_flight_ships() if roles[ship] != "capital" and ship not in NO_CABIN]


def cabins() -> list[str]:
    return [ship for ship in small_ships() if has_interior(ship) or ship not in AWAITED]


def has_interior(asset_id: str) -> bool:
    return (ROOT / asset_id / "cockpit_interior.obj").exists()


@cache
def hull(asset_id: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The generated hull's triangles (corners a, b, c) and the eye, in the game's frame."""
    obj = read_obj(ROOT / asset_id / f"{asset_id}.obj")
    tri = np.asarray(obj.vertices, dtype=float)[np.asarray(obj.faces)]
    if has_interior(asset_id):
        tri = tri[np.array(["canopy" not in name for name in obj.face_materials])]
    eye = np.array(json.loads((ROOT / asset_id / "hardpoints.json").read_text())["cockpit_camera"]["position"], dtype=float)
    return tri, eye, tri.mean(axis=1)


def view_rays(half_x_deg: float, half_y_deg: float, nx: int, ny: int) -> np.ndarray:
    """A grid of unit directions over a view looking down -Z."""
    xs = np.linspace(-1.0, 1.0, nx) * math.tan(math.radians(half_x_deg))
    ys = np.linspace(-1.0, 1.0, ny) * math.tan(math.radians(half_y_deg))
    d = np.array([[x, y, -1.0] for y in ys for x in xs])
    return d / np.linalg.norm(d, axis=1, keepdims=True)


FRUSTUM = view_rays(math.degrees(math.atan(math.tan(math.radians(FOV_DEG / 2.0)) * ASPECT)), FOV_DEG / 2.0, 17, 11)
AHEAD = view_rays(AHEAD_HALF_DEG, AHEAD_HALF_DEG, 9, 9)


def nearest_seen(asset_id: str, rays: np.ndarray, within_m: float) -> np.ndarray:
    """Per ray, the distance to the nearest face the eye sees within ``within_m`` (inf for none)."""
    tri, eye, centre = hull(asset_id)
    radius = np.linalg.norm(tri - centre[:, None, :], axis=2).max(axis=1)
    near = tri[np.linalg.norm(centre - eye, axis=1) - radius < within_m] - eye
    if not has_interior(asset_id):
        near = near[np.einsum("ij,ij->i", np.cross(near[:, 1] - near[:, 0], near[:, 2] - near[:, 0]), near[:, 0]) < 0.0]
    seen = first_hit(near, rays)[0]
    seen[seen >= within_m] = np.inf
    if has_interior(asset_id):
        met = np.flatnonzero(np.isfinite(seen))
        walls = first_hit(cabin(asset_id).room, rays[met])[0]
        seen[met[walls < seen[met]]] = np.inf
    return seen


@cache
def cabin(ship: str) -> CabinView:
    return cabin_view.load(ROOT / ship)


def luminance(srgb: tuple[float, ...]) -> float:
    linear = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in srgb]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


@cache
def brightness(ship: str) -> dict[str, float]:
    """What the surfaces of a ship's cabin shine with of their own (``MeshMaterials``): their glow, or their paint where nothing lights them."""
    text = MATERIALS_GD.read_text(encoding="utf-8")
    out = {name: luminance(tuple(float(v) for v in rgb.split(","))) for name, rgb in re.findall(r'"(\w+)": Color\(([\d., ]+)\)', text)}
    unlit = re.findall(r'"(\w+)"', re.search(r"COCKPIT_UNLIT: Array\[String\] = \[(.*?)\]", text, re.DOTALL)[1])
    paints = re.findall(r"newmtl (\w+)\n(?:K[as] .*\n)*Kd (.*)\n", (ROOT / ship / "cockpit_interior.mtl").read_text(encoding="utf-8"))
    return out | {name: luminance(tuple(float(v) for v in kd.split())) for name, kd in paints if name in unlit}


@cache
def faults(ship: str) -> dict[str, list[str]]:
    """What is wrong with a ship's cabin, by the list's points."""
    view = cabin(ship)
    return {
        "eye": cabin_view.eye_faults(view, ship in GLASSHOUSES),
        "windows": cabin_view.window_faults(view, ship in OPEN_ABOVE),
        "dash": cabin_view.dash_faults(view, cabin_view.RING if ship in RING_LAYOUT else cabin_view.ROW),
        "glow": cabin_view.glow_faults(view, brightness(ship)),
    }


class CockpitListTests(unittest.TestCase):
    """The cockpit list, a check to a point; each has a control that breaks a good cabin and sees the check fail."""

    GOOD = "ea_thunderbolt"

    def test_every_small_ship_has_a_cabin_or_is_awaited(self) -> None:
        self.assertGreaterEqual(len(cabins()), 20)
        self.assertLessEqual(AWAITED | NO_CABIN, set(free_flight_ships()))
        for ship in cabins():
            with self.subTest(ship=ship):
                spec = REPO / "assets" / "ships" / f"{SPECS.get(ship, ship)}.tres"
                self.assertNotIn("has_cockpit_interior = false", spec.read_text(encoding="utf-8"), "the game draws it")

    def test_every_cabin_passes_the_list(self) -> None:
        for ship in cabins():
            with self.subTest(ship=ship):
                self.assertTrue(has_interior(ship), "a fighter or small civilian needs a cabin")
                known = KNOWN.get(ship, ())
                found = {point: [fault for fault in own if not fault.startswith(known)] for point, own in faults(ship).items()}
                self.assertEqual(found, {"eye": [], "windows": [], "dash": [], "glow": []})

    def test_the_known_faults_are_still_there(self) -> None:
        for ship, known in KNOWN.items():
            every = [fault for own in faults(ship).values() for fault in own]
            for words in known:
                with self.subTest(ship=ship, known=words):
                    self.assert_fault(every, words)

    def assert_fault(self, faults: list[str], words: str) -> None:
        self.assertTrue(any(words in fault for fault in faults), f"no '{words}' in {faults}")

    def test_the_eye_check_fails_outside_the_cabin_and_behind_a_wall_of_hull(self) -> None:
        good = cabin(self.GOOD)
        self.assert_fault(cabin_view.eye_faults(good.moved((0.0, 3.0, 0.0))), "leave the cabin")
        self.assert_fault(cabin_view.eye_faults(replace(good, hull_names=np.full(len(good.hull), "ef_hull"))), "a part of the hull")
        glass = cabin_view.is_cleared(good.hull_names)
        keep = ~glass
        keep[np.flatnonzero(glass)[0]] = True
        shut = replace(good, hull=good.hull[keep], hull_names=good.hull_names[keep])
        self.assert_fault(cabin_view.eye_faults(shut), "none of the hull's windows")
        inside = replace(good, hull=np.concatenate([good.hull, 0.5 * good.room[:200]]), hull_names=np.append(good.hull_names, ["ef_hull"] * 200))
        self.assert_fault(cabin_view.eye_faults(inside), "before the cabin's walls")

    def test_the_window_check_fails_for_a_bar_across_the_middle_and_for_no_frame(self) -> None:
        good = cabin(self.GOOD)
        self.assert_fault(cabin_view.window_faults(good.with_plate("bar", 0.03, 0.5)), "looks at the middle")
        self.assert_fault(cabin_view.window_faults(good.with_plate("wall", 2.0, 0.9)), "looks out")
        bare = replace(good, room=good.room[:0], room_names=good.room_names[:0])
        self.assert_fault(cabin_view.window_faults(bare), "no frame at the top")

    def test_the_dash_check_fails_for_a_moved_small_blurred_or_floating_screen_and_a_lost_lamp(self) -> None:
        good = cabin(self.GOOD)
        for key, value, words in (("center", np.array([0.9, -0.4, -0.8]), "from its place"), ("size", [0.2, 0.15], "not the uniform size"),
                ("texels_per_m", 500.0, "texels a pixel"), ("normal", [0.0, 1.0, 0.0], "turned away")):
            broken = replace(good, screens={**good.screens, "right": {**good.screens["right"], key: value}})
            self.assert_fault(cabin_view.dash_faults(broken), words)
        self.assert_fault(cabin_view.dash_faults(replace(good, screens={})), "screens []")
        self.assert_fault(cabin_view.dash_faults(good.with_plate("bar", 0.05, 0.3, y_m=-0.142)), "hides the octagon")
        lost = good.room_names != cabin_view.LAMP + "guns"
        self.assert_fault(cabin_view.dash_faults(replace(good, room=good.room[lost], room_names=good.room_names[lost])), "no guns lamp")
        bare = replace(good, room=good.room[:0], room_names=good.room_names[:0])
        self.assert_fault(cabin_view.dash_faults(bare), "no dash behind")

    def test_the_glow_check_fails_for_a_bright_lamp_and_a_glowing_hull(self) -> None:
        good = cabin(self.GOOD)
        self.assert_fault(cabin_view.glow_faults(good.with_plate("beacon", 0.02, 0.5, x_m=0.2), {"beacon": 1.0}), "beacon outshines")
        away = np.array([[[-1.0, -1.0, -5.0], [1.0, -1.0, -5.0], [0.0, 1.0, -5.0]]])
        lit = replace(good, hull=np.concatenate([good.hull, away]), hull_names=np.append(good.hull_names, "ef_nozzle_glow"))
        self.assert_fault(cabin_view.glow_faults(lit, {}), "ef_nozzle_glow of the hull")
        self.assert_fault(cabin_view.glow_faults(cabin("starfury_aurora"), {**brightness("starfury_aurora"), "ef_cockpit_lamp": 1.0}), "ef_cockpit_lamp")


class CockpitViewTests(unittest.TestCase):
    def test_the_list_is_read(self) -> None:
        ships = free_flight_ships()
        self.assertIn("starfury_aurora", ships)
        self.assertGreaterEqual(len(ships), 20)

    def test_nothing_is_drawn_inside_the_near_plane(self) -> None:
        for ship in free_flight_ships():
            with self.subTest(ship=ship):
                seen = nearest_seen(ship, FRUSTUM, NEAR_MARGIN_M)
                self.assertGreater(float(seen.min()), NEAR_MARGIN_M, f"a face {seen.min():.3f} m from the eye (near plane {NEAR_M} m)")

    def test_no_hull_by_the_eye_hides_the_view_ahead(self) -> None:
        for ship in free_flight_ships():
            with self.subTest(ship=ship):
                seen = nearest_seen(ship, AHEAD, AHEAD_CLEAR_M)
                blocked = int(np.isfinite(seen).sum())
                self.assertEqual(blocked, 0, f"{blocked} of {len(AHEAD)} rays ahead meet the hull, the nearest at {seen.min():.2f} m")

    def test_the_hull_close_by_leaves_most_of_the_view_open(self) -> None:
        for ship in free_flight_ships():
            with self.subTest(ship=ship):
                for name, rays in (("view", FRUSTUM), ("middle", AHEAD)):
                    share = float(np.isfinite(nearest_seen(ship, rays, NEARBY_M)).mean())
                    self.assertLessEqual(share, NEARBY_SHARE, f"the hull within {NEARBY_M} m fills {share:.0%} of the {name}")


if __name__ == "__main__":
    unittest.main()
