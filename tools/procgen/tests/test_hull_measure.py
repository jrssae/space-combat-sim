"""The generic measuring of a hull's reference (M10-T99, lifted from the Omega's measure script): a section's outline and its
crossings, connected parts, the component list with its regions and the reference's spend a region, and a table written with its
licence first (Q118)."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.refview import hull_measure as hm
from tools.refview.hull_score import box_triangles


def box(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> np.ndarray:
    return box_triangles(np.asarray(lo, float), np.asarray(hi, float))


class SectionTests(unittest.TestCase):
    def test_a_box_cut_across_reads_as_its_outline(self) -> None:
        segs = hm.slice_segments(box((-4.0, -2.0, 0.0), (4.0, 2.0, 10.0)), 5.0)
        self.assertEqual(len(segs), 8, "two triangles a side")
        np.testing.assert_allclose(segs.reshape(-1, 2).min(0), [-4.0, -2.0])
        np.testing.assert_allclose(segs.reshape(-1, 2).max(0), [4.0, 2.0])
        xs = hm.crossings_h(segs, np.array([0.0, 3.0]))
        np.testing.assert_allclose(xs[0][[0, -1]], [-4.0, 4.0])
        self.assertEqual(len(xs[1]), 0, "a line over the box crosses nothing")
        r = hm.crossings_r(segs, (0.0, 0.0), np.array([0.0, np.pi / 2]))
        self.assertAlmostEqual(float(r[0][0]), 4.0)
        self.assertAlmostEqual(float(r[1][0]), 2.0)

    def test_the_omega_measure_script_uses_these(self) -> None:
        from tools.refview import omega_measure as om  # noqa: PLC0415

        self.assertIs(om.slice_segments, hm.slice_segments)
        self.assertIs(om._components, hm.connected_parts)
        self.assertIs(om.component_boxes, hm.component_boxes)


class ComponentTests(unittest.TestCase):
    def setUp(self) -> None:
        self.parts = [box((0, 0, 0), (4, 4, 40)), box((10, 0, 50), (11, 1, 51)), box((0, 0, 100), (30, 2, 104))]
        self.tris = np.concatenate(self.parts)
        self.comp = np.concatenate([np.full(len(p), k) for k, p in enumerate(self.parts)])

    def test_connected_parts_and_their_boxes(self) -> None:
        parts = hm.connected_parts(self.tris)
        self.assertEqual(len(parts), 3)
        self.assertEqual(len(hm.component_boxes(self.tris)), 3)

    def test_the_component_list_keeps_parts_of_two_metres_or_more_with_their_regions(self) -> None:
        region_of = hm.region_by_z([("bow", -1.0, 60.0), ("stern", 60.0, 200.0)])
        pieces = hm.component_list(self.tris, self.comp, region_of)
        self.assertEqual([p["id"] for p in pieces], [0, 2], "the 1 m fitting is under the list's size")
        self.assertEqual([p["region"] for p in pieces], ["bow", "stern"])
        self.assertEqual(pieces[1]["size"], [30.0, 2.0, 4.0])
        self.assertTrue(all(p["build"] == "MODEL" for p in pieces))
        self.assertEqual(hm.region_spend(self.comp, pieces), {"bow": 12, "stern": 12})


class TableTests(unittest.TestCase):
    def test_a_table_is_written_with_its_licence_first_and_never_without(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = hm.write_table(Path(tmp) / "x" / "hull.json", {"shells": [1], "_licence": "old"}, "CC BY-NC-SA 4.0")
            data = json.loads(path.read_text())
            self.assertEqual(list(data), ["_licence", "shells"])
            self.assertEqual(data["_licence"], "CC BY-NC-SA 4.0")
            with self.assertRaises(ValueError):
                hm.write_table(Path(tmp) / "y.json", {}, " ")


if __name__ == "__main__":
    unittest.main()
