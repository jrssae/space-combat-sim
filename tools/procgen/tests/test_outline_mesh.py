"""The unknown contact's outline solid (Q181): a hull's big parts only, built once with the asset.

Made-up hulls check the rules (seams weld, small parts go, the budget holds, the manifest entry and its files); the catalogue
check names the hulls that get one; the build hook adds it to a wanted asset and leaves the others alone.
"""

from __future__ import annotations

import dataclasses
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen import build
from tools.procgen.core import outline_mesh as om
from tools.procgen.core import wire_mesh
from tools.procgen.core.context import AssetOutputs
from tools.procgen.core.glb import GlbPrimitive, read_glb, write_glb


def _box(centre: tuple[float, float, float], size: tuple[float, float, float], split: bool = False) -> tuple[np.ndarray, np.ndarray]:
    """A closed box; ``split`` gives every face its own four corners (a UV or normal seam on every edge)."""
    c = np.asarray(centre, dtype=float)
    h = np.asarray(size, dtype=float) * 0.5
    corners = np.array([[x, y, z] for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)], dtype=float) * h + c
    quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    if not split:
        faces = [(a, b, c_) for a, b, c_, d in quads] + [(a, c_, d) for a, b, c_, d in quads]
        return corners, np.asarray(faces, dtype=np.int64)
    vertices, faces = [], []
    for quad in quads:
        base = len(vertices)
        vertices.extend(corners[list(quad)])
        faces += [(base, base + 1, base + 2), (base, base + 2, base + 3)]
    return np.asarray(vertices), np.asarray(faces, dtype=np.int64)


def _join(*meshes: tuple[np.ndarray, np.ndarray]) -> tuple[np.ndarray, np.ndarray]:
    vertices, faces, base = [], [], 0
    for v, f in meshes:
        vertices.append(v)
        faces.append(f + base)
        base += len(v)
    return np.concatenate(vertices), np.concatenate(faces)


def _sphere(radius: float, rings: int, segments: int) -> tuple[np.ndarray, np.ndarray]:
    """A closed UV sphere of ``2 * segments * (rings - 1)`` triangles."""
    vertices = [(0.0, radius, 0.0)]
    for i in range(1, rings):
        t = np.pi * i / rings
        for j in range(segments):
            p = 2.0 * np.pi * j / segments
            vertices.append((radius * np.sin(t) * np.cos(p), radius * np.cos(t), radius * np.sin(t) * np.sin(p)))
    vertices.append((0.0, -radius, 0.0))
    faces = []
    last = len(vertices) - 1
    for j in range(segments):
        faces.append((0, 1 + (j + 1) % segments, 1 + j))
    for i in range(rings - 2):
        for j in range(segments):
            a, b = 1 + i * segments + j, 1 + i * segments + (j + 1) % segments
            faces += [(a, b, a + segments), (b, b + segments, a + segments)]
    base = 1 + (rings - 2) * segments
    for j in range(segments):
        faces.append((last, base + j, base + (j + 1) % segments))
    return np.asarray(vertices, dtype=float), np.asarray(faces, dtype=np.int64)


def _write(path: Path, vertices: np.ndarray, faces: np.ndarray) -> None:
    write_glb(path, [GlbPrimitive(vertices, np.zeros_like(vertices), np.zeros((len(vertices), 2)), faces.reshape(-1), "hull")], path.stem)


class OutlineRules(unittest.TestCase):
    def test_small_parts_go_and_big_ones_stay(self) -> None:
        hull = _box((0, 0, 0), (40, 10, 10))
        wing = _box((0, 0, 12), (20, 2, 14))  # a big part on its own, not touching the hull
        aerial = _box((0, 7, 0), (0.4, 2.5, 0.4))  # 2.6 m: under 12% of the radius (3 m)
        vertices, faces = _join(hull, wing, aerial)
        radius = 25.0
        v, f = om.outline(vertices, faces, radius)
        self.assertEqual(len(f), 24, "the hull's and the wing's twelve triangles each, not the aerial's")
        self.assertLess(v[:, 1].max(), 6.0, "nothing of the aerial above the hull")

    def test_a_seam_does_not_cut_a_part(self) -> None:
        # Every face with its own corners: welded, the box is one part, not six loose squares.
        vertices, faces = _box((0, 0, 0), (1, 1, 1), split=True)
        v, f = om.outline(vertices, faces, radius_m=1.0)
        self.assertEqual(len(f), 12)
        self.assertEqual(len(v), 8, "the corners are welded")

    def test_the_budget_thins_a_big_part(self) -> None:
        vertices, faces = _sphere(10.0, 40, 64)
        self.assertGreater(len(faces), 4000)
        v, f = om.outline(vertices, faces, radius_m=10.0, max_triangles=500)
        self.assertLessEqual(len(f), 500)
        self.assertGreater(np.linalg.norm(v, axis=1).min(), 8.5, "the shape is kept")

    def test_the_outline_is_the_same_on_every_run(self) -> None:
        vertices, faces = _sphere(10.0, 30, 48)
        a = om.outline(vertices, faces, 10.0, 400)
        b = om.outline(vertices.copy(), faces.copy(), 10.0, 400)
        self.assertTrue(np.array_equal(a[0], b[0]) and np.array_equal(a[1], b[1]))


