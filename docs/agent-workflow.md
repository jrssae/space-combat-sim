# Agent workflow

The detail behind `CLAUDE.md`'s short rules: the shared machine, the GPU, locks, scratch copies, milestone files, coordination,
the other platforms and the command list. Read the section you need.

## Other docs worth knowing

- `docs/playtest.md`: how the maintainer runs the game, and the human (H) acceptance checklists.
- `docs/design-references.md`: written descriptions of the reference designs (Starfury, station, raiders, bots).
- `docs/research-notes.md`: verified versions, URLs, container quirks.
- `docs/howto-faction-fighter.md` and `docs/howto-capital-ship.md`: read the recipe before building a fighter or a capital.
- `docs/architecture/foundations.md` §1: the pinned stack (engine version, renderer, platforms).

## The GPU on the Linux machine

The maintainer's Linux machine (AMD Radeon RX 6950 XT, RADV, Wayland) runs the game on the GPU with Godot's Forward+
renderer, so an agent working there verifies GPU behavior itself:

- Run the real renderer, which opens a window for a few seconds (add `--audio-driver Dummy` unless it is a sound test), with
  the flags and the first-frame watchdog of `scripts/lib_render.sh` (`source` it; `"${RENDER_FLAGS[@]}"` is
  `--display-driver x11 --disable-vsync` on Linux, `"${RENDER_WATCH}" --` stops a run that draws no first frame, or no new frame, for 120 s):
  `scripts/godot_lock.sh read --gpu -- scripts/render_watch.sh -- timeout 300 .tools/godot/godot --path . --resolution 960x540 --display-driver x11 --disable-vsync --audio-driver Dummy -- --console-exec="...; screenshot references/screenshots/<request>/x.png; quit"`.
  The scripts that photograph (`*_sheet.sh`, `capture_m*.sh`, `launch_shot_review.sh`) already do this.
- **Never the default Wayland window for a render.** The compositor can hide it or stall its vsync, and Godot then sleeps at 0%
  CPU before its first frame (2026-12-15: 15 min with no frame, one first frame after 25 min, one 33 min asleep, all holding the GPU
  lock; the same render ran in seconds headless and on X11 without vsync). Keep a render's `timeout` short (the run's real need
  plus a minute, never an hour) and look early: `render_watch.sh` prints `first frame after N s` with the display, renderer and
  adapter (`SCS_FIRST_FRAME_S`, `SCS_FRAME_STALL_S` change its limits); if the output folder is still empty after a minute, stop it. `--display-driver x11` goes through XWayland, which
  holds a vsynced window to about 1 fps (`docs/research-notes.md`), so `--disable-vsync` goes with it.
- oscar has two FirePro D700s: `card1` (06:00.0, Vulkan index 0) drives the monitor, `card0` (02:00.0, index 1) has no
  display. `card0` shows about 14 frames a second on screen at 1080p (card1: about 105), because its frames are copied
  through `card1`; the GPU time a frame is the same. Use it for screenshots and sheets only, never for fps or timing
  (`--bench` draws on `card1`), and allow settle frames a longer `timeout`.
