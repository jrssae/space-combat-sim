"""Checks of run_timed.sh, each for something it once got wrong: python3 test_timed.py. The game is a stand-in script; about half a minute."""
import json
import os
import random
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import timed  # noqa: E402

# Writes the log a real run writes; FAKE says what goes wrong. `godot` is a renamed sleep, so the watch sees a game.
FAKE_CHECK = r'''#!/usr/bin/env python3
import os, pathlib, re, subprocess, sys
n, label, wrong = int(sys.argv[2]), sys.argv[3], os.environ.get("FAKE", "")
subprocess.run([os.environ["FAKE_GODOT"], os.environ.get("FAKE_S", "0.1")])
out = pathlib.Path("reports/perf") / label
out.mkdir(parents=True, exist_ok=True)
form = re.search(r"capital_shadows (\w+)", os.environ["FULLSCREEN_PRE_EXEC"]).group(1)
tris = 0 if form == "off" and "far station" in os.environ["FULLSCREEN_PRE_EXEC"] else 5000
if wrong == "warm" and "warm" in label: sys.exit(1)
log = [f"[bench] bench battle {n} fleet: ea_omega 20, starfury_ally {n - 20}"]
if wrong == "refused": log = ["[measure] console error on 'bench battle': bench: hull=mix needs ea_omega; run scripts/gen_assets.sh, then import"]
if wrong == "silent": log = []
if wrong == "form": form, tris = "off", 0
if wrong == "station": tris = 7
log += [f"[measure] b: frames 1, frame ms mean 5.0, gpu ms mean 2.00 max 3, render cpu ms 1.00, worst tick each second ms 9.0",
        f"[measure] b: shadow triangles mean {tris} max {tris}, shadow draw calls mean 3 max 3, capital shadows {form}: 20 capitals in the scene, 0 batches of far ones",
        "[measure] b: window 1920x1080 windowed, 3d scale 1.00, 3d scaling mode 0, frame mean ms 5.00, fps mean 200.0, frame p99 ms 6.0, fps 1% low 150.0"]
(out / "fullscreen.log").write_text("\n".join(log) + "\n")
'''


class Script(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix="t202_test_"))
        self.addCleanup(shutil.rmtree, self.dir)
        copy = self.dir / "copy"
        for d in ("scripts", ".godot", "src/rendering", "reports"):
            (copy / d).mkdir(parents=True)
        for f in ("src/rendering/capital_shadows.gd", ".godot/global_script_class_cache.cfg", "project.godot"):
            (copy / f).write_text("x")
        (copy / "scripts/fullscreen_check.sh").write_text(FAKE_CHECK)
        (copy / "scripts/fullscreen_check.sh").chmod(0o755)
        shutil.copy(shutil.which("sleep"), self.dir / "godot_stand_in")
        self.env = {**os.environ, "COPY": str(copy), "OUT": str(self.dir / "out"), "COUNTS": "100", "BUSY_LIMIT": "900", "FAKE_GODOT": str(self.dir / "godot_stand_in")}

    def start(self, *sets, **env):
        done = subprocess.run([str(HERE / "run_timed.sh"), *sets], env={**self.env, **env}, capture_output=True, text=True)
        return done.returncode, done.stdout + done.stderr

    def counted(self):
        return sorted(p.parent.name for p in (self.dir / "out").glob("*/run.json"))

    def test_good_runs_count_and_are_not_done_twice(self):
        code, said = self.start("main")
        self.assertEqual((code, len(self.counted())), (0, 4), said)
        self.assertEqual(self.start("main")[1].count("already there"), 4)

    def test_a_run_that_is_not_what_it_claims_never_counts(self):
        self.start("station", STATION_COUNTS="")  # the warm-up only
        for wrong in ("refused", "silent", "form", "station"):
            code, said = self.start("main", FAKE=wrong)
            names = self.counted()
            bad = [n for n in names if wrong in ("refused", "silent") or (wrong == "form") == ("_all_" in n)]
            self.assertEqual(bad, [], f"{wrong}: {said}")
            self.assertIn("FAILED", said, wrong)
            self.assertIn("Failed, not counted", (self.dir / "out/table.md").read_text())
            for n in names:
                shutil.rmtree(self.dir / "out" / n)

    def test_other_settings_or_another_build_are_refused(self):
        self.start("main")
        code, said = self.start("main", WINDOW="5")
        self.assertNotEqual(code, 0)
        self.assertIn("window was 25, is 5", said)
        (self.dir / "copy/src/rendering/capital_shadows.gd").write_text("y")
        code, said = self.start("main")
        self.assertNotEqual(code, 0)
        self.assertIn("build was", said)

    def test_a_failed_warm_up_stops_and_is_done_again(self):
        code, said = self.start("main", FAKE="warm")
        self.assertNotEqual(code, 0)
        self.assertIn("warm-up run failed", said)
        self.assertEqual(self.counted(), [])
        self.assertIn("warming the shader cache", self.start("main")[1])

    def test_larger_counts_go_on_after_one_failure_at_each_of_two_counts(self):
        failed = {("main", 100): 1, ("main", 300): 1}
        skips = lambda n: timed.skipped({"set": "main", "ships": n}, failed)
        self.assertFalse(skips(500))
        failed["main", 300] = 2
        self.assertTrue(skips(500))
        self.assertFalse(skips(100))

    def loops(self, after_s):
        started = [subprocess.Popen(["sh", "-c", f"sleep {after_s}; exec timeout 25 sh -c 'while :; do :; done'"]) for _ in range(4)]
        self.addCleanup(lambda: [(p.kill(), p.wait()) for p in started])

    def test_a_busy_machine_stops_the_script_with_nothing_counted(self):
        self.loops(0)
        time.sleep(0.5)
        code, said = self.start("main", BUSY_LIMIT="3", BUSY_WAIT_S="4", FAKE_S="0.1")
        self.assertNotEqual(code, 0)
        self.assertIn("STOPPED, nothing counted", said + str(self.counted()))
        self.assertEqual(self.counted(), [])

    def test_work_that_starts_in_the_middle_of_a_run_throws_it_away(self):
        self.start("station", STATION_COUNTS="")
        self.loops(4)
        code, said = self.start("main", BUSY_LIMIT="3", BUSY_WAIT_S="3", FAKE_S="11")
        self.assertIn("thrown away", said)
        self.assertNotEqual(code, 0)
        self.assertEqual(self.counted(), [])


