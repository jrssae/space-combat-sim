"""``ea_shuttle`` rebuilt to the fighter recipe (M10-T97): the measured table, the 90 % rule's silhouettes, a cut through every
part, the per-piece fill, the detail checklist's counts and sizes, the thinned mesh and the atlas. The craft's files, paint, drive
and hardpoints are checked in test_ea_shuttles.py.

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
from tools.procgen.parts import ea_shuttle as sp
from tools.procgen.parts import slabs

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / es.SHUTTLE_REFERENCE  # gitignored, on the maintainer's machine
THINNING_COSTS = 0.035  # the thinned mesh's score against the whole table's (the roof's plan loses the most, 0.03: its pipes)
DRAWN_SHARE = 0.6  # the drawn mesh against the whole table's (Q125: hidden faces left out, flat sides refilled)
DRAWN_FLOOR = 20_000
PIECES = 282  # the reference's shells of 0.3 m or more
PIECES_FILLED = 279
# Shells under the bar, each for a reason of the reference's own (docs/assets-civilian.md, "EA shuttle: the rebuild").
PIECE_WAIVERS = {
    "shell at (+9.0, +0.1, 35.0), 0.3 x 0.4 x 4.9 m": "a stern side rail: a channel 0.10 m wide with its inboard side open, so its cut "
    "fills to the window's edge; built as the closed bar its three walls bound (0.77; the whole table 0.78)",
    "shell at (-9.0, +0.1, 35.0), 0.3 x 0.4 x 4.9 m": "the port stern side rail, as the starboard one",
    "shell at (+0.6, -0.2, 1.4), 0.6 x 0.2 x 0.1 m": "a 0.1 m plate on the nose's face, 15 pixels thick in its window (0.87, the whole table the same)",
}
WAIVER_FLOOR = 0.75


class EaShuttleRecipeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.style = es.SHUTTLE.look.style
        cls.pieces = sp.assemble(cls.style)
        cls.whole = sp.assemble(cls.style, full=True)
        cls.table = sp.measured()
        cls._reference = None

    # --- helpers --------------------------------------------------------------------------------------------------------
    @classmethod
    def reference(cls) -> tuple[np.ndarray, np.ndarray]:
        """The reference's triangles in the ship's frame, and the same with each shell's gaps filled."""
        if cls._reference is None:
            from tools.refview import ea_shuttle_measure as measure
            from tools.refview import refview

            raw, _ = refview.read_stl(REFERENCE_STL)
            model = refview.to_ship_frame(raw, refview.file_rotation(*es.SHUTTLE_REFERENCE_MAPPING), es.SHUTTLE_LENGTH_M)[0]
            labels = refview.shells(model)
            cls._reference = (model, np.concatenate([measure.closed(model[labels == i]) for i in np.unique(labels)]))
        return cls._reference

    @staticmethod
    def triangles(pieces) -> np.ndarray:
        hull = Mesh.concatenate(p.part.mesh for p in cv.with_twins(pieces))
        return hull.vertices[hull.faces]

    def by_name(self) -> dict[str, Mesh]:
        return {p.part.name: sp.drawn(p.part.mesh) for p in self.pieces}  # as drawn

    # --- the table ------------------------------------------------------------------------------------------------------
    def test_the_table_holds_slabs_not_a_mesh(self) -> None:
        """The reference as stacks of slabs, each a section's corners where it starts and where it ends: no triangle of it."""
        t = self.table
        self.assertEqual((t["source"], t["length_m"], tuple(t["mapping"])), (REFERENCE_STL.name, es.SHUTTLE_LENGTH_M, es.SHUTTLE_REFERENCE_MAPPING))
        self.assertEqual(set(t), {"_licence", "source", "mapping", "length_m", "min_piece_m", "shells"})
        self.assertTrue(t["_licence"].startswith("CC BY-NC-SA 4.0"), "the table keeps the reference's licence (Q118)")
        self.assertEqual(len(t["shells"]), 162, "every shell of 0.3 m or more: centre shells, one of each mirrored pair, the lone ones")
        self.assertEqual({side: sum(s["side"] == side for s in t["shells"]) for side in "cra"}, {"c": 27, "r": 120, "a": 15})
        for shell in t["shells"]:
            self.assertEqual(set(shell) - {"frame"}, {"name", "side", "axis", "box", "slabs"})
            for t0, t1, outlines in shell["slabs"]:
                self.assertLessEqual(t0, t1)
                self.assertTrue(all(len(corner) == 4 for outline in outlines for corner in outline))
        named = {s["name"] for s in t["shells"]} - {""}
        self.assertEqual(named, {"hull", "cheek", "hood", "spine", "hatch_plate", "hatch_ring_low", "hatch_ring_high", "arch", "wing_plate"})

    def test_centre_shells_are_measured_on_their_starboard_half(self) -> None:
        """A shell astride the centre plane is built as its starboard half and that half's mirror image, so the mesh is
        symmetric to the last digit."""
        for entry, shell in sp.shells():
            if entry["side"] == "c":
                self.assertGreater(float(shell.bounds()[0][0]), -0.02, entry["name"] or str(entry["box"]))
        hull = self.by_name()["hull_cabin"].vertices
        hull = hull[(hull[:, 2] > sp.CHUNK_CUTS[0] + 1e-6) & (hull[:, 2] < sp.CHUNK_CUTS[1] - 1e-6)]  # the cut faces are drawn across both halves
        right = {tuple(v) for v in np.round(hull[hull[:, 0] > 1e-6], 6).tolist()}
        left = {tuple(v) for v in np.round(hull[hull[:, 0] < -1e-6] * sp.MIRROR, 6).tolist()}
        self.assertEqual(right, left)

    # --- the shape against the reference --------------------------------------------------------------------------------
    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        from tools.refview import compare

        model, _ = self.reference()
        result = compare.compare_shapes(model, self.triangles(self.pieces), es.SHUTTLE_LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        for view, score in result.views.items():
            self.assertGreater(score.iou, 0.99, view)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        """A cut through every part seen up close, each 0.90 or better as its flags read it; and the thinned mesh scores what
        the whole table does, less the thinning's cost."""
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        model, closed = self.reference()
        build, whole = self.triangles(self.pieces), self.triangles(self.whole)
        self.assertEqual({part for part, *_ in es.SHUTTLE_SECTION_PLANES},
                         {"bow_block", "nose", "cheek_pods", "hood", "cabin", "dorsal_antenna", "dorsal_rails", "ventral_tubes", "dorsal_stern_kit",
                          "stern", "engine_block", "engine_nozzle", "stern_hatch", "stern_side_rails", "roof_plan", "keel_plan", "plan",
                          "flank_panels", "cheek_engine_profile", "rails_profile", "spine_profile"}, "a cut through every part")  # fmt: skip
        self.assertEqual(len(es.SHUTTLE_SECTION_PLANES), 44)
        plain = {part for part, *_, flags in es.SHUTTLE_SECTION_PLANES if not flags}
        self.assertEqual(plain, {part for part, *_ in es.SHUTTLE_SECTION_PLANES}, "every part has a cut read as it is")
        failures = []
        for part, axis, value, window, pixel, flags in es.SHUTTLE_SECTION_PLANES:
            plane = SectionPlane(part, axis, value, window, outline=es.OUTLINE in flags)
            against = closed if es.CLOSED in flags else model
            score, full = section_score(against, build, plane, pixel).iou, section_score(against, whole, plane, pixel).iou
            if score < PASS_IOU or score < full - THINNING_COSTS:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score:.3f} (the whole table {full:.3f})")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_piece_of_the_model_is_filled_or_waived_by_name(self) -> None:
        """T97's per-piece check. Many of the reference's shells are open where they stand against another, so each shell's
        cut is read three ways and its best counts: as it is, against the reference with every shell's gaps filled, and by its
        outline. A shell under 0.90 must be named in ``PIECE_WAIVERS``."""
        from tools.refview.piece_fill import shell_planes
        from tools.refview.sections import PASS_IOU, section_score

        model, closed = self.reference()
        build = self.triangles(self.pieces)
        planes = shell_planes(model)
        self.assertEqual(len(planes), PIECES)
        filled, unexplained = 0, []
        for plane, pixel in planes:
            best = max(section_score(model, build, plane, pixel).iou, section_score(closed, build, plane, pixel).iou,
                       section_score(closed, build, dataclasses.replace(plane, outline=True), pixel).iou)  # fmt: skip
            if best >= PASS_IOU:
                filled += 1
            elif plane.name in PIECE_WAIVERS:
                self.assertGreater(best, WAIVER_FLOOR, plane.name)
            else:
                unexplained.append(f"{plane.name}: {best:.3f}")
        self.assertEqual(unexplained, [])
        self.assertGreaterEqual(filled, PIECES_FILLED)

    # --- the detail checklist -------------------------------------------------------------------------------------------
    def test_the_parts_are_the_references(self) -> None:
        """The detail checklist's sizes, places and counts (docs/assets-civilian.md, "EA shuttle: the rebuild")."""
        meshes = self.by_name()
        expected = {  # piece: (x from, x to), (y from, y to), (z from, z to)
            "hull_bow": ((-8.1, 8.1), (-4.61, 3.36), (1.11, 11.11)),
            "hull_cabin": ((-8.13, 8.13), (-4.65, 3.39), (11.11, 26.09)),
            "hull_stern": ((-9.39, 9.39), (-5.36, 4.1), (26.09, 38.0)),
            "nose_pipes_r": ((4.08, 8.46), (-1.77, 0.73), (1.46, 10.92)),
            "hood": ((-3.54, 3.54), (1.7, 3.39), (5.11, 11.2)),
            "spine": ((-2.08, 2.08), (-4.58, 4.88), (22.16, 36.83)),
            "engine_r": ((1.89, 7.75), (-2.27, 1.02), (35.81, 36.55)),
            "stern_plate": ((-1.2, 1.2), (-3.61, 2.56), None),
        }
        for name, spans in expected.items():
            lo, hi = meshes[name].vertices.min(axis=0), meshes[name].vertices.max(axis=0)
            for axis, span in enumerate(spans):
                if span is not None:
                    np.testing.assert_allclose((lo[axis], hi[axis]), span, atol=0.12, err_msg=f"{name} along {'xyz'[axis]}")
        self.assertEqual(set(meshes), {"hull_bow", "hull_cabin", "hull_stern", "nose_blocks", "nose_pipes_r", "hood", "spine", "engine_r",
                                       "stern_plate", "fittings_bow_r", "fittings_cabin", "fittings_cabin_r", "fittings_stern",
                                       "fittings_stern_r"})  # fmt: skip
        count = lambda piece: sum(sp.placing(entry)[0] == piece for entry, _ in sp.shells())  # noqa: E731
        self.assertEqual({name: count(name) for name in ("nose_blocks", "stern_plate", "fittings_cabin_r", "fittings_stern_r")},
                         {"nose_blocks": 15, "stern_plate": 3, "fittings_cabin_r": 35, "fittings_stern_r": 81})
        pipes = [entry for entry, _ in sp.shells() if sp.is_pipe(entry)]
        self.assertEqual(len(pipes), 17, "the roof's and the keel's pipes and the stern's rails are round, not boxes")

    def test_the_hood_has_its_window_and_the_stern_its_engine_panels(self) -> None:
        """The hood's sunk window is dark glass in a frame; each wing plate's sunk panel glows, and nothing else does."""
        hood, engine = self.by_name()["hood"], self.by_name()["engine_r"]
        self.assertEqual({m.name for m in hood.materials}, {self.style.material(r).name for r in ("hull", "canopy_hull", "canopy_frame", "canopy_glass")})
        glass = hood.vertices[np.unique(hood.faces[hood.face_material == hood.material_index(self.style.material("canopy_glass").name)])]
        self.assertLess(float(np.ptp(glass[:, 2])), 0.02, "the panes lie flat in the window's floor")
        self.assertGreater(float(np.ptp(glass[:, 0])), 3.0, "across the window's width")
        self.assertGreater(sp.EYE[2], float(glass[:, 2].max()), "the pilot's eye is behind the glass")
        self.assertTrue(float(glass[:, 1].min()) < sp.EYE[1] < float(glass[:, 1].max()), "and level with it")
        throat = self.style.material("nozzle_throat").name
        glow = engine.vertices[np.unique(engine.faces[engine.face_material == engine.material_index(throat)])]
        self.assertGreater(float(np.ptp(glow[:, 0])), 3.0, "a wide panel")
        self.assertGreater(float(glow[:, 2].min()), 0.9 * sp.LENGTH_M)
        for name, mesh in self.by_name().items():
            if name != "engine_r":
                self.assertNotIn(throat, {m.name for m in mesh.materials}, name)

    def test_the_chine_slots_are_dark_inside(self) -> None:
        """The approved paint's five dark slots on each upper chine (Q90): every face inside a slot is dark, and no other hull face."""
        dark = sp.material_of(self.style, sp.SLOT_ROLE).name
        self.assertEqual(sp.material_of(self.style, sp.SLOT_ROLE).albedo, self.style.material("canopy_glass").albedo, "the window's dark glass")
        cabin = self.by_name()["hull_cabin"]
        sunk = cabin.vertices[cabin.faces[cabin.face_material == cabin.material_index(dark)]]
        mid = sunk.mean(axis=1)
        self.assertEqual(int((mid[:, 0] > 0.0).sum()), int((mid[:, 0] < 0.0).sum()), "both chines alike")
        starboard = mid[mid[:, 0] > 0.0]
        runs = np.split(np.sort(starboard[:, 2]), np.flatnonzero(np.diff(np.sort(starboard[:, 2])) > 0.5) + 1)
        self.assertEqual(len(runs), 5, "five slots a side")
        self.assertGreater(float(starboard[:, 1].min()), 1.4, "on the upper chine")
        up = np.cross(sunk[:, 1] - sunk[:, 0], sunk[:, 2] - sunk[:, 0])
        floor = (up[:, 1] > 0.999 * np.linalg.norm(up, axis=1)) & (mid[:, 0] > 0.0)
        self.assertAlmostEqual(float(0.5 * np.linalg.norm(up[floor], axis=1).sum()), 5 * 1.41, delta=0.3, msg="each slot's whole floor")
        # The game's clear coat would mirror the key light off those level floors: every slot face shades as the chine instead.
        shade = cabin.vertex_normals()[cabin.faces[cabin.face_material == cabin.material_index(dark)]].reshape(-1, 3)
        self.assertLess(float(np.ptp(np.abs(shade), axis=0).max()), 1e-6, "one normal for every slot face, mirrored port")
        self.assertAlmostEqual(float(shade[0, 1]), 0.84, delta=0.01, msg="the chine's")
        # The floors are openings into the hull: kept as hidden faces, with a dark space behind each.
        whole = next(p for p in self.pieces if p.name == "hull_cabin").part.mesh
        self.assertIn(dark + sp.HIDDEN, {m.name for m in whole.materials})
        self.assertNotIn(dark + sp.HIDDEN, {m.name for m in cabin.materials})
        well = cabin.vertices[cabin.faces[cabin.face_material == cabin.material_index(sp.material_of(self.style, "canopy_well").name)]]
        self.assertEqual(len(well), 180, "nine flat sides behind each of the ten")
        for name in ("hull_bow", "hull_stern"):
            self.assertNotIn(dark, {m.name for m in self.by_name()[name].materials}, name)

    def test_the_hardpoints_sit_on_the_measured_skin(self) -> None:
        """The braking nozzles stand on the nose's face, the plumes in the engine panels, the hatch on the stern plate's face."""
        nose = sp.on_skin((sp.BRAKE.at[0], sp.AXIS_Y, 0.5 * sp.LENGTH_M), (0.0, 0.0, -1.0))
        self.assertTrue(sp.BRAKE.at[2] < nose[2] < sp.BRAKE.at[2] + sp.BRAKE.root_m, "out of the skin and rooted in it")
        anchors = sp.anchors_of("engine_r")
        lo, hi = sp.recess(sp.shell_named("wing_plate"))
        self.assertTrue(lo[0] < anchors["main"].position[0] < hi[0], "the plume comes out of the engine panel")
        self.assertAlmostEqual(float(sp.anchors_of("stern_plate")["hatch"].position[2]), 37.24, delta=0.02)

    # --- the thinned mesh -----------------------------------------------------------------------------------------------
    def test_the_mesh_is_thinned_and_the_mass_is_the_whole_tables(self) -> None:
        """T94: the mesh leaves out the corners and planes the rest stands in for and draws each flat side in as few triangles
        as its rim asks for; the mass and the hit volumes come from the whole table."""
        count = lambda pieces: sum(sp.drawn(p.part.mesh).face_count for p in cv.with_twins(pieces))  # noqa: E731
        thin, whole = count(self.pieces), count(self.whole)
        self.assertLessEqual(thin, CLASS_BUDGETS["small_craft"].triangles)
        self.assertLess(thin, DRAWN_SHARE * whole)
        self.assertGreater(thin, DRAWN_FLOOR, "the detail is there")
        masses = lambda pieces: {p.part.name: p.part.mass_kg for p in pieces}  # noqa: E731
        self.assertEqual(masses(self.pieces), masses(self.whole))
        self.assertAlmostEqual(sum(p.part.mass_kg for p in cv.with_twins(self.pieces)), sp.HULL_MASS_KG, delta=1.0)
        boxes = lambda pieces: [(c.name, c.center.tolist(), c.size.tolist()) for p in pieces for c in p.part.collision]  # noqa: E731
        self.assertEqual(boxes(self.pieces), boxes(self.whole))
        # 156 since the bow cheeks' slabs were split to keep the hit volumes inside the hull (13c0a448)
        self.assertLessEqual(sum(len(p.part.collision) for p in cv.with_twins(self.pieces)), 160)

    def test_thinning_keeps_a_shell_s_volume(self) -> None:
        """A thinned shell, its flat sides redrawn, is still closed and holds what the table's does."""
        for entry, shell in sp.shells():
            if entry["name"] in ("hull", "cheek", "hood", "spine"):
                volume = lambda t: float(np.einsum("ij,ij->i", t[:, 0], np.cross(t[:, 1], t[:, 2])).sum()) / 6.0  # noqa: E731
                thin, whole = volume(sp.skin(entry, shell)), volume(sp.skin(entry, shell, full=True))
                self.assertAlmostEqual(thin / whole, 1.0, delta=0.01, msg=entry["name"])

    def test_a_cut_chunk_is_closed(self) -> None:
        """Each of the hull's three chunks is shut where it was cut, so a chunk that breaks away shows no open end."""
        total = 0.0
        for span in sp.CHUNK_SPANS:
            tris, shut = sp.hull_skin(span, full=True)
            self.assertTrue(shut.any())
            area = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]).sum(axis=0)
            np.testing.assert_allclose(area, 0.0, atol=0.5, err_msg="a closed skin's faces sum to nothing (m2; a cut face is 109)")
            total += float(np.einsum("ij,ij->i", tris[:, 0], np.cross(tris[:, 1], tris[:, 2])).sum()) / 6.0
        hull = next((entry, shell) for entry, shell in sp.shells() if entry["name"] == "hull")
        whole = sp.skin(*hull, full=True)
        self.assertAlmostEqual(total, float(np.einsum("ij,ij->i", whole[:, 0], np.cross(whole[:, 1], whole[:, 2])).sum()) / 6.0, delta=1.0)

    def test_flat_sides_are_redrawn_without_losing_area(self) -> None:
        """A side cut into a strip per slab comes back as the same side in fewer triangles."""
        strip = np.array([[[x, 0.0, 0.0], [x + 1.0, 0.0, 0.0], [x + 1.0, 2.0, 0.0]] for x in range(6)]
                         + [[[x, 0.0, 0.0], [x + 1.0, 2.0, 0.0], [x, 2.0, 0.0]] for x in range(6)], dtype=float)  # fmt: skip
        again = slabs.flat_sides(strip)
        self.assertEqual(len(again), 2)
        area = lambda t: float(0.5 * np.linalg.norm(np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]), axis=1).sum())  # noqa: E731
        self.assertAlmostEqual(area(again), area(strip), places=6)
        np.testing.assert_allclose(np.cross(again[:, 1] - again[:, 0], again[:, 2] - again[:, 0])[:, 2] > 0.0, True)


if __name__ == "__main__":
    unittest.main()
