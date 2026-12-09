# Architecture: Overview (the code as it is now)

This page maps the code as it stands on `m9.5` (December 2026). It replaces the M1 layout in `foundations.md` §3 and §4. Every
claim names a file; grep the file before you trust a line number. Counts are from `git ls-files` and `git grep`.

## Modules

### `src/` (GDScript, 576 files)

One folder per area; a class is one file with the same name in snake case.

| Folder | What lives there | Key classes |
|---|---|---|
| `src/autoload/` | The autoload scripts (below), and the settings schema | `Settings`, `SettingsSchema`, `SimClock`, `DebugConsole`, `Game` |
| `src/game/` | The flight scene and what builds it: scenario load, ship build, pools, waves, wings, the player swap | `Main`, `ScenarioLoader`, `ShipAssembly`, `Combatant`, `ShipPool`, `ShipCatalog`, `WingDirector`, `WaveDirector`, `GameFlow`, `ShipSwapHost`, `InteractionHost` |
| `src/world/` | The `World` frame, universe positions, the star system, the station, its traffic, docking and cargo | `WorldFrame`, `UniversePos`, `ShiftableRegistry`, `StarSystem`, `Station`, `StationTraffic`, `DockingDirector`, `CargoBayHost`, `AsteroidBelt` |
| `src/ship/` | One fighter body: flight model and assist, the native flight batch, thrusters, hardpoints | `Ship`, `ShipSpec`, `FlightModel`, `FlightAssist`, `FlightBatch`, `Hardpoints`, `ThrusterVisuals` |
| `src/ai/` | Pilots, brains, behaviours, perception, wings, the low-attention tier | `AiPilotDriver`, `AiPilot`, `PilotBrain`, `ContactScan`, `Wing`, `TierDirector`, `AiProfile` |
| `src/combat/` | Damage, hits, rams, blasts, explosions, debris, factions, mines (`combat/mines/`) | `HitResolver`, `RamResolver`, `DestructionDirector`, `Damageable`, `Factions`, `MineField`, `TurretMount` |
| `src/weapons/` | Guns, bolts and beams as nodes and pure gates | `PulseCannon`, `PulseCannonGate`, `Projectile`, `BoltMesh`, `WeaponSpec` |
| `src/capital/` | Capital ships: bodies, sections, guns, beams, brains, hangars, docking collars, wrecks | `CapitalShip`, `CapitalBody`, `CapitalFlight`, `CapitalBrains`, `CapitalBeams`, `CapitalHangar`, `ShipDocks`, `CapitalOrders` |
| `src/props/` | Jumpgates and vortices, nav buoys, maintenance bots, cargo pods and ferries | `JumpgateHost`, `Jumpgate`, `JumpVortex`, `NavBuoy`, `BotFleet`, `CargoPodScene`, `TransitConsole` |
| `src/mission/` | The mission framework: runner, script API, triggers, dialog, launches, control checks | `MissionRunner`, `MissionApi`, `MissionScript`, `MissionStage`, `Trigger*`, `LaunchDirector`, `DialogQueue` |
| `src/encounters/` | Free-flight encounters | `EncounterDirector`, `EncounterPlan` |
| `src/targeting/` | Target selection, the target menu, capital subsystems | `TargetingController`, `TargetingSystem`, `Targetable`, `TargetMenuDirector` |
| `src/hud/` | The combat HUD, radar, comms and radial menus, pause menu, letterbox | `Hud`, `HudLayout`, `HudPainter`, `RadarModel`, `CommsMenuDirector`, `PauseMenu`, `Letterbox` |
| `src/camera/` | The camera rig, cinematic shots and their sequencer, the station tour | `CameraRig`, `ChaseCameraMath`, `CinematicShot`, `ShotSequencer`, `TourDirector` |
| `src/input/` | Pad and keyboard to commands; control profiles | `InputAdapter`, `InputSource`, `GodotInputSource`, `FlightCommand`, `CombatCommand`, `UiCommand`, `PilotCommand`, `ControlProfile` |
| `src/rendering/` | Meshes from manifests, lights, LODs and far drawing, post effects, the per-frame passes | `MeshAssets`, `LightRig`, `LightPicker`, `LodSwitcher`, `FarProp`, `FramePasses`, `PostEffects`, `RenderStatus`, `ShaderWarmup` |
| `src/environment/` | Sky, stars, planets and sun in scaled space | `SpaceEnvironment`, `StarField`, `SkyFollower`, `ScaledSpace`, `PlanetLook` |
| `src/audio/` | Buses, engine voices, gun sounds | `AudioDirector`, `EngineVoices`, `GunSounds` |
| `src/frontend/` | Boot, the menus, the loading screen, the debrief | `Boot`, `FrontEnd`, `MenuFrame`, `LoadingScreen`, `SettingsScreen`, `ControlsScreen` |
| `src/console/` | The debug console's pure parts and its two canvas layers | `ConsoleRegistry`, `ConsoleUI`, `FpsCounter`, `ConsoleLogger` |
| `src/perf/` | The native core facade, the brain batch, the library loader, the stand-ins (`perf/standins/`), benchmarks | `SimCore`, `BrainBatch`, `NativeLib`, `NativeBrains`, `StandinDirector`, `BenchRunner`, `PerfProbe`, `LoadWatch` |
| `src/ui/` | Fonts and fixed-width readouts | `GameFonts`, `ReadoutText` |
| `src/debug/` | Session-only cheats | `DebugFlags` |

