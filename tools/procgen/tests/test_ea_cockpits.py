"""The Earth civilians' cockpit interiors against the hulls they sit in (``parts/ea_cockpit_kit.py``): the pilot looks out through the ship's own
panes and nothing else, no piece of the hull shows inside the cabin, the middle of the view is open, and the three screens and the lamp row
stand where every cockpit has them. Reads the shared ``assets/generated`` build, as the cockpit view test does."""

from __future__ import annotations

import json
import re
import unittest
from dataclasses import dataclass
from functools import cache
from types import ModuleType

import numpy as np

from tools.procgen.core.obj import read_obj
from tools.procgen.parts import ea_atmo_cockpit, ea_shuttle_cabin, ea_shuttle_cockpit, ea_tender_cockpit, saturn_bridge, skylark_bridge
from tools.procgen.parts.cockpit import INDICATORS, cockpit_screens
from tools.procgen.tests.test_cockpit_views import FRUSTUM, REPO, ROOT


@dataclass(frozen=True)
class Cabin:
    part: ModuleType
    clear_m: float  # nothing of the hull stands this near in an opening
    panes: tuple[str, ...] = ("eac_canopy_glass",)  # the start of the names of the materials the pilot looks out through


FRAME = "eac_canopy_frame"  # the bars between the panes
# The tender's own arms and work lamps reach past its nose, in plain sight; the point of its nose is a small cap of the bars' paint.
CABINS = {
    "ea_atmo_shuttle": Cabin(ea_atmo_cockpit, 2.0),
    "ea_shuttle": Cabin(ea_shuttle_cockpit, 2.0),
    "ea_construction_tender": Cabin(ea_tender_cockpit, 0.3, ("eac_canopy_glass", FRAME)),
    "skylark_transport": Cabin(skylark_bridge, 2.0),
}
SATURNS = ("saturn_3_freighter", "saturn_4_tanker", "saturn_4_transport", "saturn_8_tanker", "saturn_8_transport")
# One bridge on all five; the upper edge of its window opening shows, 1.8 m out, along the top of the view.
CABINS |= {ship: Cabin(saturn_bridge, 1.5, ("eac_canopy_window",)) for ship in SATURNS}
SPHERE_RAYS = 3000
NEAR_M = 12.0  # farther pieces of a hull can neither glaze a cabin nor stand in it
BEYOND_M = 5.0  # what is seen through a slot is outside, not the slot's own chine


def sphere(count: int) -> np.ndarray:
    """Directions spread evenly all round the eye."""
    k = np.arange(count) + 0.5
    y, turn = 1.0 - 2.0 * k / count, k * np.pi * (3.0 - 5.0**0.5)
    r = np.sqrt(1.0 - y * y)
    return np.stack([r * np.cos(turn), y, r * np.sin(turn)], axis=1)


def nearest(tris: np.ndarray, rays: np.ndarray) -> np.ndarray:
    """Per ray from the origin, the distance to the nearest triangle, seen from either side (inf for none)."""
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    q = np.cross(-a, e1)
    out = np.full(len(rays), np.inf)
    with np.errstate(divide="ignore", invalid="ignore"):
        for k, d in enumerate(rays):
            p = np.cross(np.broadcast_to(d, e2.shape), e2)
            det = np.einsum("ij,ij->i", e1, p)
            u, v, t = -np.einsum("ij,ij->i", a, p) / det, q @ d / det, np.einsum("ij,ij->i", e2, q) / det
            hit = (np.abs(det) > 1e-14) & (u >= -1e-9) & (v >= -1e-9) & (u + v <= 1.0 + 1e-9) & (t > 1e-6)
            out[k] = t[hit].min(initial=np.inf)
    return out


@cache
def hardpoints(ship: str) -> dict:
    return json.loads((ROOT / ship / "hardpoints.json").read_text(encoding="utf-8"))


@cache
def hull(ship: str) -> tuple[np.ndarray, np.ndarray]:
    """The hull's triangles round the eye and the name of each one's material."""
    obj = read_obj(ROOT / ship / f"{ship}.obj")
    eye = np.array(hardpoints(ship)["cockpit_camera"]["position"])
    return np.asarray(obj.vertices)[np.asarray(obj.faces)] - eye, np.asarray(obj.face_materials)


@cache
def hull_near(ship: str) -> tuple[np.ndarray, np.ndarray]:
    """The part of ``hull`` whose triangles' boxes come within ``NEAR_M`` of the eye."""
    tris, names = hull(ship)
    gap = np.maximum(np.maximum(tris.min(axis=1), -tris.max(axis=1)), 0.0)
    near = np.linalg.norm(gap, axis=1) < NEAR_M
    return tris[near], names[near]


@cache
def cabin(ship: str) -> tuple[np.ndarray, np.ndarray]:
    part = CABINS[ship].part
    mesh = part.interior()
    return part.SCALE * mesh.vertices[mesh.faces], np.array([m.name for m in mesh.materials])[mesh.face_material]


