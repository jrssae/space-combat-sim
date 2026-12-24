"""The timed runs of M10-T202 and their table (run_timed.sh says what and how)."""
import hashlib
import json
import math
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
env = os.environ.get
COPY = Path(env("COPY", str(HERE.parent / "scratch" / "t202")))
OUT = Path(env("OUT", str(HERE / "timed")))
numbers = lambda name, default: [int(n) for n in env(name, default).split()]
WARMUP, WINDOW, ROUNDS = int(env("WARMUP", "15")), int(env("WINDOW", "25")), int(env("ROUNDS", "4"))
BLOCK_S = 2
BUSY_LIMIT, BUSY_WAIT_S = float(env("BUSY_LIMIT", "2.0")), float(env("BUSY_WAIT_S", "1200"))
SETS = ["main", "paused", "close", "station", "craft", "cheap", "main2"]
CLOSE_FLEETS = ["fleet18@1.5", "fleet36@3"]
CAPITALS = ("raider_strike_carrier,ea_omega,ea_nova,ea_hyperion,ea_asimov,centauri_vorchan,centauri_vorchan_ii,centauri_primus,"
            "minbari_sharlin,brakiri_avioki")
# Each form: the setting, the shadows' reach (m) and the shadow map's side.
FORMS = {"off": ("off", 20000, 8192), "all": ("all", 20000, 8192), "near": ("near", 20000, 8192), "far_mesh": ("far_mesh", 20000, 8192),
         "craft": ("craft", 20000, 8192), "reach10km": ("all", 10000, 8192), "atlas4096": ("all", 20000, 4096)}


def statement(form):
    return "set settings.capital_shadows %s; set lights.shadow_reach_m %d; set lights.shadow_atlas_px %d" % FORMS[form]


# ---- what to run -----------------------------------------------------------------------------------------------------------------

def run(kind, ships, form, pair, seed=1, station=False):
    beside = f"-{pair.split('.')[0]}" if form == "off" and kind == "cheap" else ""
    return {"set": kind, "ships": ships, "form": form, "pair": pair, "seed": seed, "station": station,
            "name": f"{kind}_{ships}_{form}{beside}_s{seed}_{pair.split('.')[1]}"}


def pairs(kind, ships, forms, seed=1, station=False, on_first=None):
    """Two pairs a form, each `off` and the form side by side; the second round is the first one backward unless `on_first` says."""
    out = []
    for rep in (1, 2):
        one = []
        for k, form in enumerate(forms):
            turned = k % 2 == 1 if on_first is None else on_first
            couple = [run(kind, ships, f, f"{form}.{rep}", seed, station) for f in ("off", form)]
            one += couple[::-1] if turned else couple
        out += one[::-1] if rep == 2 and on_first is None else one
    return out


def plan(sets):
    out = []
    for s in sets:
        if s in ("main", "main2"):
            for n in numbers("COUNTS", "100 300 500 700 1000 1500 2000"):
                out += pairs(s, n, ["all"], 1 if s == "main" else 2, on_first=s == "main2")
        elif s == "paused":
            out += [run(s, n, "every", "x.1") for n in numbers("PAUSED_COUNTS", "500 1000 2000")]
        elif s == "close":
            out.append(run(s, 36, "every", "x.1"))
        elif s == "station":
            for n in numbers("STATION_COUNTS", "100 500 1000"):
                out += pairs(s, n, ["all"], station=True)
        elif s == "craft":
            for n in numbers("CRAFT_COUNTS", "500 1000"):
                out += pairs(s, n, ["craft"])
        elif s == "cheap":
            out += pairs(s, int(env("CHEAP_COUNT", "1000")), ["near", "far_mesh", "reach10km", "atlas4096"])
    return out


