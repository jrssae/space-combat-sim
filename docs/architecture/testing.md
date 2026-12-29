# Architecture: Testing

## 12. Testing strategy

| Level | Tool | Runs where | Covers |
|---|---|---|---|
| Python unit | `unittest` | container, CI | UV atlas, maps, PNG and glb writers, determinism (hash of output), hardpoints schema (pods, nozzles, CoM), centroid ≈ 0, the manifest's `mesh` section, CLI registry |
| GDScript unit | GUT `tests/unit` | container, CI | `FlightModel` (pod forces at positions, r × F signs per §5.2 table, zero pitch/roll from pods, trim maths, brake symmetry, clamps, mass flow), `FlightAssist` (pod-yaw sign, deadzone, frame-rate-independent smoothing, cap at `rate_max`, converges, never exceeds limits or triggers), `InputAdapter` (radial deadzone, expo, roll ramp, edges, invert-Y, command split), `TriggerCalibration` (rest 0 and -1), `ChaseCameraMath` (frame-rate independence), `PulseCannonGate` (modes, rates, cycling), `TargetingSystem` (next, ahead, readout), `UniversePos` (64-bit precision at 1e11 m), console (tokenizer, typed args and errors, help, history, completion, provider whitelist, owner pruning), `SettingsSchema` (types, ranges, session vs save) |
| Headless integration | GUT `tests/integration`, `--headless` | container, CI | ship scene instantiates; damping guard; pod-differential yaw measured in Jolt matches the model; assist turns at the pod-yaw rate under one trigger, stops on release, and flies straight inside the deadzone; brake; projectile velocity/lifetime; the textured meshes import with their materials and maps; `World.rebase` keeps velocities and relative positions; scenario spawns buoys; targeting with live buoys; `SkyFollower`; camera toggle; console masks keyboard but not pad, and every subsystem's provider answers `state`; `main.tscn` runs 180 frames without script errors; a `--console-exec` run prints the expected `[console]` lines and exits with the requested code |
| Human acceptance | checklist in the milestone doc | Linux/Vulkan GPU + generic XInput pad | hull appearance, compositing, feel, performance, controller behaviour, trigger/deadzone calibration, targeting |

Rules: every pure class gets unit tests in the same PR; every scene gets at least an instantiate-and-run test;
anything that depends on a GPU is marked `(H)` in acceptance criteria and is never faked in CI.

CI (M3-T12) runs GUT in three jobs (two until M4, when shard 1 reached the 45-minute job limit; the limit is now 60): `GUT_SHARD=k/n` makes `scripts/run_tests.sh` run every n-th GUT script from the k-th, in path
order, and shard 1 also runs the Python tests and the console smoke runs; locally, unset, it runs everything. `scripts/gut_shards.py`
has weighted the split by measured time since M7-T43, eight shards since M9-T32, nine since M9.6-T14. Locally,
`run_tests.sh --jobs N` (M9-T32) runs N GUT shards (the same planner) and N Python shards (`scripts/python_shards.py`) at once
beside the smokes, each GUT process with a `user://` of its own; without it the run stays serial. Wall-clock budgets (AI
think time, resolver ticks, rebase cost) are asserted on the maintainer's machine and only recorded on CI (`CI=true`), through
`WallClockBudget` (`tests/fixtures/wall_clock_budget.gd`): a shared runner's clock says nothing about the game.
Tests never see the player's saved settings (M7-T47): under GUT (`gut_cmdln.gd` on the command line) or with `SCS_TEST_SETTINGS=1`
(which a GUT run passes on to the Godot processes it starts, and `scripts/run_tests.sh` exports for its smokes), `Settings`
neither reads nor writes `user://settings.cfg` or `user://gamecontrollerdb.txt`: it starts from the schema's defaults and `save`
keeps the values in memory. A test that saves and loads points `config_path` at a file of its own; a test that depends on a
setting sets it (the parity recordings were made with friendly fire off, so their tests pin it off).

Commands (also in `scripts/run_tests.sh`):

```
python3 -m unittest discover -s tools/procgen/tests -t . -v
.tools/godot/godot --headless --path . --import
.tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs -gexit -gjunit_xml_file=reports/gut.xml
.tools/godot/godot --headless --path . -- --console-strict --console-exec="wait 30; state ship; get render.renderer; quit"
```