The largest files are `docking_director.gd` (1 734 lines), `station_traffic.gd` (1 583), `main.gd` (1 426) and `ship.gd` (1 321);
`tests/size_ratchet.txt` lists every file over its limit.

### `native/src/` (Rust, gdext)

The native core: 112 `.rs` files in one crate (`native/Cargo.toml`), loaded through `bin/scs_native.gdextension`. GDScript
reaches it only through `NativeLib.instantiate` (`src/perf/native_lib.gd`). The rows store is `native/src/sim_core.rs`; each
kernel has a `<name>.rs` with an optional `<name>/` folder of submodules. Read `docs/architecture/native-core.md` (the page
list) and `docs/architecture/native-core/overview.md` first, then the page for your kernel.

### `tools/`

`tools/procgen` builds every asset from code: `python3 -m tools.procgen list | build <id>... | build all` (`tools/procgen/__main__.py`).
The registry `ASSETS` in `tools/procgen/assets/__init__.py` maps 47 asset ids to `build(ctx) -> AssetOutputs`; each id writes
`assets/generated/<id>/` with a `manifest.json`. `core/` is shared machinery with no ship knowledge, `parts/` the parametric
parts and per-hull builders, `styles/` the design languages, `tests/` the unittest suite. Details: `tools/procgen/README.md`
and `docs/architecture/assets.md`. Beside it: `tools/refview` (STL compare for the 90% fidelity rule) and `tools/balance`
(fight tuning harnesses).

### `scripts/`

Bash and Python, run under Git Bash on Windows (`scripts/lib_platform.sh`).

- Setup: `setup_godot.sh`, `setup_export_templates.sh`, `setup_appimagetool.sh`, `vendor_addons.sh`.
- Build: `gen_assets.sh`, `build_native.sh`, `build_release.sh`, `build_appimage.sh`, `pack_linux_release.sh`, `sign_macos.sh`, `release_*.sh`.
- Tests and checks: `run_tests.sh` (helpers in `lib_tests.sh`), `gut_shards.py`, `python_shards.py`, `tests_for.py`,
  `check_sections.py`, `size_ratchet.py`, `check_scripts.gd`, `task_ids.py`.
- Locks and copies: `godot_lock.sh` (`lib_locks.sh`), `scratch_project.sh`.
- Benchmarks: `bench.sh`, `bench_quick.sh` (`bench_sweep.gd`).
- Look sheets and probes: each `<name>.sh` drives a `<name>.gd` and a `<name>_node.gd` (`hull_sheet`, `look_sheet`,
  `station_sheet`, `planet_sheet`, `flicker_probe`, ...).
- Smokes: `release_smoke.sh`, `distro_smoke.sh`, `proton_smoke.sh`, `fullscreen_check.sh`.
- Generated docs: `gen_ship_catalog.sh` writes `docs/catalogue/ships.md`.

### `tests/`