def rounds():
    """(form, pair) of each comparison within one run: every form beside its own `off`, each round the one before turned round."""
    forms = [f for f in FORMS if f != "off"]
    out = []
    for r in range(ROUNDS):
        one = []
        for k, form in enumerate(forms):
            couple = [("off", f"{form}.{r}"), (form, f"{form}.{r}")]
            one += couple[::-1] if k % 2 else couple
        out += one[::-1] if r % 2 else one
    return out


def paused_blocks():
    return [(form, None) for form in FORMS] + rounds()  # the first of each only fills caches


def close_phases():
    return [(fleet, form, pair) for fleet in CLOSE_FLEETS for form, pair in rounds() if pair.split(".")[0] in ("near", "far_mesh")]


def seconds(r):
    """What a run takes, from trial runs: loading grows with the fleet."""
    if r["set"] == "close":
        return 12 + len(close_phases()) * 2.4
    window = len(paused_blocks()) * BLOCK_S if r["set"] == "paused" else WINDOW
    return WARMUP + window + LOAD_S + LOAD_S_PER_1000 * r["ships"] / 1000


LOAD_S, LOAD_S_PER_1000 = 12, 14


# ---- is a run good ---------------------------------------------------------------------------------------------------------------

def value(pattern, text):
    found = re.search(pattern, text)
    return float(found.group(1)) if found else None


def read_blocks(text):
    keys = ["frame", "gpu", "cpu", "tris", "draws", "mhz"]
    return [{**dict(zip(keys, map(float, m.groups()[:6]))), "paused": m[7] == "true"} for m in re.finditer(
                r"\[measure\] block \d+ '[^']*': frames \d+, frame ms ([0-9.]+), gpu ms ([0-9.]+), render cpu ms ([0-9.]+), "
                r"shadow triangles ([0-9.]+), shadow draws ([0-9.]+), gpu MHz ([0-9.]+), paused (\w+)", text)]


def problem(r, log):
    """Why the run is not what it claims; "" when it is."""
    if r["set"] == "close":
        missing = len(close_phases()) - len(read_close(log))
        return f"{missing} phases missing" if missing else ""
    refused = re.search(r"\[measure\] console error on .*", log)
    if refused:
        return refused.group(0)[:200]
    if "not the mixed fleet" in log:
        return "the bench found a stand-in or a missing ship"
    fleet = re.search(r"\[bench\] .* fleet: (.*)", log)
    if not fleet:
        return "the bench never started: no fleet in the log"
    placed = sum(int(n) for n in re.findall(r" (\d+)(?:,|$)", fleet.group(1).strip()))
    if placed != r["ships"]:
        return f"{placed} ships placed, not {r['ships']}"
    if "3d scale" not in log:
        return "no measurement"
    if r["set"] == "paused":
        wanted, got = paused_blocks(), read_blocks(log)
        if len(got) != len(wanted):
            return f"{len(got)} blocks, not {len(wanted)}"
        for (form, _), block in zip(wanted, got):
            if not block["paused"] or (block["tris"] == 0) != (form == "off"):
                return f"a block of {form}: paused {block['paused']}, {block['tris']:.0f} shadow triangles"
        return ""
    if f"capital shadows {FORMS[r['form']][0]}:" not in log:
        return f"the shadows were not {FORMS[r['form']][0]}"
    tris = value(r"shadow triangles mean ([0-9.]+)", log)
    if tris is None or (tris > 0) != (r["form"] != "off" or r["station"]):
        return f"{tris} shadow triangles with {r['form']}, Babylon 5 {'there' if r['station'] else 'away'}"
    return ""


# ---- is the machine quiet --------------------------------------------------------------------------------------------------------

TICK = os.sysconf("SC_CLK_TCK")


def machine_busy_s():
    f = [int(x) for x in Path("/proc/stat").read_text().split("\n", 1)[0].split()[1:]]
    return (f[0] + f[1] + f[2] + f[5] + f[6] + f[7]) / TICK


