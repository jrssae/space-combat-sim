"""``brakiri_bokmai``, the Brakiri Bokmai transport, rebuilt to the fighter recipe (M10-T97): the measured table, the 90 % rule's
silhouettes, a cut through every part, the per-piece fill, the detail checklist's sizes and places, the thinned mesh, the class
budget and every nozzle at the skin. The hull's files, paint and hardpoints are checked in test_brakiri_bokmai.py.

The checks against the reference are skipped where its model (references/, gitignored) is not in the checkout.
"""

from __future__ import annotations

import dataclasses
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import brakiri_bokmai as bok
from tools.procgen.core import civilian as cv
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.textured_mesh import TexturedPart, phase_steps
from tools.procgen.parts import brakiri as bp
from tools.procgen.styles.brakiri import BRAKIRI

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / bok.REFERENCE  # gitignored, on the maintainer's machine
LENGTH_M = 80.0
THINNING_COSTS = 0.07  # the thinned mesh's score against the whole table's: the reduction pass spends up to 6.4 points (the arm at z 25)
PIECES = 62  # the reference's shells of 0.3 m or more
# The waiver (docs/assets-civilian.md, "Bokmai: the rebuild"): the reference's four corner rails run on across all three pods, joined
# at the gaps by eight couplers; the pods come off one by one (Q131 item 5), so each carries its own length of rail and the couplers
# are left out. Those 12 shells' cuts read as built, the rest all fill.
RAILS_AND_COUPLERS = 12
RAIL_AT = ((7.5, 7.0), (8.3, 6.1))  # |x|, y of the two rails on each side
TRIANGLES_AS_BUILT = 34_100  # the hull as drawn (24 635) and three pods (3 136 each) after the reduction pass, 2026-12-04
TEXEL_MAX_M = 0.04  # at the hull's 3 840 px atlas


class BrakiriBokmaiRecipeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.pieces = bp.assemble(BRAKIRI)
        cls.whole = bp.assemble(BRAKIRI, full=True)
        cls.table = bp.measured()
        cls._reference = None

    # --- helpers --------------------------------------------------------------------------------------------------------
    @classmethod
    def reference(cls) -> tuple[np.ndarray, np.ndarray]:
        """The reference's triangles in the ship's frame, and the same with each shell's gaps filled."""
        if cls._reference is None:
            from tools.refview import ea_shuttle_measure as measure
            from tools.refview import refview

            raw, _ = refview.read_stl(REFERENCE_STL)
            model = refview.to_ship_frame(raw, refview.file_rotation(*bok.REFERENCE_MAPPING), LENGTH_M)[0]
            labels = refview.shells(model)
            cls._reference = (model, np.concatenate([measure.closed(model[labels == i]) for i in np.unique(labels)]))
        return cls._reference

    @staticmethod
    def triangles(pieces, full: bool = False) -> np.ndarray:
        """The hull with a pod on every mount, as the reference has them."""
        pod = bp.cargo_pod(BRAKIRI, full).part.mesh
        mesh = Mesh.concatenate([*(p.part.mesh for p in cv.with_twins(pieces)), *(pod.translated((0.0, bp.SPINDLE[0], z)) for _, z in bok.POD_MOUNTS)])
        return mesh.vertices[mesh.faces]

    def solids(self) -> list:
        return [p.solid for p in cv.with_twins(self.whole) if p.solid is not None]

    # --- the table ------------------------------------------------------------------------------------------------------
    def test_the_table_holds_rings_and_slabs_not_a_mesh(self) -> None:
        """The frame and the pod's body as rings read round their cuts, the small shells as stacks of slabs: no triangle of it."""
        t = self.table
        self.assertEqual((t["source"], t["length_m"], tuple(t["mapping"])), (REFERENCE_STL.name, LENGTH_M, bok.REFERENCE_MAPPING))
        self.assertEqual(set(t), {"_licence", "source", "mapping", "length_m", "points", "parts", "shells"})
        self.assertTrue(t["_licence"].startswith("CC BY-NC-SA 4.0"), "the table keeps the reference's licence (Q118)")
        self.assertEqual(set(t["parts"]), {"bow", "crown", "keel", "web", "spine", "arm", "strut", "post", "engine", "cup", "lip_top",
                                           "lip_bot", "fin_top", "fin_bot", "pod_body"})  # fmt: skip
        for name, rings in t["parts"].items():
            self.assertGreaterEqual(len(rings), 4, name)
            self.assertEqual(len({len(r["ring"]) for r in rings}), 1, f"{name}: every ring the same points")
        self.assertEqual({s["name"] for s in t["shells"]},
                         {"dome", "fin_inset_in", "fin_inset_out", "flank_inset", "spindle", "drum", "pod_strap", "pod_sleeve", "pod_top",
                          "pod_saddle_fwd", "pod_saddle_aft", "pod_side", "pod_lug_low", "pod_lug_high", "rail_out", "rail_in",
                          "coupler_out", "coupler_in"})  # fmt: skip
        for shell in t["shells"]:
            for t0, t1, outlines in shell["slabs"]:
                self.assertLessEqual(t0, t1)
                self.assertTrue(all(len(corner) == 4 for outline in outlines for corner in outline))

    # --- the shape against the reference --------------------------------------------------------------------------------
    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        from tools.refview import compare

        model, _ = self.reference()
        result = compare.compare_shapes(model, self.triangles(self.pieces), LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        for view, score in result.views.items():
            self.assertGreater(score.iou, 0.96, view)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        """A cut through every part seen up close, each 0.90 or better read as it is; the thinned mesh scores what the whole table
        does, less the thinning's cost."""
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        model, _ = self.reference()
        build, whole = self.triangles(self.pieces), self.triangles(self.whole, full=True)
        self.assertEqual({part for part, *_ in bok.SECTION_PLANES},
                         {"bow", "bow_plan", "bow_profile", "flank_inset", "spine", "web", "arm", "arm_profile", "strut", "post", "nacelle",
                          "cup_and_dome", "nacelle_profile", "nacelle_plan", "fin_top", "fin_bot", "fins", "spindle", "pods", "pods_plan",
                          "pods_profile"}, "a cut through every part")  # fmt: skip
        self.assertEqual(len(bok.SECTION_PLANES), 100)
        self.assertFalse([part for part, *_, flags in bok.SECTION_PLANES if flags], "every plane read as it is")
        failures = []
        for part, axis, value, window, pixel, _ in bok.SECTION_PLANES:
            plane = SectionPlane(part, axis, value, window)
            score, full = section_score(model, build, plane, pixel).iou, section_score(model, whole, plane, pixel).iou
            if score < PASS_IOU or score < full - THINNING_COSTS:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score:.3f} (the whole table {full:.3f})")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_piece_of_the_model_is_filled_but_the_waived_rails_and_couplers(self) -> None:
        """T97's per-piece check: each shell's cut read as it is, against the reference with its gaps filled and by its outline; the
        best counts. All fill but the rails and couplers that run across the pods (the waiver)."""
        from tools.refview.piece_fill import shell_planes
        from tools.refview.sections import PASS_IOU, section_score

        model, closed = self.reference()
        build = self.triangles(self.pieces)
        planes = shell_planes(model)
        self.assertEqual(len(planes), PIECES)
        unfilled = []
        for plane, pixel in planes:
            best = max(section_score(model, build, plane, pixel).iou, section_score(closed, build, plane, pixel).iou,
                       section_score(closed, build, dataclasses.replace(plane, outline=True), pixel).iou)  # fmt: skip
            if best < PASS_IOU:
                unfilled.append(plane.name)
        self.assertEqual(len(unfilled), RAILS_AND_COUPLERS, unfilled)
        for name in unfilled:
            x, y = (float(v) for v in name.split("(")[1].split(")")[0].split(",")[:2])
            self.assertTrue(any(abs(abs(x) - rx) < 0.1 and abs(y - ry) < 0.1 for rx, ry in RAIL_AT), name)

    # --- the detail checklist -------------------------------------------------------------------------------------------
    def test_the_parts_are_the_references(self) -> None:
        """The detail checklist's sizes, places and counts (docs/assets-civilian.md, "Bokmai: the rebuild")."""
        by = {p.name: p.part for p in cv.with_twins(self.pieces)}
        np.testing.assert_allclose(bp.pod_size(), (17.81, 11.74, 13.32), atol=0.05, err_msg="the pod's body")
        self.assertEqual(sum(name.startswith("fin_panel") for name in by), 4, "two raised panels on each face... of each upper fin")
        self.assertEqual(sum(name.startswith("inset") for name in by), 2, "a flank inset each side (the turrets' seats)")
        for name, box in (("dome_r", ((12.31, 0.68, 76.11), (14.01, 3.51, 80.0))),
                          ("inset_r", ((1.61, 7.23, 4.07), (2.50, 9.67, 8.97)))):  # fmt: skip
            lo, hi = by[name].mesh.bounds()
            np.testing.assert_allclose(lo, box[0], atol=0.1, err_msg=name)
            np.testing.assert_allclose(hi, box[1], atol=0.1, err_msg=name)
        lo, hi = by["spindle"].mesh.bounds()
        np.testing.assert_allclose((hi[0], lo[2], hi[2]), (bp.DRUM[0], bp.SPINDLE[2], bp.SPINDLE[3]), atol=0.02, err_msg="the spindle")
        # The cups are open: no skin on the nacelle's axis aft of the cup's floor.
        cup = min(r[0, 2] for r in bp.rings_of("cup", True))
        nacelle = next(p for p in self.whole if p.name == "nacelle_r")
        axis = np.array([[*bp.AXIS, z] for z in np.arange(cup + 0.1, 78.2, 0.2)])
        self.assertFalse(nacelle.solid.contains(axis, 0.0).any(), "the cup is open to its floor")

    def test_the_mesh_is_thinned_and_the_budgets_held(self) -> None:
        thin = sum(p.part.mesh.face_count for p in cv.with_twins(self.pieces))
        full = sum(p.part.mesh.face_count for p in cv.with_twins(self.whole))
        self.assertLess(thin, 0.5 * full, "rings and ring points their neighbours stand in for are left out")
        drawn = sum(p.part.mesh.face_count for p in cv.with_twins(bok.hull_pieces()))
        self.assertLess(drawn, thin, "the faces another piece buries whole are not drawn")
        whole = drawn + len(bok.POD_MOUNTS) * bp.cargo_pod(BRAKIRI).part.mesh.face_count
        self.assertLess(whole, CLASS_BUDGETS[bok.SHIP_CLASS].triangles, "the hull and three pods inside the cruiser's budget")
        self.assertLess(whole, TRIANGLES_AS_BUILT)
        parts = [TexturedPart(p.part.mesh, phase_steps(p.name, False), (), p.name) for p in cv.with_twins(bok.hull_pieces())]
        self.assertLess(cv.texel_of(parts, bok.ATLAS_PX), TEXEL_MAX_M)
        # The burial volumes and masses keep the whole table.
        self.assertEqual([p.part.mass_kg for p in self.pieces], [p.part.mass_kg for p in self.whole])

    def test_the_hull_is_one_piece_with_no_flicker_or_bleed(self) -> None:
        """The recipe's final gates (docs/howto-capital-ship.md, section 10): nothing stands off the hull, no two faces z-fight where
        the reference's parts share a surface, no corner shaded round; the pod alike. No authored LOD1, so LOD0 is the only level."""
        from tools.refview import hull_gates

        drawn = [(p.name, p.part.mesh) for p in cv.with_twins(bok.hull_pieces())]
        pod = [("pod", bp.cargo_pod(BRAKIRI).part.mesh)]
        self.assertEqual(hull_gates.one_hull([m.vertices[m.faces] for _, m in drawn]), [])
        for parts in (drawn, pod):
            self.assertEqual(hull_gates.flicker_scan({"LOD0": parts})["LOD0"], [])
            self.assertEqual(hull_gates.bleed_scan(parts), [])

    # --- the nozzles at the skin ----------------------------------------------------------------------------------------
    def test_every_nozzle_stands_on_the_skin_and_fires_clear(self) -> None:
        """T108's ray cast (2026-12-04): no port's rim starts inside the hull, and its exhaust meets none of it for 30 m."""
        solids = self.solids()
        by = {p.name: p.part for p in cv.with_twins(self.pieces)}
        nacelle = by["nacelle_r"]
        ports = [("main", nacelle.anchor("main").position, nacelle.anchor("main").direction, 1.0),
                 ("retro", bp.retro_port(), np.array([0.0, 0.0, -1.0]), bp.RETRO_RADIUS_M),
                 *((name, np.asarray(at), np.asarray(out), 0.2) for name, at, out in bok.rcs_ports(by))]  # fmt: skip
        for name, at, out, radius in ports:
            out = np.asarray(out, dtype=float)
            side = np.cross(out, (0.0, 1.0, 0.0) if abs(out[1]) < 0.9 else (1.0, 0.0, 0.0))
            side /= np.linalg.norm(side)
            up = np.cross(out, side)
            angles = np.linspace(0.0, 2.0 * np.pi, 16, endpoint=False)
            rim = np.asarray(at) + radius * (np.cos(angles)[:, None] * side + np.sin(angles)[:, None] * up)
            for solid in solids:
                self.assertFalse(solid.contains(np.concatenate([rim, [at]]), 0.0).any(), f"{name}: its rim is outside the hull")
            ray = np.concatenate([rim + d * out for d in np.arange(0.05, 30.0, 0.25)])
            for solid in solids:
                self.assertFalse(solid.contains(ray, 0.0).any(), f"{name}: its exhaust is clear")
        # The retro's bell meets the skin: its mouth stands just ahead of the shoulder, its body runs into it.
        z0, z1 = bp.retro_span()
        self.assertAlmostEqual(float(bp.retro_port()[2]), z0 - bp.RETRO_CLEAR_M, places=6)
        lo, hi = by["retro_r"].mesh.bounds()
        self.assertGreater(float(hi[2]), z1, "the bell reaches into the shoulder all round")


if __name__ == "__main__":
    unittest.main()
