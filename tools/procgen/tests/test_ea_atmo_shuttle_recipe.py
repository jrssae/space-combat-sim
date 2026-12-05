"""``ea_atmo_shuttle``, the Kestrel, rebuilt to the fighter recipe (M10-T97): the measured table, the 90 % rule's silhouettes, a cut
through every part, the per-piece fill, the detail checklist's counts and sizes, the thinned mesh and the atlas. The craft's files,
paint, drive and hardpoints are checked in test_ea_shuttles.py.

The checks against the reference are skipped where its model (references/, gitignored) is not in the checkout.
"""

from __future__ import annotations

import dataclasses
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ea_shuttles as es
from tools.procgen.core import civilian as cv
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import ea_atmo_shuttle as ap
from tools.procgen.parts import slabs

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / es.ATMO_REFERENCE  # gitignored, on the maintainer's machine
LENGTH_M = 29.0
THINNING_COSTS = 0.01  # the thinned mesh's score against the whole table's
DRAWN_SHARE = 0.5  # the drawn mesh against the whole table's (hidden faces left out, flat sides refilled)
DRAWN_FLOOR = 9_784  # the reference's own triangle count: thinning stops short of drawing less than it does
PIECES = 35  # the reference's shells of 0.3 m or more: every one is filled
# The vanes are mirrored on their engines (the maintainer, 2026-12-03), but the reference's own are not: their port blades are 1 to
# 4 cm thinner than the starboard ones, which the build mirrors. Through the prongs that costs a blade a centimetre plate's worth,
# and these cuts read 0.82 to 0.86; the waiver's floor (docs/assets-civilian.md, "Kestrel: the rebuild").
MIRRORED_VANE_CUTS = {("tailplane", 27.0), ("upper_vanes", 27.0), ("lower_vanes", 24.5)}
MIRRORED_VANE_FLOOR = 0.80


class EaAtmoShuttleRecipeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.style = es.ATMO.look.style
        cls.pieces = ap.assemble(cls.style)
        cls.whole = ap.assemble(cls.style, full=True)
        cls.table = ap.measured()
        cls._reference = None

    # --- helpers --------------------------------------------------------------------------------------------------------
    @classmethod
    def reference(cls) -> tuple[np.ndarray, np.ndarray]:
        """The reference's triangles in the ship's frame, its vanes and struts centred on their engines as the build has them (the
        maintainer, 2026-12-03), and the same with each shell's gaps filled."""
        if cls._reference is None:
            from tools.refview import ea_shuttle_measure as measure
            from tools.refview import refview

            from tools.refview.ea_atmo_shuttle_measure import centred

            raw, _ = refview.read_stl(REFERENCE_STL)
            model = refview.to_ship_frame(raw, refview.file_rotation(*es.ATMO_REFERENCE_MAPPING), LENGTH_M)[0]
            labels = refview.shells(model)
            model = centred(model, labels)  # its vanes and struts on their engines' axes, as the build has them
            cls._reference = (model, np.concatenate([measure.closed(model[labels == i]) for i in np.unique(labels)]))
        return cls._reference

    @staticmethod
    def triangles(pieces) -> np.ndarray:
        hull = Mesh.concatenate(p.part.mesh for p in cv.with_twins(pieces))
        return hull.vertices[hull.faces]

    def by_name(self) -> dict[str, Mesh]:
        return {p.part.name: ap.drawn(p.part.mesh) for p in self.pieces}  # as drawn

    # --- the table ------------------------------------------------------------------------------------------------------
    def test_the_table_holds_slabs_not_a_mesh(self) -> None:
        """The reference as stacks of slabs, each a section's corners where it starts and where it ends: no triangle of it."""
        t = self.table
        self.assertEqual((t["source"], t["length_m"], tuple(t["mapping"])), (REFERENCE_STL.name, LENGTH_M, es.ATMO_REFERENCE_MAPPING))
        self.assertEqual(set(t), {"_licence", "source", "mapping", "length_m", "min_piece_m", "shells"})
        self.assertTrue(t["_licence"].startswith("CC BY-NC-SA 4.0"), "the table keeps the reference's licence (Q118)")
        self.assertEqual(len(t["shells"]), 22, "every shell: the centre ones, one of each mirrored pair, the centre engine's side struts")
        self.assertEqual({side: sum(s["side"] == side for s in t["shells"]) for side in "crpa"}, {"c": 9, "r": 11, "p": 2, "a": 0})
        for shell in t["shells"]:
            self.assertEqual(set(shell) - {"frame"}, {"name", "side", "axis", "box", "slabs"})
            if "frame" in shell:
                frame = np.array(shell["frame"])
                np.testing.assert_allclose(frame @ frame.T, np.eye(3), atol=1e-6, err_msg="a measured frame is a true rotation")
            for t0, t1, outlines in shell["slabs"]:
                self.assertLessEqual(t0, t1)
                self.assertTrue(all(len(corner) == 4 for outline in outlines for corner in outline))
        named = {s["name"] for s in t["shells"]} - {""}
        engines = {f"{part}_{way}_{engine}" for part in ("vane", "strut", "brace") for way in ("up", "down") for engine in "cr"}
        engines = {name for name in engines if not name.startswith("brace_up_r") and not name.startswith("brace_down_r")}
        engines |= {f"brace_{way}_r_{side}" for way in ("up", "down") for side in ("out", "in")}  # the outer engine's side struts, each built
        self.assertEqual(named, {"body", "canopy", "intake", "fin", "tailplane", "wing", "nacelle", "nacelle_c", *engines})

    def test_centre_shells_are_measured_on_their_starboard_half(self) -> None:
        """A shell astride the centre plane is built as its starboard half and that half's mirror image."""
        for entry, shell in ap.shells():
            if entry["side"] == "c":
                self.assertGreater(float(shell.bounds()[0][0]), -0.02, entry["name"])
        body = self.by_name()["body"].vertices
        right = {tuple(v) for v in np.round(body[body[:, 0] > 1e-6], 6).tolist()}
        left = {tuple(v) for v in np.round(body[body[:, 0] < -1e-6] * ap.MIRROR, 6).tolist()}
        self.assertEqual(right, left)

    # --- the shape against the reference --------------------------------------------------------------------------------
    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        from tools.refview import compare

        model, _ = self.reference()
        result = compare.compare_shapes(model, self.triangles(self.pieces), LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        for view, score in result.views.items():
            self.assertGreater(score.iou, 0.99, view)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        """A cut through every part seen up close, each 0.90 or better read as it is (the three through the mirrored vanes' prongs
        0.80); and the thinned mesh scores what the whole table does, less the thinning's cost."""
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        model, _ = self.reference()
        build, whole = self.triangles(self.pieces), self.triangles(self.whole)
        self.assertEqual({part for part, *_ in es.ATMO_SECTION_PLANES},
                         {"bow_retros", "nose", "canopy", "body", "intake_r", "intake_l", "intake_profile", "spine_profile", "plan", "wing", "wing_plan",
                          "fin", "fin_profile", "tailplane", "pod_l", "pod_c", "pod_r", "pod_l_profile", "pod_c_profile", "pod_r_profile", "upper_vanes",
                          "lower_vanes", "vane_struts_low", "vane_struts_up"}, "a cut through every part")  # fmt: skip
        self.assertEqual(len(es.ATMO_SECTION_PLANES), 69)
        self.assertFalse([part for part, *_, flags in es.ATMO_SECTION_PLANES if flags], "every plane read as it is")
        failures = []
        for part, axis, value, window, pixel, _ in es.ATMO_SECTION_PLANES:
            plane = SectionPlane(part, axis, value, window)
            score, full = section_score(model, build, plane, pixel).iou, section_score(model, whole, plane, pixel).iou
            floor = MIRRORED_VANE_FLOOR if (part, value) in MIRRORED_VANE_CUTS else PASS_IOU
            if score < floor or score < full - THINNING_COSTS:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score:.3f} (the whole table {full:.3f})")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_piece_of_the_model_is_filled(self) -> None:
        """T97's per-piece check: each shell's cut read as it is, against the reference with its gaps filled (the canopy is open
        along its foot) and by its outline; the best counts. All 35 fill."""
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
                unfilled.append(f"{plane.name}: {best:.3f}")
        self.assertEqual(unfilled, [])

    # --- the detail checklist -------------------------------------------------------------------------------------------
    def test_the_parts_are_the_references(self) -> None:
        """The detail checklist's sizes, places and counts (docs/assets-civilian.md, "Kestrel: the rebuild")."""
        meshes = self.by_name()
        expected = {  # piece: (x from, x to), (y from, y to), (z from, z to)
            "body": ((-11.64, 11.64), (-2.46, 1.97), (0.0, 21.73)),
            "spine": ((-1.95, 1.95), (0.33, 1.83), (2.02, 20.32)),
            "intake_r": ((4.52, 9.35), (-0.17, 1.6), (10.45, 20.02)),
            "wing_r": ((10.55, 25.82), (-0.67, 3.75), (16.6, 29.0)),
            "fin": ((-0.13, 0.13), (1.71, 3.97), (14.45, 24.8)),
            "tailplane": ((-8.26, 8.26), (3.87, 4.85), (21.38, 27.45)),
            "engine_c": ((-1.76, 1.76), (-2.3, 1.23), (20.05, 24.56)),
            "engine_r": ((3.25, 6.78), (-4.85, 4.34), (20.03, 28.78)),
            "vanes": ((-1.66, 1.66), (-4.85, 4.34), (20.43, 28.78)),
        }
        self.assertEqual(set(meshes), set(expected))
        for name, spans in expected.items():
            lo, hi = meshes[name].vertices.min(axis=0), meshes[name].vertices.max(axis=0)
            for axis, span in enumerate(spans):
                np.testing.assert_allclose((lo[axis], hi[axis]), span, atol=0.05, err_msg=f"{name} along {'xyz'[axis]}")
        count = lambda piece: sum(ap.placing(entry)[0] == piece for entry, _ in ap.shells())  # noqa: E731
        # Each engine: two forked vanes, a middle strut under the upper one and over the lower one, two side struts to each. The
        # centre engine's set is its own piece (its side struts a pair in it); the starboard engine's rides on its nacelle.
        self.assertEqual({name: count(name) for name in ("engine_r", "engine_c", "vanes")}, {"engine_r": 9, "engine_c": 1, "vanes": 6})
        for entry, shell in ap.shells():  # each vane and strut centred on its engine, mirrored (the maintainer, 2026-12-03)
            if entry["name"].startswith(ap.VANE_PARTS):
                tris = ap.skin(entry, shell, full=True)
                axis = ap.ENGINE_X if entry["side"] == "r" else 0.0
                if entry["name"].startswith("brace_") and entry["side"] == "r":
                    twin = ap.entry_named(entry["name"].replace("_out", "_in") if entry["name"].endswith("_out") else entry["name"].replace("_in", "_out"))
                    tris = np.concatenate([tris, ap.skin(*twin, full=True)])
                lo, hi = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
                self.assertAlmostEqual(0.5 * float(lo[0] + hi[0]), axis, delta=0.005, msg=entry["name"])

    def test_the_vanes_are_forked(self) -> None:
        """Each vane's aft end is split in two prongs."""
        for entry, shell in ap.shells():
            if entry["name"].startswith("vane_"):
                tris = ap.skin(entry, shell, full=True)
                lo, hi = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
                from tools.refview.sections import SectionPlane, section_mask

                z = float(hi[2]) - 0.6
                mask = section_mask(tris, SectionPlane("prongs", 2, z, (float(lo[0]) - 0.1, float(hi[0]) + 0.1, float(lo[1]) - 0.1, float(hi[1]) + 0.1)), 0.01)
                columns = mask.any(axis=0).astype(int)
                self.assertEqual(int((np.diff(columns) == 1).sum()) + int(columns[0]), 2, entry["name"])

    def test_the_windshield_and_the_nozzles(self) -> None:
        """The windshield's three panes, sunk into the canopy's solid front, are glass and nothing else is; each nacelle's nozzle is
        hollow with a glowing floor, and nothing else glows."""
        spine = self.by_name()["spine"]
        panes = spine.face_material == spine.material_index(self.style.material("canopy_glass").name)
        corners = spine.vertices[spine.faces[panes]]
        self.assertAlmostEqual(float(0.5 * np.linalg.norm(np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0]), axis=1).sum()),
                               0.66, delta=0.05, msg="the panes' area, not the whole front")  # fmt: skip
        spans = sorted(zip(corners[:, :, 0].min(axis=1), corners[:, :, 0].max(axis=1), strict=True))
        reach, gaps = spans[0][1], 0
        for lo, hi in spans[1:]:
            gaps += lo > reach + 0.05
            reach = max(reach, hi)
        self.assertEqual(gaps, 2, "three panes across, a post between each two")
        glass = spine.vertices[np.unique(spine.faces[panes])]
        self.assertGreater(float(np.ptp(glass[:, 0])), 2.0, "across the canopy's front")
        self.assertLess(float(glass[:, 2].max()), ap.EYE[2], "the pilot's eye is behind the glass")
        self.assertTrue(float(glass[:, 1].min()) < ap.EYE[1] < float(glass[:, 1].max()), "and level with it")
        throat = self.style.material("nozzle_throat").name
        for name, mesh in self.by_name().items():
            if name in ("engine_r", "engine_c"):
                glow = mesh.vertices[np.unique(mesh.faces[mesh.face_material == mesh.material_index(throat)])]
                self.assertAlmostEqual(float(np.ptp(glow[:, 0])), 2.0 * ap.ENGINE_EXIT_R, delta=0.03, msg=name)
                self.assertGreater(float(glow[:, 2].min()), 0.8 * LENGTH_M, name)
            else:
                self.assertNotIn(throat, {m.name for m in mesh.materials}, name)

    def test_the_hardpoints_sit_on_the_measured_skin(self) -> None:
        """The braking ports on the nose's rim, the plumes in the nozzles, the side thruster on the wing's root."""
        np.testing.assert_allclose(ap.retro(), ap.RETRO[:3], atol=0.01)
        lo, hi = ap.nozzle()
        main = next(p for p in self.pieces if p.name == "engine_r").part.anchor("main").position
        self.assertTrue(lo[0] < main[0] < hi[0] and lo[1] < main[1] < hi[1], "the plume comes out of the nozzle")
        self.assertAlmostEqual(float(main[2]), float(hi[2]), delta=0.01)
        x, y, z = ap.wing_root_port()
        self.assertGreater(x, float(ap.measured()["shells"][0]["box"][3]), "outboard of the body's rim")
        self.assertAlmostEqual(float(ap.on_skin((x, 5.0, z), (0.0, -1.0, 0.0))[1]), y, delta=0.01, msg="on the wing's lower face")

    # --- the thinned mesh -----------------------------------------------------------------------------------------------
    def test_the_mesh_is_thinned_and_the_mass_is_the_whole_tables(self) -> None:
        """T94: the mesh leaves out the corners and planes the rest stands in for (within a centimetre, the recipe's) and draws
        each flat side in as few triangles as its rim asks for; the mass and the hit volumes come from the whole table."""
        self.assertLessEqual(max(ap.LEAN_TOL_M, *ap.LEAN_TOLS.values()), 0.01)
        count = lambda pieces: sum(ap.drawn(p.part.mesh).face_count for p in cv.with_twins(pieces))  # noqa: E731
        thin, whole = count(self.pieces), count(self.whole)
        self.assertLessEqual(thin, CLASS_BUDGETS["small_craft"].triangles)
        self.assertLess(thin, DRAWN_SHARE * whole)
        self.assertGreater(thin, DRAWN_FLOOR, "the detail is there")
        masses = lambda pieces: {p.part.name: p.part.mass_kg for p in pieces}  # noqa: E731
        self.assertEqual(masses(self.pieces), masses(self.whole))
        self.assertAlmostEqual(sum(p.part.mass_kg for p in cv.with_twins(self.pieces)), ap.HULL_MASS_KG, delta=1.0)
        boxes = lambda pieces: [(c.name, c.center.tolist(), c.size.tolist() if c.size is not None else c.radius) for p in pieces for c in p.part.collision]  # noqa: E731
        self.assertEqual(boxes(self.pieces), boxes(self.whole))
        self.assertLessEqual(sum(len(p.part.collision) for p in cv.with_twins(self.pieces)), 110)

    def test_thinning_keeps_a_shell_s_volume(self) -> None:
        """A thinned shell, its flat sides redrawn, is still closed and holds what the table's does."""
        volume = lambda t: float(np.einsum("ij,ij->i", t[:, 0], np.cross(t[:, 1], t[:, 2])).sum()) / 6.0  # noqa: E731
        open_area = lambda t: 0.5 * np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]).sum(axis=0)  # nothing for a closed skin  # noqa: E731
        for entry, shell in ap.shells():
            if entry["name"] in ("body", "canopy", "intake", "wing", "nacelle", "tailplane"):
                thin, whole = volume(ap.skin(entry, shell)), volume(ap.skin(entry, shell, full=True))
                self.assertAlmostEqual(thin / whole, 1.0, delta=0.01, msg=entry["name"])
                np.testing.assert_allclose(open_area(ap.skin(entry, shell)), open_area(ap.skin(entry, shell, full=True)), atol=0.02,
                                           err_msg=f"{entry['name']}: thinning opens no hole")  # fmt: skip
                self.assertLess(float(np.linalg.norm(open_area(ap.skin(entry, shell, full=True)))), 0.06, f"{entry['name']}: the table is closed")


if __name__ == "__main__":
    unittest.main()