def own_busy_s():
    """Processor seconds of this script and everything it started; and whether the game is among them."""
    parent, used, name = {}, {}, {}
    for p in Path("/proc").iterdir():
        if p.name.isdigit():
            try:
                head, tail = (p / "stat").read_text().rsplit(")", 1)
            except OSError:
                continue
            f = tail.split()
            parent[int(p.name)], name[int(p.name)] = int(f[1]), head.split("(", 1)[1]
            used[int(p.name)] = sum(int(x) for x in f[11:15]) / TICK
    mine, more = {os.getpid()}, True
    while more:
        new = {p for p, up in parent.items() if up in mine} - mine
        mine |= new
        more = bool(new)
    return sum(used.get(p, 0) for p in mine), any(name.get(p, "").startswith("godot") for p in mine)


def others_busy(for_s):
    """Cores that programs outside this script keep busy, over `for_s` seconds, and whether the game ran all that time."""
    a, (own_a, game_a), t = machine_busy_s(), own_busy_s(), time.monotonic()
    time.sleep(for_s)
    b, (own_b, game_b) = machine_busy_s(), own_busy_s()
    return max(0.0, (b - a) - (own_b - own_a)) / (time.monotonic() - t), game_a and game_b


def wait_until_quiet():
    until, told = time.monotonic() + BUSY_WAIT_S, False
    while True:
        busy, _ = others_busy(2.0)
        if busy < BUSY_LIMIT:
            return busy
        if time.monotonic() >= until:
            sys.exit(f"run_timed.sh: STOPPED, nothing counted: other programs still keep {busy:.1f} processor cores busy after {BUSY_WAIT_S / 60:.0f} "
                     f"minutes (the limit is {BUSY_LIMIT}). Stop them (ps aux --sort=-%cpu | head) and start it again; finished runs are kept.")
        if not told:
            print(f"    other programs keep {busy:.1f} cores busy; waiting up to {BUSY_WAIT_S / 60:.0f} minutes", flush=True)
            told = True
        time.sleep(min(8.0, BUSY_WAIT_S / 4))


def watched(command, extra, log):
    """Runs `command` in the copy; returns the most cores others kept busy over five seconds while the game ran."""
    with open(log, "w") as out:
        child = subprocess.Popen(command, cwd=COPY, env={**os.environ, **extra}, stdout=out, stderr=subprocess.STDOUT)
        last, worst = [], 0.0
        while child.poll() is None:
            busy, game = others_busy(1.0)
            last = (last + [busy])[-5:] if game else []
            if len(last) == 5:
                worst = max(worst, sum(last) / 5)
    return worst


# ---- running ---------------------------------------------------------------------------------------------------------------------

def build_id():
    """The code, the native library and the assets' manifests of the copy, and this script: runs of two builds never share a table."""
    h = hashlib.sha256(Path(__file__).read_bytes())
    files = [COPY / "project.godot", *(COPY / "bin").glob("*")]
    for top in ("src", "scripts", "data", "addons", "assets/shaders"):
        files += (COPY / top).rglob("*")
    files += (COPY / "assets/generated").glob("*/*.json")
    for f in sorted(files):
        if f.is_file():
            h.update(str(f.relative_to(COPY)).encode() + b"\0" + hashlib.sha256(f.read_bytes()).digest())
    return h.hexdigest()[:12]


def settings():
    base = COPY / "reports" / "BASE.txt"
    return {"build": build_id(), "code": base.read_text().strip() if base.exists() else "unknown", "warmup": WARMUP, "window": WINDOW, "rounds": ROUNDS,
            "block_s": BLOCK_S}


def keep_settings():
    """Refuses a folder whose runs were made with other settings or another build."""
    now, file = settings(), OUT / "settings.json"
    if file.exists():
        then = json.loads(file.read_text())
        changed = [f"{k} was {then.get(k)}, is {now[k]}" for k in now if then.get(k) != now[k]]
        if changed:
            sys.exit(f"run_timed.sh: {OUT} holds runs made otherwise ({'; '.join(changed)}). Set OUT to a new folder, or move that one away.")
    elif list(OUT.glob("*/run.json")):
        sys.exit(f"run_timed.sh: {OUT} holds runs without their settings; set OUT to a new folder.")
    else:
        file.write_text(json.dumps(now, indent=1))