The slow files (M4-T36, Q58: `test_dogfight`, `test_m3_sandbox`, `test_brain_tolerance`, `test_flight_parity_fight`,
`test_weapon_rows_battle`) skip themselves unless `GUT_SLOW=1` (`tests/fixtures/slow_tests.gd`). `scripts/run_tests.sh` sets it
unless told otherwise and CI sets it, so the full run includes them; a direct GUT run as above leaves them out (GUT logs "Script
skipped"), so put `GUT_SLOW=1` in front of it for a complete run.

**Four tiers (M6-T17).** `scripts/run_tests.sh` takes `--quick`, `--standard` (the default and the merge gate), `--balance` or
`--full`. *Quick* (about 3.5 minutes) builds the native library, compiles every script, runs the Rust kernel tests, the Python modules
of `tests/quick_python.txt` and the GUT files of `tests/quick_suite.txt` with `GUT_SLOW=0 GUT_BALANCE=0`, and two console smokes; it
is for iteration, not a gate (`tests/unit/test_quick_suite.gd` keeps slow, balance and GPU files out of the list). *Standard* is
everything the script ran before plus `cargo test --release --lib`, with the slow files and without the balance tests. *Balance*
runs only the files of `tests/balance_suite.txt` with `GUT_BALANCE=1` (`tests/fixtures/balance_tests.gd`: `test_dogfight`'s six-minute
fight, `test_m3_sandbox`'s three waves, `test_turret_balance`); *full* is standard with the balance tests on. CI runs the standard tier.
The balance fights themselves (D14) are data, `tests/balance/fights.json`: `scripts/balance_fights.sh [id ...]` flies them headless with real
fleets, a line of results a fight and seed, and judges them against their bars; no tier runs it. In a line, a ship's `lost` names whole
hull sections only; `engines_out_s` and `guns_out_s` say when it had no engine or no gun against warships left (-1: never).
The cost files (`tests/fixtures/bench_tests.gd`: `test_station_jolt_cost`, `test_mine_cost`) only hold a
tick's cost to a budget on this machine's wall clock, so no tier runs them: they skip unless `GUT_BENCH=1`, which
`scripts/bench_quick.sh` sets for its `COST_FILES` (`tests/unit/test_bench_tests.gd` keeps the two in step).
The full-run files (`tests/fixtures/full_tests.gd`, listed in `tests/unit/test_full_tests.gd`: long scenario files untouched for a
milestone that hold no parity, damping, kernel or thread guard) skip unless `GUT_FULL=1`: `--full` sets it, and so do CI's nightly
and manual runs (the Linux shards and `windows-full`); the merge gate leaves them out, and `scripts/gut_shards.py` weighs them as
skipped files there.

**Shared test steps (M5-T38).** `tests/fixtures/test_steps.gd` (`TestSteps`, extends `GutTest`) holds the helpers scene tests used to
copy: `_ticks(n)` (n physics frames), `_exec(line)` (one console line) and `_console(line)` (the same, asserting a single
statement). A test file that needs them extends `TestSteps`; a file with a different `_ticks` (seconds in, ticks out) keeps its own
under another name.

**Mission tests (M9.5-T06).** A mission's test file extends `MissionTestCase` (`tests/fixtures/mission_test_case.gd`, on
`TestSteps`): it puts the game's flow and career aside per test and gives `fly(id, seed)`, `api()`, `run(line)`,
`wait_for(what, reached)`, `goto(step)`, `skip_to_end()`, `journal_has(prefix)`, `assert_ended(success, reason)`, `debrief()` and
`dry_run(id)` (the script alone on a `MissionWorld`, every step skipped). `test_every_mission.gd` (quick tier) checks every mission
`MissionCatalog` lists both ways: the dry run ends in success with no error, and the skip run in the real Main reaches the debrief in
success with no pool run dry; a new mission is covered there without a line of its own. The mission templates
(`tests/fixtures/missions/templates/<id>/`, `MissionTestCase.TEMPLATE_DIR`) are checked there too, and their own
`test_<id>.gd` beside them runs in the standard tier. `test_civilian_escort.gd` and the tutorial's files (through
`TutorialSteps`) use it; other scene tests keep their own copies until next touched.

CI runs the Python tests in a job of their own (`PYTHON_TESTS=0` on the GUT shards) and both restore
`assets/generated` from a cache keyed on `hashFiles('tools/procgen/**')`. The smoke blocks of `run_tests.sh` go through
`main_run` (`scripts/lib_tests.sh`), and the lock files and their order are in `scripts/godot_lock.sh`.