- Read `state render` (`renderer = forward_plus`, `driver = vulkan`, fps, draw calls) or the `render_watch` first-frame line.
- Read VRAM from `/sys/class/drm/card1/device/mem_info_vram_used` (inside a lock on oscar, `/sys/class/drm/$SCS_GPU_CARD/...`;
  the sheet scripts' card VRAM lines always read `card1`). On Windows the whole-card `vram_used_gb`, `vram_total_gb`
  and `vram_pct` read -1, and `screenshot` with no path writes under `user://screenshots/`. The maintainer's RTX 3060 PC is the
  Windows check.
- Judging how something looks or feels stays with the human tester as `(H)`.
- In a container without a GPU, mark GPU checks `(H)` instead of faking them. llvmpipe (`scripts/capture.sh`) shows geometry
  and layout, not the GPU's speed (`docs/research-notes.md`).

## Screenshots

Every screenshot or captured frame, for any request, goes under `references/screenshots/<request>/` (gitignored), in a
subfolder named for the request, such as `references/screenshots/T13 Saturn 4 current replacement/`. Never `/tmp` or
`reports/`, and never committed. In a worktree, use the main checkout's `references/` so the maintainer finds them in one place.

## Locks

Parallel agents share one machine. Wrap every Godot or asset-building command in `scripts/godot_lock.sh`, with
`SCS_LOCK_LABEL=<task id>` set (once per shell command is enough). Linux only: on Windows `godot_lock.sh` runs the command
unlocked, and CI sets `SCS_NO_LOCK=1`.

- `write` for `--import`, the native build and builds into `assets/generated/` (`gen_assets.sh`, `python3 -m tools.procgen build`).
- A command that reads and writes only inside a scratch copy takes a lock of its own, `SCS_GODOT_LOCK=/tmp/scs-<task>.lock`, so
  that a copy's long asset build never holds up another agent. The GPU lock (`--gpu`) stays shared.
- `read` for tests, the compile check, smokes and `--console-exec` runs (readers overlap).
- Add `--gpu` for anything that opens a window. The Godot lock comes before the GPU lock, never the reverse.
- With two GPUs (oscar) there is one GPU lock per card, so two `--gpu` runs go at once (renders take the `read` Godot lock).
  `--gpu` takes whichever card is free, the monitor's first; `--gpu=N` waits for `cardN`; `--bench` takes every card. Run
  windowed Godot through `render_watch.sh` (or `lib_render.sh`'s flags inside the lock): they pass `--gpu-index` for the
  locked card, and a command without it draws on the default card whatever it holds. Ask for `--bench` or another card on the
  outermost lock, not inside a one-card one. `flock /tmp/gpu.lock` (and an older checkout's script) still holds both cards.
- A `--gpu` run is stopped after 900 s of holding (1800 s with `--bench`), the lock is freed and the exit code is 76
  ("held too long", naming the label); `--max-hold SECONDS` asks for more (0: none), `SCS_GPU_MAX_HOLD` changes the default.
  Give every GPU run a `timeout` below its hold limit, so the command ends itself first.
- `status` and the waiting messages show how long each holder has held and when its limit stops it, and a queued write
  names itself as blocking every later reader. A TERM or INT on a waiting or running `godot_lock.sh` ends its waits and its command
  (a plain `kill <pid>` works). Edit `godot_lock.sh` through a new file and `mv`: bash reads a running script from its file.
- Hold a lock per command, never around a long script or a whole test-suite wrapper (`run_tests.sh` and the render scripts take
  their own).
- `scripts/godot_lock.sh status` shows who holds and who waits; every run is logged in `reports/locks.log`.
- A run that must outlive the agent's session (a full test suite, a long measurement) goes under `systemd-run --user`: a
  restart of the agent host kills background jobs, even ones started with `setsid` or `nohup`.

## Scratch copies

Never swap or rebuild a shared asset to get a baseline: make an isolated copy with `scripts/scratch_project.sh <name>` (its own
`.godot/` and `assets/generated/`, under `reports/scratch/`), run Godot with `--path` there, then `--clean` it.
Without `--staged`, the copy's code, tests and data are symlinks to the main checkout: a file written there through one of
them (a test fixture, a recording, a doc) lands in the shared checkout. Write only into the copy's own
`.godot/`, `assets/generated/` and `reports/`, or use `--staged`, whose files are real.

**Verify against the committed code.** Several agents share one checkout, so the working copy holds other agents' uncommitted
files, and tests run there can pass while CI, which builds from the committed code, fails. Before every commit:

1. `scripts/scratch_project.sh <name> --staged` makes a copy of HEAD plus your staged changes (real files from the index, its
   own `.godot/` and `assets/generated/`, the native library). `--build-native` rebuilds the library from the staged sources
   when they touch `native/`.
2. Rebuild the assets whose generators you touched there:
   `cd reports/scratch/<name> && python3 -m tools.procgen build <id> --out assets/generated`.
3. `--import`, then run your touched GUT files with `--path reports/scratch/<name>` and your Python tests from inside it.
4. Report the counts from that copy, and `--clean` it.

**Clean up.** A scratch copy is 7 to 10 GB. `--clean` a copy as soon as you no longer need it, and delete any copy under
`reports/scratch/` untouched for more than 48 hours (check no process uses it first).

## Commits in a shared checkout

`git commit -- <paths>` and `git add <file>` sweep in other agents' edits to the same files. Stage only your own hunks, from a
private index, and serialize the commit with other agents under a `flock` the milestone's working rules name. Run
`git read-tree HEAD` immediately before the commit, never earlier in the task: an index read before another agent's commit
reverts that commit. Then check that `git diff --cached --stat` lists only your files:

```
export GIT_INDEX_FILE="$(git rev-parse --git-dir)/index.mine"
git read-tree HEAD && git apply --cached my.patch && git diff --cached --stat
git commit -m "..."    # only if the list is yours
```

Never amend, rebase or rewrite a commit; a mistake is fixed by a new commit. Do not commit `assets/generated/`, `.tools/`,
`.godot/`, `references/` or `reports/`.

## Before a push (local CI)

The controller pushes only after this gate passes on the commit to push (Q9 of M9.6); GitHub CI still runs after the push.

1. Linux: `scripts/run_tests.sh --standard --jobs N` (exit 0).
2. Windows under Proton, from this machine: `scripts/build_release.sh --windows --no-gen --no-smoke`, then
   `scripts/proton_smoke.sh --local build/windows-local/B5-Space-Combat-Sim-<version>-windows-x86_64.zip --mute` (every check
   ok; `build_release.sh --windows --no-gen` runs both, without `--mute`). The DLL is cross-built by cargo-xwin with the static
   C runtime; once per machine, `scripts/setup_xwin.sh --accept-license` (Microsoft's CRT/SDK terms, in `docs/third-party.md`;
   it warns when Clang is missing, which only a dependency that compiles C would need). Build the zip from the commit to push:
   the export packs the working tree. The rule is a clean tree: no file changed from HEAD and no untracked file git does not
   ignore (`git status` empty). `build_release.sh --windows` refuses a dirty tree up front, samples it again at the end and
   writes the commit and its state beside the zip; `proton_smoke.sh --local` refuses a zip that is not HEAD's clean build, and
   `proton_smoke.sh --local <zip> --check-commit` only checks that. `--any-commit` (both scripts) overrides, for a trial run.
3. Commit through a private index (`export GIT_INDEX_FILE=<own file>`, `git read-tree HEAD`, `git add <your paths>`) and read
   `git diff --cached --stat` first: the shared index can hold another agent's staged files.
4. Push, then wait for CI with `scripts/ci_wait.sh <commit>` and nothing of your own: short ids are resolved (`gh run list --commit`
   matches only a full SHA, so a hand loop never saw the run), the default limit is 180 min (a full run takes about 1h45, the
   asset job alone an hour), and the one result line says passed, failed (with the failing jobs' names), timed out or no run
   found after 5 min; exit 0 only when passed. Run it in the background or under a shell timeout above its `--timeout`.
   A docs-only commit has no run (the paths filter in `ci.yml`); a job queued for
   15+ minutes is named "no runner assigned". macOS is GitHub's `macos` job only: gobook cannot fetch unpushed commits. When that
   job fails or never gets a runner, the controller gives the maintainer the commands to run on gobook
   (`scripts/run_tests.sh --quick`, `scripts/build_release.sh --no-gen --unsigned`).

## Milestone files

- A milestone file holds the header, the questions, the acceptance criteria, the working rules, the task table
  (`## Task breakdown (ordered)`, with a Status column) and the order, and stays under about 15k tokens.
- A milestone whose questions grow large may move its Q table to `docs/milestones/<m>/decisions.md` (M10 does), leaving a
  one-line pointer under the milestone file's Decisions heading; new answers then go there. `scripts/gen_decisions.py` reads
  that file when it exists, else the milestone file.
- The task table is the index: one short line a row, and the id cell is a link to the task's page (as in M10's table). Each
  task's detail lives on that page, `docs/milestones/<m>/T<nn>.md`, at most 30 lines; no per-task sections or list of task
  files in the milestone file. As-built notes go to the area's architecture page in the same commit. A path after "new" in
  these files names a file still to make.
- A mission milestone starts from `docs/milestones/templates/mission-milestone.md`.
- Every new milestone has a **Platforms** acceptance criterion (every supported platform's CI green on every push; each
  platform's full run green once on the merge candidate) and a close-out step that runs, before the merge to `main`, the full
  runs (Windows: `workflow_dispatch` of `ci.yml`), `scripts/distro_smoke.sh all` and `scripts/proton_smoke.sh` on the merge
  candidate (`docs/architecture/platforms.md` §23.6).
- Older docs use the milestone numbers from before the renumberings of 2026-11-18 and 2026-12-23; `docs/history/milestone-numbers.md`
  has the map.

## Dependencies

- Every dependency and its license are in `docs/third-party.md`; a new one enters it in the same commit, GPL-3.0 compatible.
- A new native dependency builds on every platform's toolchain (Windows: MSVC and the static C runtime;
  `docs/architecture/platforms.md` §23.4).

## STL fidelity

A generator built from a reference STL in `references/` passes the **90% rule**:

- Top, side and front silhouette IoU >= 0.90 against the STL at the same length, and L/W/H within 10% (`tools/refview` compare).
- For large assets (stations, capital ships), also per-part cross-sections: cuts at fixed planes through every part seen up
  close (for Babylon 5: the Cobra arms, both bays, the spine, the command section) each overlap the STL's section by IoU >= 0.90.
  Whole-asset silhouettes cannot see a part's shape: a pentagonal arm built as a slab and a roofed bay built open both scored
  0.965 overall.
- Measurement tasks record section profiles, not just extents, and look sheets for close-up places show the STL's sections
  beside the build.

The harness and its gates: `docs/howto-capital-ship.md`; for fighters, `docs/howto-faction-fighter.md`.

## Cinematic shots

A cut never lands on the same or nearly the same camera angle as the shot before it, even from a different take; consecutive
shots differ clearly in camera position and direction. The rule and its margin: `docs/architecture/missions/m8-tutorial-slice.md`
("No same angle after a cut"); `src/camera/cut_angle.gd` measures it and `tests/integration/test_gate_shots.gd` holds it. No frame is all black, all white or one dead flat colour but
for the gate jump's white ring flash and its 0.75 s black cut (Q149): judge captured frames with `ShotRules.broken` (`src/camera/shot_rules.gd`).

## Platforms: the rules not in CLAUDE.md

The contract is `docs/architecture/platforms.md` (§23; the green-keeping rules are §23.6). Linux is the reference platform.

- Native maths go only through fully qualified `libm::` calls (§23.2; `test_the_native_maths_never_reach_the_c_runtime` holds it).
- A new parity file gets its class in `tests/fixtures/parity/README.md` (a non-Linux mode when Jolt or engine trig is in its
  run); recordings are made on Linux only (§23.2).
- Scripts CI runs on Windows work under Git Bash (§23.4).
- A new native dependency builds on every platform's toolchain (Windows: MSVC and the static C runtime, §23.4).
- The Linux release's glibc floor stays at or below `scripts/check_glibc_floor.sh`'s limit in `release.yml` (§23.5).

### Windows

The same scripts run under Git Bash (Git for Windows), never PowerShell or cmd. Needs `python` 3.11+ with `numpy` (and
`pillow` to build the assets here), Git LFS (in Git for Windows), rustup with
the MSVC toolchain (VS Build Tools), and `curl`. `scripts/setup_godot.sh` installs `.tools/godot/godot.exe` (the editor; it
prints to a pipe, so `GODOT` finds it) and `scripts/setup_export_templates.sh` the Windows export templates. Use
`.tools/godot/godot.exe` where this page says `.tools/godot/godot`. `godot_lock.sh` runs unlocked (no `flock`);
`scripts/build_native.sh` builds `bin/scs_native.dll` and refuses while a Godot has the DLL loaded. `native/.cargo/config.toml`
names the engine as `.tools/godot/godot`, with no `.exe`, for gdext's api-custom bindings; the scripts set `GODOT4_BIN` to
`godot.exe` themselves (`export_godot4_bin`). For plain `cargo` or rust-analyzer, set it first: in Git Bash
`source scripts/lib_platform.sh && export_godot4_bin`, for rust-analyzer `rust-analyzer.cargo.extraEnv` = `{"GODOT4_BIN": "<checkout>/.tools/godot/godot.exe"}`.

The Windows CI job (`windows`: `run_tests.sh --quick` and the release zip) runs on every push; the whole GUT suite with
`GUT_SLOW=1` (`windows-full`) runs on `workflow_dispatch` and nightly from `main`. No agent machine runs Windows, so a task's
Windows half is proven on those runs. Assets are built once, on Linux, and handed to the Windows job as an artifact; building
them on Windows is for local use only.

### macOS

First `brew install bash coreutils flock git-lfs` and `git lfs install` (stock bash is 3.2; `scripts/lib_platform.sh` moves every script to Homebrew's bash
and GNU tools; `flock` is optional, and without it the Godot lock is skipped), plus rustup and a `.venv` with `numpy` and `pillow`. The asset
builder reads macOS's free memory itself; no `PROCGEN_*` is needed.

## Commands

Set up and test in this order: `scripts/setup_godot.sh` (installs the pinned Godot into `.tools/godot/`, checked by SHA-256),
`scripts/build_numpy_noblas.sh --install` (Linux; puts the pinned NumPy, built without BLAS in a container, into `.venv`; with
`pip install pillow` for the reference Babylon 5), `scripts/gen_assets.sh` (builds `assets/generated/`; refuses any other NumPy),
`scripts/run_tests.sh` (must exit 0). Run `git lfs install` once per machine before cloning or pulling: the Babylon 5 source model
(`assets/source/babylon5_classic/`) is under Git LFS, and in a checkout without it (`git lfs pull` fetches it) that asset is skipped.
The shared checkout's `.venv` already holds the NumPy without BLAS; a PyPI NumPy there makes every asset build refuse to run.

```
scripts/setup_godot.sh
scripts/build_numpy_noblas.sh --install # the asset tools' NumPy (no BLAS: the same bits on every CPU); needs docker or podman
scripts/gen_assets.sh
scripts/run_tests.sh                    # --standard, the default: the merge gate (Python, Rust, import, compile check, GUT with the slow files, smokes)
scripts/run_tests.sh --quick            # about 3.5 min, every area touched, for iteration; not a gate
scripts/run_tests.sh --balance          # only the balance tests (long fights; tests/balance_suite.txt)
scripts/run_tests.sh --full             # standard plus the balance tests
scripts/run_tests.sh --jobs N           # standard (or --full) with N GUT and N Python shards at once; logs in reports/jobs/ (default serial)
# pieces, if you need them individually:
python3 -m unittest discover -s tools/procgen/tests -t . -v
python3 -m tools.procgen list
.tools/godot/godot --headless --path . --import
.tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs -gexit
GUT_SLOW=1 .tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs -gexit  # with the slow files (run_tests.sh and CI set it)
.tools/godot/godot --path . --quit-after 180 --headless        # smoke-run the main scene
.tools/godot/godot --headless --path . -- --console-strict --console-exec="wait 30; state ship; quit"  # drive a live build
scripts/mission_check.sh [--fast] <id>|all                      # a mission's gate: lint (file:line), dry run, skip run, its test
scripts/bench_quick.sh                                          # quick performance check, ramps the ship count (< 10 min)
scripts/bench.sh <label>                                        # the full benchmark sweep (max N per layout; 30 min or more)
scripts/build_release.sh                                        # the release export and its smoke (Linux: build/release/; Windows: build/windows/ and its zip; macOS: build/macos/, the app
                                                                #   and its DMG, signed and notarized by scripts/sign_macos.sh; exit 3 not notarized, 4 signing key not allowed;
                                                                #   on a Mac the export opens the editor's window, to bake the shaders)
scripts/build_release.sh --no-gen --unsigned                    # macOS CI's build: the app ad-hoc signed in build/macos-unsigned/, no DMG, smoked
scripts/release_macos.sh vX.Y.Z [--reuse]                       # Apple Silicon only: the signed DMG and its SHA256SUMS line onto the tag's draft release
scripts/distrobox_setup.sh create|status|remove [arch|cachyos|mint|all]   # Linux only: the distrobox containers for other distributions
scripts/distro_smoke.sh [arch|cachyos|mint|all|host]            # Linux only: the Linux release in those boxes, Wayland and X11, glibc floor
scripts/build_windows_installer.sh [export dir] [out dir]       # the Windows installer from a finished export (Inno Setup; on Linux set ISCC to run it under Wine)
scripts/installer_smoke.sh <setup.exe>                          # install, smoke, install over, remove (Windows; under Wine with WINEPREFIX)
scripts/proton_smoke.sh [<CI run id>]                           # Linux only: CI's Windows zip under Proton
scripts/setup_xwin.sh --accept-license                          # Linux only, once: cargo-xwin and Microsoft's CRT/SDK into .tools/ for the Windows DLL
scripts/build_release.sh --windows [--no-gen] [--no-smoke]      # Linux only: the Windows zip built here (build/windows-local/), then proton_smoke.sh --local on it
scripts/proton_smoke.sh --local <zip> [--mute]                  # Linux only: a local Windows zip under Proton (--mute: Dummy audio in the windows)
scripts/ci_wait.sh <commit> [--timeout MINUTES]                 # wait for the commit's CI run: one result line, exit 0 only when it passed
scripts/render_watch.sh -- <cmd>                                # fail a GPU render that draws no first frame in 120 s
scripts/shot_probe.sh <out dir> [far|near|reference ...]        # every weapon's shot from the largest and the smallest flown ship; then tools.refview.shots
scripts/missile_view.gd                                         # films one guided round of the player's or a friend's ship; run it as its header says
scripts/check_links.py                                          # no doc link or named path dangles
scripts/check_sections.py                                       # every cited architecture § names a section
scripts/size_ratchet.py                                         # no file past its size limit; the mission reading budget
scripts/task_ids.py [T05 ...]                                   # task ids with titles; a bare id reads CLAUDE.md's current milestone, else exits 2
```

The console commands are listed in `info.md` (`tests/integration/test_console_command_list.gd` keeps it in sync).