def bench(r, folder):
    """One run of the bench in the copy; returns the others' busy cores."""
    label = f"t202_timed/{folder.name}"
    form = "off" if r["set"] == "paused" else r["form"]
    window = len(paused_blocks()) * BLOCK_S if r["set"] == "paused" else r.get("window", WINDOW)
    extra = {"FULLSCREEN_WINDOW_FLAGS": "--display-driver x11 --audio-driver Dummy", "FULLSCREEN_SEED": str(r["seed"]), "FULLSCREEN_WARMUP": str(WARMUP),
             "FULLSCREEN_WINDOW": str(window), "FULLSCREEN_BENCH_OPTS": "hull=mix capitals=0.2",
             "FULLSCREEN_PRE_EXEC": ("" if r["station"] else "far station; ") + statement(form)}
    if r["set"] == "paused":
        extra |= {"FULLSCREEN_PAUSE_AT": str(WARMUP), "FULLSCREEN_BLOCKS": "|".join(statement(f) for f, _ in paused_blocks()), "FULLSCREEN_BLOCK_S": str(BLOCK_S)}
    made = COPY / "reports" / "perf" / label
    for old in made.glob("*") if made.exists() else []:
        old.unlink()
    busy = watched(["scripts/fullscreen_check.sh", "battle", str(r["ships"]), label], extra, folder / "run.txt")
    for f in made.glob("*") if made.exists() else []:
        (folder / f.name).write_bytes(f.read_bytes())
    return busy


def close_up(folder):
    phases = "empty," + ",".join(f"{fleet}@auto@{form}@{pair}" for fleet, form, pair in close_phases())
    extra = {"PROBE_FLEET": CAPITALS, "PROBE_PHASES": phases, "PROBE_SETTLE": "300", "PROBE_FRAMES": "2000"}
    return watched(["scripts/godot_lock.sh", "read", "--gpu", "--bench", "--", "scripts/far_mesh_probe.sh", str(folder), str(COPY)], extra, folder / "fullscreen.log")


def attempt(r):
    """Runs `r` until it counts; "" or why it failed. Others' work during a run throws the run away."""
    folder = OUT / r["name"]
    folder.mkdir(parents=True, exist_ok=True)
    for _ in range(3):
        before = wait_until_quiet()
        for old in folder.glob("*"):
            old.unlink()
        busy = max(before, close_up(folder) if r["set"] == "close" else bench(r, folder))
        log = folder / "fullscreen.log"
        why = problem(r, log.read_text(errors="replace") if log.exists() else "")
        if why:
            return f"{why}; see {folder}"
        if busy < BUSY_LIMIT:
            (folder / "run.json").write_text(json.dumps({**r, "busy": round(busy, 1)}))
            return ""
        print(f"    thrown away: other programs kept {busy:.1f} cores busy while it ran", flush=True)
    sys.exit(f"run_timed.sh: STOPPED: {r['name']} was disturbed three times and is not counted. Start it again on a quiet machine; finished runs are kept.")


def skipped(r, failed):
    """Two failures at one ship count end its set there: more ships would fail too."""
    return any(s == r["set"] and n <= r["ships"] and c >= 2 for (s, n), c in failed.items())


def warm_shaders():
    """One run nobody counts fills the shader cache of the fresh user folder, or the first timed run would pay for it."""
    marker = OUT / "warm" / "done"
    if marker.exists():
        return
    print("warming the shader cache (not counted)", flush=True)
    marker.parent.mkdir(exist_ok=True)
    r = {**run("warm", 100, "craft", "x.1"), "window": 5}
    bench(r, marker.parent)
    log = marker.parent / "fullscreen.log"
    why = problem(r, log.read_text(errors="replace") if log.exists() else "")
    if why:
        sys.exit(f"run_timed.sh: STOPPED: the warm-up run failed ({why}); see {marker.parent}")
    marker.touch()


