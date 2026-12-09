"""scripts/tests_for.py maps changed files to their tests; run_tests.sh --area refuses an unknown area (M9.5-T19)."""

from __future__ import annotations

import shutil
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "scripts" / "tests_for.py"


def tests_for(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, str(SCRIPT), *args], cwd=ROOT, capture_output=True, text=True, check=True)


class TestsForTest(unittest.TestCase):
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
        found = self.lines("native/src/hit_sweep.rs", "native/src/hit_sweep.rs")
        self.assertEqual(found, sorted(set(found)))

    def test_gut_flag_prints_one_argument(self) -> None:
        out = self.lines("--gut", "tests/unit/test_flight_model.gd")
        self.assertEqual(out, ["-gtest=res://tests/unit/test_flight_model.gd"])

    def test_an_unknown_file_is_noted_on_stderr(self) -> None:
        run = tests_for("README.md")
        self.assertEqual(run.stdout, "")
        self.assertIn("no mapping for README.md", run.stderr)


@unittest.skipUnless(shutil.which("bash") and shutil.which("awk"), "bash and awk needed")
class AreaTest(unittest.TestCase):
    def test_a_bad_area_lists_the_areas_and_fails(self) -> None:
        run = subprocess.run(["bash", "scripts/run_tests.sh", "--area", "no-such-area"], cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(run.returncode, 2)
        self.assertIn("flight", run.stderr)
        self.assertIn("python", run.stderr)


if __name__ == "__main__":
    unittest.main()
