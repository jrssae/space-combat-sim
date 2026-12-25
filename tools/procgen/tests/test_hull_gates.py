"""The generic hull gates (M10-T99; docs/howto-capital-ship.md, sections 5, 6, 8 and 10) on made-up meshes: one hull, balloon
shading, flicker per level, a sliced hull's joins and cut planes, metres a texel, the detail tile's contrast by feature size, and
the bench rule, turrets only on the model's own seats, rotors that keep all their geometry, a bay's hall as drawn, and the walls
at a sliced hull's cuts."""

from __future__ import annotations

import json
import re
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import numpy as np

from tools.procgen.core import geometry as g
from tools.refview import bench_gate as bg
from tools.refview import hull_gates as hg
from tools.refview.hull_score import box_triangles

REPO = Path(__file__).resolve().parents[3]


GREY = g.Material("grey", (0.5, 0.5, 0.5))


def box_mesh(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> g.Mesh:
    """A box with hard edges (its corners not shared between faces)."""
    lo_, hi_ = np.asarray(lo, float), np.asarray(hi, float)
    return g.box(hi_ - lo_, GREY, center=0.5 * (lo_ + hi_))


class MeshGateTests(unittest.TestCase):
    def test_one_hull_finds_only_the_group_standing_off(self) -> None:
        hull, seated, off = (box_triangles(np.array(lo, float), np.array(hi, float)) for lo, hi in
                             (((0, 0, 0), (10, 10, 100)), ((10, 0, 0), (14, 4, 4)), ((12, 0, 20), (16, 4, 24))))
        self.assertEqual(hg.one_hull([hull, seated]), [])
        loose = hg.one_hull([hull, seated, off])
        self.assertEqual(len(loose), 1)
        self.assertAlmostEqual(float(loose[0][0]), 2.0, places=3)

    def test_flicker_is_scanned_per_level(self) -> None:
        a, b = box_mesh((0, 0, 0), (10, 10, 10)), box_mesh((2, 2, 8), (8, 8, 10.01))  # b's top 1 cm over a's, facing the same way
        hits = hg.flicker_scan({"LOD0": [("a", a), ("b", b)], "far": [("a", a)]})
        self.assertEqual(len(hits["LOD0"]), 1)
        self.assertEqual(hits["far"], [])

    def test_a_welded_box_reads_as_a_balloon(self) -> None:
        """Smooth normals across a box's corners (a welded box): the bleed-through scan names it."""
        welded = g.Mesh(np.array([[x, y, z] for x in (0, 1) for y in (0, 1) for z in (0, 1)], float),
                      np.array([[0, 1, 3], [0, 3, 2], [4, 6, 7], [4, 7, 5], [0, 4, 5], [0, 5, 1], [2, 3, 7], [2, 7, 6], [0, 2, 6], [0, 6, 4],
                                [1, 5, 7], [1, 7, 3]]), np.zeros(12, dtype=int), (GREY,))
        self.assertEqual([f.kind for f in hg.bleed_scan([("welded", welded)])], ["bulbous"])
        self.assertEqual(hg.bleed_scan([("split", box_mesh((0, 0, 0), (1, 1, 1)))]), [])


class SectionGateTests(unittest.TestCase):
    SECTIONS = [dict(name="bow", z0=None, z1=-100.0, aabb_min=[0, 0, -50], aabb_max=[0, 0, 50]),
                dict(name="mid", z0=-100.0, z1=100.0, aabb_min=[0, 0, -100], aabb_max=[0, 0, 100]),
                dict(name="stern", z0=100.0, z1=None, aabb_min=[0, 0, -60], aabb_max=[0, 0, 60])]

    def test_sound_sections_have_no_problems(self) -> None:
        self.assertEqual(hg.section_joins(self.SECTIONS), [])

    def test_disagreeing_planes_an_open_inner_end_and_a_long_section_are_named(self) -> None:
        bad = [dict(s) for s in self.SECTIONS]
        bad[1]["z0"] = -99.9
        bad[2]["aabb_max"] = [0, 0, 2000.0]
        bad.append(dict(name="tail", z0=None, z1=None))
        problems = hg.section_joins(bad)
        self.assertTrue(any("disagree" in p for p in problems), problems)
        self.assertTrue(any("over 1500" in p for p in problems), problems)
        self.assertTrue(any("tail: an inner end is open" in p for p in problems), problems)

    def test_the_join_tolerance_is_the_games(self) -> None:
        gd = (REPO / "src" / "rendering" / "piece_sections.gd").read_text(encoding="utf-8")
        self.assertAlmostEqual(float(re.search(r"JOIN_TOLERANCE_M: float = ([\d.]+)", gd).group(1)), hg.JOIN_TOLERANCE_M)

    def test_faces_fighting_across_a_cut_plane_are_found(self) -> None:
        fore = box_mesh((0, 0, -10), (10, 10, 0))  # its end face at the cut, facing aft
        fitting, set_back = box_mesh((2, 2, -0.5), (8, 8, 0.01)), box_mesh((2, 2, -0.5), (8, 8, 0.5))  # in the aft section
        self.assertEqual(len(hg.cut_plane_flicker([("fore", fore), ("aft", fitting)], [0.0])), 1, "its top 1 cm past the end face")
        self.assertEqual(hg.cut_plane_flicker([("fore", fore), ("aft", set_back)], [0.0]), [], "half a metre past it")


class SkinGateTests(unittest.TestCase):
    def test_metres_a_texel_per_region(self) -> None:
        """Two 10 m squares, one over a quarter of a 1 024 px atlas (512 px: about 2 cm a texel), one over a 64 px corner."""
        def square(x0: float) -> np.ndarray:
            return np.array([[(x0, 0, 0), (x0 + 10, 0, 0), (x0 + 10, 10, 0)], [(x0, 0, 0), (x0 + 10, 10, 0), (x0, 10, 0)]], float)

        def uv(size: float) -> np.ndarray:
            return np.array([[(0, 0), (size, 0), (size, size)], [(0, 0), (size, size), (0, size)]], float)

        tris, uvs = np.concatenate([square(0.0), square(100.0)]), np.concatenate([uv(0.5), uv(1 / 16)])
        got = hg.metres_per_texel(tris, uvs, 1024, {"fine": ((-1, -1, -1), (11, 11, 1)), "coarse": ((99, -1, -1), (111, 11, 1)),
                                                    "empty": ((500, 0, 0), (600, 1, 1))})
        self.assertAlmostEqual(got["fine"], 10 / 512, places=3)
        self.assertAlmostEqual(got["coarse"], 10 / 64, places=3)
        self.assertNotIn("empty", got)

    def test_fine_grain_falls_with_block_size_and_soft_blocks_do_not(self) -> None:
        rng = np.random.default_rng(3)
        grain = rng.random((512, 512))
        blocks = np.kron(rng.random((4, 4)), np.ones((128, 128)))  # soft rectangles as big as the biggest block: magnified pixels
        self.assertTrue(hg.falls_with_size(hg.block_std_curve(grain)))
        self.assertFalse(hg.falls_with_size(hg.block_std_curve(blocks)))
        self.assertLess(hg.contrast_ratio(hg.block_std_curve(grain)), 0.2)
        self.assertAlmostEqual(hg.contrast_ratio(hg.block_std_curve(blocks)), 1.0)


def summary(fps: float, frame_ms: float, load: str = "0.80 0.95 1.10 2/3210 837216") -> dict:
    return {"render": {"window": {"fps": fps, "frame_ms_median": frame_ms, "gpu_ms_median": 2.0, "draw_calls_median": 250.0}},
            "stages": {"tick": {"median_us": 3000.0}}, "machine": {"load_average": load}}


class BenchGateTests(unittest.TestCase):
    def test_the_bench_rule(self) -> None:
        mix = summary(144.0, 6.9)
        self.assertFalse(bg.verdict(mix, summary(130.0, 7.7))[0], "10 % fewer fps and +0.8 ms is within the rule")
        self.assertTrue(bg.verdict(mix, summary(120.0, 8.3))[0], "17 % fewer fps")
        self.assertTrue(bg.verdict(summary(40.0, 25.0), summary(37.0, 27.5))[0], "+2.5 ms at a low frame rate")

    def test_the_collision_shapes_are_every_sections(self) -> None:
        self.assertEqual(bg.collision_shapes({"sections": [{"shapes": 43}, {"shapes": 7}, {"name": "x"}]}), 50)
        self.assertIn("collision shapes a hull: 50", bg.report(summary(144.0, 6.9), summary(144.0, 6.9), 50))

    def test_a_run_on_a_busy_machine_is_noisy(self) -> None:
        self.assertEqual(bg.noisy(summary(144.0, 6.9)), "")
        self.assertEqual(bg.noisy(summary(144.0, 6.9, "5.65 5.45 4.39 1/3405 913811")), "load average 5.65 above 2.0")
        self.assertEqual(bg.noisy({"machine": {}}), "no load average recorded")
        text = bg.report(summary(144.0, 6.9), summary(60.0, 16.0, "3.10 2.0 1.0 1/1 1"))
        self.assertIn("NOISY", text)
        self.assertNotIn("WORSE", text, "no verdict from a noisy run")

    def test_gate_runs_hold_every_lock(self) -> None:
        runs = bg.gate_commands("ea_omega", "gate/ea_omega")
        self.assertEqual(set(runs), {"mix", "hull"})
        for name, cmd in runs.items():
            self.assertEqual(tuple(cmd[:4]), ("scripts/godot_lock.sh", "write", "--gpu", "--bench"), name)
            self.assertIn(f"label=gate/ea_omega/{name}", cmd[-1])
        self.assertIn("capitals=1 hull=ea_omega", runs["hull"][-1])
        self.assertNotIn("hull=", runs["mix"][-1])

    def test_the_load_is_read_before_godot_starts(self) -> None:
        cmd = bg.gate_commands("ea_omega", "gate/ea_omega")["hull"]
        sample = cmd.index("sh")
        self.assertEqual(cmd[sample:sample + 4], ["sh", "-c", bg.SAMPLE, "reports/perf/gate/ea_omega/hull.load"],
                         "under the locks, before Godot")
        self.assertLess(sample, cmd.index(".tools/godot/godot"))
        self.assertIn("/proc/loadavg", bg.SAMPLE)

        def fake_run(argv: list[str], cwd: Path, **_: object) -> None:  # a run whose own report read a busy machine
            name = argv[-1].split("label=gate/ea_omega/")[1].split()[0].rstrip(";")
            out = cwd / "reports" / "perf" / "gate" / "ea_omega" / name / "x"
            out.mkdir(parents=True)
            (out / "summary.json").write_text(json.dumps(summary(144.0, 6.9, "3.40 2.1 1.0 9/9 9")))
            (cwd / argv[argv.index("-c") + 2]).write_text("0.60 0.80 1.00 1/1 1\n")

        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(subprocess, "run", fake_run):
            runs = bg.run("ea_omega", "gate/ea_omega", Path(tmp))
        for name, s in runs.items():
            self.assertEqual(bg.load_average(s), 0.6, f"{name}: the load before the run, not its own")
            self.assertEqual(bg.noisy(s), "", name)



def _hardpoints(turret: tuple[float, float, float], seats: list[tuple[float, float, float]]) -> dict:
    """A made-up ``hardpoints.json``: one turret, the seats given, and a 10 m name board facing +x at the origin."""
    return {"weapons": [{"name": "gun", "kind": "turret", "position": list(turret)}],
            "seats": [{"name": f"seat_{k}", "position": list(p)} for k, p in enumerate(seats)],
            "marks": [{"name": "board", "position": [0.0, 0.0, 0.0], "normal": [1.0, 0.0, 0.0], "up": [0.0, 1.0, 0.0], "height_m": 4.0,
                       "width_m": 10.0}]}


class SeatGateTests(unittest.TestCase):
    def test_a_turret_on_its_seat_passes(self) -> None:
        hp = _hardpoints((50.0, 8.0, 0.0), [(50.0, 8.0, 0.02)])
        self.assertEqual((hg.mounts_off_seats(hp), hg.doubled_seats(hp), hg.mounts_on_marks(hp)), ([], [], []))

    def test_a_turret_off_every_seat_or_with_none_is_named(self) -> None:
        self.assertEqual(hg.mounts_off_seats(_hardpoints((50.0, 8.0, 0.0), [(50.0, 8.0, 0.2)])), ["gun"])
        self.assertEqual(hg.mounts_off_seats(_hardpoints((50.0, 8.0, 0.0), [])), ["gun"])

    def test_one_gun_exported_twice_is_doubled(self) -> None:
        self.assertEqual(hg.doubled_seats(_hardpoints((50.0, 8.0, 0.0), [(50.0, 8.0, 0.0), (50.3, 8.0, 0.0)])), [("seat_0", "seat_1")])

    def test_a_turret_on_the_name_board_is_named(self) -> None:
        hp = _hardpoints((3.0, 1.0, 4.0), [(3.0, 1.0, 4.0)])
        self.assertEqual(hg.mounts_on_marks(hp), [("gun", "board"), ("seat_0", "board")])
        self.assertEqual(hg.mounts_on_marks(_hardpoints((3.0, 1.0, 9.0), [])), [], "clear of the board's edge")



class RotorGateTests(unittest.TestCase):
    def test_a_fixed_part_inside_the_drum_and_a_drum_part_outside_are_named(self) -> None:
        def tris(z: float) -> np.ndarray:
            box = box_mesh((-1.0, -1.0, z - 1.0), (1.0, 1.0, z + 1.0))
            return box.vertices[box.faces]

        depth = lambda p: np.minimum(p[:, 2] - 10.0, 20.0 - p[:, 2])  # noqa: E731 - a drum spanning z 10 to 20
        parts = [("spine", "hull", tris(0.0)), ("arm", "drum", tris(15.0)), ("lattice", "hull", tris(13.0)), ("stray", "drum", tris(30.0))]
        self.assertEqual(hg.rotor_strays(parts, ["drum"], depth),
                         ["lattice (hull): 12 faces inside the rotor's swept volume", "stray (drum): 12 faces outside the rotor's swept volume"])


class HallGateTests(unittest.TestCase):
    """A 4 by 2 m hall 10 m deep, its mouth at z 0 facing -z, its walls turned inward (M10-T68)."""

    BAY = {"exit": [0.0, -1.0 / 3.0, 0.0], "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0], "mouth_m": [4.0, 2.0], "depth_m": 10.0}

    def setUp(self) -> None:
        box = box_mesh((-2.0, -1.0, 0.0), (2.0, 1.0, 10.0))
        tris = box.vertices[box.faces]
        out = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        self.walls = tris[out[:, 2] > -1e-9][:, ::-1]  # no face over the mouth; the rest turned to face into the hall

    def test_a_closed_hall_passes_and_measures_its_depth(self) -> None:
        self.assertEqual(hg.hall_strays(np.zeros((0, 3, 3)), self.BAY), 0)
        self.assertEqual(hg.hall_leaks(self.walls, self.BAY, step_m=3.0, rays=48), [])
        self.assertAlmostEqual(hg.hall_depth(self.walls, self.BAY), 10.0, places=6)

    def test_a_face_standing_in_the_hall_is_counted(self) -> None:
        skirt = np.array([[[1.4, -0.4, 5.0], [1.4, 0.4, 5.0], [0.8, 0.0, 5.0]]])  # a skirt 0.6 m into the hall
        self.assertEqual(hg.hall_strays(skirt, self.BAY), 1)
        self.assertEqual(hg.hall_strays(skirt + [0.0, 0.0, 20.0], self.BAY), 0, "behind the back wall")

    def test_a_missing_wall_face_lets_the_eye_through(self) -> None:
        side = np.flatnonzero(np.all(np.abs(self.walls[:, :, 0] - 2.0) < 1e-9, axis=1))
        leaks = hg.hall_leaks(np.delete(self.walls, side[:1], axis=0), self.BAY, step_m=3.0, rays=48)
        self.assertGreater(len(leaks), 0)
        self.assertTrue(all(d[0] > 0.0 for _, d in leaks), "out through the starboard wall")

    def test_a_back_face_does_not_close_the_hall(self) -> None:
        """The game culls back faces: a wall turned away from the hall is a hole seen from inside it."""
        self.assertGreater(len(hg.hall_leaks(self.walls[:, ::-1], self.BAY, step_m=3.0, rays=48)), 0)


class OpenWallTests(unittest.TestCase):
    """The walls that hide a sliced hull's joint, on a square bar cut across its middle."""

    @staticmethod
    def _open(half: float) -> float:
        bar = box_triangles(np.array((-half, -half, -20.0)), np.array((half, half, 20.0)))
        return hg.open_walls(bar, (0.0,))[0.0]

    def test_a_cut_through_a_thick_block_keeps_them_inside(self) -> None:
        self.assertEqual(self._open(10.0), 0.0)

    def test_a_cut_through_a_thin_bar_leaves_them_in_the_open(self) -> None:
        self.assertGreater(self._open(1.0), 20.0)

    def test_walls_held_inside_stay_in_the_thin_bar(self) -> None:
        bar = box_triangles(np.array((-1.0, -1.0, -20.0)), np.array((1.0, 1.0, 20.0)))
        self.assertEqual(hg.open_walls(bar, (0.0,), held=True)[0.0], 0.0)


if __name__ == "__main__":
    unittest.main()