def main(args):
    unknown = [a for a in args if a not in SETS + ["--list"]]
    if unknown:
        sys.exit(f"run_timed.sh: unknown set {unknown[0]}; the sets are {', '.join(SETS)}")
    if not (COPY / "src/rendering/capital_shadows.gd").exists() or not (COPY / ".godot/global_script_class_cache.cfg").exists():
        sys.exit(f"run_timed.sh: {COPY} does not hold M10-T202's code, imported (set COPY)")
    runs = plan([a for a in args if a != "--list"] or SETS)
    total = sum(seconds(r) + 3 for r in runs) + 40
    print(f"run_timed.sh: {len(runs)} runs, about {math.ceil(total / 60)} minutes on a quiet machine, into {OUT}/table.md", flush=True)
    if "--list" in args:
        for r in runs:
            print(f"  {r['name']:34} {seconds(r):4.0f} s")
        return
    OUT.mkdir(parents=True, exist_ok=True)
    keep_settings()
    os.environ.update(SCS_LOCK_LABEL="M10-T202-timed", SCS_GODOT_LOCK="/tmp/scs-t202.lock", SCS_FRAME_STALL_S="240", SCS_FIRST_FRAME_S="240",
                      XDG_DATA_HOME=str(OUT / "userdata"))  # the game's own defaults, not the player's settings
    warm_shaders()
    failed, failures = {}, []
    for k, r in enumerate(runs, 1):
        at = f"[{k}/{len(runs)}] {time.strftime('%H:%M:%S')} {r['name']}"
        if (OUT / r["name"] / "run.json").exists():
            print(f"{at}: already there", flush=True)
        elif skipped(r, failed):
            print(f"{at}: skipped, {r['set']} failed twice at this many ships or fewer", flush=True)
            failures.append(f"{r['name']} (skipped)")
        else:
            print(at, flush=True)
            why = attempt(r)
            if why:
                failed[r["set"], r["ships"]] = failed.get((r["set"], r["ships"]), 0) + 1
                failures.append(f"{r['name']} ({why})")
                print(f"    FAILED: {why}", flush=True)
            (OUT / "table.md").write_text(table(OUT, failures))
    print(f"run_timed.sh: finished, {len(failures)} failed or skipped; {OUT}/table.md")


# ---- the table -------------------------------------------------------------------------------------------------------------------

FIELDS = [("fps", "FPS", r"fps mean ([0-9.]+)", 1), ("low", "1 % low", r"fps 1% low ([0-9.]+)", 1), ("p99", "p99 frame ms", r"frame p99 ms ([0-9.]+)", 1),
          ("frame", "frame ms", r"frame mean ms ([0-9.]+)", 2), ("gpu", "GPU ms", r"gpu ms mean ([0-9.]+)", 2),
          ("cpu", "render CPU ms", r"render cpu ms ([0-9.]+)", 2), ("tick", "worst tick a second, ms", r"worst tick each second ms ([0-9.]+)", 1),
          ("speed", "sim speed", r"\(([0-9.]+) of real time", 2), ("vram", "video memory MB", r"process's VRAM before [0-9.]+ MB, peak ([0-9.]+)", 0),
          ("tris", "shadow triangles", r"shadow triangles mean ([0-9.]+)", 0), ("calls", "shadow draws", r"shadow draw calls mean ([0-9.]+)", 0),
          ("rams", "rams", r"window, ([0-9]+) in it", 1)]
# Student's t, 95 %, two-sided.
T95 = [12.71, 4.30, 3.18, 2.78, 2.57, 2.45, 2.36, 2.31, 2.26, 2.23, 2.20, 2.18, 2.16, 2.14, 2.13, 2.12, 2.11, 2.10, 2.09, 2.09]
CPU_BOUND = 0.7  # a GPU busy for less of the frame than this waits for the processor