class EaCockpitTests(unittest.TestCase):
    def test_the_game_draws_them(self) -> None:
        for ship in CABINS:
            with self.subTest(ship=ship):
                spec = (REPO / "assets" / "ships" / f"{ship}.tres").read_text(encoding="utf-8")
                self.assertRegex(spec, r"has_cockpit_interior = true")
                self.assertTrue((ROOT / ship / "cockpit_interior.obj").exists())

    def test_the_pilot_looks_out_through_the_ships_own_panes_only(self) -> None:
        for ship, entry in CABINS.items():
            with self.subTest(ship=ship):
                rays = sphere(SPHERE_RAYS)
                inside = nearest(cabin(ship)[0], rays)
                open_ = np.isinf(inside)
                self.assertGreater(int(open_.sum()), SPHERE_RAYS // 100, "there are windows")
                tris, names = hull_near(ship)
                pane = nearest(tris[[name.startswith(entry.panes) for name in names]], rays[open_])
                self.assertEqual(int(np.isinf(pane).sum()), 0, "every line of sight out of the cabin passes one of the hull's panes")
                drawn = tris[np.char.find(names.astype(str), "canopy") < 0]
                self.assertGreater(float(nearest(drawn, rays[open_]).min()), entry.clear_m, "and nothing of the hull stands close before it")

    def test_no_piece_of_the_hull_shows_in_the_cabin(self) -> None:
        """The game draws the hull round the interior but for its ``canopy`` surfaces."""
        for ship in CABINS:
            with self.subTest(ship=ship):
                rays = sphere(SPHERE_RAYS)
                tris, names = hull_near(ship)
                drawn = tris[np.char.find(names.astype(str), "canopy") < 0]
                inside, outside = nearest(cabin(ship)[0], rays), nearest(drawn, rays)
                through = np.isfinite(inside) & (outside < inside)
                self.assertEqual(int(through.sum()), 0, f"the hull stands before the interior toward {rays[through][:3].round(2).tolist()}")

    def test_the_middle_of_the_view_is_open(self) -> None:
        middle = FRUSTUM[(np.abs(FRUSTUM[:, 0] / FRUSTUM[:, 2]) < 0.35) & (np.abs(FRUSTUM[:, 1] / FRUSTUM[:, 2]) < 0.16)]
        for ship in CABINS:
            with self.subTest(ship=ship):
                self.assertTrue(np.isinf(nearest(cabin(ship)[0], middle)).all())

    def test_the_shuttles_ten_slots_are_open_to_the_eye(self) -> None:
        eye, middle = np.array(ea_shuttle_cabin.EYE), []
        for z0, z1 in ea_shuttle_cabin.SLOT_Z:
            x, y = np.mean(ea_shuttle_cabin.SLOT_FLOOR, axis=0)
            middle += [(side * x, y, 0.5 * (z0 + z1)) for side in (-1.0, 1.0)]
        rays = np.array(middle) - eye
        far = np.linalg.norm(rays, axis=1)
        rays /= far[:, None]
        self.assertTrue(np.isinf(nearest(cabin("ea_shuttle")[0], rays)).all(), "over the bulkhead, through each of the chines' slots")
        tris, names = hull("ea_shuttle")
        drawn = tris[np.char.find(names.astype(str), "canopy") < 0]
        self.assertTrue((nearest(drawn, rays) > far + BEYOND_M).all(), "and on: the hull there is the ship's own stern, further aft")

    def test_the_tenders_beams_lie_on_the_hulls_bars(self) -> None:
        tris, names = hull("ea_construction_tender")
        bars = tris[np.char.startswith(names.astype(str), FRAME)]
        bars = bars[bars[..., 2].min(axis=1) > -0.5]  # not the cap on the nose's point
        middles = bars.mean(axis=1)
        far = np.linalg.norm(middles, axis=1)
        inside = nearest(cabin("ea_construction_tender")[0], middles / far[:, None])
        self.assertGreater(len(bars), 100)
        self.assertGreater(float((inside < far).mean()), 0.99, "each bar seen from outside has its beam before it inside")

    def test_the_screens_and_lamps_stand_in_the_uniform_places(self) -> None:
        for ship, entry in CABINS.items():
            with self.subTest(ship=ship):
                eye, found = np.array(hardpoints(ship)["cockpit_camera"]["position"]), hardpoints(ship)["screens"]
                uniform = cockpit_screens(entry.part.SPEC, np.zeros(3))
                self.assertEqual(set(found), {"octagon", "left", "right"})
                for name, screen in found.items():
                    at, wanted = np.array(screen["center"]) - eye, np.array(uniform[name]["center"])
                    np.testing.assert_allclose(at / np.linalg.norm(at), wanted / np.linalg.norm(wanted), atol=2e-3)
                    np.testing.assert_allclose(np.array(screen["size"]) / np.linalg.norm(at), np.array(uniform[name]["size"]) / np.linalg.norm(wanted), atol=5e-3)
                    self.assertGreater(screen["texels_per_m"] * screen["size"][0], 440.0, "sharp however near the eye it stands")
                    self.assertTrue(np.isfinite(nearest(cabin(ship)[0], (at / np.linalg.norm(at))[None]))[0], "a screen has the dash behind it")
                lamps = {m.removeprefix("ef_cockpit_ind_") for m in cabin(ship)[1] if m.startswith("ef_cockpit_ind_")}
                self.assertEqual(lamps, set(INDICATORS))

    def test_the_game_knows_what_glows(self) -> None:
        from tools.procgen.parts import ea_cockpit_kit as kit

        text = (REPO / "src" / "rendering" / "mesh_materials.gd").read_text(encoding="utf-8")
        self.assertEqual(set(re.findall(r'"ec_cockpit_(\w+)": Color', text)), set(kit.GLOWING))
        self.assertIn('"ec_cockpit_"', text)

    def test_the_light_is_a_share(self) -> None:
        for ship, entry in CABINS.items():
            with self.subTest(ship=ship):
                mesh, light = entry.part.lit(np.zeros(3))
                self.assertEqual(light.shape, mesh.vertices.shape)
                self.assertTrue(((light >= 0.0) & (light <= 1.0)).all())


if __name__ == "__main__":
    unittest.main()
