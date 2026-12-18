"""The defense grid's bays cut into the reference station (``parts/station_ref_grid_bays.py``): on a toy plate, the turrets' own
housings, and, where the station is built here, every mount of ``data/station/grid_mounts.json`` open in its skin with its stowed
turret no more than 2 m out of it."""

from __future__ import annotations

import importlib
import json
import unittest

import numpy as np

from tools.procgen.assets import babylon5_station_ref as station
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import DEFAULT_OUT_ROOT
from tools.procgen.parts import station_ref as ref
from tools.procgen.parts import station_ref_grid_bays as gb

HALF = 200.0  # the toy plate's half size


def plate(y: float = 0.0) -> ref.Faces:
    """A flat square of two triangles at height ``y``, facing up."""
    c = np.array([[-HALF, y, -HALF], [HALF, y, -HALF], [HALF, y, HALF], [-HALF, y, HALF]])
    tris = np.array([[c[0], c[2], c[1]], [c[0], c[3], c[2]]])
    return ref.Faces(tris, np.tile([0.0, 1.0, 0.0], (2, 3, 1)), np.zeros((2, 3, 2)), np.zeros(2, dtype=np.int64))


def area(faces: ref.Faces) -> float:
    p = faces.positions
    return float(0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1).sum())


def toy_mount(kind: str, skin_y: float = 0.0) -> dict:
    """A mount of ``kind`` set into the toy plate: a deck bay facing up, a casemate back-mounted with its door up."""
    bay = gb.BAYS[kind]
    if bay.mouth == "top":
        return {"name": "toy", "kind": kind, "body": "frame", "position": [0.0, skin_y - bay.skin_m, 0.0], "up": [0.0, 1.0, 0.0],
                "forward": [0.0, 0.0, -1.0]}
    return {"name": "toy", "kind": kind, "body": "frame", "position": [0.0, skin_y + bay.skin_m, 0.0], "up": [1.0, 0.0, 0.0],
            "forward": [0.0, 1.0, 0.0]}


def outline_area(kind: str) -> float:
    a0, a1, b0, b1 = gb.BAYS[kind].outline
    return (a1 - a0) * (b1 - b0)


class ToyTests(unittest.TestCase):
    def test_every_kind_opens_its_outline_in_a_plate(self) -> None:
        for kind in gb.BAYS:
            with self.subTest(kind=kind):
                mount = toy_mount(kind)
                self.assertGreater(gb.skin_left(plate(), mount), 0)
                opened, report = gb.open_bays(plate(), [mount])
                self.assertEqual(gb.skin_left(opened, mount), 0)
                skin = opened.normals.mean(axis=1)[:, 1] > 0.5
                kept = ref.Faces(opened.positions[skin], opened.normals[skin], opened.uvs[skin], opened.home[skin])
                self.assertAlmostEqual(area(kept), (2.0 * HALF) ** 2 - outline_area(kind), delta=0.5)
                self.assertEqual(report[0]["rim_missing"], 0)

    def test_the_opening_sits_on_the_mounts_outline(self) -> None:
        for kind in gb.BAYS:
            with self.subTest(kind=kind):
                mount = toy_mount(kind)
                abn, origin, bay = gb.mouth_frame(mount)
                self.assertAlmostEqual(float(origin[1]), 0.0, places=6)
                self.assertAlmostEqual(float(abn[2][1]), 1.0, places=6)

    def test_a_collar_rises_from_a_sunk_housing_to_the_skin(self) -> None:
        for kind in gb.BAYS:
            with self.subTest(kind=kind):
                opened, _ = gb.open_bays(plate(), [toy_mount(kind)])
                walls = np.abs(opened.normals.mean(axis=1)[:, 1]) < 0.5
                floor = gb.rim_height(gb.BAYS[kind])
                if floor >= 0.0:
                    self.assertFalse(walls.any())
                    continue
                ys = opened.positions[walls][..., 1]
                self.assertAlmostEqual(float(ys.min()), floor, places=6)
                self.assertGreater(float(ys.max()), 0.0)
                # each wall faces the opening's middle
                a0, a1, b0, b1 = gb.BAYS[kind].outline
                abn, origin, _ = gb.mouth_frame(toy_mount(kind))
                middle = origin + np.array([0.5 * (a0 + a1), 0.5 * (b0 + b1)]) @ abn[:2]
                centre = opened.positions[walls].mean(axis=1)
                facing = np.einsum("ij,ij->i", opened.normals[walls][:, 0], middle - centre)
                self.assertTrue(np.all(facing > 0.0))

    def test_a_skin_above_the_housing_gets_a_collar_round_the_opening(self) -> None:
        opened, report = gb.open_bays(plate(0.6), [toy_mount("light_pulse", 0.0)])
        self.assertAlmostEqual(report[0]["rim_m"][0], 0.6, places=6)
        walls = np.abs(opened.normals.mean(axis=1)[:, 1]) < 0.5
        self.assertGreater(float(opened.positions[walls][..., 1].max()), 0.6)