**Tests for a change (M9.5-T19).** `scripts/tests_for.py <files>` prints the test files that cover the given source files, one per
line, sorted and deduplicated; `--staged` reads `git diff --cached --name-only`, `--base <rev>` the files changed since a revision.
`--gut` prints the GUT `-gtest=res://...` argument and `--python` the unittest module names. The mapping: a GDScript file maps to
the tests that name its `class_name`, load its `res://` path or are called `test_<stem>*.gd`; a Rust file under `native/src/` to the
tests that name its file or its `#[class(...)]` Godot classes in code (comments are ignored), the tests of the GDScript wrapper
named for those classes, for a `#[godot_api(secondary)]` module the tests named for its stem (`blast_rows.rs` -> `test_blast*.gd`),
plus `test_sim_core.gd` (the kernel guard) and every test that reads the parity recordings (`fixtures/parity`); a Python file under `tools/` or `scripts/` to the unittest modules
that import it (or are called `test_<stem>.py`); a test file to itself. A file no test names is followed up the users graph (GDScript
by class name and `res://` path, Python by absolute, relative and literal `importlib` imports, a Rust kernel by the native modules
that name it) one level at a time until tests turn up; those lines end in `(indirect)` in the default output. Any changed `.rs` file
ends the output with `run: cd native && cargo test --release --lib`, the only runner of the in-file and `tests.rs` tests (stderr
with `--gut` and `--python`, which keep stdout clean). A recognised file with no test warns on stderr and names the area or quick
run to try. A widely used class (`ScenarioLoader`) maps to many tests; that is the honest list, run what fits the change. Other
files print a note on stderr. Python 3.11 standard library only, so it runs under Git Bash and on macOS.

```
scripts/tests_for.py --staged --gut          # then: .tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd <the -gtest= line> -gexit
scripts/run_tests.sh --area <name>           # the GUT files under one heading of tests/quick_suite.txt
```

`run_tests.sh --area <name>` resolves the name first (an unknown or ambiguous one exits 2, before anything needs Godot), then builds the native library, imports and runs that area's files with `GUT_SLOW=0 GUT_BALANCE=0`. A name
is a heading in lowercase with dashes (`flight`, `targeting-and-hud`, `world-and-rebase`), and a unique prefix is enough; `python`
runs the quick Python list. `python` needs no Godot. `--list` prints the area's files and runs nothing (exit 0). Each run's logs carry its PID. An unknown or ambiguous name lists the areas. A new test goes under the fitting heading
of `tests/quick_suite.txt` (a new area is a new heading line directly above its first test). `tools.procgen.tests.test_tests_for`
checks both.

**Size ratchet and reading budget (M9.5-T16).** `scripts/size_ratchet.py` (test: `tools.procgen.tests.test_size_ratchet`, quick tier)
holds the Q5 hard limits: every tracked GDScript file except the vendored addons 600 lines, Rust under `native/src/` 1 000, Python
under `tools/` and `scripts/` 800, docs 10k tokens (bytes / 4; M9.5's milestone files 15k), `CLAUDE.md` 8 000 bytes. Files already over
are rows in `tests/size_ratchet.txt` (`<path> <size> <lines|tokens> # reason`; the unit is the file kind's). Rows only tighten: a
listed file may not grow past its row, a row above the file's size is lowered to it, an unlisted file may not cross its limit, and a
row whose file is gone or back under its limit is stale; duplicate rows and a wrong unit fail. Exempt by path: `info.md`,
`docs/architecture/decisions.md`, `docs/catalogue/` (generated), `docs/history/`, and the files (`mN-*.md` and its `mN/` task folder)
of a milestone whose own `**Status:**` line says accepted; every other milestone is measured. Raise a row only with a one-line
reason, when a planned M9.5 task must grow the file before its split; remove a row in the commit that brings the file under its limit.
The script reads tracked and staged files only (an untracked file is checked once staged, and in CI), like `check_sections.py`.
The same test sums the paths under "Write a mission" in `docs/README.md` (`-`, `*` or numbered items, every backticked path; a
directory counts its files) and fails above 30k tokens; a path that does not exist must say "planned" on its line, else it is a typo.
Each existing file's size listed in `docs/README.md` must be within max(25%, 0.5k) of the real one. `python3 scripts/size_ratchet.py
--baseline` prints today's over-limit files.

### §18.33 Tests and CI as built (T38, L14)

`TestSteps` (`tests/fixtures/test_steps.gd`, §12) holds the steps the scene tests share. `scripts/run_tests.sh` has four tiers:
`--quick` (iteration, not a gate), `--standard` (the gate and CI: the slow files, no balance tests), `--balance` and `--full`.
Each starts with the import, since the compile check and GUT know a new `class_name` only after it (T20). The smoke runs go
through `main_run` in `scripts/lib_tests.sh`; the lock files and their order are in `scripts/godot_lock.sh`. CI runs the Python tests in a job of
their own and the GUT files in three shards, with `assets/generated` cached on a hash of `tools/procgen`.