- `tests/unit/` (360 `.gd` files): pure classes. `tests/integration/` (295): headless scenes; 155 of them load `main.tscn`.
- `tests/fixtures/`: helper scenes and scripts (`recording_main.tscn`, `fake_input_source.gd`, `physics_ticker.gd`), test data
  (`scenarios/`, `missions/`, `ships/`), and the native parity recordings in `tests/fixtures/parity/`.
- Suite lists: `quick_suite.txt`, `quick_python.txt`, `balance_suite.txt`, `windows_quick_exclude.txt` (stays empty), and
  `size_ratchet.txt`.
- The generator's tests are in `tools/procgen/tests/` (124 files); the Rust tests are `#[cfg(test)]` modules in `native/src/`.

### `data/`

JSON read at run time, plus the mission scripts. See "Where data lives".

## Autoloads

In `project.godot` order (`[autoload]`); all are nodes under the root, so they outlive scene changes.

1. `Fonts` (`src/autoload/fonts.gd`): puts the game's two fonts into the project theme before any control exists.
2. `Settings` (`src/autoload/settings.gd`): typed settings from `SettingsSchema`; `set_value` applies, `save()` writes.
3. `SimClock` (`src/autoload/sim_clock.gd`): the only gameplay clock; `sim_time_s` and `ticks` advance in `_physics_process`.
4. `DebugConsole` (`src/autoload/debug_console.gd`): the console registry, `ConsoleUI` (layer 100), `FpsCounter` (layer 99),
   the logger, `DebugFlags`; runs while paused.
5. `ControlProfiles` (`src/autoload/control_profiles.gd`): saved control layouts; applies `settings.control_profile`.
6. `Game` (`src/autoload/game.gd`): front end to loading screen to `Main` and back (the pure `GameFlow` decides); console `menu`, `play`.
7. `LoadWatch` (`src/perf/load_watch.gd`): times the start-up and Play loads and their longest stall.
8. `Joypads` (`src/autoload/joypads.gd`): logs gamepads, toasts on hotplug, the front end's "no gamepad" notice.
9. `FramePassesNode` (`src/rendering/frame_passes.gd`): the frame's per-ship visual passes (plumes, flashes, far dots).

The project's main scene is `src/frontend/boot.tscn` (`project.godot`, `run/main_scene`). `Boot` hands the command line to `Game`,
which shows the front end or, for a scripted run, `Main`. `Game.finish_loading` (`src/autoload/game.gd`) instantiates
`src/game/main.tscn` and sets the request on it by name (`main.set(&"scenario_path", ...)`, seven properties).

## The flight scene (`src/game/main.tscn`)

```
Main (Node3D, main.gd)              process_mode ALWAYS (set in _ready), so Start can unpause
├── SpaceEnvironment                sky, stars, light rig; camera-relative, never rebased
├── World (world_frame.gd)          PAUSABLE; auto_rebase_distance_m 5000, auto_boost_speed_mps 2000
│   ├── CameraRig, Targets, Projectiles
│   ├── Ships (ship_pool.gd), Effects, Fx (fx_pool.gd), Debris (debris_pool.gd), Audio (audio_director.gd)
│   └── made at run time: SimCore, FlightBatch, TierDirector, Standins, CapitalFlight/Beams/Guns/Brains, ships, props
├── Combat (process_mode 1)         HitResolver, RamResolver, DestructionDirector, WingDirector, WaveDirector
├── RenderStatus
├── Hud (CanvasLayer 40)
└── DebugOverlay (CanvasLayer 50)
```

`Main._ready` (`src/game/main.gd`) runs named set-up phases (`_bind_scene_nodes` to `_finish_ready`) that fill the `GameServices`
(`src/game/game_services.gd`) Main made with itself: they load the scenario (`ScenarioLoader.load`), build the player and pools, then
add `PipelineWatch`, then its hosts and directors as its own children in this order: `StarSystemHost`, `JumpgateHost`, `InteractionHost`,
`CargoBayHost`, `FarPropHost`, `LaunchDirector`, `StationTraffic`, `AutopilotAbort`, `DockingDirector`, `ShipDocks`,
`StationCommands`, `CapitalOrders`, `TourDirector`, the `MissionRunner` (when the scenario has a mission), `FlightReference`,
`Letterbox`, `ShipSwapHost`, `PauseMenu`, the `EncounterDirector` (when the scenario has a pool file), `CommsMenuDirector`, `TargetMenuDirector`, `NavGoto`, `ShaderWarmup`.
`Main._setup_perf` adds the stand-ins and attaches the tier and capital nodes under `World`. Each child gets `main` or what it
needs in its `setup`.