class TurretTests(unittest.TestCase):
    """The bays against the turrets' own models (``tools/procgen/assets/grid_*``)."""

    def test_each_outline_is_its_housings(self) -> None:
        for kind, bay in gb.BAYS.items():
            with self.subTest(kind=kind):
                rig = importlib.import_module(f"tools.procgen.assets.{bay.model}").rig()
                housing = next(n for n in rig.nodes if n.name == "housing")
                pts = np.concatenate([np.asarray(m.vertices, dtype=float) for _, m in housing.meshes])
                box = next(np.asarray(m.vertices, dtype=float) for name, m in housing.meshes if name == "bay")
                lo, hi = pts.min(axis=0), pts.max(axis=0)
                if bay.mouth == "front":
                    np.testing.assert_allclose(bay.outline, (lo[0], hi[0], lo[1], hi[1]), atol=0.05)
                    self.assertAlmostEqual(bay.rim_m, float(box[:, 2].min()), delta=0.05)
                    self.assertGreaterEqual(bay.depth_m, float(box[:, 2].max()) - bay.skin_m - 0.05)
                else:
                    np.testing.assert_allclose(bay.outline, (lo[0], hi[0], lo[2], hi[2]), atol=0.05)
                    self.assertAlmostEqual(bay.rim_m, float(box[:, 1].max()), delta=0.05)
                    self.assertGreaterEqual(bay.depth_m, bay.skin_m - float(box[:, 1].min()) - 0.05)

    def test_every_stowed_turret_stands_within_2_m_of_a_flat_skin(self) -> None:
        for kind in gb.BAYS:
            with self.subTest(kind=kind):
                self.assertLessEqual(gb.stowed_proud(kind), gb.MAX_PROUD_M)

    def test_the_stowed_barrels_are_inside_the_hull(self) -> None:
        # a deployed turret stands well out of the skin, so the stowed pose is what keeps it in
        for kind, bay in gb.BAYS.items():
            with self.subTest(kind=kind):
                rig = importlib.import_module(f"tools.procgen.assets.{bay.model}").rig()
                deployed = np.concatenate([np.asarray(m.vertices, dtype=float) for n in rig.nodes for _, m in n.meshes])
                out = (bay.skin_m - deployed[:, 2].min()) if bay.mouth == "front" else (deployed[:, 1].max() - bay.skin_m)
                self.assertGreater(out, gb.MAX_PROUD_M + 5.0)

    def test_every_mount_kind_has_a_bay(self) -> None:
        data = json.loads(gb.MOUNTS_FILE.read_text(encoding="utf-8"))
        for m in data["mounts"] + data["left_out"]:
            self.assertIn(m["kind"], gb.BAYS, m["name"])


def _built() -> dict:
    path = DEFAULT_OUT_ROOT / station.ASSET_ID / manifest_io.MANIFEST_NAME
    made = json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}
    return made if made.get("generator_version") == station.GENERATOR_VERSION else {}


@unittest.skipIf(station.missing(), station.missing())
@unittest.skipUnless(_built(), "babylon5_station_ref is not built on this machine")
class BuiltTests(unittest.TestCase):
    """Every built mount's opening, read from the generated manifest."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.bays = {b["name"]: b for b in _built()["pieces"]["frame"]["grid_bays"]}

    def test_every_mount_has_an_opening(self) -> None:
        names = [m["name"] for m in gb.mounts()]
        self.assertEqual(sorted(self.bays), sorted(names))
        for name, bay in self.bays.items():
            with self.subTest(mount=name):
                self.assertGreater(bay["cut"], 0)
                self.assertEqual(bay["skin_left"], 0)
                self.assertEqual(bay["rim_missing"], 0)

    def test_every_stowed_turret_stands_within_2_m_of_the_hull_round_it(self) -> None:
        for name, bay in self.bays.items():
            with self.subTest(mount=name):
                self.assertLessEqual(bay["proud_m"], gb.MAX_PROUD_M)
                self.assertLessEqual(bay["rim_m"][1] - bay["rim_m"][0], 1.0)  # the skin round it is flat


if __name__ == "__main__":
    unittest.main()
