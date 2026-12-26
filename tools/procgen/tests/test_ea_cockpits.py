"""The Earth civilians' cockpit interiors against the hulls they sit in (``parts/ea_cockpit_kit.py``): the pilot looks out through the ship's own
panes of glass and nothing else, and what is particular to each (the crew shuttle's slots, the tender's beams, the light). What holds for every
ship's cabin is checked in ``test_cockpit_views.py``. Reads the shared ``assets/generated`` build, as that test does."""

from __future__ import annotations

import json
import re
import unittest
from dataclasses import dataclass
from functools import cache
from types import ModuleType

import numpy as np

from tools.procgen.core.obj import read_obj
from tools.procgen.parts import ea_atmo_cockpit, ea_shuttle_cabin, ea_shuttle_cockpit, ea_tender_cockpit, panama_bridge, saturn_bridge, skylark_bridge
from tools.procgen.tests.cabin_view import first_hit, sphere
from tools.procgen.tests.test_cockpit_views import REPO, ROOT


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
    "ea_panama": Cabin(panama_bridge, 2.0, ("eac_canopy_hull",)),
}
SATURNS = ("saturn_3_freighter", "saturn_4_tanker", "saturn_4_transport", "saturn_8_tanker", "saturn_8_transport")
# One bridge on all five; the upper edge of its window opening shows, 1.8 m out, along the top of the view.
CABINS |= {ship: Cabin(saturn_bridge, 1.5, ("eac_canopy_window",)) for ship in SATURNS}
SPHERE_RAYS = 3000
NEAR_M = 12.0  # farther pieces of a hull can neither glaze a cabin nor stand in it
BEYOND_M = 5.0  # what is seen through a slot is outside, not the slot's own chine


def nearest(tris: np.ndarray, rays: np.ndarray) -> np.ndarray:
    """Per ray from the origin, the distance to the nearest triangle, seen from either side (inf for none)."""
    return first_hit(tris, rays)[0]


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