class Plan(unittest.TestCase):
    def test_every_form_has_its_own_off_right_beside_it(self):
        runs = timed.plan(timed.SETS)
        by_pair = {}
        for k, r in enumerate(runs):
            if r["set"] not in ("paused", "close"):
                by_pair.setdefault((r["set"], r["ships"], r["seed"], r["pair"]), []).append((k, r["form"]))
        for key, two in by_pair.items():
            self.assertEqual(len(two), 2, key)
            self.assertEqual(two[1][0] - two[0][0], 1, key)
            self.assertEqual([f for _, f in two].count("off"), 1, key)
        self.assertEqual(len({r["name"] for r in runs}), len(runs))

    def test_a_steady_drift_adds_nothing_to_any_difference(self):
        def drift(sequence):
            """The mean difference a form shows when only time passes."""
            at, diff = {}, {}
            for k, (form, pair) in enumerate(sequence):
                at.setdefault(pair, {})[form] = k
            for pair, two in at.items():
                form = next(f for f in two if f != "off")
                diff.setdefault(pair[:-1] + (form,), []).append(two[form] - two["off"])
            return {k: sum(d) for k, d in diff.items()}
        flying = [(r["form"], (r["set"].rstrip("2"), r["ships"], r["pair"].split(".")[0], r["seed"], r["pair"])) for r in timed.plan(timed.SETS) if r["set"] not in ("paused", "close")]
        got = {}
        for (kind, ships, pair, _, form), d in drift(flying).items():
            got[kind, ships, form] = got.get((kind, ships, form), 0) + d
        self.assertEqual(set(got.values()), {0}, got)
        self.assertEqual(set(drift([(f, (p.split(".")[0], p)) for f, p in timed.rounds()]).values()), {0})

    def test_the_whole_takes_under_two_hours(self):
        self.assertLess(sum(timed.seconds(r) + 3 for r in timed.plan(timed.SETS)) + 40, 7200)


class Table(unittest.TestCase):
    def rows(self, rng, effect, noise_ms, pairs=4, frame=60.0):
        measured = []
        for p in range(pairs):
            for form in ("off", "all"):
                add = effect if form == "all" else 0.0
                measured.append({"form": form, "pair": p, "gpu": 3 + add + rng.gauss(0, noise_ms), "cpu": 1 + rng.gauss(0, noise_ms), "frame": frame + rng.gauss(0, 3)})
        return timed.cost_rows(measured)[0]

    def test_noise_is_not_called_a_cost(self):
        rng = random.Random(1)
        for pairs in (2, 4):
            false = sum(self.rows(rng, 0.0, 0.1, pairs)["gpu"][3] != "no measurable cost" for _ in range(4000)) / 4000
            self.assertLess(false, 0.06, f"{pairs} pairs")

    def test_a_real_cost_is_found_and_the_frame_time_is_context_when_cpu_bound(self):
        rng = random.Random(2)
        row = self.rows(rng, 0.5, 0.02)
        self.assertEqual((row["gpu"][3], row["bound"]), ("cost", True))
        self.assertEqual(self.rows(rng, -0.5, 0.02)["gpu"][3], "gain")
        self.assertFalse(self.rows(rng, 0.5, 0.02, frame=3.6)["bound"])
        self.assertTrue(timed.said(row["gpu"]).endswith(", cost"))
        self.assertTrue(timed.said((0.1, -0.1, 0.3, "no measurable cost")).startswith("no measurable cost"))


if __name__ == "__main__":
    unittest.main()
