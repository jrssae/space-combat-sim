"""``ea_aegis`` (400 m over its heat exchangers), its plasma turrets, and its missile pods (docs/assets-capital/ships/ea_aegis.md): closed solids
that make one hull, the outlines of the kit, pods and turrets with room to turn, shots clear of the hull, the loadout's guns on their seats, the
sections, the class budget and the two far meshes, and no flicker, bleed or place seen from behind."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ea_aegis as aegis
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.collision import Shape
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import ea_aegis_guns as guns
from tools.procgen.parts import ea_aegis_hull as hull
from tools.procgen.parts.ea_aegis_solids import MIDDLE_Z, UNIT_M, place, polar, way
from tools.procgen.parts.narn_station_solids import signed_volume
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import compare, hull_gates
from tools.refview.refview import read_stl

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 2.0, "cover_spacing": 4.0}
KIT = Path(__file__).resolve().parents[3] / "assets" / "source" / "ea_aegis"
KIT_BODY = ("gun", "collar", "body", "body_marks", "sensors", "waist", "waist_marks", "foot", "stud_port", "stud_starboard")
MIN_IOU = 0.9
CLEAR_M = 1.0  # a shot passes the hull no nearer than this, m
SWEEP = guns.POD_HALF * np.sqrt(2.0)  # how far a pod's corners reach from its stud as it turns, kit units


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def _parts() -> list[tuple[str, Mesh]]:
    return [(m.name, m.part.mesh) for m in aegis.modules()]


def _kit(name: str) -> np.ndarray:
    """A part of the kit in the drawing's frame: its x, its z, and its height over the foot."""
    t = read_stl(KIT / f"Aegis_Kit_{name}.stl")[0].astype(float)
    return np.stack([t[..., 0], t[..., 2], 158.4 - t[..., 1]], axis=-1)


def _put(tris: np.ndarray) -> np.ndarray:
    return place(tris.reshape(-1, 3)).reshape(-1, 3, 3)


def _within(shape: Shape, points: np.ndarray, clear: float) -> np.ndarray:
    """Which points come nearer than ``clear`` to a shape (or a little farther off, past its corners)."""
    if shape.faces is None:
        return shape.distance(points) < clear
    return (points @ shape.faces.normals.T - shape.faces.offsets).max(axis=1) < clear


def _at_rest(what: str) -> list[np.ndarray]:
    return [m.vertices[m.faces] for name, m in guns.at_rest(aegis.gun_style()) if name.startswith(what)]


