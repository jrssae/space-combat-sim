"""The agents' waits that cannot hang (M10-T145): scripts/ci_wait.sh against a stubbed `gh`, and scripts/godot_lock.sh's hold
limit, its status lines, its clean-up when the wrapper is told to end and its per-card GPU locks. Linux only (flock, pgrep)."""

from __future__ import annotations

import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
BASH = shutil.which("bash") or "bash"
LINUX = sys.platform.startswith("linux")

# A gh that answers from files: `run list` returns list.<n>.json for its n-th call (the last file once they run out), but only
# when --commit is a full SHA, as the real one does; `run view <id>` returns jobs.<id>.json.
STUB_GH = r"""#!/usr/bin/env bash
dir="$(dirname "$0")"
[[ -f "${dir}/gh_fails" ]] && exit 1
if [[ "$1 $2" == "run list" ]]; then
    n=$(( $(cat "${dir}/calls" 2> /dev/null || echo 0) + 1 )); echo "${n}" > "${dir}/calls"
    sha=""; while (( $# > 0 )); do [[ "$1" == "--commit" ]] && sha="$2"; shift; done
    [[ "${sha}" =~ ^[0-9a-f]{40}$ ]] || { echo "[]"; exit 0; }
    f="${dir}/list.${n}.json"; [[ -f "${f}" ]] || f="$(ls "${dir}"/list.*.json | sort -V | tail -n 1)"
    cat "${f}"
elif [[ "$1 $2" == "run view" ]]; then
    cat "${dir}/jobs.$3.json"
fi
"""


def sh(*args: object, env: dict | None = None, timeout: float = 60) -> subprocess.CompletedProcess:
    return subprocess.run(
        [BASH, *map(str, args)], capture_output=True, text=True, check=False, timeout=timeout, env={**os.environ, **(env or {})}
    )