def mean(values):
    return sum(values) / len(values)


def noise(groups):
    """The spread of one pair's difference about its own form's mean, from every form of a scene, and its degrees of freedom."""
    free = sum(len(g) - 1 for g in groups)
    return (math.sqrt(sum((d - mean(g)) ** 2 for g in groups for d in g) / free) if free else None), free


def verdict(diffs, sd, free):
    """A difference is a cost (or a gain) only when every pair agrees and their mean stands out of the noise at 95 %."""
    if not free:
        return "too few pairs to say"
    t = T95[min(free, len(T95)) - 1]
    agree = all(d > 0 for d in diffs) or all(d < 0 for d in diffs)
    if not agree or abs(mean(diffs)) <= t * sd / math.sqrt(len(diffs)):
        return "no measurable cost"
    return "cost" if mean(diffs) > 0 else "gain"


def read_run(folder):
    r = json.loads((folder / "run.json").read_text())
    log = (folder / "fullscreen.log").read_text(errors="replace")
    text = "\n".join(l for l in log.splitlines() if l.startswith("[measure]") and "[measure] block" not in l)
    return {**r, "log": log, "errors": len(re.findall(r"^(?:SCRIPT )?ERROR", log, re.M)), **{key: value(pattern, text) for key, _, pattern, _ in FIELDS}}


def read_close(log):
    return [{"fleet": m[1], "form": m[2], "pair": m[3], "frame": float(m[4]), "gpu": float(m[5]), "cpu": None} for m in re.finditer(
        r"\[far\] (fleet\d+@[0-9.]+)@auto@(\w+)@(\w+\.\d+): .*?frame ([0-9.]+) ms, gpu ([0-9.]+) ms", log)]


def scenes(runs):
    """{(what, ships): [{form, pair, gpu, cpu, frame, mhz}]}: everything measured, by the scene its pairs may be compared in."""
    out = {}
    for r in runs:
        if r["set"] == "paused":
            for (form, pair), block in zip(paused_blocks(), read_blocks(r["log"])):
                if pair:
                    out.setdefault(("paused, same picture", r["ships"]), []).append({**block, "form": form, "pair": pair})
        elif r["set"] == "close":
            for phase in read_close(r["log"]):
                ships = int(re.search(r"\d+", phase["fleet"]).group(0))
                out.setdefault(("capitals filling the view", ships), []).append(phase)
        else:
            what = "flying, Babylon 5 there" if r["station"] else "flying"
            out.setdefault((what, r["ships"]), []).append({**r, "pair": (r["set"], r["seed"], r["pair"])})
    return out


def cost_rows(measured):
    """One row a form of a scene: its mean difference to the `off` beside it, for GPU ms and render CPU ms, and what may be said of it."""
    off = {m["pair"]: m for m in measured if m["form"] == "off"}
    couples = {f: [(m, off[m["pair"]]) for m in measured if m["form"] == f and m["pair"] in off] for f in FORMS if f != "off"}
    couples = {f: c for f, c in couples.items() if c}
    diffs = {k: {f: [a[k] - b[k] for a, b in c if a[k] is not None and b[k] is not None] for f, c in couples.items()} for k in ("gpu", "cpu")}
    spread = {k: noise([d for d in by.values() if d]) for k, by in diffs.items()}
    rows = []
    for form, couple in couples.items():
        row = {"form": form, "pairs": len(couple), "bound": mean([a["gpu"] for a, _ in couple]) < CPU_BOUND * mean([a["frame"] for a, _ in couple]),
               "frame": mean([a["frame"] - b["frame"] for a, b in couple]), "off_gpu": mean([b["gpu"] for _, b in couple]),
               "mhz": mean([m["mhz"] for c in couple for m in c]) if "mhz" in couple[0][0] else None}
        for k in ("gpu", "cpu"):
            d = diffs[k][form]
            row[k] = (mean(d), min(d), max(d), verdict(d, *spread[k])) if d else None
        rows.append(row)
    return rows