class ShapeTests(unittest.TestCase):
    """The drawing itself, before any build."""

    def test_every_solid_is_closed_and_turned_outward(self) -> None:
        turning = {"house": guns.turret_house(), "barrel": guns.turret_barrel(), "pod": guns.pod_box(), "tubes": guns.pod_tubes()}
        for name, solids in {**hull.drawn(), **turning}.items():
            for k, tris in enumerate(solids.solids):
                self.assertGreater(signed_volume(tris), 0.0, f"{name} {k}")
                edges = np.round(np.concatenate([tris[:, [0, 1]], tris[:, [1, 2]], tris[:, [2, 0]]]), 4) + 0.0
                forth, back = ({tuple(e.reshape(-1)) for e in way_} for way_ in (edges, edges[:, ::-1]))
                self.assertEqual(forth, back, f"{name} {k}: every edge is shared by two faces")

    def test_it_is_one_hull_with_nothing_loose(self) -> None:
        self.assertEqual(hull_gates.one_hull([b for s in hull.drawn().values() for b in s.solids]), [])

    def test_it_measures_400_m_over_its_heat_exchangers(self) -> None:
        for k in (1, 2, 3):
            at = hull.drawn()[f"exchanger_{k}"].shells().reshape(-1, 3)
            self.assertAlmostEqual(2.0 * float(np.hypot(at[:, 0], at[:, 1]).max()), aegis.SPAN_M, delta=1.0)

    def test_the_outlines_are_the_kits(self) -> None:
        turned = np.radians(hull.PANELS[0] - 90.0)
        panel = _kit("Heat_radiator") + (0.0, hull.EXCHANGER_OUT, -24.0)
        face = lambda t: _put(np.stack([t @ (-np.sin(turned), np.cos(turned), 0.0), t @ (np.cos(turned), np.sin(turned), 0.0), t[..., 2]], axis=-1))  # noqa: E731
        ours = hull.drawn()["exchanger_1"].shells() / UNIT_M * (-1.0, 1.0, -1.0) + (0.0, 0.0, MIDDLE_Z)
        pod = _kit("misile_pod") - (38.5, 0.0, 36.5) + (hull.STUD_END + 0.5 * guns.POD_LONG, 0.0, hull.STUD_Z)
        flat = np.stack([panel[..., 1], panel[..., 0], panel[..., 2]], axis=-1)
        for what, kit, drawn, views in (
            ("body", _put(_kit("Platform_body")), np.concatenate([hull.drawn()[n].shells() for n in KIT_BODY] + _at_rest("plasma")), ("top", "side", "front")),
            ("pod", _put(pod), np.concatenate(_at_rest("torpedoes_port")), ("top", "side", "front")),
            ("heat exchanger's face", _put(flat), face(ours), ("top",)),
        ):
            found = compare.compare_shapes(kit, drawn, float(np.ptp(kit.reshape(-1, 3), axis=0).max()))
            for view in views:
                self.assertGreaterEqual(found.views[view].iou, MIN_IOU, f"{what}, {view}")

    def test_the_pods_turn_all_the_way_round_clear_of_everything(self) -> None:
        lo, hi = hull.STUD_END + 0.1, hull.STUD_END + guns.POD_LONG + 0.1
        for name, tris in [*((n, s.shells()) for n, s in hull.drawn().items()), *(("turret", t) for t in _at_rest("plasma"))]:
            at = np.unique(np.round(tris.reshape(-1, 3), 3), axis=0) / UNIT_M
            beside = np.abs(at[:, 0]) > lo
            if name.startswith("stud") or not beside.any():
                continue
            off = np.hypot(at[:, 1], MIDDLE_Z - at[:, 2] - hull.STUD_Z)
            self.assertFalse(bool((beside & (np.abs(at[:, 0]) < hi) & (off < SWEEP)).any()), name)

    def test_a_plasma_turrets_shots_clear_the_hull_the_pods_and_the_other_turrets(self) -> None:
        shapes = [s for m in aegis.modules() for s in m.shapes]
        steps = np.concatenate([np.arange(0.0, 60.0, 1.5), np.arange(60.0, 190.0, 4.0)]) + 2.0 * UNIT_M
        bearings = np.arange(-180.0, 180.0, 5.0)
        low = np.maximum(np.interp(bearings, *np.array(guns.FLOOR_DEG).T), guns.TILT_DEG[0])
        for turret in hull.TURRETS:
            pin, d = place(polar(hull.TURRET_R, turret, hull.SEAT_Z + guns.PIN_UP)), way(turret)
            ahead, up = np.array([-d[0], d[1], 0.0]), np.array([0.0, 0.0, -1.0])
            q = np.radians(np.repeat(bearings, 4))
            t = np.radians((low[:, None] + (guns.TILT_DEG[1] - low)[:, None] * np.array([0.0, 0.1, 0.4, 1.0])).reshape(-1))
            shots = (np.cos(q)[:, None] * ahead + np.sin(q)[:, None] * np.cross(up, ahead)) * np.cos(t)[:, None] + np.sin(t)[:, None] * up
            at = (pin + steps[None, :, None] * shots[:, None]).reshape(-1, 3)
            for shape in shapes:
                self.assertFalse(bool(_within(shape, at, CLEAR_M).any()), f"plasma turret at {turret:.0f}: {shape.name}")
            x, off = np.abs(at[:, 0]) / UNIT_M, np.hypot(at[:, 1] / UNIT_M, MIDDLE_Z - at[:, 2] / UNIT_M - hull.STUD_Z)
            self.assertFalse(bool(((x > hull.STUD_END) & (x < hull.STUD_END + guns.POD_LONG) & (off < SWEEP - 0.4)).any()), f"plasma turret at {turret:.0f}: a pod")
            for other in hull.TURRETS:
                if other != turret:
                    ball = place(polar(hull.TURRET_R, other, hull.SEAT_Z + guns.PIN_UP))
                    self.assertGreater(float(np.linalg.norm(at - ball, axis=1).min()), 3.0 * UNIT_M, f"{turret:.0f} past {other:.0f}")

    def test_a_pod_has_four_rows_of_tubes_and_two_that_fire(self) -> None:
        self.assertEqual(len(guns.TUBES_X) * len(guns.TUBES_Y), 24)
        self.assertEqual(len(guns.pod_muzzles()), 2)
        for x, y in guns.WORKING:
            self.assertIn(x, guns.TUBES_X)
            self.assertIn(y, guns.TUBES_Y)

    def test_no_part_is_buried_or_bleeds_through(self) -> None:
        self.assertEqual(hull_gates.bleed_scan(_parts()), [])

    def test_the_drawing_does_not_flicker(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": _parts()}), {"LOD0": []})


class BuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / aegis.ASSET_ID
        aegis.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.tris = glb_triangles(cls.dir / cls.mesh["file"])

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        kinds = {s["name"]: s["kind"] for s in self.manifest["sections"]}
        self.assertEqual({k: kinds[k] for k in ("collar", "body", "waist", "pod_port", "pod_starboard")}, {"collar": "bridge", "body": "reactor", "waist": "fuel", "pod_port": "magazine", "pod_starboard": "magazine"})
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.99)
        self.assertEqual(loadout.read()["hulls"][aegis.ASSET_ID]["heat_exchangers"]["sections"], [n for n in kinds if n.startswith("exchanger")])

    def test_its_guns_are_the_loadouts_and_stand_on_their_seats(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), aegis.ASSET_ID), [])
        self.assertEqual(sorted((w["name"], w["weapon"]) for w in self.hp["weapons"]),
                         [("cannon", guns.HEAVY), *((f"plasma_{k}", guns.PLASMA) for k in (1, 2, 3)), *((f"torpedoes_{s}", guns.TORPEDO) for s in ("port", "starboard"))])  # fmt: skip
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(self.hp.get("bays", []), [], "no crew, so no escape pods and no craft")

    def test_inside_the_cruiser_budget_with_far_meshes_that_hold(self) -> None:
        budget = self.manifest["budget"]
        maps = [aegis.ATLAS_PX], 1024, 0, [aegis.ATLAS_PX]
        self.assertEqual(over_budget(aegis.SHIP_CLASS, budget["triangles"], texture_mb(*maps), low_set_mb(*maps)), [])
        self.assertEqual([lod["triangles"] <= most for lod, most in zip(self.mesh["lods"], (8000, 2100), strict=True)], [True, True])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_the_files_the_game_draws_do_not_flicker_and_are_shut(self) -> None:
        near = [("file", soup(self.tris))]
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in self.mesh["lods"]]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far[:1], "far2": far[1:]}), {"LOD0": [], "far": [], "far2": []})
        self.assertEqual(hull_gates.see_through([self.tris]), [])


if __name__ == "__main__":
    unittest.main()