The seams from `CLAUDE.md`:

- **World.** Every world object is a child of `World` (`WorldFrame`), placed from a `UniversePos` (`src/world/universe_pos.gd`,
  64-bit, with a `system_id`). `World` rebases the positions when the player is 5 km from the local origin and boosts the frame's
  velocity past 2 km/s; group `world_shiftable` and `ShiftableRegistry` say what moves (`src/world/world_frame.gd`, header).
  With a star system set, `World` free-falls with an anchor and samples gravity once a tick.
- **SimClock.** Gameplay time is `delta` or `SimClock.now()`; `Main._enter_tree` calls `SimClock.reset()` so each battle starts
  at 0.
- **Commands.** Ships take a `FlightCommand` and a `CombatCommand`; the player's come from `InputAdapter.sample` in
  `Main._physics_process`, an AI ship's from its pilot.

## The tick

Physics runs at Godot's default 60 Hz (`project.godot` sets no rate) with Jolt and interpolation. Godot calls
`_physics_process` by `process_physics_priority`, low first; equal priorities run in tree order, so autoloads come before `Main`,
and `Main` before `World`'s children. Jolt steps after the last node.

| Priority | Node | What it does | Set at |
|---|---|---|---|
| -2 000 000 | `BenchRunner` (bench runs only) | opens and closes a timing window | `src/perf/bench_runner.gd:115` |
| -100 | `World/FrameSample` | the tick's gravity sample | `src/world/world_frame.gd:94` |
| -100 | `VortexKeepOuts` | a new vortex is avoided this tick | `src/props/vortex_keep_outs.gd:52` |
| -50 | `Station` | the drum's spin, before the core's sync | `src/world/station.gd:54` |
| -45, -44 | `LaunchDirector`, `DockingDirector` | the launch and docking sequences | `src/mission/launch_director.gd:40`, `src/world/docking_director.gd:43` |
| -12 | `TierDirector` | far ships into and out of the native tier | `src/ai/tier_director.gd:35` |
| -11 | `SimCore` | `sync_in`: the engine into the core's rows | `src/perf/sim_core.gd:52` |
| -10 | `AiPilotDriver` (per AI ship) | hands its inputs to the batch | `src/ai/ai_pilot_driver.gd:215` |
| -9 | `SimCore/BrainBatch` | joins last tick's AI job, applies its commands, launches this tick's | `src/perf/brain_batch.gd:28` |
| -5 | `CapitalBrains`, `StandinDirector`, `FlightReference` | capital thinks; stand-ins; the player's reference frame | `src/capital/capital_brains.gd:20`, `src/perf/standins/standin_director.gd:26`, `src/world/flight_reference.gd:15` |
| -1 | `FlightBatch`, `CapitalFlight` | every AI ship's flight step in one native call | `src/ship/flight_batch.gd:28`, `src/capital/capital_flight.gd:18` |
| 0 | `SimClock`, `DebugConsole`, `Main`, `World`, ships | clock; console waits; player input to `combatant.apply_commands`; rebase and boost; each ship | `src/game/main.gd:611` (`Main._physics_process`) |
| 1 | `SimCore/SimCoreStep` | cannon gates and owned bolts | `src/perf/sim_core.gd:56` |
| 50 | `FreighterCargo` | a Saturn's cargo pods | `src/props/freighter_cargo.gd:19` |
| 100 | `TargetingController`, `SimCore/SimCoreTargeting` | target selection | `src/targeting/targeting_controller.gd:33` |
| 195 | `CapitalBeams` | beams, before the hits | `src/capital/capital_beams.gd:18` |
| 200 | `HitResolver` | the hit sweep | `src/combat/hit_resolver.gd:38` |
| 205 | `CapitalWrecks`, `PlanetImpact` | capital break-ups; a ship that hits a planet | `src/capital/capital_wrecks.gd:21`, `src/world/planet_impact.gd:10` |
| 210 | `RamResolver` | collisions | `src/combat/ram_resolver.gd:55` |
| 290 | `WingDirector` | wing orders, after the losses | `src/game/wing_director.gd:59` |
| 300 | `WaveDirector` | waves | `src/game/wave_director.gd:46` |
| 400 | `MissionRunner` | the mission's triggers and steps | `src/mission/mission_runner.gd:30` |
| 1 000 000 | `World/RebaseSettler` | interpolation reset after a rebase | `src/world/world_frame.gd:92` |
| 1 999 999 | `AsteroidBelt` | the rocks' step (`RockBodies.STEP_PRIORITY`) | `src/world/rock_bodies.gd:25`, `src/world/asteroid_belt.gd:26` |
| 2 000 000 | `SimCore/SimCoreOut` | `sync_out`: the rows back to the engine | `src/perf/sim_core.gd:53` |
| 2 000 001 | `World/FrameStep` | the free-falling anchor's step | `src/world/world_frame.gd:96` |

