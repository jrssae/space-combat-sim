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
NESTED = "SCS_TESTS_FOR_NESTED"  # set for the child of the python-area test, which runs this module again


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
    @classmethod
    def setUpClass(cls) -> None:
        if os.environ.get(NESTED):
            raise unittest.SkipTest("the python area's own run of this module repeats nothing")

    def lines(self, *args: str) -> list[str]:
        return tests_for(*args).stdout.splitlines()

    def test_a_test_file_maps_to_itself(self) -> None:
        self.assertEqual(self.lines("tests/unit/test_flight_model.gd"), ["tests/unit/test_flight_model.gd"])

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
        self.assertNotIn("cargo", run.stdout)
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
    def run_area(self, name: str, **env: str) -> subprocess.CompletedProcess:
        # GODOT_BIN points nowhere: the area must resolve, and a python area must run, without Godot.
        full_env = {**os.environ, "GODOT_BIN": "/nonexistent/godot", **env}
        return subprocess.run([BASH, "scripts/run_tests.sh", "--area", name], cwd=ROOT, capture_output=True, text=True, env=full_env)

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

    def test_the_python_area_runs_without_godot(self) -> None:
        if os.environ.get(NESTED):
            self.skipTest("this is the python area's own run of this module")
        run = self.run_area("python", **{NESTED: "1"})
        self.assertNotIn("Godot not found", run.stdout + run.stderr)
        self.assertIn("Python tests", run.stdout)


if __name__ == "__main__":
    unittest.main()