class OutlineFiles(unittest.TestCase):
    def _asset(self, out: Path) -> dict:
        _write(out / "hull.glb", *_join(_box((0, 0, 0), (40, 10, 10)), _box((0, 7, 0), (0.5, 3, 0.5))))
        _write(out / "hull_far.glb", *_box((0, 0, 0), (40, 10, 10)))
        _write(out / "drum.glb", *_box((0, 0, 0), (10, 10, 10)))
        return {"aabb_min": [-20, -5, -5], "aabb_max": [20, 8.5, 5],
                "mesh": {"file": "hull.glb", "lods": [{"file": "hull_mid.glb", "triangles": 24, "from_m": 200.0},
                                                          {"file": "hull_far.glb", "triangles": 12, "from_m": 500.0}]},
                "pieces": {"hull": {"mesh": {"file": "hull.glb", "lods": [{"file": "hull_mid.glb", "triangles": 24, "from_m": 200.0},
                                                                           {"file": "hull_far.glb", "triangles": 12, "from_m": 500.0}]}},
                           "drum": {"mesh": {"file": "drum.glb", "lods": []}}}}

    def test_each_entry_gets_its_outline_beside_its_source(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            manifest = self._asset(out)
            written = om.add_outlines(out, manifest)
            self.assertEqual(sorted(p.name for p in written), ["drum_outline.glb", "hull_far_outline.glb"],
                             "the last far level is the source; a hull and its piece share one file")
            entry = manifest["mesh"]["outline"]
            self.assertEqual(entry["file"], "hull_far_outline.glb")
            self.assertEqual(entry["source"], "hull_far.glb")
            self.assertEqual(entry["version"], om.OUTLINE_VERSION)
            self.assertEqual(manifest["pieces"]["hull"]["mesh"]["outline"], entry)
            self.assertEqual(manifest["pieces"]["drum"]["mesh"]["outline"]["file"], "drum_outline.glb")
            glb = read_glb(out / "hull_far_outline.glb")
            self.assertEqual(len(glb.primitives), 1)
            self.assertEqual(len(glb.primitives[0].indices) // 3, entry["triangles"])
            sidecar = (out / "hull_far_outline.glb.import").read_text(encoding="utf-8")
            self.assertIn("meshes/generate_lods=false", sidecar)
            self.assertEqual(sorted(om.files_of(manifest)), ["drum_outline.glb", "hull_far_outline.glb", "hull_far_outline.glb"])

    def test_a_hulls_own_wire_mesh_is_the_source_of_its_outline(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            manifest = {**self._asset(out), "centroid_offset": [0.0, 0.0, 100.0]}
            written = wire_mesh.add_wire(out, manifest, "hull", *_box((0, 0, 100), (30, 8, 8)))
            self.assertEqual([p.name for p in written], ["hull_wire.glb", "hull_wire.glb.import"])
            entry = manifest["pieces"]["hull"]["mesh"]
            self.assertEqual(entry["wire"], {"file": "hull_wire.glb", "triangles": 12, "vertices": 8})
            self.assertEqual(manifest["mesh"]["wire"], entry["wire"], "a hull and its piece share it")
            self.assertNotIn("wire", manifest["pieces"]["drum"]["mesh"])
            places = read_glb(out / "hull_wire.glb").primitives[0].positions
            np.testing.assert_allclose(places.max(axis=0), (15, 4, 4), err_msg="in the asset's frame, not the ship's")
            self.assertEqual(sorted(p.name for p in om.add_outlines(out, manifest)), ["drum_outline.glb", "hull_wire_outline.glb"])
            self.assertEqual(entry["outline"]["source"], "hull_wire.glb")

    def test_the_catalogue_names_the_hulls_that_get_one(self) -> None:
        ships = json.loads(om.CATALOGUE.read_text(encoding="utf-8"))["ships"]
        for ship in ships:
            self.assertTrue(om.wanted(ship["asset"]), ship["asset"])
        for asset_id in ("babylon5_station_ref", "cargo_pod_craft", "maintenance_bot", "saturn_8_transport", "ea_omega"):
            self.assertTrue(om.wanted(asset_id), asset_id)
        for asset_id in ("nav_buoy", "jumpgate", "asteroids", "sky_default"):
            self.assertFalse(om.wanted(asset_id), asset_id)

    def test_the_build_adds_it_to_a_wanted_asset_only(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            manifest = {"asset_id": "starfury_aurora", "generator_version": 1, "seed": 1, "frame": "godot", "units": "m",
                        "centroid_offset": [0, 0, 0], "files": {}, **self._asset(out)}
            del manifest["mesh"]  # a full textured mesh section is more than this test needs; the pieces carry it
            (out / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
            outputs = AssetOutputs("starfury_aurora", out, manifest, (out / "hull.glb",))
            added = build.add_outlines(outputs)
            self.assertIn(out / "hull_far_outline.glb", added.files)
            on_disk = json.loads((out / "manifest.json").read_text(encoding="utf-8"))
            self.assertEqual(on_disk["pieces"]["hull"]["mesh"]["outline"]["file"], "hull_far_outline.glb")
            other = dataclasses.replace(outputs, asset_id="nav_buoy")
            self.assertIs(build.add_outlines(other), other)


if __name__ == "__main__":
    unittest.main()
