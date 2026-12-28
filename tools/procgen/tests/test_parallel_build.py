"""``build --jobs N`` (M4-T30d fix round 1): assets built in worker processes give the same bytes as one at a time; a failing asset
is named and the rest still build; a worker that dies hard is named too, the others are built, and the exit is nonzero."""

from __future__ import annotations

import multiprocessing
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from tools.procgen import __main__ as cli
from tools.procgen.assets import ASSETS
from tools.procgen.core.context import REPO_ROOT, AssetOutputs, BuildContext
from tools.procgen.tests.test_cli import make_fake, run

SMALL = ("nav_buoy", "sfx_combat")


def _files(root: Path) -> dict[str, bytes]:
    return {str(p.relative_to(root)): p.read_bytes() for p in sorted(root.rglob("*")) if p.is_file()}


def _dies(ctx: BuildContext) -> AssetOutputs:
    os._exit(3)  # a worker killed outright (an out-of-memory kill, say), not an exception


class SameBytesTests(unittest.TestCase):
    def test_two_jobs_write_the_same_files_as_one(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            serial, parallel = Path(tmp) / "serial", Path(tmp) / "parallel"
            for out, jobs in ((serial, "1"), (parallel, "2")):
                result = subprocess.run([sys.executable, "-m", "tools.procgen", "build", *SMALL, "--out", str(out), "--jobs", jobs],
                                        cwd=REPO_ROOT, capture_output=True, text=True, timeout=600, check=False)
                self.assertEqual(result.returncode, 0, result.stderr)
                for asset_id in SMALL:
                    self.assertIn(f"built {asset_id}", result.stdout)
            a, b = _files(serial), _files(parallel)
            self.assertIn("nav_buoy/manifest.json", a)
            self.assertIn("nav_buoy/nav_buoy_albedo.png", a)
            self.assertEqual(sorted(a), sorted(b))
            for name in a:
                self.assertEqual(a[name], b[name], name)

    def test_jobs_must_be_a_positive_integer(self) -> None:
        import contextlib
        import io

        for bad in ("0", "x"):
            with self.subTest(bad), contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as raised:
                cli.main(["build", "nav_buoy", "--jobs", bad])
            self.assertEqual(raised.exception.code, 2)


@unittest.skipUnless("fork" in multiprocessing.get_all_start_methods(), "needs the fork start method (not on Windows)")
class ParallelFailureTests(unittest.TestCase):
    """Fake assets in forked workers (``fork`` carries the patched registry into them)."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.out = Path(self._tmp.name)
        fork = mock.patch.object(cli, "_pool_context", lambda: multiprocessing.get_context("fork"))
        fork.start()
        self.addCleanup(fork.stop)
        # Fake assets: the NumPy guard (tested in test_numpy_check) stays out of the way on any NumPy.
        guard = mock.patch("tools.numpy_check.problems", return_value=[])
        guard.start()
        self.addCleanup(guard.stop)

    def test_a_failing_asset_is_named_and_the_rest_build(self) -> None:
        fakes = {i: make_fake([], i, fail=(i == "bravo")) for i in ("alpha", "bravo", "charlie")}
        with mock.patch.dict(ASSETS, fakes, clear=True):
            code, out, err = run("build", "all", "--out", str(self.out), "--jobs", "2")
        self.assertEqual(code, 1)
        self.assertIn("bravo failed", err)
        self.assertIn("built alpha", out)
        self.assertIn("built charlie", out)
        self.assertTrue((self.out / "charlie" / "manifest.json").is_file())

    def test_a_worker_that_dies_is_named_and_the_others_still_build(self) -> None:
        fakes = {i: make_fake([], i) for i in ("alpha", "charlie", "delta")}
        fakes["bravo"] = _dies
        with mock.patch.dict(ASSETS, fakes, clear=True):
            code, out, err = run("build", "all", "--out", str(self.out), "--jobs", "2")
        self.assertEqual(code, 1)
        self.assertIn("bravo failed", err)
        self.assertIn("worker process died", err)
        self.assertNotIn("Traceback", err)
        for name in ("alpha", "charlie", "delta"):
            self.assertIn(f"built {name}", out)
            self.assertTrue((self.out / name / "manifest.json").is_file(), name)
        self.assertNotIn("alpha failed", err)

    def test_a_pool_that_breaks_as_a_build_is_handed_in_builds_every_asset(self) -> None:
        # A worker can die after the last look at the running builds, and then the pool refuses the next one.
        handed: list[str] = []

        class Breaks(cli.ProcessPoolExecutor):
            def submit(self, fn, *args, **kwargs):  # type: ignore[no-untyped-def]
                handed.append(args[0])
                if len(handed) == 3:
                    raise cli.BrokenProcessPool("a worker died")
                return super().submit(fn, *args, **kwargs)

        names = ("alpha", "bravo", "charlie", "delta")
        with mock.patch.dict(ASSETS, {i: make_fake([], i) for i in names}, clear=True), mock.patch.object(cli, "ProcessPoolExecutor", Breaks):
            code, out, err = run("build", "all", "--out", str(self.out), "--jobs", "2")
        self.assertEqual(code, 0, err)
        for name in names:
            self.assertIn(f"built {name}", out)
        self.assertEqual(handed.count("charlie"), 2, "the refused one is handed in again")

    def test_an_asset_that_builds_alone_waits_for_the_pool(self) -> None:
        # M7-T04: the station's bake needs the memory to itself, so it starts only once every pooled build has finished.
        import json
        import time

        def timed(name: str):
            inner = make_fake([], name)

            def builder(ctx: BuildContext) -> AssetOutputs:
                start = time.monotonic()
                time.sleep(0.3)
                out = inner(ctx)
                (self.out / f"{name}.json").write_text(json.dumps([start, time.monotonic()]))
                return out

            return builder

        fakes = {i: timed(i) for i in ("alpha", "bravo", "charlie")}
        with mock.patch.dict(ASSETS, fakes, clear=True), mock.patch.object(cli, "BUILD_ALONE", frozenset({"alpha"})):
            code, out, err = run("build", "all", "--out", str(self.out), "--jobs", "3")
        self.assertEqual(code, 0, err)
        spans = {i: json.loads((self.out / f"{i}.json").read_text()) for i in fakes}
        self.assertGreaterEqual(spans["alpha"][0], max(spans["bravo"][1], spans["charlie"][1]))
        self.assertLess(spans["bravo"][0], spans["charlie"][1], "the others still share the pool")
        self.assertEqual([line.split()[1].rstrip(":") for line in out.splitlines() if line.startswith("built")],
                         ["alpha", "bravo", "charlie"], "reported in the asked order")

    def test_builds_start_only_while_their_peaks_fit_the_memory(self) -> None:
        # M10-T21: CI's 16 GB runner died running two 6 GB bakes at once; three 5 GB builds in a 12 GB budget run two at a time.
        import json
        import time

        def timed(name: str):
            inner = make_fake([], name)

            def builder(ctx: BuildContext) -> AssetOutputs:
                start = time.monotonic()
                time.sleep(0.3)
                out = inner(ctx)
                (self.out / f"{name}.json").write_text(json.dumps([start, time.monotonic()]))
                return out

            return builder

        names = ("alpha", "bravo", "charlie")
        fakes = {i: timed(i) for i in names}
        with (mock.patch.dict(ASSETS, fakes, clear=True), mock.patch.object(cli, "BUILD_ALONE", frozenset()),
              mock.patch.dict(cli.PEAK_MB, {i: 5000 for i in names}), mock.patch.dict(os.environ, {"PROCGEN_MEM_MB": "12000"})):
            code, out, err = run("build", "all", "--out", str(self.out), "--jobs", "3")
        self.assertEqual(code, 0, err)
        spans = sorted(json.loads((self.out / f"{i}.json").read_text()) for i in names)
        self.assertLess(spans[1][0], spans[0][1], "two fit together")
        self.assertGreaterEqual(spans[2][0], min(spans[0][1], spans[1][1]), "the third waits for memory")


class GenAssetsJobsTests(unittest.TestCase):
    def test_gen_assets_takes_its_jobs_from_the_cores_up_to_four(self) -> None:
        script = (REPO_ROOT / "scripts" / "gen_assets.sh").read_text(encoding="utf-8")
        self.assertIn("nproc", script)
        self.assertIn("--jobs", script)
        for cores, jobs in (("1", "1"), ("2", "2"), ("20", "4")):
            snippet = script[script.index("# jobs:") : script.index("# end jobs")]
            result = subprocess.run(["bash", "-c", f"nproc() {{ echo {cores}; }}; {snippet} echo \"$JOBS\""], capture_output=True,
                                    text=True, timeout=10, check=False)
            self.assertEqual(result.stdout.strip(), jobs, (cores, result.stderr))


if __name__ == "__main__":
    unittest.main()


VM_STAT_SAMPLE = """Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free:                                    11246.
Pages active:                                 340190.
Pages inactive:                               340384.
Pages speculative:                              4580.
Pages throttled:                                   0.
Pages wired down:                             140742.
Pages purgeable:                                3603.
"Translation faults":                      907950306.
"""


class MacMemoryBudgetTests(unittest.TestCase):
    """M9-T25: macOS has no /proc/meminfo, so the budget comes from `vm_stat`."""

    def test_available_memory_counts_the_reclaimable_pages_only(self) -> None:
        pages = 11246 + 340384 + 4580 + 3603  # free, inactive, speculative, purgeable (not active, not wired)
        self.assertEqual(cli.available_mb_from_vm_stat(VM_STAT_SAMPLE), pages * 16384 // (1 << 20))

    def test_output_without_the_counters_is_refused(self) -> None:
        with self.assertRaises(ValueError):
            cli.available_mb_from_vm_stat("not vm_stat output")
        with self.assertRaises(ValueError):
            cli.available_mb_from_vm_stat("Mach Virtual Memory Statistics: (page size of 4096 bytes)\nPages free: 10.\n")

    def test_the_budget_on_macOS_is_eighty_percent_of_that(self) -> None:
        done = subprocess.CompletedProcess(["vm_stat"], 0, stdout=VM_STAT_SAMPLE)
        with (mock.patch.object(cli.sys, "platform", "darwin"), mock.patch.object(cli.subprocess, "run", return_value=done),
              mock.patch.dict(os.environ, {}, clear=False)):
            os.environ.pop("PROCGEN_MEM_MB", None)
            self.assertEqual(cli.memory_budget_mb(), cli.available_mb_from_vm_stat(VM_STAT_SAMPLE) * 8 // 10)