@unittest.skipUnless(LINUX, "the wait scripts run on Linux")
class CiWaitTests(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        gh = self.dir / "gh"
        gh.write_text(STUB_GH)
        gh.chmod(0o755)
        self.sha = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()
        self.env = {"CI_WAIT_GH": str(gh), "CI_WAIT_POLL_S": "0.2", "CI_WAIT_TIMEOUT_S": "2", "CI_WAIT_NO_RUN_S": "1"}

    def listing(self, n: int, *runs: dict) -> None:
        full = [{"databaseId": 7, "workflowName": "CI", "headSha": self.sha, "createdAt": "2026-01-01T00:00:00Z", "url": "u", **r} for r in runs]
        (self.dir / f"list.{n}.json").write_text(json.dumps(full))

    def jobs(self, run_id: int, *jobs: dict) -> None:
        (self.dir / f"jobs.{run_id}.json").write_text(json.dumps({"jobs": [{"startedAt": "2026-01-01T00:00:00Z", **j} for j in jobs]}))

    def wait(self, commit: str | None = None, *args: object) -> subprocess.CompletedProcess:
        return sh(ROOT / "scripts" / "ci_wait.sh", commit or self.sha[:8], *args, env=self.env)

    def test_a_short_id_is_resolved_and_a_passed_run_exits_zero(self) -> None:
        self.listing(1, {"status": "completed", "conclusion": "success"})
        result = self.wait(self.sha[:8])
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("passed", result.stdout)
        self.assertEqual(len(result.stdout.strip().splitlines()), 1)

    def test_a_run_going_then_passing_is_waited_for(self) -> None:
        self.listing(1, {"status": "in_progress", "conclusion": ""})
        self.jobs(7, {"name": "a", "status": "in_progress", "conclusion": ""})
        self.listing(3, {"status": "completed", "conclusion": "success"})
        result = self.wait()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_a_failed_run_names_the_failing_jobs(self) -> None:
        self.listing(1, {"status": "completed", "conclusion": "failure"})
        self.jobs(7, {"name": "linux gut", "status": "completed", "conclusion": "failure"},
                  {"name": "assets", "status": "completed", "conclusion": "success"},
                  {"name": "windows quick", "status": "completed", "conclusion": "failure"})
        result = self.wait()
        self.assertEqual(result.returncode, 1)
        self.assertIn("failed", result.stdout)
        self.assertIn("linux gut, windows quick", result.stdout)
        self.assertNotIn("assets", result.stdout)

    def test_a_failed_job_ends_the_wait_while_the_run_still_goes(self) -> None:
        self.listing(1, {"status": "in_progress", "conclusion": ""})
        self.jobs(7, {"name": "macos", "status": "in_progress", "conclusion": ""}, {"name": "lint", "status": "completed", "conclusion": "failure"})
        result = self.wait()
        self.assertEqual(result.returncode, 1)
        self.assertIn("lint", result.stdout)
        self.assertIn("still going", result.stdout)

    def test_a_run_that_never_ends_times_out_with_a_nonzero_exit(self) -> None:
        self.listing(1, {"status": "in_progress", "conclusion": ""})
        self.jobs(7, {"name": "a", "status": "in_progress", "conclusion": ""})
        started = time.monotonic()
        result = self.wait()
        self.assertEqual(result.returncode, 3)
        self.assertIn("timed out", result.stdout)
        self.assertLess(time.monotonic() - started, 15)

    def test_no_run_found_is_reported_after_the_limit(self) -> None:
        self.listing(1)
        result = self.wait()
        self.assertEqual(result.returncode, 4)
        self.assertIn("no run found", result.stdout)

    def test_an_empty_list_after_the_run_was_seen_is_not_no_run(self) -> None:
        self.listing(1, {"status": "in_progress", "conclusion": ""})
        self.jobs(7, {"name": "a", "status": "in_progress", "conclusion": ""})
        self.listing(2)
        result = self.wait()
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertIn("last seen", result.stdout)

    def test_a_job_queued_for_long_is_named_as_without_a_runner(self) -> None:
        self.listing(1, {"status": "queued", "conclusion": ""})
        self.jobs(7, {"name": "macos", "status": "queued", "conclusion": ""})
        result = self.wait()
        self.assertEqual(result.returncode, 3)
        self.assertIn("'macos' queued", result.stdout)
        self.assertIn("no runner assigned", result.stdout)

    def test_a_cancelled_run_is_not_a_pass(self) -> None:
        self.listing(1, {"status": "completed", "conclusion": "cancelled"})
        result = self.wait()
        self.assertEqual(result.returncode, 6)
        self.assertIn("cancelled", result.stdout)

    def test_a_gh_that_keeps_failing_ends_the_wait(self) -> None:
        (self.dir / "gh_fails").write_text("")
        self.env["CI_WAIT_POLL_S"] = "0"
        result = self.wait()
        self.assertEqual(result.returncode, 5)
        self.assertIn("gh does not answer", result.stdout)

    def test_a_name_that_is_no_commit_is_a_usage_error(self) -> None:
        result = self.wait("no-such-commit-anywhere")
        self.assertEqual(result.returncode, 2)


@unittest.skipUnless(LINUX and shutil.which("flock") and shutil.which("pgrep"), "needs flock and pgrep (Linux)")
class GodotLockTests(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.env = {
            "SCS_GODOT_LOCK": str(self.dir / "godot.lock"), "SCS_GPU_LOCK": str(self.dir / "gpu.lock"),
            "SCS_BENCH_LOCK": str(self.dir / "bench.lock"), "SCS_LOCK_LOG": str(self.dir / "locks.log"),
            "SCS_LOCK_LABEL": "T-test", "SCS_LOCK_KILL_GRACE": "1", "SCS_LOCK_REPORT_EVERY": "1",
            # One GPU unless a test says otherwise, and no lock inherited from the run that started the tests.
            "SCS_GPU_CARDS": "0:0", "SCS_LOCK_MODE": "", "SCS_LOCK_GPU": "0", "SCS_LOCK_BENCH": "0",
            "SCS_GPU_CARD": "", "SCS_GPU_INDEX": "",
        }
        self.procs: list[subprocess.Popen] = []
        self.addCleanup(self.reap)

    def reap(self) -> None:
        for proc in self.procs:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
            for pipe in (proc.stdout, proc.stderr):
                if pipe:
                    pipe.close()
        for pidfile in self.dir.glob("*.pid"):
            try:
                os.kill(int(pidfile.read_text()), signal.SIGKILL)
            except (ValueError, ProcessLookupError, OSError):
                pass

    def lock(self, *args: object) -> list[str]:
        return [BASH, str(ROOT / "scripts" / "godot_lock.sh"), *map(str, args)]

    def start(self, *args: object, label: str = "T-test") -> subprocess.Popen:
        proc = subprocess.Popen(self.lock(*args), env={**os.environ, **self.env, "SCS_LOCK_LABEL": label},
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.procs.append(proc)
        return proc

    def run_lock(self, *args: object, timeout: float = 30) -> subprocess.CompletedProcess:
        return subprocess.run(self.lock(*args), env={**os.environ, **self.env}, capture_output=True, text=True, timeout=timeout)

    def pid_of(self, name: str, wait: float = 5.0) -> int:
        path = self.dir / f"{name}.pid"
        deadline = time.monotonic() + wait
        while time.monotonic() < deadline:
            if path.exists() and path.read_text().strip():
                return int(path.read_text())
            time.sleep(0.05)
        self.fail(f"{name}.pid never appeared")

    def alive(self, pid: int) -> bool:
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return False
        return Path(f"/proc/{pid}/stat").exists() and Path(f"/proc/{pid}/stat").read_text().split()[2] != "Z"

    def test_a_sleeping_command_is_stopped_at_the_hold_limit_and_the_lock_is_freed(self) -> None:
        pidfile = self.dir / "cmd.pid"
        started = time.monotonic()
        result = self.run_lock("write", "--gpu", "--max-hold", 1, "--", "bash", "-c", f"echo $$ > {pidfile}; exec sleep 60")
        self.assertEqual(result.returncode, 76, result.stderr)
        self.assertLess(time.monotonic() - started, 10)
        self.assertIn("held too long", result.stderr)
        self.assertIn("[T-test]", result.stderr)
        self.assertFalse(self.alive(int(pidfile.read_text())))
        again = self.run_lock("write", "--gpu", "--timeout", 3, "--", "true")
        self.assertEqual(again.returncode, 0, again.stderr)
        log = (self.dir / "locks.log").read_text()
        self.assertIn("exit=76", log)
        self.assertIn("held-too-long", log)

    def test_a_command_that_ignores_term_is_killed_after_the_grace(self) -> None:
        pidfile = self.dir / "stubborn.pid"
        script = f'trap "" TERM; echo $$ > {pidfile}; while true; do sleep 0.2; done'
        started = time.monotonic()
        result = self.run_lock("read", "--gpu", "--max-hold", 1, "--", "bash", "-c", script)
        self.assertEqual(result.returncode, 76, result.stderr)
        self.assertLess(time.monotonic() - started, 12)
        self.assertFalse(self.alive(int(pidfile.read_text())))

    def test_the_default_limit_of_a_gpu_run_shows_in_status_and_other_runs_have_none(self) -> None:
        holder = self.start("read", "--gpu", "--", "sleep", 30, label="T-holder")
        self.wait_holding()
        status = self.run_lock("status").stdout
        self.assertIn("limit 900 s", status)
        self.assertIn("[T-holder]", status)
        plain = self.start("read", "--", "sleep", 30, label="T-plain")
        time.sleep(0.5)
        self.assertIn("no hold limit", self.run_lock("status").stdout)
        for proc in (holder, plain):
            proc.terminate()

    def wait_holding(self) -> None:
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if "holds" in self.run_lock("status").stdout:
                return
            time.sleep(0.1)
        self.fail("no holder appeared")

    def test_a_waiting_wrapper_names_the_holder_and_its_hold_time_and_ends_promptly_on_term(self) -> None:
        holder = self.start("write", "--gpu", "--", "sleep", 30, label="T-holder")
        self.wait_holding()
        waiter = self.start("read", "--gpu", "--", "true", label="T-waiter")
        time.sleep(2.5)  # long enough for a "waiting" report
        waiter_pids: list[str] = []
        deadline = time.monotonic() + 3
        while not waiter_pids and time.monotonic() < deadline:  # the flock child is renewed every report step
            waiter_pids = subprocess.run(["pgrep", "-P", str(waiter.pid)], capture_output=True, text=True).stdout.split()
            time.sleep(0.05)
        self.assertTrue(waiter_pids, "the waiting wrapper should have its flock child")
        started = time.monotonic()
        waiter.send_signal(signal.SIGTERM)
        waiter.wait(timeout=5)
        self.assertLess(time.monotonic() - started, 3)
        self.assertEqual(waiter.returncode, 143)
        err = waiter.stderr.read()
        waiter.stderr.close()
        self.assertIn("[T-holder]", err)
        self.assertRegex(err, r"holds write\+gpu for \d+ s \(limit 900 s")
        for pid in waiter_pids:
            self.assertFalse(self.alive(int(pid)), "the waiter's children must end with it")
        holder.terminate()

    def test_term_on_a_running_wrapper_stops_its_command(self) -> None:
        pidfile = self.dir / "run.pid"
        proc = self.start("read", "--", "bash", "-c", f"echo $$ > {pidfile}; exec sleep 60")
        pid = self.pid_of("run")
        proc.send_signal(signal.SIGTERM)
        proc.wait(timeout=8)
        self.assertEqual(proc.returncode, 143)
        self.assertFalse(self.alive(pid))

    def test_exit_code_and_stdin_pass_through(self) -> None:
        self.assertEqual(self.run_lock("read", "--", "bash", "-c", "exit 7").returncode, 7)
        result = subprocess.run(self.lock("read", "--", "cat"), env={**os.environ, **self.env}, input="piped", capture_output=True, text=True)
        self.assertEqual(result.stdout, "piped")


    # Two cards as on the two-GPU machine: card1 drives the display and is Vulkan's default device.
    TWO_CARDS = "1:0 0:1"

    def hold(self, name: str, *flags: str) -> subprocess.Popen:
        """A GPU run that writes which card it got to <name>.card and then stays."""
        script = f'echo "${{SCS_GPU_CARD:-none}} ${{SCS_GPU_INDEX:-none}}" > {self.dir / name}.card; echo $$ > {self.dir / name}.pid; exec sleep 30'
        proc = self.start("read", *flags, "--", "bash", "-c", script, label=name)
        self.pid_of(name)
        return proc

    def card_of(self, name: str) -> str:
        return (self.dir / f"{name}.card").read_text().strip()

    def stop(self, *procs: subprocess.Popen) -> None:
        for proc in procs:
            proc.terminate()
            proc.wait(timeout=8)

    def gpu_env_of_a_run(self, *flags: str) -> subprocess.CompletedProcess:
        return self.run_lock("read", *flags, "--timeout", 2, "--", "bash", "-c",
                             'echo "${SCS_GPU_CARD:-none} ${SCS_GPU_INDEX:-none}"')

    def test_two_gpu_runs_get_different_cards_and_a_third_waits_for_a_free_one(self) -> None:
        self.env["SCS_GPU_CARDS"] = self.TWO_CARDS
        first = self.hold("T-first", "--gpu")
        second = self.hold("T-second", "--gpu")
        self.assertEqual(self.card_of("T-first"), "card1 0", "the default device goes first")
        self.assertEqual(self.card_of("T-second"), "card0 1")
        status = self.run_lock("status").stdout
        self.assertRegex(status, r"holds read\+gpu on card1 for \d+ s .*\[T-first\]")
        self.assertRegex(status, r"holds read\+gpu on card0 for \d+ s .*\[T-second\]")
        third = self.gpu_env_of_a_run("--gpu")
        self.assertEqual(third.returncode, 75, third.stderr)
        self.assertIn("for a free GPU card", third.stderr)
        self.assertIn("[T-first]", third.stderr)
        waiter = self.start("read", "--gpu", "--", "bash", "-c", 'echo "$SCS_GPU_CARD"', label="T-waiter")
        time.sleep(1.0)
        self.assertIsNone(waiter.poll())
        self.stop(second)
        self.assertEqual(waiter.communicate(timeout=8)[0].strip(), "card0")
        self.stop(first)
        log = (self.dir / "locks.log").read_text()
        self.assertIn("mode=read+gpu card=card0", log)

    def test_a_named_card_is_waited_for_while_another_is_free(self) -> None:
        self.env["SCS_GPU_CARDS"] = self.TWO_CARDS
        holder = self.hold("T-zero", "--gpu=0")
        self.assertEqual(self.card_of("T-zero"), "card0 1")
        same = self.gpu_env_of_a_run("--gpu=0")
        self.assertEqual(same.returncode, 75, same.stderr)
        self.assertIn("card0", same.stderr)
        other = self.gpu_env_of_a_run("--gpu")
        self.assertEqual(other.stdout.strip(), "card1 0", other.stderr)
        self.stop(holder)
        self.assertEqual(self.gpu_env_of_a_run("--gpu=0").stdout.strip(), "card0 1")
        unknown = self.gpu_env_of_a_run("--gpu=7")
        self.assertEqual(unknown.returncode, 2)
        self.assertIn("no card7", unknown.stderr)

    def test_a_bench_takes_every_card(self) -> None:
        self.env["SCS_GPU_CARDS"] = self.TWO_CARDS
        holder = self.hold("T-render", "--gpu")
        blocked = self.gpu_env_of_a_run("--gpu", "--bench")
        self.assertEqual(blocked.returncode, 75, blocked.stderr)
        self.assertIn("[T-render]", blocked.stderr)
        self.stop(holder)
        bench = self.hold("T-bench", "--gpu", "--bench")
        self.assertEqual(self.card_of("T-bench"), "card1+card0 none", "a timing run draws on the default device")
        self.assertIn("on card1+card0", self.run_lock("status").stdout)
        for flags in (("--gpu",), ("--gpu=0",), ("--gpu=1",)):
            waits = self.gpu_env_of_a_run(*flags)
            self.assertEqual(waits.returncode, 75, f"{flags}: {waits.stderr}")
        self.stop(bench)

    def test_a_waiting_bench_is_not_overtaken_by_later_gpu_runs(self) -> None:
        self.env["SCS_GPU_CARDS"] = self.TWO_CARDS
        holder = self.hold("T-render", "--gpu")
        bench = self.start("read", "--gpu", "--bench", "--", "true", label="T-bench")
        time.sleep(1.0)
        later = self.gpu_env_of_a_run("--gpu")
        self.assertEqual(later.returncode, 75, later.stderr)
        self.stop(holder)
        self.assertEqual(bench.wait(timeout=8), 0)

    def test_the_old_single_gpu_lock_still_holds_the_whole_machine(self) -> None:
        self.env["SCS_GPU_CARDS"] = self.TWO_CARDS
        gpu_lock = self.env["SCS_GPU_LOCK"]
        holder = self.hold("T-new", "--gpu")
        self.assertNotEqual(subprocess.run(["flock", "-n", gpu_lock, "true"]).returncode, 0, "an older script must wait")
        self.stop(holder)
        old = subprocess.Popen(["flock", gpu_lock, "bash", "-c", f"echo $$ > {self.dir / 'old.pid'}; exec sleep 30"])
        self.procs.append(old)
        sleeper = self.pid_of("old")
        waits = self.gpu_env_of_a_run("--gpu")
        self.assertEqual(waits.returncode, 75, waits.stderr)
        os.kill(sleeper, signal.SIGKILL)
        old.wait(timeout=8)

    def test_one_gpu_keeps_the_single_lock_and_sets_no_index(self) -> None:
        holder = self.hold("T-one", "--gpu")
        self.assertEqual(self.card_of("T-one"), "none none")
        self.assertEqual(self.gpu_env_of_a_run("--gpu").returncode, 75)
        self.stop(holder)
        named = self.gpu_env_of_a_run("--gpu=1")
        self.assertEqual(named.stdout.strip(), "none none", named.stderr)
        self.assertIn("one GPU here", named.stderr)
        self.assertEqual(list(self.dir.glob("gpu.lock.*")), [])

    def test_the_cards_are_the_discrete_gpus_of_the_first_ones_model(self) -> None:
        del self.env["SCS_GPU_CARDS"]
        if "SCS_GPU_CARDS" in os.environ:
            self.skipTest("SCS_GPU_CARDS is set in the environment")
        drm = self.dir / "drm"
        for card in ("card0", "card1", "card2"):
            (drm / card).mkdir(parents=True)
        report = ""
        for gpu, (kind, name, minor) in enumerate((
                ("DISCRETE_GPU", "Twin (RADV)", 1), ("INTEGRATED_GPU", "Small (RADV)", 2), ("DISCRETE_GPU", "Twin (RADV)", 0))):
            report += (f"GPU{gpu}:\nVkPhysicalDeviceProperties:\n\tdeviceType        = PHYSICAL_DEVICE_TYPE_{kind}\n"
                       f"\tdeviceName        = {name}\nVkPhysicalDeviceDrmPropertiesEXT:\n\tprimaryMinor = {minor}\n")
        (self.dir / "report.txt").write_text(report)
        stub = self.dir / "vulkaninfo"
        stub.write_text(f'#!/usr/bin/env bash\ncat "{self.dir / "report.txt"}"\n')
        stub.chmod(0o755)
        self.env.update({"SCS_DRM_DIR": str(drm), "PATH": f"{self.dir}{os.pathsep}{os.environ['PATH']}"})
        status = self.run_lock("status").stdout
        self.assertIn("card1: Vulkan index 0", status)
        self.assertIn("card0: Vulkan index 2", status)
        self.assertNotIn("card2", status)


@unittest.skipUnless(LINUX and shutil.which("pgrep"), "needs pgrep (Linux)")
class RenderWatchTests(unittest.TestCase):
    def watch(self, *command: str, first_frame: int = 1, stall: int = 0) -> subprocess.CompletedProcess:
        return sh(ROOT / "scripts" / "render_watch.sh", "--first-frame", first_frame, "--stall", stall, "--", *command, timeout=30)

    def test_a_render_that_never_draws_is_stopped_with_a_clear_message(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pidfile = Path(tmp) / "r.pid"
            started = time.monotonic()
            result = self.watch("bash", "-c", f"echo $$ > {pidfile}; exec sleep 60")
            self.assertEqual(result.returncode, 77, result.stderr)
            self.assertLess(time.monotonic() - started, 10)
            self.assertIn("no frame drawn within 1 s", result.stderr)
            self.assertIn("--display-driver x11 --disable-vsync", result.stderr)
            self.assertFalse(Path(f"/proc/{int(pidfile.read_text())}").exists())

    def test_a_render_that_draws_passes_its_exit_code_and_reports_the_first_frame(self) -> None:
        result = self.watch("bash", "-c", 'sleep 0.3; echo "display=x11 renderer=forward_plus" > "$SCS_FRAME_BEACON"; sleep 1.5; exit 3', first_frame=5)
        self.assertEqual(result.returncode, 3, result.stderr)
        self.assertRegex(result.stderr, r"first frame after \d+ s: display=x11 renderer=forward_plus")

    def test_a_render_that_stops_drawing_after_its_first_frame_is_stopped(self) -> None:
        started = time.monotonic()
        result = self.watch("bash", "-c", 'echo "display=x11 frames=1" > "$SCS_FRAME_BEACON"; exec sleep 60', first_frame=5, stall=2)
        self.assertEqual(result.returncode, 77, result.stderr)
        self.assertLess(time.monotonic() - started, 12)
        self.assertIn("no new frame for 2 s", result.stderr)

    def test_a_render_whose_frame_count_keeps_changing_is_left_running(self) -> None:
        script = 'for i in 1 2 3 4 5 6 7 8; do echo "display=x11 frames=$i" > "$SCS_FRAME_BEACON"; sleep 0.4; done; exit 5'
        result = self.watch("bash", "-c", script, first_frame=5, stall=1)
        self.assertEqual(result.returncode, 5, result.stderr)

    def test_a_godot_command_gets_the_locked_cards_index_unless_it_names_one(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            godot = Path(tmp) / "godot"
            godot.write_text('#!/usr/bin/env bash\necho "$@"\n')
            godot.chmod(0o755)
            watch = ROOT / "scripts" / "render_watch.sh"
            locked = sh(watch, "--", "timeout", 5, godot, "--path", ".", env={"SCS_GPU_INDEX": "1"})
            self.assertEqual(locked.stdout.strip(), "--gpu-index 1 --path .", locked.stderr)
            named = sh(watch, "--", godot, "--gpu-index", 0, "--path", ".", env={"SCS_GPU_INDEX": "1"})
            self.assertEqual(named.stdout.strip(), "--gpu-index 0 --path .", named.stderr)
            free = sh(watch, "--", godot, "--path", ".", env={"SCS_GPU_INDEX": ""})
            self.assertEqual(free.stdout.strip(), "--path .", free.stderr)

    def test_the_render_flags_pick_the_locked_card(self) -> None:
        script = f'source "{ROOT / "scripts" / "lib_render.sh"}"; echo "${{RENDER_FLAGS[@]}}"'
        self.assertIn("--gpu-index 1", sh("-c", script, env={"SCS_GPU_INDEX": "1"}).stdout)
        self.assertNotIn("--gpu-index", sh("-c", script, env={"SCS_GPU_INDEX": ""}).stdout)

    def test_a_command_that_ends_before_any_frame_keeps_its_own_code(self) -> None:
        self.assertEqual(self.watch("bash", "-c", "exit 4", first_frame=5).returncode, 4)


if __name__ == "__main__":
    unittest.main()
