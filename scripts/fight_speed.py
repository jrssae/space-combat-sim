#!/usr/bin/env python3
"""The same large fight in two versions of the game, in turn, and what got faster or slower.
Usage: scripts/fight_speed.py <before> <after> [--runs 5] [--out reports/perf/fight_speed] [--warm] [--report-only]
<before>, <after>: a commit (a worktree with its own build is made in reports/scratch/speed-<sha>) or the folder of one that is ready.

The fight is the bench's seeded battle (`bench battle`, src/perf/bench_layout.gd): 8 capital ships and 60 fighters on four sides over
Epsilon III, 1920x1080, the chase camera on the player, default settings but for the adaptive resolution, which would hide a slower
GPU, and the vsync. scripts/fight_speed_node.gd measures a fixed stretch of ticks once the fight is warm. One unmeasured run of each
version fills its shader cache first; then the two take turns. It holds one card (SPEED_CARD, 1 on oscar) and leaves the other free.
A difference counts only when the medians differ by more than the larger spread (highest run minus lowest) of the two versions.
Environment: SPEED_SHIPS (68), SPEED_CAPITALS (8), SPEED_WARMUP (15), SPEED_SECONDS (30), SPEED_SEED (1), SPEED_CARD (1),
SPEED_QUIET (4) and SPEED_PATIENCE (60): a run waits that many minutes at most for other work to keep fewer threads busy than this,
SPEED_BUILD (assets to build anew in a worktree made here, whose others are copied from this checkout), SPEED_ARGS (more Godot flags).
Needs Linux and scripts/setup_godot.sh."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
PROBE = ("fight_speed.gd", "fight_speed_node.gd")
Run = dict[str, float]


def env(name: str, default: str) -> str:
    return os.environ.get(f"SPEED_{name}", default)


def sh(args: list[str], cwd: Path, **extra: str) -> None:
    print("fight_speed:", " ".join(args), flush=True)
    subprocess.run(args, cwd=cwd, check=True, env={**os.environ, **extra})


def project(where: str) -> Path:
    """The folder of a version, made ready when `where` is a commit."""
    if Path(where).is_dir():
        return Path(where).resolve()
    sha = subprocess.run(["git", "rev-parse", "--short=9", f"{where}^{{commit}}"], cwd=ROOT, check=True, text=True, capture_output=True).stdout.strip()
    tree = ROOT / "reports/scratch" / f"speed-{sha}"
    if (tree / "reports/.speed_ready").exists():
        return tree
    own = {"SCS_GODOT_LOCK": f"/tmp/scs-speed-{sha}.lock", "CARGO_TARGET_DIR": str(tree / "reports/native-target")}
    if not tree.exists():
        sh(["git", "worktree", "add", "--detach", str(tree), sha], ROOT)
        for name in (".tools", ".venv"):
            (tree / name).symlink_to((ROOT / name).resolve())
        (tree / "reports").mkdir(exist_ok=True)
        (tree / "reports/.gdignore").touch()
        for name in (".godot", "assets/generated"):
            sh(["cp", "-a", "--reflink=auto", str(ROOT / name), str(tree / name)], ROOT)
    lock = [str(tree / "scripts/godot_lock.sh"), "write", "--"]
    sh([*lock, "scripts/build_native.sh"], tree, **own)
    if env("BUILD", ""):
        sh([*lock, ".venv/bin/python", "-m", "tools.procgen", "build", *env("BUILD", "").split()], tree, **own)
    sh([*lock, ".tools/godot/godot", "--headless", "--path", ".", "--import"], tree, **own)
    (tree / "reports/.speed_ready").touch()
    return tree


def fly(tree: Path, out: Path) -> None:
    """One run of the fight in `tree`, its samples to `out`."""
    for name in PROBE:
        if (tree / "scripts" / name).resolve() != (ROOT / "scripts" / name).resolve():
            shutil.copy(ROOT / "scripts" / name, tree / "scripts" / name)
    home = tree / "reports/speed-user"  # default settings, and out of the way of the player's own
    home.mkdir(parents=True, exist_ok=True)
    out.unlink(missing_ok=True)
    ships, capitals = int(env("SHIPS", "68")), int(env("CAPITALS", "8"))
    bench = (f"bench battle {ships} {env('SECONDS', '30')} warmup={env('WARMUP', '15')} seed={env('SEED', '1')} "
             f"capitals={capitals / ships:.6f} arrive=placed label=speed_run")
    command = [str(ROOT / "scripts/godot_lock.sh"), "read", f"--gpu={env('CARD', '1')}", "--", str(ROOT / "scripts/render_watch.sh"), "--", "timeout", "600",
               ".tools/godot/godot", "--path", ".", "--resolution", "1920x1080", "--display-driver", "x11", "--disable-vsync", "--audio-driver", "Dummy",
               *env("ARGS", "").split(), "-s", "res://scripts/fight_speed.gd", "--", f"bench={bench}", f"out={out}", f"shot={out.with_suffix('.png')}",
               "exec=set settings.adaptive_resolution off"]
    with out.with_suffix(".log").open("w") as log:
        code = subprocess.run(command, cwd=tree, stdout=log, stderr=subprocess.STDOUT, check=False,
                              env={"SCS_FRAME_STALL_S": "400", "SCS_FIRST_FRAME_S": "400", **os.environ,
                                   "XDG_DATA_HOME": str(home), "SCS_GODOT_LOCK": f"/tmp/scs-{tree.name}.lock"}).returncode
    if code != 0 or not out.exists():
        sys.exit(f"fight_speed: the run failed ({code}), see {out.with_suffix('.log')}")


def quiet() -> None:
    """Waits until everything else keeps fewer than SPEED_QUIET threads busy, at most SPEED_PATIENCE minutes; the report says what it was."""
    def times() -> list[float]:
        return [float(v) for v in Path("/proc/stat").read_text().split("\n", 1)[0].split()[1:9]]
    limit, end = float(env("QUIET", "4")), time.monotonic() + 60 * float(env("PATIENCE", "60"))
    while True:
        first = times()
        time.sleep(5)
        spent = [b - a for a, b in zip(first, times(), strict=True)]
        busy = (os.cpu_count() or 1) * (1 - (spent[3] + spent[4]) / sum(spent))
        if busy < limit or time.monotonic() > end:
            print(f"fight_speed: {busy:.1f} threads busy with other work", flush=True)
            return


def share(values: list[float], part: float) -> float:
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(part * len(ordered)))]


def others_busy(before: str, after: str) -> float:
    """How many processor threads everything but the game kept busy."""
    def read(text: str) -> tuple[float, float, float]:
        machine, own = text.splitlines()[:2]
        times = [float(v) for v in machine.split()[1:9]]
        game = own.rsplit(")", 1)[1].split()
        return sum(times), sum(times) - times[3] - times[4], float(game[11]) + float(game[12])
    (all0, busy0, own0), (all1, busy1, own1) = read(before), read(after)
    return (os.cpu_count() or 1) * ((busy1 - busy0) - (own1 - own0)) / (all1 - all0)


def numbers(data: dict[str, Any]) -> Run:
    """What one run comes to."""
    frame = {name: [row[i] for row in data["frames"]] for i, name in enumerate(data["frame_columns"])}
    tick = {name: [row[i] / 1000 for row in data["ticks"]] for i, name in enumerate(data["tick_columns"])}
    bench, mean = data["bench"], statistics.fmean
    stages = {name: stage["mean_us"] / 1000 for name, stage in bench["stages"].items()}
    tick0, ran0, waited0 = (float(v) for v in data["main_before"].split()[:3])
    tick1, ran1, waited1 = (float(v) for v in data["main_after"].split()[:3])
    out = {"frame mean, ms": mean(frame["frame"]), "frame 95 %, ms": share(frame["frame"], 0.95), "frame 99 %, ms": share(frame["frame"], 0.99),
           "frame worst, ms": max(frame["frame"]), "GPU a frame, ms": mean(frame["gpu"]), "scripts a frame, ms": mean(frame["scripts"]),
           "draw on the CPU, ms": mean(frame["draw_cpu"]), "ticks a frame": bench["ticks"] / len(frame["frame"]),
           "ticks a second": bench["ticks"] / bench["wall_s"], "sim step mean, ms": stages["tick"],
           "sim step 99 %, ms": bench["stages"]["tick"]["p99_us"] / 1000,
           "step: scripts, ms": stages["tick"] - stages["physics"], "step: engine physics, ms": stages["physics"],
           "step: native core, ms": sum(mean(v) for name, v in tick.items() if name != "brain_job"), "brains' own thread, ms": mean(tick["brain_job"])}
    out |= {"main thread's own CPU time a tick, ms": (ran1 - ran0) / (tick1 - tick0) / 1e6,
            "main thread kept waiting a tick, ms": (waited1 - waited0) / (tick1 - tick0) / 1e6}
    out |= {f"stage {name}, ms": stages[name] for name in ("other", "ai", "flight", "targeting", "resolvers", "late")}
    out |= {f"weapons {name}, ms": us / 1000 for name, us in bench["weapons"]["parts_us"].items()}
    out |= {"draw calls": mean(frame["draw_calls"]), "triangles, M": mean(frame["triangles"]) / 1e6, "memory, MB": max(frame["memory_mb"]),
            "video memory, MB": max(frame["video_mb"]), "gun shots": bench["weapons"]["gun_shots"], "ships at the end": bench["ships_min"],
            "station's end: frames being made ready, %":
                100 * mean([left > 0 for left in frame["station_fire_left"]]),
            "flight built, s": data.get("build_ms", 0) / 1000, "others' CPU threads": others_busy(data["cpu_before"], data["cpu_after"])}
    return out


def table(before: list[Run], after: list[Run]) -> str:
    def cell(values: list[float]) -> str:
        return f"{statistics.median(values):.2f} ({min(values):.2f} to {max(values):.2f})"
    lines = ["| | before | after | change | |", "|---|---|---|---|---|"]
    for name in before[0]:
        a, b = [run[name] for run in before], [run[name] for run in after]
        change = statistics.median(b) - statistics.median(a)
        real = abs(change) > max(max(a) - min(a), max(b) - min(b))
        part = f" ({100 * change / statistics.median(a):+.0f} %)" if statistics.median(a) else ""
        lines.append(f"| {name} | {cell(a)} | {cell(b)} | {change:+.2f}{part} | {'**real**' if real else 'within the spread'} |")
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("before")
    parser.add_argument("after")
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--out", default="reports/perf/fight_speed")
    parser.add_argument("--warm", action="store_true", help="the shader caches are filled already: no unmeasured run")
    parser.add_argument("--report-only", action="store_true", help="the table of the runs already in --out")
    args = parser.parse_args()
    out = (ROOT / args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    (ROOT / "reports/.gdignore").touch()
    os.environ.setdefault("SCS_LOCK_LABEL", "fight-speed")
    if not args.report_only:
        trees = {"before": project(args.before), "after": project(args.after)}
        for turn in range(1 if args.warm else 0, args.runs + 1):  # the first is the unmeasured one
            for name in ("before", "after") if turn % 2 else ("after", "before"):
                target = out / (f"{name}_{turn}.json" if turn else f"{name}_warm.json")
                if turn:
                    quiet()
                fly(trees[name], target)
                run = numbers(json.loads(target.read_text()))
                print(f"fight_speed: {target.stem}: " + ", ".join(f"{k} {run[k]:.2f}" for k in (
                    "frame mean, ms", "frame 99 %, ms", "GPU a frame, ms", "sim step mean, ms", "others' CPU threads")), flush=True)
    runs = {name: [numbers(json.loads((out / f"{name}_{i + 1}.json").read_text())) for i in range(args.runs)] for name in ("before", "after")}
    text = f"# The same fight, before ({args.before}) and after ({args.after}): median of {args.runs} runs (lowest to highest)\n\n"
    text += table(runs["before"], runs["after"]) + "\n"
    (out / "report.md").write_text(text)
    print(text)


if __name__ == "__main__":
    main()
