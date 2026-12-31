"""``centauri_brezebel`` rebuilt to the fighter recipe (M10-T97): the measured table, the 90 % rule's silhouettes, a cut through
every part, the per-piece fill, the detail checklist's counts and spans, the drawn mesh against its budget, and every nozzle on
the skin. The craft's files, paint, drive and hardpoints are checked in test_centauri_brezebel.py.

The checks against the reference are skipped where its model (references/, gitignored) is not in the checkout.
"""

from __future__ import annotations

import dataclasses
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import centauri_brezebel as brez
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.obj import read_obj
from tools.procgen.parts import brezebel
from tools.procgen.parts.braking_nozzles import BrakingNozzle
from tools.procgen.tests.mesh_checks import TEST_OPTIONS
from tools.procgen.tests.test_centauri_brezebel import ray_hits

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / "Centauri_Brezebel_Transport.stl"  # gitignored, on the maintainer's machine
DRAWN_TRIANGLES = 20_382  # as built
PIECES = 565  # cuts through the reference's shells of 0.3 m or more
PIECES_FILLED = 505
# The pieces under the bar are small fittings the budget builds plainer: rim ports, coil springs, the drum's ribs, fin lamps
# and grille vanes (docs/assets-civilian.md, "Brezebel: the rebuild").
PIECE_FLOOR = 0.75
# Cuts under the bar, each for a reason (the same section of docs/assets-civilian.md): (part, axis, value) -> floor.
SECTION_WAIVERS = {
    ("tip", 2, 59.7): 0.0,  # past the arm's tip face the game's own main nozzle stands in for the reference's cone
}
HOOK_BAND = (11.6, 11.8, 12.0, 12.2, 12.25, 12.29)  # the upper fin's hook top, cut across
NOZZLE_CLEAR_M = 0.35  # the bay blocks' plumes pass under the C-coil the reference arches over each nozzle plate, about 0.4 m out
PROBE_M = 0.05  # how far out the ray back to the skin starts
ON_SKIN_M = 0.01


class CentauriBrezebelRecipeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.pieces = brez.assemble(brez.DEFAULT_SPEC, brez.CENTAURI)
        cls.table = brezebel.measured()
        cls._reference = None

    # --- helpers --------------------------------------------------------------------------------------------------------
    @classmethod
    def reference(cls) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """The reference in the ship's frame, the same with each mirrored pair at the mean of its two, and that with each
        shell's gaps filled."""
        if cls._reference is None:
            from tools.refview import centauri_brezebel_measure as measure
            from tools.refview import ea_shuttle_measure as em
            from tools.refview import refview

            raw, _ = refview.read_stl(REFERENCE_STL)
            model = refview.to_ship_frame(raw, refview.file_rotation(*measure.MAPPING), measure.LENGTH_M)[0]
            even, labels = measure.reference()
            closed = np.concatenate([em.closed(even[labels == i]) for i in np.unique(labels)])
            cls._reference = (model, even, closed)
        return cls._reference

    def triangles(self) -> np.ndarray:
        """The whole build, hidden faces kept so every shell is closed for the cuts."""
        hull = Mesh.concatenate(p.part.mesh for p in brez.with_twins(self.pieces))
        return hull.vertices[hull.faces]

    def drawn(self) -> dict[str, Mesh]:
        return {p.part.name: brezebel.drawn(p.part.mesh) for p in brez.with_twins(self.pieces)}

    # --- the table ------------------------------------------------------------------------------------------------------
    def test_the_table_holds_slabs_not_a_mesh(self) -> None:
        t = self.table
        self.assertEqual((t["source"], t["length_m"], t["min_piece_m"]), (REFERENCE_STL.name, 60.0, 0.3))
        self.assertEqual(set(t), {"_licence", "source", "mapping", "length_m", "min_piece_m", "shells"})
        self.assertTrue(t["_licence"].startswith("CC BY-NC-SA 4.0"), "the table keeps the reference's licence (Q118)")
        self.assertEqual({side: sum(s["side"] == side for s in t["shells"]) for side in "cr"}, {"c": 32, "r": 266})
        self.assertEqual(len(t["shells"]), 298, "every shell of 0.3 m or more but the lens: centre shells and one of each pair")
        for shell in t["shells"]:
            self.assertEqual(set(shell) - {"frame"}, {"name", "side", "axis", "box", "slabs"})
            for t0, t1, outlines in shell["slabs"]:
                self.assertLessEqual(t0, t1)
                self.assertTrue(all(len(corner) == 4 for outline in outlines for corner in outline))
        named = {s["name"] for s in t["shells"]} - {""}
        self.assertEqual(named, {"fairing_top", "fairing_bot", "fin_top", "fin_bot", "dorsal", "bay_block", "drum", "nozzle"})

    # --- the shape against the reference --------------------------------------------------------------------------------
    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        from tools.refview import compare

        model, _, _ = self.reference()
        result = compare.compare_shapes(model, self.triangles(), 60.0)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        for view, score in result.views.items():
            self.assertGreater(score.iou, 0.965, view)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        """A cut through every part seen up close, scored against the reference with each mirrored pair at its mean."""
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        _, even, _ = self.reference()
        build = self.triangles()
        self.assertEqual({part for part, *_ in brez.SECTION_PLANES},
                         {"nose", "bow", "dorsal", "dorsal_profile", "rim_ports", "bay", "bay_profile", "bay_plan", "engine",
                          "engine_profile", "arm", "fairing", "fairing_profile", "fin", "fin_plan", "fin_profile", "rail",
                          "rail_section", "tip", "plan", "profile"}, "a cut through every part")  # fmt: skip
        self.assertEqual(len(brez.SECTION_PLANES), 72)
        failures = []
        for part, axis, value, window, pixel in brez.SECTION_PLANES:
            score = section_score(even, build, SectionPlane(part, axis, value, window), pixel).iou
            floor = SECTION_WAIVERS.get((part, axis, value), PASS_IOU)
            if score < floor:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score:.3f}")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_upper_fin_s_hook_top_is_the_reference_s(self) -> None:
        """The hook's top, which T15's plain fin drew at 0.94 to 0.98 (the review of 2026-12-04). Not at y 12.3: the cut there runs
        through the hook tip's corners (12.301 with the sections' nudge) and reads the seam between two slabs as open."""
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        _, even, _ = self.reference()
        build = self.triangles()
        for y in HOOK_BAND:
            score = section_score(even, build, SectionPlane("hook", 1, y, (8.0, 14.0, 40.0, 58.0)), 0.02).iou
            self.assertGreaterEqual(score, PASS_IOU, f"y {y}")

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_pieces_of_the_model_are_filled(self) -> None:
        """T97's per-piece check: each shell's cut read as it is, gap-filled and by its outline, its best counting."""
        from tools.refview.piece_fill import shell_planes
        from tools.refview.sections import PASS_IOU, section_score

        _, even, closed = self.reference()
        build = self.triangles()
        planes = shell_planes(even)
        self.assertEqual(len(planes), PIECES)
        filled, low = 0, []
        for plane, pixel in planes:
            best = max(section_score(even, build, plane, pixel).iou, section_score(closed, build, plane, pixel).iou,
                       section_score(closed, build, dataclasses.replace(plane, outline=True), pixel).iou)  # fmt: skip
            filled += best >= PASS_IOU
            if best < PIECE_FLOOR:
                low.append(f"{plane.name}: {best:.3f}")
        self.assertEqual(low, [])
        self.assertGreaterEqual(filled, PIECES_FILLED)

    # --- the detail checklist -------------------------------------------------------------------------------------------
    def test_the_parts_are_the_references(self) -> None:
        """The detail checklist's spans and counts (docs/assets-civilian.md, "Brezebel: the rebuild")."""
        meshes = self.drawn()
        expected = {  # piece: (x from, x to), (y from, y to), (z from, z to)
            "dorsal": ((-4.85, 4.85), (1.23, 4.3), (1.51, 11.68)),
            "engine": ((-1.6, 1.6), (-1.7, 1.5), (25.41, 31.37)),
            "bay_r": ((0.08, 10.53), (-4.23, 3.99), (19.0, 31.29)),
            "fairing_r": ((10.73, 18.45), (-3.9, 3.73), (21.73, 42.78)),
            "fin_top_r": ((9.13, 12.48), (0.84, 12.71), (41.41, 57.17)),
            "fin_bot_r": ((9.12, 12.5), (-12.63, -1.04), (41.41, 57.17)),
            "rail_r": ((10.27, 18.13), (-3.70, 3.49), (18.55, 59.68)),
            "arm_r": (None, None, (19.0, 60.0)),
        }
        for name, spans in expected.items():
            lo, hi = meshes[name].vertices.min(axis=0), meshes[name].vertices.max(axis=0)
            for axis, span in enumerate(spans):
                if span is not None:
                    np.testing.assert_allclose((lo[axis], hi[axis]), span, atol=0.05, err_msg=f"{name} along {'xyz'[axis]}")
        regions = {}
        for entry, _ in brezebel.shells():
            regions[brezebel.region(entry)] = regions.get(brezebel.region(entry), 0) + 1
        self.assertEqual(regions, {"bay": 194, "arm": 86, "rim": 10, "fairing": 2, "engine": 2, "fin_top": 2, "dorsal": 1, "fin_bot": 1})
        self.assertEqual(len(brezebel.rcs_blocks()), 6, "three blocks above and three below each side of the bay")
        self.assertEqual(len(brezebel.rcs_nozzles()), 6, "each with its nozzle plate")
        windows = meshes["windows"]
        self.assertEqual(len({round(float(x), 2) for x in windows.vertices[:, 0]}), 2 * brezebel.WINDOWS, "five panes across")

    def test_the_drawn_mesh_fits_the_small_craft_budget(self) -> None:
        drawn = sum(m.face_count for m in self.drawn().values())
        self.assertEqual(drawn, DRAWN_TRIANGLES)
        self.assertLessEqual(drawn, CLASS_BUDGETS["small_craft"].triangles)
        hidden = sum(p.part.mesh.face_count for p in brez.with_twins(self.pieces)) - drawn
        self.assertGreater(hidden, 0, "buried faces are kept for the cuts but never drawn")

    def test_the_hull_is_one_piece_with_no_flicker_or_bleed(self) -> None:
        """The recipe's final gates (docs/howto-capital-ship.md, section 10) on the drawn pieces: nothing stands off the hull, no
        two faces z-fight, no corner shaded round. A civilian craft has no authored LOD1 (Godot thins it at import), so LOD0 is
        the only level to scan."""
        from tools.refview import hull_gates

        drawn = list(self.drawn().items())
        self.assertEqual(hull_gates.one_hull([m.vertices[m.faces] for _, m in drawn]), [])
        self.assertEqual(hull_gates.flicker_scan({"LOD0": drawn})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(drawn), [])

    # --- the nozzles ----------------------------------------------------------------------------------------------------
    def test_every_nozzle_sits_on_the_skin(self) -> None:
        """T108's plume audit: a plume starts at the hull's surface, never inside it. The RCS ports sit on the skin
        and fire clear of it; the retros sit in their small nozzles' mouths and the mains in their bells' mouths with nothing behind them but the bell."""
        with tempfile.TemporaryDirectory() as tmp:
            import json

            out = Path(tmp)
            brez.build(BuildContext(out, seed=42, options=TEST_OPTIONS))
            hp = json.loads((out / brez.HARDPOINTS_NAME).read_text(encoding="utf-8"))
            obj = read_obj(out / brez.OBJ_NAME)
        v, f = obj.vertices, obj.faces
        ports = [(f"{p['name']}_{k}", p[k]) for p in hp["pods"] for k in ("main", "retro")]
        ports += [(r["name"], r) for r in hp["rcs"]]
        for name, port in ports:
            at, out_dir = np.array(port["position"]), np.array(port["exhaust"])
            ahead = ray_hits(at, out_dir, v, f)
            ahead = ahead[ahead > 1e-3]  # a hit at the port is the face it sits on
            self.assertTrue(np.all(ahead > NOZZLE_CLEAR_M), (name, np.round(ahead, 3)))
            behind = ray_hits(at + PROBE_M * out_dir, -out_dir, v, f)
            self.assertGreater(len(behind), 0, name)
            if name.endswith("_main"):
                continue  # down the bell to its throat
            floor = BrakingNozzle.deep * port["radius"] if name.endswith("_retro") else 0.0
            self.assertAlmostEqual(float(behind.min()), PROBE_M + floor, delta=ON_SKIN_M, msg=f"{name} on the skin, or its nozzle's floor behind it")


if __name__ == "__main__":
    unittest.main()