**Main thread and worker.** The AI runs one tick behind (Q53): at -9 of tick N `BrainBatch` launches the brains as a job over a
snapshot of the rows (`ScsBrains.launch_rows`, on the `scs-sim-step` thread when `sim_step` is `threaded`, inline when
`delayed`), and at -9 of tick N+1 joins it and writes the commands into the core; `FlightBatch` flies them at -1
(`src/perf/brain_batch.gd`, header; `docs/architecture/native-core/worker-thread.md`). Everything that writes to the engine in
the same tick stays on the main thread: the sync points, the flight step, the cannon and bolt step, the hit sweep, rams, the
weapon kernels, and the player's input in `Main`. The player's ship is never batched; it flies the GDScript path in
`Ship._physics_process` (`src/ship/ship.gd`, header).

**Frame order** (`process_priority`, for `_process`): `LoadWatch` -1000 (`src/perf/load_watch.gd:21`), `FramePasses` -10
(`src/rendering/frame_passes.gd:24`), default 0 (`Main._process`: mouse capture, overlay, bracket), then `ScaledSpace`,
`FarProp` and `SkyFollower` at 1000 (`src/environment/scaled_space.gd:30`, `src/rendering/far_prop.gd:118`,
`src/environment/sky_follower.gd:13`), `SpaceEnvironment` 1001 (`src/environment/space_environment.gd:49`), `PostEffects` 1002
(`src/rendering/post_effects.gd:40`).

## Native or GDScript

Per-tick work that scales with the number of ships, bolts or missiles is Rust in `native/`; game rules, scenarios, UI, glue
and per-event logic are typed GDScript. `CLAUDE.md` ("Rules of the road", the two-languages and threads rules) is the rule;
`docs/architecture/native-core/` says where each kernel sits.

## `Main`'s public members (T20's input)

Counted with `git grep -ohE '\b(main|_main|p_main)\.[a-z_]+' -- 'src/*.gd'` (the regex also catches `host.main.`), minus four
false hits (`main.tscn` in strings, a local `main` in `thruster_layout.gd`): **1 091 reach-ins, in 35 files, to 55 members of
`Main` and 4 `Node` methods.** The most: `jumpgate_host.gd` 126, `docking_director.gd` 124, `station_traffic.gd` 92,
`launch_director.gd` 78, `cargo_bay_host.gd` 66, `encounter_director.gd` 53, `bench_runner.gd` 45.

| Group | Total | Members (count) |
|---|---|---|
| Player | 361 | `ship` 205, `player_alive` 54, `combatant` 40, `player_type()` 22, `adapter` 11, `input_source` 8, `controls_locked()` 6, `player_died` (signal) 6, `cannon` 2, `autopilot_look_point()` 2, `player_respawned` (signal) 1, `build_player()` 1, `adopt_player()` 1, `start_with_hull_launch()` 1, `debug_throttle` 1 |
| World and scene nodes | 374 | `world` 203, `ships` 67, `camera_rig` 65, `space_environment` 12, `audio` 11, `hud` 5, `effects` 5, `targets` 2, `debris` 2, `buoys` 2 |
| Combat directors (`main.tscn`) | 80 | `wings` 65, `director` 11, `waves` 4 |
| Hosts and directors (`_ready`) | 227 | `traffic` 32, `launches` 31, `docking` 28, `gates` 26, `mission` 14, `far_props` 14, `ship_docks` 10, `bench` 10, `tours` 8, `pause_menu` 8, `flight_reference` 8, `encounter_director` 7, `capital_orders` 6, `station_commands` 5, `cargo_bay` 5, `letterbox` 5, `interactions` 4, `target_menu` 3, `comms` 2, `star_system` 1 |
| Run settings and pools | 37 | `scenario_seed` 21, `ensure_free()` 6, `ensure_pool()` 4, `raider_pool_size` 2, `ally_pool_size` 2, `mission_checkpoint` 1, `scenario_route()` 1 |
| `Node` API | 12 | `set` 7 (`game.gd`, by name), `add_child` 2, `get_node` 2, `get_node_or_null` 1 |