def said(cell):
    if cell is None:
        return "not read"
    m, low, high, word = cell
    span = f"{m:+.3f} ({low:+.3f} to {high:+.3f})"
    return f"**{span}**, {word}" if word in ("cost", "gain") else f"{word}: {span}"


def table(root, failures=()):
    runs = [read_run(p.parent) for p in sorted(root.glob("*/run.json"))]
    made = json.loads((root / "settings.json").read_text()) if (root / "settings.json").exists() else {}
    out = ["# M10-T202: the cost of the capital ships' own shadows", "",
           f"Code: {made.get('code', 'unknown')}, build {made.get('build', 'unknown')}. `hull=mix`, 20 % capitals, 1920x1080 window, no vsync, {made.get('warmup')} s warm-up, "
           f"{made.get('window')} s window.", "", "## The cost", "",
           "What a form adds to the `off` measured right beside it: mean of the pairs (lowest to highest), ms a frame. It is called a cost only when all pairs agree in",
           "sign and the mean stands out of the pairs' own noise at 95 %. **GPU ms and render CPU ms are the cost.** Where the frame waits for the processor (CPU bound:",
           "GPU under 70 % of the frame), frame time shows the tick and its noise, so it is only context. A GPU with little to do runs at a low clock (MHz",
           "column), so its ms are an upper bound.", "",
           "| scene | ships | form | pairs | GPU ms added | render CPU ms added | GPU ms with `off` | GPU MHz | frame ms, context |", "|" + "---|" * 9]
    measured = scenes(runs)
    order = ["paused, same picture", "flying", "flying, Babylon 5 there", "capitals filling the view"]
    for key in sorted(measured, key=lambda k: (order.index(k[0]), k[1])):
        for row in cost_rows(measured[key]):
            frame = f"CPU bound ({row['frame']:+.2f}, not the cost)" if row["bound"] else f"{row['frame']:+.2f}"
            out.append(f"| {key[0]} | {key[1]} | {row['form']} | {row['pairs']} | {said(row['gpu'])} | {said(row['cpu'])} | {row['off_gpu']:.2f} | "
                       f"{'' if row['mhz'] is None else format(row['mhz'], '.0f')} | {frame} |")
    out += ["", "## The flying runs", "", "Means of the runs. A sim speed under 1.00 is a battle slower than real time.", "",
            "| set | ships | seed | form | runs | " + " | ".join(f[1] for f in FIELDS) + " |", "|" + "---|" * (len(FIELDS) + 5)]
    groups = {}
    for r in runs:
        if r["set"] not in ("paused", "close"):
            groups.setdefault((SETS.index(r["set"]), r["ships"], r["seed"], list(FORMS).index(r["form"])), []).append(r)
    for key in sorted(groups):
        g = groups[key]
        cells = [[r[f[0]] for r in g if r[f[0]] is not None] for f in FIELDS]
        out.append(f"| {g[0]['set']} | {key[1]} | {key[2]} | {g[0]['form']} | {len(g)} | " + " | ".join(
            format(mean(c), f".{f[3]}f") if c else "" for c, f in zip(cells, FIELDS)) + " |")
    out += ["", f"{len(runs)} runs counted. None had other programs on {BUSY_LIMIT} processor cores or more."]
    if failures:
        out.append("Failed, not counted: " + "; ".join(failures) + ".")
    wrong = [r["name"] for r in runs if r["errors"]]
    if wrong:
        out.append("With engine errors in the log: " + "; ".join(wrong) + ".")
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    if sys.argv[1:2] == ["--table"]:
        print(table(Path(sys.argv[2])))
    else:
        try:
            main(sys.argv[1:])
        except KeyboardInterrupt:
            sys.exit("\nrun_timed.sh: interrupted; finished runs are kept")
