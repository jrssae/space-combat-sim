"""scripts/tests_for.py maps changed files to their tests; run_tests.sh --area resolves its name before it needs Godot."""

from __future__ import annotations

import importlib.util
import io
import os
import shutil
import subprocess
import sys
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "scripts" / "tests_for.py"
BASH = shutil.which("bash")  # the full path: on Windows a bare "bash" can resolve to System32's WSL stub


def load_script():
    spec = importlib.util.spec_from_file_location("tests_for_under_test", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


_MOD = load_script()
_INDEX = None


def tests_for(*args: str) -> subprocess.CompletedProcess:
    """Runs the script's main in-process with one shared index (building it takes seconds)."""
    global _INDEX
    if _INDEX is None:
        _INDEX = _MOD.Index()
    _MOD.Index = lambda: _INDEX
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        code = _MOD.main(list(args))
    return subprocess.CompletedProcess(args, code, out.getvalue(), err.getvalue())


class TestsForTest(unittest.TestCase):
    def lines(self, *args: str) -> list[str]:
        return tests_for(*args).stdout.splitlines()

    @staticmethod
    def lines_of(*args: str) -> list[str]:
        return tests_for(*args).stdout.splitlines()

    def test_a_test_file_maps_to_itself(self) -> None:
        self.assertEqual(self.lines("tests/unit/test_flight_model.gd"), ["tests/unit/test_flight_model.gd"])

    def test_a_fixture_named_like_a_test_finds_the_tests_that_extend_it(self) -> None:
        found = self.lines("tests/fixtures/test_steps.gd")
        self.assertNotIn("tests/fixtures/test_steps.gd", found)
        self.assertIn("tests/unit/test_turret_kernel.gd", found)

    def test_a_gdscript_file_finds_the_test_named_for_it(self) -> None:
        self.assertIn("tests/unit/test_scenario_loader.gd", self.lines("src/game/scenario_loader.gd"))

    def test_a_rust_file_finds_its_module_tests_and_the_kernel_guard(self) -> None:
        found = self.lines("native/src/hit_sweep.rs")
        self.assertIn("tests/unit/test_hit_broad_phase.gd", found)
        self.assertIn("tests/unit/test_sim_core.gd", found)

    def test_a_python_file_finds_the_modules_that_import_it(self) -> None:
        self.assertIn("tools.procgen.tests.test_geometry", self.lines("--python", "tools/procgen/core/geometry.py"))

    def test_output_is_sorted_and_deduplicated(self) -> None:
        found = [line for line in self.lines("native/src/hit_sweep.rs", "native/src/hit_sweep.rs") if not line.startswith("run:")]
        self.assertEqual(found, sorted(set(found)))

    def test_gut_flag_prints_one_argument(self) -> None:
        out = self.lines("--gut", "tests/unit/test_flight_model.gd")
        self.assertEqual(out, ["-gtest=res://tests/unit/test_flight_model.gd"])

    def test_an_unknown_file_is_noted_on_stderr(self) -> None:
        run = tests_for("README.md")
        self.assertEqual(run.stdout, "")
        self.assertIn("no mapping for README.md", run.stderr)

    def test_a_script_maps_to_its_test(self) -> None:
        self.assertIn("tools/procgen/tests/test_size_ratchet.py", self.lines("scripts/size_ratchet.py"))
        self.assertIn("tools/procgen/tests/test_tests_for.py", self.lines("scripts/tests_for.py"))

    def test_a_python_module_nobody_tests_directly_finds_the_tests_of_its_importers(self) -> None:
        found = self.lines("tools/procgen/parts/ea_omega_arms.py")
        self.assertIn("tools/procgen/tests/test_ea_omega_build.py (indirect)", found)
        self.assertNotIn("(indirect)", "".join(self.lines("--python", "tools/procgen/parts/ea_omega_arms.py")))

    def test_a_gdscript_file_nobody_tests_directly_finds_the_tests_of_its_users(self) -> None:
        self.assertIn("tests/integration/test_ai_driver.gd (indirect)", self.lines("src/ai/ai_console.gd"))

    def test_a_rust_class_finds_the_tests_of_its_gdscript_wrapper(self) -> None:
        found = "\n".join(self.lines("native/src/beam_rows.rs"))
        self.assertIn("tests/integration/test_beam_threads.gd", found)
        self.assertIn("tests/integration/test_capital_beams.gd", found)

    def test_a_kernel_is_tested_through_the_module_that_uses_it(self) -> None:
        self.assertIn("tests/integration/test_capital_beams.gd (indirect)", self.lines("native/src/beam_kernels.rs"))

    def test_a_rust_change_ends_with_the_cargo_line_and_gut_output_stays_clean(self) -> None:
        self.assertEqual(self.lines("native/src/beam_kernels.rs")[-1], "run: cd native && cargo test --release --lib")
        run = tests_for("--gut", "native/src/beam_kernels.rs")
        self.assertTrue(run.stdout.startswith("-gtest="))
        self.assertNotIn("cargo test", run.stdout)
        self.assertIn("cargo test", run.stderr)

    def test_a_known_file_with_no_test_warns_with_the_run_to_try(self) -> None:
        mod = load_script()
        mod.tests_for_one = lambda name, idx: ((set(), set()), True)
        mod.Index = lambda: None
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            mod.main(["src/perf/load_watch.gd"])
        self.assertEqual(out.getvalue(), "")
        self.assertIn("no tests found for src/perf/load_watch.gd", err.getvalue())
        self.assertIn("--area", err.getvalue())
        self.assertIn("--quick", err.getvalue())


@unittest.skipUnless(BASH and shutil.which("awk"), "bash and awk needed")
class AreaTest(unittest.TestCase):
    def run_area(self, *args: str) -> subprocess.CompletedProcess:
        # GODOT_BIN points nowhere: an area must resolve, and --list must answer, without Godot.
        env = {**os.environ, "GODOT_BIN": "/nonexistent/godot"}
        return subprocess.run([BASH, "scripts/run_tests.sh", "--area", *args], cwd=ROOT, capture_output=True, text=True, env=env)

    def test_a_bad_area_lists_the_areas_and_fails_before_it_needs_godot(self) -> None:
        run = self.run_area("no-such-area")
        self.assertEqual(run.returncode, 2)
        self.assertIn("flight", run.stderr)
        self.assertIn("python", run.stderr)
        self.assertNotIn("Godot not found", run.stderr)

    def test_a_gut_area_needs_godot_once_it_is_resolved(self) -> None:
        run = self.run_area("flight")
        self.assertEqual(run.returncode, 1)
        self.assertIn("Godot not found", run.stderr)

    def test_list_prints_the_files_of_an_area_and_runs_nothing(self) -> None:
        run = self.run_area("flight", "--list")
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("test_flight_model.gd", run.stdout)
        self.assertNotIn("Godot not found", run.stderr)

    def test_the_python_area_lists_its_modules_without_running_them(self) -> None:
        run = self.run_area("python", "--list")
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("test_tests_for", run.stdout)
        self.assertNotIn("Python tests", run.stdout)

    def test_list_with_a_bad_area_still_fails(self) -> None:
        self.assertEqual(self.run_area("no-such-area", "--list").returncode, 2)


class WrapperTest(unittest.TestCase):
    """The full #[class] name alone ties a GDScript file to a Rust class; the autoload name ties tests to its file."""

    def test_the_gdscript_simcore_does_not_pull_in_every_simcore_user(self) -> None:
        for name in ("native/src/sim_core.rs", "native/src/bolt_kernels.rs"):
            found = [line for line in TestsForTest.lines_of(name) if not line.startswith("run:")]
            self.assertLess(len(found), 180, name)  # every SimCore user's tests would be several hundred

    def test_an_autoload_name_counts_as_a_direct_test_of_its_file(self) -> None:
        found = TestsForTest.lines_of("src/autoload/joypads.gd")
        self.assertIn("tests/integration/test_pad_press_highlight.gd", found)  # names Joypads, not called test_joypads
        self.assertFalse([line for line in found if "indirect" in line])

    def test_rust_classes_keep_only_the_full_struct_name(self) -> None:
        own, extended = _MOD.rust_classes("sim_core")
        self.assertIn("ScsSimCore", own)
        self.assertNotIn("SimCore", own)
        self.assertIn("ScsSimCore", _MOD.rust_classes("blast_rows")[1])

    def test_own_tests_add_to_the_wrappers_tests(self) -> None:
        found = TestsForTest.lines_of("native/src/sim_core.rs")
        self.assertIn("tests/unit/test_core_threads.gd (indirect)", found)
        self.assertIn("tests/unit/test_sim_core.gd", found)

    def test_a_module_is_matched_by_its_file_not_a_name_prefix(self) -> None:
        found = TestsForTest.lines_of("native/src/civilian.rs")
        self.assertFalse([line for line in found if "civilian_colours" in line or "civilian_meshes" in line])

    def test_a_secondary_impl_module_adds_the_tests_named_for_its_stem(self) -> None:
        self.assertIn("tests/integration/test_blast_threads.gd", TestsForTest.lines_of("native/src/blast_rows.rs"))

    def test_comments_do_not_name_a_module(self) -> None:
        self.assertEqual(_MOD.gd_code('var a := 1  # ScsSimCore\nvar s := "# keep"  # gone\n'), 'var a := 1  \nvar s := "# keep"  \n')

    def test_the_parity_set_is_the_tests_that_read_the_recordings(self) -> None:
        always = _MOD.rust_always(_MOD.Index() if _INDEX is None else _INDEX)
        self.assertIn("tests/unit/test_sim_core.gd", always)
        self.assertIn("tests/unit/test_parity_fixture.gd", always)
        self.assertNotIn("tests/unit/test_keyboard_parity.gd", always)

    def test_a_module_with_only_always_tests_warns(self) -> None:
        run = tests_for("native/src/maths_golden.rs")
        self.assertIn("no tests found for native/src/maths_golden.rs", run.stderr)


class InheritanceTest(unittest.TestCase):
    """Setup moved into a base class or a helper module still ties a test to the files it covers."""

    def test_the_parent_is_found_by_class_name_or_path(self) -> None:
        by_class = {"BrainThinkCase": "tests/fixtures/brain_think_case.gd"}
        self.assertEqual(_MOD.gd_parent("extends BrainThinkCase\n", by_class), "tests/fixtures/brain_think_case.gd")
        self.assertEqual(_MOD.gd_parent('extends "res://src/autoload/game.gd"\n', by_class), "src/autoload/game.gd")
        self.assertEqual(_MOD.gd_parent("extends GutTest\n", by_class), "")

    def test_a_test_counts_what_its_base_class_names(self) -> None:
        self.assertIn("tests/unit/test_brain_think_parity.gd", TestsForTest.lines_of("src/ai/behaviour_evade.gd"))
        self.assertIn("tests/integration/test_tier_handover.gd", TestsForTest.lines_of("src/game/ship_pool.gd"))
        self.assertIn("tests/integration/test_docking.gd", TestsForTest.lines_of("src/world/dock_autopilot.gd"))

    def test_a_base_class_reading_the_recordings_puts_its_tests_in_the_native_set(self) -> None:
        self.assertIn("tests/unit/test_contact_field.gd", TestsForTest.lines_of("native/src/tier.rs"))

    def test_a_python_test_imports_what_its_helper_module_imports(self) -> None:
        self.assertIn("tools/procgen/tests/test_starfury_hardpoints.py", TestsForTest.lines_of("tools/procgen/core/manifest.py"))

    def test_a_module_reached_through_a_re_export_finds_the_tests_of_its_users(self) -> None:
        found = TestsForTest.lines_of("tools/procgen/parts/wedge_fuselage.py")
        self.assertIn("tools/procgen/tests/test_parts.py", found)
        self.assertIn("tools/procgen/tests/test_starfury_aurora.py (indirect)", found)
        self.assertIn("tools/procgen/tests/test_starfury_hardpoints.py (indirect)", found)


if __name__ == "__main__":
    unittest.main()