Top ten: `ship` 205, `world` 203, `ships` 67, `wings` 65, `camera_rig` 65, `player_alive` 54, `combatant` 40, `traffic` 32,
`launches` 31, `docking` 28.

How they reach `Main`: 23 classes hold a `var main: Main` field, most set in `Main._ready` (`gates.main = self`); `mission_stage.gd`
keeps `_main`; `MissionRunner.create`, `EncounterDirector.create` and `GateWingJump.begin` take `p_main`; three reach it through
another object (`transit_console.gd` via `host.main`, `cargo_pod_scene.gd` via `station.main`, `liner_traffic.gd` via
`traffic.main`); `look_scene.gd` casts `get_parent() as Main`; `game.gd` sets seven properties by name.

What T20 must keep in mind, from the code:

- The player is reassigned at run time: `GameServices.adopt_player` (`Main.adopt_player` forwards to it) sets `combatant`, `ship`,
  `thrusters`, `cannon`; `ShipSwapHost` points the rest of the scene at the new ship. Some nodes keep their own copy, for example
  `StandinDirector.player` (set in `Main._setup_perf`).
- Statics hold "the current one": `SimCore._current`, `BrainBatch._current`, `TierDirector._current`,
  `DestructionDirector._current`, `RamResolver._current`, `ShiftableRegistry._current`, `FramePasses._instance`.
- `Game` sets `scenario_path`, `scenario_seed`, `encounters`, `player_ship`, `start_by_hull`, `mission_checkpoint` and
  `warm_up` by string, so a rename breaks it silently.
- `LaunchDirector` and `DockingDirector` are `Main`'s children but run before it (-45, -44).

## Where data lives

- **`data/`** (committed, read with `res://`): `scenarios/*.json` (one per scenario id; `GameFlow.scenario_path`),
  `missions/<id>.gd` (mission scripts extending `MissionScript`) and `missions/tutorial_rules.json`, `ships/catalogue.json`
  (`ShipCatalog`), `factions.json` (`Factions`), `star_systems.json` (`StarSystem`, `StarCatalog`), and folders for `capitals/`,
  `station/`, `encounters/`, `dialog/`, `launch/`, `jump/`, `wings/`, `camera/`, `tour/`, `hud/`, `checks/`, `controls/`.
- **`assets/generated/`** (gitignored, built by `scripts/gen_assets.sh`): one folder per asset id; the game finds a ship's
  through `ShipSpec.ASSET_ROOT` (`src/ship/ship_spec.gd`) and reads its `manifest.json` and `hardpoints.json`.
- **`assets/`, committed**: `ships/*.tres` (`ShipSpec`), `ai/*.tres` (`AiProfile`), `weapons/*.tres`, `materials/`, `shaders/`,
  `fx/`, `environment/`, `fonts/`. Small hand-made resources only; no meshes or textures.
- **`user://`**: `settings.cfg` and `gamecontrollerdb.txt` (`src/autoload/settings.gd:10`), `controls/`
  (`src/input/control_profile_store.gd:10`), `career.json` (the save, `src/game/career_store.gd:7`), `console_history.txt`
  (`src/console/console_history.gd:8`), `autoexec.cfg` (`src/autoload/debug_console.gd:32`), `screenshots/` (the console's
  `screenshot` with no path, `src/autoload/debug_console.gd:661`), `reports/` (benchmarks, `src/perf/bench_paths.gd:7`).
