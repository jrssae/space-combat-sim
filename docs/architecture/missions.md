# Architecture: Missions and tutorial

## 18. Mission framework and front end (M5)

What M5 adds to §1-§17 (tasks in `docs/milestones/m5-mission-framework-and-front-end.md`). M4's §17 joined `m5` in two merges
of `main` (2026-11-07, M4 through T22; 2026-11-08, the rest, after M4 was accepted); its language split and threading rules
(§17.13, `CLAUDE.md`) bind M5's per-tick work too. Every earlier rule still holds; task ids below are M5 tasks. Decision
numbers start at D50 (D46-D49 are M4's).

The subsections were written task by task, so here is where each part of M5 is described and what a later task replaced:

| Part | Read | Replaced or changed by |
|---|---|---|
| Boot, `Game`, loading | D50, §18.3 | - |
| Menu kit, front end, pause menu | D57, §18.6 | the root lists and the settings entry points: §18.28 (T45); the view behind the pause menu: §18.27 (T42) |
| Settings and controls menus, audio buses | §18.31 | their grouping: §18.28 |
| Missions, triggers, objectives | D51, D52, §18.5 | - |
| Dialog and the comms panel | D53 | - |
| Comms menu | §18.22 | D54's D-pad picking, plate and timer are gone |
| Cinematics and locked controls | D55, §18.8 | - |
| Debrief | D56, §18.7 | - |
| The demo mission | §18.15 (Civilian escort) | §18.9 (Buoy defense) is removed from the game |
| Civilian ships, turrets, colours, surfaces | §18.10, §18.11, §18.14, §18.30 | the turret's first strength in §18.10: §18.11 |
| Encounters | §18.12 | - |
| Asteroids, belts, rock rams | §18.13, §18.16 | - |
| Target menu, preview, focus pull | §18.19, §18.20, §18.21 | - |
| Sound pass | §18.32, §18.26 | - |
| Performance block (L1 to L13) | §18.17, §18.18, §18.23, §18.24, §18.25, §18.29 | - |
| Tests and CI (L14) | §12 ("Shared test steps"), §18.33 | - |

### §18.1 Decisions

| # | Decision | Rationale (short) |
|---|---|---|
| D50 | Boot and the `Game` flow (T01). The main scene is `src/frontend/boot.tscn`; `Boot` hands the command line to the `Game` autoload once, and the pure `GameFlow.boot_route` decides: a windowed launch shows the front end; `--headless` (the display server or the engine argument), `--console-exec` or `--console-file` with a script, `--scenario=<id>` (after `--`, or before it) and `settings.skip_front_end` go straight to Main, which reads `Settings.scenario` as before (`--scenario=<id>` sets it for the session, like the `scenario` command). `GameFlow` (`RefCounted`) holds the states `FRONT_END`, `LOADING`, `IN_SPACE`, `DEBRIEF`, the request `{kind: free_flight \| mission \| sandbox, scenario_id, encounters, seed}` and the last result; a run starts at `FRONT_END`, and a refused move changes nothing and says why. `Game` only swaps scenes: the loading screen loads `main.tscn` with `ResourceLoader.load_threaded_request` (its scripts compiled first on the main thread, §18.3), `Game` builds Main with the request's `scenario_path` and `scenario_seed`, and `Main._ready` fills the pools behind the loading screen (D22 unchanged). Leaving a scene unpauses the tree and frees the mouse. The console's `scenario <id>` still reloads Main in place | Every tool, benchmark, smoke run and test starts as it did, and the menus get a flow that the debrief, retry and missions plug into without touching Main |
| D51 | Missions are scenarios with a script of named steps (T05). `ScenarioLoader` passes a scenario's `mission` block through (`title`, `briefing`, `script`, `dialog`, `objectives[]`; strings type-checked only, objectives by `ObjectiveBook.declare`) and `cinematics` beside it; `Main` creates a `MissionRunner` (under Main, physics priority 400, pausable) when the block is there. The script extends `MissionScript` (`steps()`, `step_<name>(m)`); `MissionSequencer` awaits each step as a coroutine, and every wait in `MissionApi` resumes on the sequencer's `wake`, emitted once per tick after the world moved, so mission time is sim time. `mission skip` marks the step skipped and emits `wake` at once: waits return, an awaited trigger is first made true (`Trigger.make_true`), the objectives are evaluated right after, and the step runs to its end and the next starts inside the command (an emission calls only the waits it began with); `mission goto <step>` skips every step before the named one. World changes go through `MissionStage`: pools, `AiContext.objective_name` for `send`, the jump points. `cinematic` and `lock_controls` are D55's (T08); `say` is D53's (T06). Success: every primary done, or `m.end(true)`; failure: a primary failed, `m.end(false)`, or the player destroyed. The result goes to `Game.end_mission` (`last_result`, `DEBRIEF`); Main stays in space with `MISSION COMPLETE` or `MISSION FAILED - <REASON>` on the status line until T09's debrief. In a mission the player does not respawn (the runner cancels it, Back is ignored); a spawn past its pool is a `push_error`, never a new ship. Jump arrivals (Q12): **as built, M6-T19 replaced M5's `JumpArrivalPool` and `JumpArrival` flash with `JumpPointPool` (§19.10)**: it holds 4 stand-alone `JumpVortex` points (the gate's vortex, sized for the ship, the `jump_in` sound and a light), a spawn with `arrival: "jump"` opens one (a group within 600 m in the same second shares it) and comes out of it on its own velocity; `arrival: "gate"` comes through the jumpgate | Scripts read like the mission; skipping by forcing leaves the world where the step would have (a skipped wave is gone, not alive and ignored), which M8's tutorial checks need; one script surface keeps missions out of Main |
| D52 | Triggers and objectives (T05). Seven kinds (`proximity`, `area`, `timer`, `destroyed`, `dialog_finished`, `input_performed`, `arrived`), each a `RefCounted` with its `test` and `force` side by side, over a `MissionWorld` snapshot: actors by name (case-free; `player` is the player) with `UniversePos`, alive and route end, sim time, finished lines, and this tick's `PlayerActions` from the `PilotCommand` Main sampled (`InputAdapter.last`; held controls past half way and edges). Forced, `destroyed` releases its ships to the pool (no explosion, no credit), `proximity`, `area` and `arrived` place the actor (`reset_to`, velocity kept; beside a goal actor at half the radius), the rest latch. `TriggerSpec.from_dict` builds them from JSON and has builders for scripts. `ObjectiveBook` (pure): hidden, active, done, failed (final); success and fail triggers evaluated while active, fail first; `snapshot()` is `{id, text, primary, state}`. Cost: every lookup is one unit of `MissionWorld.work`, and the stage refreshes only the names the live triggers read, from a name map `ShipPool.acquired` keeps current, so a tick costs a check and at most two lookups per trigger plus one refresh per name, whatever the number of ships | Pure predicates are unit-tested without a scene; a counted bound is stable on any machine where a millisecond budget is not |
| D53 | Dialog, subtitles and the comms panel (T06). Lines are data: `data/dialog/<file>.json` `{lines: [{id, speaker, text, voice, hold_s?}]}` and `data/dialog/speakers.json` `{id, name, callsign, faction}`; `DialogBook` loads and validates them (a bad file stops the mission from starting), a line's hold is `hold_s` or about 2.5 words a second, at least 2 s. `DialogQueue` (pure, sim-time deltas) plays one line at a time with a 0.4 s gap, and a `say` with `interrupt` cuts the line showing. `MissionApi.say` queues the line and resolves when it has finished showing; skipped, it is logged and recorded finished. `CommsPanel` (a `CanvasLayer`, layer 41, above the HUD and below the pause menu) draws the callsign in the faction's colour over the subtitle at the bottom of the window in both views, and plays the `sfx_ui` `radio_open` / `radio_close` squelches (a cut line makes no close); the cockpit's right screen keeps the wing roster. A test checks every line id a mission script uses exists in its dialog file and every speaker exists | Lines as data keep M15's voices from touching any script; the panel sits on its own layer so a cinematic that hides the HUD keeps its subtitles |
| D54 | The comms menu on D-pad Right (T07; the D-pad picking, the plate view and the timer are superseded by §18.22, T46). New action `comms_menu`: D-pad Right and Ctrl (the left hand's last free key; keys 1-4 stay the wing orders, 5 the lights). `CommsMenu` (pure, `src/hud/comms_menu.gd`) holds pages of up to four `{label, payload}` entries, one per D-pad direction (up, right, down, left), a 4 s close timer on sim time, and `push_page` / `pop_page` so a later mission can push a page of replies (M5 builds none). Page one is the wing orders, payload an `AiContext.Order`, in the order of keys 1-4. `Main` owns the model and a `CommsMenuView` (`CanvasLayer` 42, a plate at the left edge, vertically centred: free of the roster and acknowledgements top-left and top-right, the gauges at the bottom and the subtitles at bottom centre), opens it on `UiCommand.comms_open`, and calls `WingDirector.give_order` for a pick, the call keys 1-4 make. A pick closes the menu. `Main` tells `InputAdapter.comms_open`; while set, the adapter turns the D-pad's four actions into `UiCommand.comms_pick` 0-3 and either B button into `comms_close`, and reports no assist, next-weapon, lights or target-cycle edge (a B press held through the close taps nothing when released). The timer is stepped with the physics tick, so it stops behind the pause menu; the pause edge and the player's death close the menu. A profile saved before M5 gets `comms_menu` from `default` when it loads (D36's fill); `m1_classic` keeps its D-pad rolls and has Ctrl alone (`ControlProfile.KEYBOARD_ONLY`) | The pad gets the wing orders without a new button, and one adapter rule keeps every D-pad action quiet while the menu is up |
| D55 | The `CINEMATIC` camera and locked controls (T08). A shot is data in the scenario's `cinematics: {<shot_id>: {keys: [{t, position, look_at, fov?}]}}`; a point is `{actor, offset?}` (metres in that actor's frame, -z its nose) or `{origin: [x, y, z]}` (a universe offset from the scenario origin, 64-bit); `fov` defaults to 70°. `CinematicShot` (pure) reads and checks a shot and gives the pose at a time from the actors' poses handed in each frame: Catmull-Rom on positions with the key times (Godot's `cubic_interpolate_in_time`, mirrored at the ends), the look-at point and the field of view eased key to key (smoothstep), up the world's +y. It keeps nothing between calls, and `CameraRig`'s `CinematicCamera` is `top_level` in `world_shiftable` with interpolation off, so a rebase mid-shot moves nothing on screen. The rig's `play_shot` switches to `CINEMATIC` (only a shot does; `camera_default` keeps chase and cockpit), clocks the shot on physics ticks and goes back to the mode it left when the shot ends or `stop_shot` cuts it; a mode asked for during a shot is the one it goes back to. Main hides the HUD (`Hud.cinematic`) and slides in the `Letterbox` (layer 39, under the comms panel) while the camera is cinematic. `ControlLock` (pure) zeroes the player's `FlightCommand` and `CombatCommand` during a shot or while `MissionApi.controls_locked` is set (the ship drifts on; assist stays as set), holds the wing orders (keys 1-4, the comms menu's opening and picks; Main closes the menu), and during a shot reads Start or a fresh A press as a skip; the A that skipped does not fire until released. `m.cinematic` plays the shot through `MissionStage` and resolves at its end, on a player skip or a `mission skip` (which cuts it), or when the mission ends; a bad shot stops the mission from starting | Shots as data relative to actors read like direction and survive ships moving; a stateless pose is rebase-proof without bookkeeping; zeroing commands, not physics, keeps the world honest during a shot |
| D56 | The debrief (T09). When a mission ends, `MissionRunner` asks `DebriefRecorder` for the result with the player's counters (`MissionApi.result` plus `kills` and `assists` from `WaveDirector.credit`, the `KillCredit` of §15.10, and `shots_fired`, `shots_hit` and `wing_losses` from the pure `MissionTally`) and gives it to `Game.end_mission`, which moves the flow to `DEBRIEF` only for a run the flow started as a `mission` (anything else keeps the result and shows nothing). After a short beat the runner calls `Game.show_debrief`, which `GameFlow.debrief_problem` guards (state `DEBRIEF`, a mission request, a result: a debrief with no mission never opens) and which replaces Main with `src/frontend/debrief_screen.tscn`: the sky and a `MenuFrame` (D57) whose `DebriefPage` offers **Retry** (`Game.retry`: the same scenario, encounters and seed through the loading screen) and **Front end** (`Game.show_front_end`), with the whole debrief on the right. `DebriefModel` (pure) turns the result into that panel and into the console's `debrief` provider | The result carries everything, so the debrief needs nothing from the Main it replaces; the menu kit and the one flow serve retry and the way out without a new path |
| D57 | The front end, the pause menu and the three-panel frame (T02). `MenuFrame` (`menu_frame.tscn`) is the one layout of Q15: the options top left (a scroll container), the controller diagram with what each button does bottom left, the objectives right. It holds a stack of `MenuScreen` pages (the D-pad and left stick walk Godot's `ui_*` focus, A accepts, B goes back; arrow keys, Enter, Esc and the mouse work too) and reads three providers: `bindings_source` (a `ControlProfile`; unset, the InputMap as it is now, so a rebind shows at once), `objectives_source` (`Array[Dictionary]`, the `ObjectiveBook.snapshot()` shape) and `request_source` (`Game`'s request). `PadLegend` (pure) maps each pad descriptor of the profile to a part of the pad and the menu's word for the action; `PadDiagram` draws the pad in code, no image. The right panel shows the page's own content (a mission's briefing), else the objectives, else the run (`Free flight`, `Encounters: on|off`), else nothing (`ObjectivesModel`, pure). The front end is the sky (the camera sways about the nebula view) behind a frame whose root page is Missions, Free flight, Sandbox, Settings, Controls and Quit; the pause menu (`src/hud/pause_menu.tscn`, a `CanvasLayer` that always processes, created by `Main`) opens on the `pause` edge, pauses the tree and offers Resume, Restart, Settings, Controls and Quit to menu. Missions are the scenarios with a `mission` block (`MissionCatalog`, through `ScenarioLoader`); Settings and Controls were placeholders from `MenuScreens` until T03 and T04 returned their pages from there (§18.31). **Changed by T45 (§18.28):** the front end's root is New game, Load game, Free flight, Settings, Quit with no pad diagram or right panel, the pause menu is Resume, Restart, Settings, Quit to menu, and Controls is a group inside Settings | One layout for the pause menu, settings and controls screens, and providers so the mission core and the controls screen plug in without touching the frame |

### §18.2 Layout additions

```
src/game/game_flow.gd                    RefCounted, pure: states, moves, the request, the boot rule (T01)
src/autoload/game.gd                     autoload `Game` after ControlProfiles: scene changes, `menu`, `play`, provider `game` (T01)
src/frontend/boot.tscn|.gd               the project's main scene: hands the command line to Game (T01)
src/frontend/loading_screen.tscn|.gd     shown while main.tscn loads on a thread (T01)
src/frontend/front_end.tscn|.gd          the sky with a slow drift and the main menu in a MenuFrame (T01 placeholder, T02)
src/frontend/menu_frame.tscn|.gd, menu_screen.gd, theme.tres   the three-panel frame, the base page, the one Theme (T02)
src/ui/game_theme.tres, game_fonts.gd     the project theme and `GameFonts` (M8-T21, D87): Babylon5Credits for every control and the
                                 HUD, Babylon5 for the `Title`, `Headline` and `Heading` label variations; `GameFonts.draw_line`
                                 gives each digit a slot as wide as "0" (the fonts' digits differ in width)
src/autoload/fonts.gd             autoload `Fonts`, the first: `GameFonts.install` puts the fonts into the project theme at start
                                 (the theme's file names none: the engine loads it before a fresh checkout's first import)
src/ui/readout_text.gd, readout_columns.gd   the debug overlay's and the FPS counter's text: digit slots, and columns placed
                                 by cell instead of padding spaces (M8-T21)
src/frontend/choice_list_screen.gd, free_flight_select.gd, placeholder_screen.gd, menu_screens.gd   the pages (T02)
src/frontend/new_game_select.gd, settings_groups_screen.gd   missions then sandbox scenes; the five settings groups (T45; they
                                 replaced T02's mission_select.gd and sandbox_select.gd)
src/frontend/settings_screen.tscn|.gd, settings_menu_model.gd   a settings page built from the schema; its pure model (T03)
src/frontend/controls_screen.tscn|.gd, controls_model.gd, binding_capture.gd   profiles and rebinding; the pure model and capture (T04)
src/audio/audio_buses.gd, default_bus_layout.tres   Master, SFX, UI, Comms and their volumes (T03)
tests/unit/test_settings_schema.gd, test_settings_menu_model.gd, test_settings_groups.gd, test_controls_model.gd,
  tests/integration/test_settings_screen.gd, test_controls_screen.gd   (T03, T04, T45)
src/frontend/pad_legend.gd, pad_diagram.gd, objectives_model.gd, objectives_panel.gd, mission_catalog.gd   legend, diagram, right panel, mission list (T02)
src/hud/pause_menu.tscn|.gd              the pause menu, created by Main (T02)
tools/procgen/assets/sfx_ui.py           `ui_move`, `ui_accept`, `ui_back` (T02)
tests/unit/test_pad_legend.gd, test_pad_diagram.gd, test_objectives_model.gd, test_mission_catalog.gd, tests/integration/test_front_end.gd, test_pause_menu.gd, test_menu_frame.gd, test_loading_screen.gd   (T02)
tests/unit/test_game_flow.gd, tests/integration/test_boot_routing.gd   (T01)
src/mission/mission_script.gd, mission_sequencer.gd, mission_api.gd   the script's base, step and skip sequencing, the script surface (T05)
src/mission/mission_runner.gd, mission_stage.gd, mission_console.gd   the node under Main, its game side, provider and command `mission` (T05)
src/mission/mission_world.gd, trigger.gd, trigger_*.gd, trigger_spec.gd, player_actions.gd, objective_book.gd   pure (T05)
src/mission/jump_arrival.gd, jump_arrival_pool.gd   the jump point opening (Q12) and its fixed pool (T05)
tools/procgen/assets/sfx_world.py        `jump_in` (T05)
src/mission/debrief_model.gd, mission_tally.gd   the debrief's content and the player's shot, hit and wing-loss counters, pure (T09)
src/mission/debrief_recorder.gd   feeds the tally from the game's signals and adds the counters to a mission's result (T09)
src/frontend/debrief_screen.tscn|.gd, debrief_page.gd   the debrief shown by `Game.show_debrief` (T09)
tests/unit/test_debrief_model.gd, test_mission_tally.gd, tests/integration/test_debrief.gd, tests/fixtures/recording_main.tscn|.gd   (T09)
tests/fixtures/missions/test_mission.json|.gd   the test mission (T05)
src/camera/cinematic_shot.gd   a camera shot from the scenario's `cinematics`, pure (T08)
src/input/control_lock.gd   zeroes the player's commands during a shot or a lock, reads the skip, pure (T08)
src/hud/letterbox.gd   the cinematic's black bars (T08)
tests/unit/test_cinematic_shot.gd, test_control_lock.gd, test_mission_cinematic.gd, tests/integration/test_cinematic_camera.gd, tests/fixtures/missions/test_cinematic.json|.gd   (T08)
tests/unit/test_triggers.gd, test_objective_book.gd, test_mission_sequencer.gd, tests/integration/test_mission_runner.gd, test_mission_skip.gd   (T05)
src/mission/dialog_book.gd, dialog_queue.gd, src/hud/comms_panel.gd, comms_layout.gd, data/dialog/speakers.json   lines as
                                 data, the one-line queue (pure), the subtitle panel (T06)
tests/unit/test_dialog_book.gd, test_dialog_queue.gd, test_dialog_ids.gd, test_comms_layout.gd, tests/integration/test_comms_panel.gd   (T06)
data/scenarios/civilian_escort.json, data/missions/civilian_escort.gd, data/dialog/civilian_escort.json   the Civilian escort
                                 mission (T30; it replaced T10's Buoy defense, whose files and the buoy ring are gone)
tests/integration/test_civilian_escort.gd   (T30)
tools/procgen/assets/asteroids.py, tools/procgen/tests/test_asteroids.py   the rock shapes and their spheres (T29)
src/world/belt_layout.gd   a belt's rocks in its box, pure (T29)
src/world/asteroid_belt.gd   a multimesh per shape, static spheres in StaticRows (T29)
tests/unit/test_belt_layout.gd, tests/integration/test_asteroid_belt.gd, data/scenarios/belt_showcase.json   (T29)
src/hud/feature_edges.gd, feature_edge_job.gd, wire_framing.gd, target_preview_layout.gd, src/targeting/target_preview_model.gd   pure (T43)
src/hud/wire_preview.gd, target_preview.gd, assets/shaders/wire_solid|wire_lines|wire_outline.gdshader   the preview's viewport and panel (T43)
tests/unit/test_feature_edges.gd, test_wire_framing.gd, test_target_preview_model.gd, tests/integration/test_target_preview.gd   (T43)
src/hud/radial_menu.gd, radial_layout.gd, radial_menu_view.gd   the radial framework (T25)
src/targeting/target_menu.gd, target_categories.gd, target_menu_director.gd, src/hud/hud_waypoint.gd   the target menu (T25)
tests/unit/test_radial_menu.gd, test_target_menu.gd, test_target_categories.gd, tests/integration/test_target_menu.gd   (T25)
src/hud/focus_pull.gd, focus_pull_view.gd, assets/shaders/focus_pull.gdshader, tests/unit/test_focus_pull.gd   (T44)
src/hud/comms_menu.gd, comms_menu_director.gd, tests/unit/test_comms_menu.gd, tests/integration/test_comms_menu_input.gd   (T07, T46)
src/camera/pause_orbit_path.gd, tests/unit/test_pause_orbit_path.gd   the pause backdrop's path, pure (T42)
src/audio/engine_voices.gd, tests/unit/test_engine_voices.gd, test_voice_query.gd, tests/integration/test_engine_audio.gd   (T19, T28)
tests/fixtures/test_steps.gd   the scene tests' shared steps (T38, §12)
```

The turrets', civilians', encounters' and native files are listed in their own subsections (§18.10 to §18.12, §18.23 to
§18.26, §18.29, §18.30).

### §18.3 Boot, scene changes and the console's startup scripts

- `Boot._ready` runs while the root is still readying its children, so `Game` changes the scene with a deferred call. On the
  straight route that call adds Main in the first message flush, before the first process frame ends; `DebugConsole` waits a
  process frame and then a physics frame (§6.4), so its startup scripts still run after `Main._ready` and after the calls
  Main deferred from it. A script's first statement finds Main's providers without a `wait` (smoke run in
  `scripts/run_tests.sh`).
- `Game` replaces the current scene itself (remove, `queue_free`, add, `current_scene`), rather than through
  `change_scene_to_*`, which adds the new scene only at the end of the frame, after the console has started waiting. Tests
  point `Game.scene_parent` at a node of their own and `Game.main_scene_path` at a light stand-in.
- Loading: `Game.play(request)` checks the request and that `data/scenarios/<id>.json` exists, moves to `LOADING` and shows
  the loading screen. After two drawn frames the screen compiles `main.tscn`'s own scripts on the main thread (holding
  them), then requests the scene on a worker thread, polls it, and hands the `PackedScene` to `Game.finish_loading`, which
  builds Main and moves to `IN_SPACE`. A failed load goes back to the front end with an error. Why the scripts first: in
  Godot 4.7.2, when Main's scripts compile on the worker thread, the preloads they resolve there leave 8 to 10 engine
  objects behind ("ObjectDB instances leaked at exit"); compiled on the main thread first, nothing leaks. The smoke run
  that starts at the front end rejects the warning.
- Shader warm-up (M9-T22): after Main's build, while the loading screen is still the frame on screen, `ShaderWarmup` draws every
  distinct mesh and material set in the viewport (`WarmupGather`) and the HUD's 2D shape kinds (`WarmupCanvas`). It draws them with
  `RenderingServer.force_draw` under the scenario's light rig until the frames compile nothing, so play's first frames compile no
  pipelines. A node that builds what it draws lazily gets a `prepare_warmup()` method. The setting `shader_warmup` turns it off
  for measuring, and the `pipelines` command measures it.
- The `scenario` command reloads Main without telling `Game`, so `game.request` keeps naming the scenario that was started
  (from the menu, `play` or boot).
- `play` does not change `Settings.scenario`: the `scenario` command with no argument still names the scenario the setting holds, not the one `play` started.
- `scenario x; menu` on one console line races the engine's deferred reload of Main: put a `wait` between them.
- `user://autoexec.cfg` runs at the first scene the console sees: the front end on a normal launch, Main on a scripted run.

### §18.4 Console and settings (additions to §6.4)

| Provider | Owner (task) | Keys |
|---|---|---|
| `game` | Game (T01) | `state` (`front_end`, `loading`, `in_space`, `debrief`), `request` (`<scenario> (<kind>), encounters on\|off, seed <n>`, or `none`), `last_result` (`success`, `failure: <reason>`, or `none`) |
| `mission` | MissionRunner (T05), only while a mission runs | `id`, `title`, `state` (`running`, `success`, `failure`, `error`), `result`, `step` (`<name> (n/N)`), `steps`, `time_s`, `objectives`, `live_triggers`, `tick_work`, `skipping`, `waypoint`, `controls_locked`, `jump_points`, `opening_skip`, `hull_bars` (M7-T54) |
| `debrief` | Game (T09) | `result` (`success`, `failure`), `reason`, `time` (`m:ss`), `kills`, `assists`, `wing_losses`, `shots_fired`, `shots_hit`, `accuracy` (`45%` or `no shots fired`), `objectives` (`id state, ...`); every key `none` until a mission ends |
| `camera` | CameraRig (M1; T08 adds) | `mode` now also reads `cinematic` while a shot plays (setting it then picks the view after the shot), `shot` (the shot's id or `none`), `shot_time_s` |
| `encounters` | EncounterDirector (T17), free flight only | `on`, `pools_built`, `seed`, `interval_s`, `max_ships`, `alive`, `raiders`, `patrol`, `traffic`, `next_index`, `next_in_s`, `waiting`, `started`, `released`, `last_event`, `check_work`, `build_ms` |
| `pause_menu` | PauseMenu (T02) | `open`, `page` (the title of the page on top: `PAUSED`, `Settings`, a group's name, `Controls`), `depth` (pages open, 1 is the pause list) |
| `dialog` | CommsPanel (T06), only while a mission runs | whether a line shows, its id, callsign and text, lines queued, time left, lines shown |
| `belts` | Main (T29) | `count`, `rocks`, `spheres`, `draw_groups` |
| `target_menu` | TargetMenuDirector (T25) | open, the ring and its entries, the highlight, the target and waypoint as the HUD names them, the last pick, `focus` (T44) |
| `comms_menu` | CommsMenuDirector (T46) | open, the page, the highlight, the ring's entries, orders picked, the last order, why it last closed |
| `audio` | AudioDirector (M2; M5 adds) | `engine_voices`, `engine_sounding`, `engine_frame_work`, `engine_rank_work` (T19, T28), `shots_culled` (T37) |
| `target_preview` | TargetPreview (T43) | `visible`, `entity`, `kind` (`none`, `ship`, `beacon`, `objective`, `unknown`), `hull` (the asset drawn, `+n pods`), `edges`, `building`, `rendering`, `lines`, `flag`, `cache`, `last_build_ms`, `last_build_slice_ms`, `last_build_frames`, `shows`, `frame_ms` |

Commands: `retry` (T09: in the debrief, play the same mission again, same scenario and seed, through the loading screen; refused anywhere else); `menu` (back to the front end); `play <scenario_id> [seed] [ship]` (any `data/scenarios/*.json`, through the loading screen
as the menu does; seed 0 by default, encounters off). Setting: `skip_front_end` (bool, false). Command line: `--scenario=<id>`
(goes straight to Main with that scenario for the session). T05: `mission [status|skip|goto <step>|objectives|journal]`, registered only while a mission runs (elsewhere `mission` is an unknown command); a bad action, `goto` without a step or with an unknown or past one, and a step given to anything but `goto` are refused. T43: `targetmenu highlight <entry>` points at an entry of the open ring without picking it. T25 and T46: `targetmenu` and `commsmenu` (`open|pick <entry>|highlight <entry>|back|close`); T42: `pausemenu [on|off]`; T17: `encounters` (§18.12).

`info.md` at the repository root is the full list of commands and providers, held to the game by
`tests/integration/test_console_command_list.gd`; the keys above are the ones a script is likely to read. M5's settings:
`skip_front_end`, `encounters`, `encounter_interval_s`, `encounter_max_ships` (§18.12), `master_volume`, `sfx_volume`,
`ui_volume`, `comms_volume`, `engine_voice_cap` (§18.31, §18.32), `target_hold_s`, `target_menu_blur` (§18.19, §18.21),
`pause_backdrop`, `pause_backdrop_loop_s` (§18.27), `hull_sheen`, `ambient_level` (§18.14) and `texture_detail` (§18.30).

### §18.5 Missions as built (T05)

- **Rule for mission text: never write a control's name** (M8-T33, the maintainer: a line shows the control an action is
  mapped to now, not the default). A dialog line, a briefing, an objective or a script's string that means a control writes
  an action placeholder, `{action:<name>}` (`Tap {action:autotrack}.`), or `{action:a,b}` where the pad and the keyboard use
  different actions for one thing (`{action:target_cycle,target_next}`). `ControlText` resolves it as the comms panel shows the
  line, for the device the pilot used last (`InputSource.device`: the pad's glyph, or the key and the mouse button), from the
  live `InputMap`, so a rebind or a change of device shows while the line is still up. `tests/unit/
  test_text_names_no_control.gd` reads every file in `data/dialog/`, `data/missions/` and `data/scenarios/` and fails on a
  control named in prose (its table `CONTROL_NAMES`) or a placeholder that names no action.
- **Tick.** `MissionRunner` (400) runs after `WaveDirector` (300) and before the `RebaseSettler`: time, the player's actions, the
  snapshot for the watched names, the objectives (and the result rules), then `wake`, where the waiting step tests its trigger.
  The first step starts in a call deferred from the runner's `_ready`, so it runs before the first tick and before any console
  startup script. Paused, nothing ticks.
- **Lifetime.** A waiting step holds the API and the script, and the API holds the sequencer: `MissionSequencer.release`
  (the runner's `_exit_tree`) disconnects every wait, so the step is dropped and nothing is left at exit. After `end` a step that
  waits again never resumes, and world changes after `end` are ignored.
- **Journal.** `MissionApi.journal` lists every world change in order (`spawn RAIDER 1 raider_fighter`, `send ...`,
  `objective_add ...`, `objective raiders done`, `end success: ...`); `mission journal` prints its tail, and the skip test
  compares a skipped run's whole journal, objectives and ships in play with a played one's.
- **Not yet arrived is not destroyed.** `MissionWorld` remembers every name it has seen in play; `destroyed` counts a name only
  once it was seen and is gone, so an objective or an `until` may be live before its ships spawn (a new spawn is refreshed at
  once, so a ship lost before the next tick still counts). A name the stage knows (placed at load, or handed out by the pool to
  anyone) but finds gone is recorded as seen and gone, however long ago it died and whether or not a trigger watched it; a name
  the game never had stays "not arrived". Forcing a never-seen name releases nothing and latches. A name is the ship's
  identity: a `destroyed` that goes live between a ship's loss and a later spawn reusing its name holds at once.
- **Skips and polling.** Scripts wait with `until`, never poll: a skipped step's waits return at once, so after
  `MissionApi.SKIP_SPIN_LIMIT` (1 000) such returns in one skip the step is reported (`push_error`) and waits a tick at a time.
  `until_objective` on a hidden objective warns. A forced release takes the ship out of its wing slots first (not marked lost);
  a wing it led hands the lead on. A forced placement goes through `Ship.reset_to` (D51), which also refills the tank and
  starts the assist afresh; velocity and spin are put back.
- **HUD and menus.** `Hud.extra_input` (set by the runner) adds the active objectives (top right, right-aligned, on the window
  in both views: `HudSurface.OBJECTIVES`, only while there are any), the mission's waypoint when no route marks one, and the
  result line. `Main.objectives()` returns `ObjectiveBook.snapshot()` (empty outside a mission): the pause menu's
  `objectives_source`.
- **Spawns.** `m.spawn` takes a scenario spawn (`ScenarioLoader.parse_spawn`) plus `arrival` and `invulnerable`; `anchor` is the
  player's position at the call or the scenario origin. `ShipPool` is unchanged: the stage checks `free_count` first and pushes
  the error itself.
- **Game.** `GameFlow.kind_for` reads the scenario file: one with a `mission` block is a `mission` (so `play <id>` and boot ask
  for it). `Game.end_mission` moves the flow to `DEBRIEF`, or, for a Main the flow did not start (tests), keeps the result
  through `GameFlow.keep_result`. The console's `respawn` is refused in a mission, as Back is.
- **Wingmen's names.** A replacement from `WingDirector.replenish` flies under the lost wingman's callsign, so a `destroyed` on
  wing names is only safe as an objective's `fail` with `all` false (Civilian escort's `home`): it fails at the loss, before any
  replacement, and failure is final. A success trigger or an `until` on wing names could be satisfied, or undone, by a
  replacement. Civilian escort pools exactly its two wingmen and runs no `WaveDirector` waves (which replenish), so no
  replacement comes.
- **Left for later.** `cinematic` and the control lock are T08's (§18.8); the debrief screen is T09's (§18.7).

### §18.6 Front end and pause menu as built (T02)

- **Input.** Menus are UI and use Godot's `ui_*` actions; gameplay still never reads them. Godot 4.7's defaults put the D-pad and the
  left stick on `ui_up/down/left/right` but only keys on `ui_accept` and `ui_cancel`, so `project.godot` adds pad A and B to those two.
  `ControlProfile` covers `InputAdapter.ACTIONS` only, so applying a profile leaves every `ui_*` action alone (test).
- **Held directions repeat (M10-T98).** `MenuRepeat` (pure) times the auto-repeat of a held `ui_up/down/left/right` (first move on
  the press, 0.35 s delay, 0.1 s steps, 0.05 s after 1.5 s); `MenuFrame` feeds it from the events it sees (key, d-pad, left stick
  alike), swallows OS echoes and stick jitter, and injects the repeats from `_process`, so every page in the frame gets them.
- **Esc and Start.** In flight Esc is both `ui_cancel` and the `pause` action, so one press would go back twice. The pause menu's pages
  ignore the key (`MenuScreen.cancel_ignores_keys`); `Main` hands the pause edge (Start, Esc) to `PauseMenu.on_pause_action`, which
  opens the menu, goes back a page, or at the list resumes. B on the pad is `ui_cancel`: the page asks the frame to go back, and at
  the list that closes the menu. In the front end Esc and B both go back.
- **Sounds.** `AudioDirector` loads `sfx_ui` (`ui_move` on a focus move, `ui_accept` on a press, `ui_back` on going back) and plays it
  with `play_ui`; its UI voices always process, so the sounds play behind the paused World. The front end carries an `AudioDirector`
  of its own. They play on the UI bus at `ui_volume` (T03, §18.31).
- **Objectives.** `Main` sets `pause_menu.objectives_source` to its `objectives()` (`ObjectiveBook.snapshot()`, empty outside a mission), so the right panel lists the running mission's objectives with a mark per state and `(optional)` on the secondary ones.
- **Behind the menu.** While the menu is open `Main._physics_process` calls `InputAdapter.sample_menu` instead of `sample`: only the pause edge is read, every other button is re-seeded from what is held and the mouse and wheel are drained, so Back, Y, D-pad left and X (and T03's D-pad sliders) move the menu and do nothing in the game, and nothing fires when the menu closes. Closing drops the menu's pages (no hidden button keeps the focus), and a page with no focus takes it back on the next D-pad or A press.
- **Resume.** `Main` re-seeds the adapter's edges when the menu closes (`InputAdapter.resync_edges`), so the button that closed it (B is also the target button) does not also tap a target when it is released.
- **Missions.** `MissionCatalog.entries(dir, read)` lists the scenario files whose loader result has a non-empty `mission` block (its
  `title`, else the id made readable, and `briefing`). Civilian escort is the one shipped mission; with none the page says "No missions yet".
- **Free flight.** `encounters` lives in `Game`'s request (true when any of free flight's three switches is on, M8-T28; `play` and boot keep it
  off); T17 (§18.12) added the setting and a fresh session seed for each menu start. Restart is `Game.restart()`: the request that started the run, else the scenario setting.
- **Ship choice (M10-T98, Q116, Q122).** The Free flight page's first row, `Ship: <name>`, opens the ship list
  (`ShipListScreen`): every ship in `FreeFlightShips.SHIPS` (a new ship is one line there) under its faction's name, the factions
  in the line-up's order, civilians before military (`ShipListModel`, pure); up/down walk it, LB/RB and PageUp/PageDown jump a
  page, Home/End go to the ends, A chooses, B keeps the old ship. A choice is kept in `free_flight_ship` (a saved id not in the
  list flies the Starfury). The right panel (`ShipWireView.panel_content`) is the ship's name, its turning `ShipWireView` (the
  target menu's `WirePreview`, so the same turn; an `ObjectivesPanel` line with a `view`) and the page's text: the chosen ship on
  the Free flight page, the highlighted one in the list. The request carries
  the hull (`make_request(..., ship)`, `Main.player_ship` over the scenario's `player.type`); respawns reset that hull. In free
  flight only (`ShipSwapHost.offered_in`), the pause menu adds Change ship after Restart: the same `ShipListScreen`, opened on the
  ship flying. Choosing a ship there (`ShipSwapHost.swap_to`, console `changeship`) keeps the setting and the request's ship (so Restart
  flies it), takes the old hull out of the tree and frees it, builds the new one through `Main.build_player` at the same pose,
  velocity and spin with a full hull, and turns the camera, HUD screens, World focus, flight reference, wing lead, destruction
  and wave directors, sounds and the AI think rate to it; AI ships that had the old hull targeted select the new one on the next
  running tick. Refused while dead or while an autopilot or launch holds the controls. Provider `ship_choice`.
- **Loading.** Leaving the loading screen mid-load collects the threaded request; a failed load is collected too. `Game` refuses a scene
  it cannot build instead of failing on a null.
- **Sky.** The front end's camera has the rig's far plane (50 km): the sky sphere is 20 km across and a default far plane clips the stars.
- **Pad diagram.** The legend lists each side's rows top to bottom by where the button sits, pushed apart where several are close
  (`PadDiagram.stack_rows`); the face buttons carry their letter and need no leader line. The controls page lights the buttons of the
  action in focus through `MenuFrame.highlight_actions`.

### §18.7 The debrief as built (T09)

- **The beat.** The mission ends, the HUD shows `MISSION COMPLETE` or `MISSION FAILED - <REASON>`, and `Game` is in `DEBRIEF` at once
  (`game.state`, `game.last_result`); the debrief screen follows `MissionRunner.DEBRIEF_DELAY_S` (3 s) later. The beat is sim time counted
  in the runner's `_physics_process`: a pause holds it, and quitting to the menu or restarting from the pause menu drops it with
  Main, so a late debrief never lands on top of another screen. Why not at once: a win would cut the last explosion and a death
  would cut the break-up of the ship before the player has seen either; why not longer: the player has nothing left to do in space.
  A scripted run (`--console-exec`, headless) gets the same beat and the same swap: a console script that carries on with
  Main's providers after the mission ends has to read them within the beat (3 s, 180 physics frames); `debrief.*` and
  `game.last_result` stay readable afterwards.
- **The counters.** `DebriefRecorder` (a node under the runner) counts the player's own bolts only: a shot is the player's cannon's
  `projectile_fired`; a hit is a `HitResolver.hit_resolved` with cause `bolt` whose `shooter_id` is the player's ship (rams, console
  damage and other ships' bolts do not count). A wing loss is a `DestructionDirector.ship_destroyed` of a ship in the player's wing
  slots (or of an AI leader of it), counted at the hit, before the wings drop the ship at their next tick. Kills and assists are the
  session's `KillCredit`, which M3 feeds from raiders (the pool's default type) only: a civilian or an ally destroyed earns none,
  and a ship released by `mission skip` earns none.
- **The page.** Retry is first and focused, Front end second; B does nothing, so the debrief is never skipped by accident. A is fire
  in flight, so presses in the first `DebriefScreen.INPUT_GUARD_S` (0.7 s) are ignored: a tap meant for the fight does not pick Retry. A
  refused retry says why under the options. The right panel (`DebriefPage.info`, so it stays when the focus is lost) lists the mission,
  the verdict (green or red) and why (a failed primary is named by its text, not its id), every objective with its mark and, for an
  optional one, `(optional)`; an objective still open at the end reads `not finished`, one that was never shown `not reached`; then the
  time (`m:ss`, sim time), kills and assists, wing losses, shots fired and hit with the accuracy. The panel sets its lines small
  (`compact: true` in the content, `ObjectivesPanel`), because a debrief is the longest thing the right panel shows.
- **Retry.** `Game.retry` is `GameFlow.retry` (the request, seed and encounters unchanged, state `LOADING`) and the loading screen,
  so Main is built again exactly as the first time; `last_result` stays readable. The console's `retry` does the same.
- **No debrief without a mission.** `Game.end_mission` moves to `DEBRIEF` only when the request is a mission; free flight, the sandbox
  and a Main the flow did not start (a test's) only keep the result; a Main the `scenario` command reloaded is judged by `game.request`, which
  that command leaves as it was. `show_debrief` refuses outside `DEBRIEF` or with an empty result, and a `DebriefScreen` opened with nothing to show
  reports it and goes back to the front end.
- **Objectives that only guard.** An optional objective with only a `fail` trigger (`protect` in the test mission) stays active when the
  mission ends well, so the debrief says `not finished`; a mission that wants it to read done completes it before `m.end`.

### §18.8 Cinematics and locked controls as built (T08)

- **The frame.** The rig's `_physics_process` advances the shot's clock; `_process` places the camera at the time between the last
  two ticks (`Engine.get_physics_interpolation_fraction()`) from the actors' interpolated poses
  (`get_global_transform_interpolated`), so the shot moves with what the renderer draws. `update_cinematic(fraction)` is public for
  tests. If a key's actor is gone (destroyed, released) on the segment playing, the camera holds where it is (it is shiftable, so a
  rebase still moves it with the world); a missing neighbour key only flattens the curve.
- **One lookup.** `MissionStage.actor_pose` and `origin_to_local` place the points: the same name map as the triggers (the player,
  the buoys, pooled ships by the name they fly under) and the scenario's system.
- **Skips.** The skip edge is read in `Main._physics_process` before anything else uses the command, so Start never reaches the
  pause menu during a shot. A held since before the shot is not a skip until it has been let go (a trigger finger from the fight
  does not throw the shot away). `mission skip` cuts the shot inside the command; the step goes on at once.
- **What stays.** The rest of the UI part of the command (overlay, screenshot, lights) passes during a lock; with no shot Start still
  opens the pause menu. The input-performed triggers read `InputAdapter.last`, which the lock zeroes, so a player action held
  during a lock does not count (M8's tutorial unlocks before it asks). The adapter's own latches (auto-track) are not reset.
- **Console.** `camera.shot`, `camera.shot_time_s`; `camera <mode>` during a shot picks the view after it. No new command: a shot is
  played by a mission script, and `mission skip` cuts it.

### §18.9 Buoy defense as built (T10)

*Superseded by §18.15 (T30, Q36, Q41): the mission, `BuoyRing`, the `buoy_rings` field and their tests are removed, and
`NavBuoy.BROADCAST_RANGE_M` is back at 1 000 km. Kept for the framework pieces it added: `player.velocity`, closing lines and the
fly-past shot.*

- **The ring (Q21).** A scenario may declare `buoy_rings: [{centre, radius_m, count, normal, first, prefix}]`; `ScenarioLoader`
  turns each into nav buoy props (after the hand-placed ones, names checked for duplicates) from `BuoyRing` (pure): the ring in the
  plane square to `normal`, the first buoy along `first` from the centre, the rest at equal angles, named `prefix` + ALPHA, BRAVO,
  ... (3 to 26 buoys), sums in 64 bits. Buoy defense has 16 on a ring of 20 000 km radius centred 20 000 km behind the scenario
  origin, so NAV ALPHA sits at the origin and its neighbours are 7 804 km away (7 854 km along the arc). No planet there (M6 put Epsilon III in the system, but this scenario's ring is gone, §18.15).
- **Broadcast range: 10 000 km (changes M3's Q21).** `NavBuoy.BROADCAST_RANGE_M` is 1.0e7 m for every buoy in the game (M3-T17 had
  1.0e6 m, 1 000 km). On the ring every point hears at least two buoys. Off it the rule holds in every direction to about 4 900 km
  (`test_buoy_ring.gd`); straight out of the plane and inward it holds to 6 000 km and more, but straight outward beside a buoy the
  second buoy drops out at 4 913 km, because both neighbours draw away. The maintainer's "within about 6 000 km" is therefore true
  except on the ring's outer side near a buoy (about 10 750 km of range, or more buoys, would close that). From NAV ALPHA the radar
  shows NAV BRAVO and NAV PAPA on its rim; NAV CHARLIE and NAV OSCAR, 15 300 km out, are not heard. In the AI's `ContactScan`
  each buoy is one broadcast entry: 16 here against the sandbox's five, a list it already walks for allies; M5 leaves the scan
  (M4's) alone and measured nothing there.
  Comments in `perception.gd`, `targeting_system.gd` and `targetable.gd` still say 1 000 km: they are M4's files and are
  corrected on the rebase.
- **Far buoys and drawing.** The ring's far buoys stay in the tree (D22) thousands of km out, beyond every camera's far plane. M4
  replaces the buoy's splats with a mesh, so T10 adds no splat hiding; whether 15 far meshes cost anything to cull is checked after
  the rebase (T20).
- **Starting in flight.** A scenario's `player` may carry `velocity` (m/s, zero by default); Main gives it to the ship at the first
  spawn only (a respawn still starts at rest). Buoy defense starts the wing coasting at 40 m/s toward the buoy, the wingmen spawned
  on their finger-four slots at the same velocity, on a line that passes the buoy 110 m or more to one side, so a hands-off
  player does not ram it.
- **The intro.** Two shots, every actor in play from load (the player and NAV ALPHA; `test_buoy_defense.gd` checks): `relay`
  (6 s, origin points round the buoy on the far side from the key star, so it stands against the star and its flare) and `wing`
  (7 s, points in the player's frame moving back at 40 m/s, so the camera holds still in space while the finger-four flies past it
  on its left). Control's hail is said, not awaited, as the second shot starts and plays over it. The controls stay locked
  (`lock_controls`) through the brief and hand over with the objectives.
- **Closing lines.** `mission.closing_lines` maps a result's reason (`player destroyed`, `objective failed: protect`) or `success` /
  `failure` to a line id (`MissionApi.closing_line_for`: the reason first). When the mission ends the queue is cleared as before,
  then the closing line is said; the API keeps ticking the queue after the end, and the runner's debrief beat is the longer of
  `DEBRIEF_DELAY_S` and what is left of the line. Why: a mission lost at a stroke (the buoy, the player) has no step left to speak
  in, and "nothing keeps talking over the debrief" still holds. `test_dialog_ids.gd` checks closing lines like spoken ones.
- **The script.** Steps `intro`, `brief`, `wave_one` (three raiders jump in about 9.5 km off the wing's port side, beyond the AI's
  5 km sensors, each sent at NAV ALPHA with `m.send`), `wave_two` (Control's warning, 4 s, then four from starboard and below) and
  `wrap` (the optional objective completes if no wingman was lost, the success lines, then `protect` completes and, as the last
  primary, ends the mission). Pools: 7 raiders and 3 allied Starfuries, every ship the script and the scenario place.

### §18.10 Defensive turrets as built (T21, D61)

```
native/src/turret_kernels.rs     the mounts, the attacker memory, the pick (PickJob, run in the AI job) and the aim, gate, spread
                                 and shot; engine-free, under test_sim_core's guard; Rust unit tests in turret_kernels/tests.rs
native/src/turret_rows.rs        ScsSimCore's shell: add_turret and the bindings, step_turrets (main thread), note_attackers,
                                 the launch's copy and the join's picks, the readouts and the digest
native/src/brain_step.rs         Snapshot.turrets and pick_turrets: the pick beside the thinks, on the frozen rows and memory
native/src/brain.rs              the picks applied at both joins (take_turret_picks, against each mount's stamp)
src/perf/turret_rows.gd          TurretRows: binds the mounts, keeps the relation table, steps once a tick, hands the shots back
src/combat/turret_mount.gd       TurretMount: the mount's place on the ship and its model (yaw, pitch), turned by FramePasses
src/ship/hardpoints.gd           turrets[] {name, position, up, arc_deg, barrel_m}, optional
assets/weapons/turret_light.tres the light turret (WeaponSpec with its Turret group: range, spread, slew rates)
assets/ships/saturn_4_transport.tres  a minimal Saturn 4 for the balance fight (catalog type saturn_4_transport; T16 owns it)
```

D61 as built: the turret kernels went into their own engine-free files (`turret_kernels.rs`, `turret_rows.rs`) beside
M4-T20's capital stand-ins rather than into `weapon_kernels.rs` and `weapon_rows.rs`, so M4-T37's reshaping of those files
(Q28) meets no turret code at the next merge of `main`. Everything else is D61 as written.

- **The split.** The pick is a decision, so it rides in the brains' job (`brain_step::run`): the launch copies the live mounts,
  the memory and the relations into the snapshot (`snapshot_into`), the job picks for every mount, and the join applies each
  pick only when the mount's stamp is still the one it was picked for (a mount parked, rebound or removed meanwhile gets a
  new stamp: `turret_picks_stale` counts the dropped picks). `BrainBatch` launches a job on a tick with turrets even when no
  AI ship thinks. The aim, gate and shot run in `SimCore.step_now` (priority 1) after the cannons and before the bolt step,
  from the ship's row; the shot is an owned bolt row (`add_owned_bolt`), so the native hit sweep lands it like any other bolt.
  The memory is written on the main thread: `HitResolver` notes each landed bolt's shooter and victim in the sweep's order
  (`SimCore.note_hit`, before the hit applies), a destroyed hull is forgotten at once (a pooled ship comes back as someone
  new), and the step prunes what is older than 30 s. A shot's spread is a splitmix hash of the mount's id and the core's tick.
- **The pick.** Over the remembered pairs only (work linear in mounts times pairs, never a walk of every ship): an attacker of
  the mount's own ship, or of a ship within 2 km that is friendly to it or a civilian not hostile to it (`SimCore.set_civilian`,
  set by `ShipAssembly`'s `civilian` option); the attacker alive, not in the low-attention tier, not friendly, within 1.25
  times the turret's range; the nearest inside the arc, else the nearest outside it (the barrel waits at the arc's edge).
- **The mount.** `arc_deg` is a cone round the base's `up` (200: a hemisphere and 10 degrees below the base), so traverse is
  free all round and the elevation runs from `90 - arc / 2` to straight up. Azimuth 0 is the ship's nose laid flat on the
  base (its top when the base faces the nose). The aim leads by `InterceptMath.solve` (the brains' `brain_maths::solve`: the
  bolt inherits the ship's velocity) and slews at the weapon's traverse and elevation rates. The gate opens when the lead is
  solvable and inside the arc, the target within range, the gun ready, and the barrel's miss at the lead point no wider than
  the bolt's spread there plus the target's radius.
- **Strength (Q14; retuned by Q31 to Q33 in T16, §18.11: 6 damage every 2.4 s, 0.5 degree spread, the Saturns'
  hulls per variant; M7-T16: 0.4 degree spread for the raider's new hull).** As T21 built it: the light turret: 900 m/s, one shot every 3.0 s, 4.5 damage, 2 s life, 1.5 km range, 0.8 degree spread,
  50 and 40 degrees a second. Few, harder shots: two hits finish a raider at 15 %, but a full raider takes fourteen, so two
  raiders still win. Pinned by `test_turret_defense` against a Saturn 4 of 1000 hull flown by the `civilian` profile: the
  raid wins in all three seeds (52, 91 and 88 s), the turrets finish a 15 % raider in all three (70, 43 and 34 s). The first
  numbers (2.5 damage every 1.2 s) killed both raiders in every seed.
- **Visuals and sound.** The mount shows its hull's turret model (the manifest's `turret` entry, T27): `TurretMount.model_for`
  splits the mesh once per asset into the base, on `Yaw`, and the barrels, on `Pitch` at the trunnion. A barrel triangle
  lies near a muzzle's axis and is a barrel's side or a flat ring, so the dome the barrels' roots sink into stays on the
  base. A far dot hides the turrets with the hull. `FramePasses` turns every bound mount's `Yaw` and `Pitch` holders once a
  frame from one read of the core's aims (`turret_aims`). A shot emits `TurretMount.shot_fired`, which `AudioDirector` plays
  as `turret_fire` (the sfx_combat generator's lighter gun, version 6).
- **Line of fire (Q33, M5-T16).** A ship's own hull blocks its turrets' fire. `TurretRows` gives the core the ship's own hit
  volumes (its `Damageable`'s boxes and capsules in the body frame, `set_turret_hull`) when its first mount binds and again
  on `Damageable.volumes_changed`; never per tick. `turret_kernels::line_blocked` takes the line into the ship's frame and
  tests it against each volume (a bounding-sphere reject, a slab test for a box, the segment-to-axis distance for a
  capsule, in 64 bits; a volume the line starts in does not count). The line starts `LINE_LIFT_M` (1.5 m) above the
  mount's base, about the trunnion, so a barrel dipping into the hull still reads as blocked. The gate tests the line to
  the lead point and withholds a blocked shot (`turret_readouts()[4]` counts them); the pick tests the line to each
  attacker that would win, on the job's copy of the volumes (re-copied when their version changes), so a turret never
  holds a target its hull hides. About 0.56 us a line test on 45 volumes; work linear in mounts times attackers times the
  own ship's volumes. Every turreted ship has it.
- **No fallback.** Turrets need the core and its bolt rows; without them a mount stays unbound and holds fire.
- **Tests.** Rust: `turret_kernels/tests.rs` (13). GUT: `test_turret_kernel` (aim, arc, gate, pick, memory and stamps through
  the core; the Saturn 4's model split and turned), `test_turret_threads` (threaded against delayed, one thread against six,
  byte for byte), `test_turret_defense` (the balance fight, three seeds), `test_sim_core`'s guard. The mechanics tests fire a
  copy of the light turret at 1.2 s (`TurretScene.MECHANICS_INTERVAL_S`), so a few seconds carry several shots whatever the
  balance sets.

### §18.11 Civilian ships in the game as built (T16, D58, D59, Q24, Q25, Q30, Q31)

```
data/factions.json               + narn, centauri, brakiri (hostile to raiders, neutral to everyone else; Q24)
assets/ships/<civilian>.tres     a ShipSpec per hull: mass and inertia from its hardpoints, heavy and slow, no cannon
src/game/ship_catalog.gd         the nine types, each its people's faction; civilian_types, is_civilian (the role), read from data/ships/catalogue.json (M10-T61)
src/ship/cargo_pods.gd           CargoPods: the Bokmai's 0-3 pods (mass, inertia, Jolt shapes, hit volumes, far dot, debris)
native/src/rows.rs               the role column (ROLE_COMBAT, ROLE_CIVILIAN), fed from SimCore.set_civilian, kept in the tier
native/src/civilian.rs           the civilian flight: kin, shelter, group, alarm; engine-free, tests in civilian/tests.rs
native/src/brain_behaviours.rs   the retreat runs the civilian flight for a civilian row; Field marks the fleeing civilians
data/scenarios/ship_showcase.json   the ship line-up beside Babylon 5 (M10-T64): every finalized hull parked and held still, a row per faction (alphabetical, civilians then military, T92)
tests/fixtures/civilian_row.json     the old civilian showcase (civilians parked, they flee a raider) kept for test_civilian_ships.gd
tests/integration/test_civilian_flight.gd, test_civilian_ships.gd, test_turret_balance.gd (GUT_SLOW)
```

- **Role, not faction (Q24).** A civilian hull flies for its people (`earth_alliance` for the Saturns and the Skylark,
  `narn`, `centauri`, `brakiri`); `civilian` is a role. `ShipPool.prepare` builds a catalog civilian with
  `ShipAssembly`'s `civilian` option, which calls `SimCore.set_civilian` (T21's turret set). The core reads the role with a
  body's other attributes (on activation and on touch; `set_civilian` touches the body), into `Rows.roles`; a tier row
  takes it at `tier_add`. Rows built without the column (tests) are combat rows (`Rows.role`). No per-tick gather.
- **The flight (`civilian.rs`, in the AI job).** The retreat keeps M3's rule for every other ship and for a civilian with
  nobody to run to (bit for bit). A civilian that sees a hostile in range runs to the nearest ship of its own faction among
  its contacts, of any kind: to a warship's far side from the nearest threat (a standoff of three radii of the larger hull,
  at least 150 m, slowing over 10 s and matching the warship there), or to a freighter (swinging off the threat's side; once
  together, on away); with its people's other fleeing civilians it closes up (a pull toward their centre beyond a group's
  gap, half the run's speed at most). Panic (Q25): before its pass the job marks, from every brain's last think, which
  civilian rows are fleeing (retreat or evade) and which are alarmed (fleeing a threat they see, or dodging fire); a
  civilian with an alarmed kin within 5 km scores retreat at the threat level and runs with it for 20 s after the last
  alarm it heard. The alarm is one hop (only a civilian that sees a threat raises it), so two panicked ships never keep
  each other running. Every query walks the ship's own contacts; the marks are one pass over the brains a tick, sequential
  inside the job, so one thread and six, `threaded` and `delayed`, give the same bits (`test_civilian_flight`).
- **Fleeing that reads (M7-T55, m5-054: "I didn't see the civilians flee at all").** Four things held a civilian where it
  was. (1) The retreat faced the velocity it wanted and burned only within the main engine's 12 degree cone, so a freighter
  already moving (on its lane, at 100 m/s) turned its nose to the new heading and never lit its main engine: its thrusters
  alone changed its velocity by a few m/s in half a minute. A civilian now turns its nose onto the change of velocity and
  uses every thruster while it turns (`RetreatState::burn`). (2) It ran only while a hostile was within 3 km, so a raider
  swinging out for its next pass sent it back onto its route; it now keeps running `PANIC_HOLD_S` after a hostile was last
  within 3 km or a hostile bolt last hit it, while a hostile is in sight. (3) A hit forced a fighter's jink (the evade, its
  weight 1 in the `civilian` profile), which held a 0.3 g hull in place while it was shot; the profile's evade is now 0, so a
  hit makes it run, and its idle brakes (`idle_hold`) so a route-less civilian stops after a flight instead of drifting.
  (4) Babylon 5 was no shelter (its rows are big hulls, not ships). A station of the civilian's own people, or a neutral
  port, within `STATION_SIGHT_M` (20 km) of its skin is now a shelter beside its warships and freighters, nearest by skin
  (Babylon 5 is a neutral port, the maintainer's decision of 2026-11-16: it shelters every civilian, Earth Alliance, Narn,
  Centauri or Brakiri, its own people's ships and stations staying shelters too; `Station` marks both its surfaces with
  `ScsSimCore.set_surface_owner`, which sets `Surface.port` and `Surface.named_by`, the drum going by the station's name in
  the `ai` readout's `goal`): the civilian
  runs (round the hull, `detour`) to a point `STATION_STANDOFF_M` (1.5 km) off the skin on the far side from the threat,
  matching the station, slowing no faster than its retro can stop it (every shelter now); on an alarm it runs there from
  the alarmed ship. A station comes before a fellow civilian, and no shelter or kin that lies beyond the threat (farther
  than it, the straight way there closing on it to within `PASS_CLEAR_M`, 800 m) is run to, so a freighter never runs past
  its attacker. Within `STATION_COVER_M` (1 km) of that skin it is under the guns and keeps its course against raiders
  (a docking lane is no place to turn), a friend's close fire still frightening it. Turrets are unchanged: they fire in
  self-defense while it runs. The showcase's hulls fly the `civilian` pilot (they had none), and an encounter raid drawn for
  a civilian also finds the station run's traffic between the gate and the station. A lone Saturn now runs tail-on from
  raiders it cannot outrun, so its turrets see less of them (the hull hides a chase from astern, Q33): two raiders won
  0, 0, 1, 1, 1 of 10 (Saturn 3, 4 transport, 4 tanker, 8 transport, 8 tanker; 2, 1, 3, 1, 1 before), three none; the
  Saturn 4 transport's hull 450 → 540 brings it back to 1 of 10 (three: none); the Saturn 3 stays at 0 (1000 hull still 0:
  with two turrets and the chase astern, hull alone does not do it). The maintainer accepted that band (2026-11-16): a
  lone fleeing Saturn rarely beats two raiders (0 to 2 of 10) and never three; it survives by reaching shelter. Tests:
  `brain_behaviours/tests.rs`, `civilian/tests.rs`, `test_civilian_flight`, `test_civilian_flee_station`,
  `test_civilian_ships`, `test_turret_balance`.
- **Fire from a ship that is not an enemy (M7-T29).** A bolt cannot land on a friendly or neutral hull (D31), so a civilian
  hears no hit from the player. Its think therefore also takes any side's bolt but its own that passes within its radius
  plus `CLOSE_FIRE_M` (15 m) in the incoming-fire horizon (`contact::close_fire_from`): the shooter, when among the contacts,
  not hostile and not a big hull (the station's grid fire is aimed past its traffic; M7-T40), is kept `PANIC_HOLD_S` as a threat (`RetreatState.scare`) and fled from by the rules above, never run to
  (`civilian::View.shun`); the civilian counts as alarmed. If the shooter had the civilian selected, the job reports the
  pair (`PickJob.provoked`) and the main thread notes it at the join (`Memory.note_provoked`): that civilian's own turrets
  may then pick the shooter though it is a friend, and `HitResolver` lets that civilian's bolts land on that shooter alone
  (`ScsSimCore.provoked_pair`, asked only while `provoked_count` is above 0). Stray fire is fled from with the turrets
  silent. Civilian rows only, so every other row's maths and every recording is unchanged.
- **A big hull for what it is.** Against a civilian target the attack brain and the slashing pass measure their ranges to
  its skin (centre distance less its radius) and widen the miss gate by half the radius; the attack's pick ranks a civilian
  by its skin distance. Avoidance gives a civilian contact the rocks' horizon (time for a sideways burn to clear its reach).
  A turret defends a civilian (by role or by its memory's flag) within 2 km of skin. The tier demotes and promotes a
  civilian by its surface distance. Every other row's maths is unchanged, so the brains' parity tests hold.
- **Specs (Q30).** Turning is torque only (no pod torque about pitch or roll, `test_civilian_ships`); zero damping. The
  Saturn 4 and 8 variants share the Saturn 4 transport's engine and thrusters, their mass and inertia their own, so they
  accelerate 0.304, 0.204, 0.168 and 0.106 g; the Saturn 3 keeps its own engine (0.31 g). `rate_max` is three seconds of
  each hull's angular acceleration (the same rule sized the smaller hulls' torque from a rate of about 950 / length deg/s).
  No hull has a cannon; each has its turrets (T21). `damage_layout` is none, so a civilian bursts into its chunks.
- **The Bokmai's pods (D59).** `CargoPods` builds every mount's pod mesh and Jolt shapes once with the ship (pooled with it)
  and `set_count` mounts the first n: the ship's mass and inertia (point masses about the hull's centre of mass), the shapes
  enabled, the `Damageable`'s hit volumes rebuilt (`set_volumes`, the hull kept), the core touched for the new radius. A
  pool hand-out mounts all three; a spawn's `cargo_pods` (0-3) sets it. The far dot hides them with the hull; the pod mesh
  switches LOD with it. A destroyed Bokmai sheds its mounted pods as one-shot debris chunks beside its hull's chunk set.
  The flight model's assist reads the spec's mass, so a laden Bokmai answers a little slower than the assist expects.
- **Turrets and balance (Q31, Q32, Q33).** Every Saturn's command disc carries two flank turrets (`flank_l`, `flank_r` on
  posts at the rim's widest point, up ±x outboard, 200 degrees) instead of Q19's hub turret; the cargo sections keep their
  dorsal one, so a Saturn 3 has 2 and the others 3. The own hull blocks their fire (§18.10): a Saturn 4 transport's blind
  spot lies near its axis astern and a little below (its wide flanks see past the narrow cargo hull elsewhere). Each
  Saturn alone beat two raiders in 1 to 3 of 10 seeds and three raiders in none until M7-T55; since then it flees tail-on
  and rarely beats two (0 to 2 of 10, the band the maintainer accepted) and never three (`test_turret_balance`, behind
  `GUT_BALANCE`): the light turret 6 damage every 2.4 s with 0.4 degree spread, hulls per variant (Saturn 3 640, Saturn 4
  transport 540, Saturn 4 tanker 440, Saturn 8 transport 715, Saturn 8 tanker 380); the counts are in M5's T16 Done block,
  and M7-T16's (the raider rebuilt to its model) retune in M7's. **M7-T16 retune** (Q31's order: the turret first, then the
  hulls; never the raiders' specs or AI): with the raider's new hull the same fights came out within noise of before (turret
  hits 32 % of shots against 31 %, the same loss times and raider hull left), but three variants fell to 0 wins against two
  raiders and the Saturn 8 transport won one of ten against three. The spread at 0.4 degrees (0.5 before) brings the Saturn 3
  to 2 wins and the Saturn 4 tanker to 3; the Saturn 8 tanker needs 380 (330: 0 wins); the Saturn 8 transport sits in a
  narrow window, 715 (1150 before): its one win against two raiders (seed 8) ends with about 700 points taken, and its
  three-raider seed 3 kills them all after about 725 taken, so 700 and below wins none against two and 725 and above wins one
  against three. The turrets finish a 15 % raider in every seed of `test_turret_defense`.

### §18.12 Free-flight encounters as built (T17, D58, Q3, Q9, Q12)

```
src/encounters/encounter_plan.gd       RefCounted, pure: the schedule and each event's draws, hashed from (seed, index, salt)
src/encounters/encounter_event.gd      RefCounted, pure: one event's kind, ships, offsets, velocities, routes, pods
src/encounters/encounter_director.gd   node under Main (pausable): pools, starts, the cap, releases
src/encounters/encounter_console.gd    command and provider `encounters`
data/encounters/free_flight.json       the pools built when encounters turn on, and the kinds' weights
tests/unit/test_encounter_plan.gd, tests/integration/test_encounters.gd, tests/fixtures/encounters/small.json
```

- **Plan.** Event `i` is due `interval * (1 + 0.5 * (2u - 1))` of encounter time (sim seconds with encounters on) after event
  `i - 1` started (event 0: after encounters turn on), so gaps run from half to one and a half intervals (60-180 s at the default
  120) whatever held an event back (M7-T56: an absolute slot let one held event bunch the next ones up behind it). Its kind (weights raid 0.4, patrol 0.25, traffic 0.35
  from the pools file), sizes, directions (within 30 degrees of the horizontal plane), ranges and hulls are each `hash([seed, i,
  salt])`: an event never depends on what was drawn before it. Raids: 2-6 raiders around one jump point 6-12 km from their target,
  flying at it at 120 m/s plus the target's velocity; half of them go for an encounter civilian within 20 km of the player when
  there is one (picked by the event's draw), else for the player. Patrols (2, 4 or 6 Starfuries, 220 m/s, passing 0.5-5 km out)
  and traffic (1-3 hulls of any of the nine, 120 m/s, passing 2-10 km out, a Bokmai with 0-3 pods) start 26-30 km out at
  cruise on straight, parallel routes that end as far out on the other side.
- **Director.** A Main whose scenario has `data/encounters/<scenario_id>.json` (free flight) gets one, off. `Main.encounters` (set
  by `Game.finish_loading` from the request) turns it on at load, behind the loading screen; anything else stays off until
  `encounters on`, which builds the pools then (a hitch, a debug path; D58 had it refuse). Pools are grown with
  `Main.ensure_pool`, their debris sets prepared and every pooled ship watched by the `DestructionDirector` (ships built after
  load were not). Ships come from the existing paths: `ShipPool.acquire`, `BrainFactory` (`raider` with the target as
  objective; `ally_starfury` engaging; `civilian`), a `Route` (`pace` none, no loop; a patrol's yields to attacks) through
  `BehaviourFollowPath`, raiders through the director's own `JumpPointPool` (4 points, built with the director; M6-T19 replaced `JumpArrivalPool`). Encounter
  civilians broadcast 15 km (a transponder) so a raid sent from 6-12 km finds them; the range is cleared when they leave.
- **Cap.** `encounter_max_ships` (24, live) counts the director's ships in play near the player and those waiting for the gate.
  A ship in the low-attention tier (a cheap native row), a raider docked aboard its carrier, or one flown off beyond 20 km
  (`FLOWN_OFF_M`, going home before its release at 40 km) holds no slot, and civilians that joined the station's run do not count (they are bounded by their
  pools, 27 in free flight; maintainer, 2026-11-21: the schedule stalled behind them). A due event that would pass the cap starts
  with the ships that still fit when that is at least `EncounterPlan.MIN_PARTIAL` (3); otherwise, or when its pool is spent
  (raids and patrols need their own type free), it gives way to the same index drawn as another kind, gentlest first
  (`EncounterPlan.substitutes`: traffic, then patrol, then raid), and waits only when none fits; one bigger than the whole cap is
  trimmed to it once nothing else is in play. Worst case in free flight: 24 flying encounter ships, 27 run civilians, 3
  carriers, the station's 12 raiders and 48 wing fighters, and the player's wing, about 117 ships (the M4 benchmark holds 300). A traffic hull whose pool is spent gives way to the next civilian hull with a free ship.
- **The station's run (M7-T56, m5-056).** A pools file with `station_run` (free flight) sends traffic events along the run
  between the jumpgate and Babylon 5 (`StationTraffic.lane_event`: an arriving convoy, 800 m apart, joining the run 22-40 km
  from the station and moved toward the gate until it is past the player's radar; a Saturn to the cargo bay when it is free,
  every other hull in one that fits the docking tunnel), keeps `StationTraffic`'s own run going while encounters are on, and
  builds its pools on top of what the station keeps for its raids and wings (`StationTraffic.reserved_count`; the shipped file:
  12 raiders and 12 Starfuries beside the station's 12 of each, five of each tunnel hull, two of every other civilian hull, 75
  ships). `station_raid_share` (0.3 shipped) draws that share of raids for the station (`EncounterEvent.at_station`), honoured
  while the player is within 25 km of it: the raiders come out 11-17 km from its centre with it as their objective and its
  wings are scrambled (`scramble_for_raid`).
- **Releases.** Once a second, over its own ships only (`check_work` = their number, whatever else is in play): a ship 40 km
  from the player (its tier row's position when tiered) or at its route's end goes back to its pool, then the engine voices are
  re-ranked once. A destroyed ship leaves the count at once (`ship_destroyed`). Encounter ships are pooled, never freed, so
  `AudioDirector.unwatch_ship` is not needed; a parked ship drops out of the core's rows by itself (T28).
- **Console.** `encounters [status|on|off|next|force|clear] [raid|patrol|traffic]`: `force` draws from indices from 1 000 000 up,
  so the schedule is untouched; `next` takes the next scheduled event now (another kind standing in, or waiting when none
  fits) and times the one after from it.
- **Settings.** `encounters_civilian`, `encounters_allied`, `encounters_enemy` (bools, true; M8-T28: neutral ships and the station's
  run, allied patrols, raids; the Free flight page keeps the player's toggles there, any combination works, all off is an empty sky;
  an old saved `encounters` loads into all three via `SettingsSchema.SPLIT`), `encounter_interval_s` (120, read when encounters first turn on), `encounter_max_ships` (24). The front end gives each
  free flight it starts a fresh seed (`FrontEnd.session_seed`); Restart keeps it.



### §18.13 Generated asteroids and belts as built (T29, D63, Q38)

- **The rocks.** `tools/procgen/assets/asteroids.py` writes 16 shapes from twelve kinds (`KINDS`): potato, fragment, peanut,
  shard, boulder, slab, cratered, rubble, half, banana, spindle and pitted; every kind once, then four again with other draws.
  A shape is an icosphere whose radius along each direction comes from its kind (an ellipsoid, or fused lobes through a soft
  maximum for the peanut and the rubble pile), roughened by five octaves of value noise, pressed with craters, clipped by
  fracture planes (fragments, shards, boulders, slabs, the half rock), then bent or tapered along its long axis. It is
  authored at about 4 m (`AUTHOR_RADIUS_M`, so the fine mesh's detail lies inside the normal map's 0.12 m transfer reach) and
  written as M4's textured mesh: a 5 120-triangle render mesh whose normal map carries an 81 920-triangle fine mesh, painted
  through a `rock` style with no plating, rivets, streaks or bare metal: a grey, brown or cold-grey family per shape, soft
  grime, darker regolith in crater floors, fresher rock on fracture faces. Godot's importer builds the mesh levels.
  `shapes.json` (and the manifest) lists each shape's kind, mesh section, bounding radius and collision spheres: one for a
  round rock, two or three spaced along a long one (its principal axis), each the mean distance of its stretch of surface.
- **The layout.** `BeltLayout.place(belt, shape_count)` (pure) scatters a belt's rocks through its box: sizes drawn as
  `min * (max / min) ^ (u ^ 3)` so small rocks outnumber large ones, placed largest first by rejection against a hash grid so
  no two are closer than `min_gap_m` plus their radii and every rock lies inside the box; seeded (`RandomNumberGenerator`),
  so a scenario's belt is the same every run. A count that cannot fit places what fits and reports the `shortfall`, which `Main` warns about.
- **In the game.** A scenario's `asteroid_belts[]` (`{centre, size, count, radius_m: [min, max], seed, min_gap_m}`, the
  radius a rock's bounding radius) comes out of `ScenarioLoader` as `belts`; `Main._spawn_belts` spawns an `AsteroidBelt` per
  belt from `UniversePos` and connects the world's `rebased`. The belt draws one `MultiMeshInstance3D` per shape (2 km cells
  were tried and measured: more draw calls, no fewer triangles), and makes each collision sphere a static body by RID registered in `StaticRows` (kind `STATIC`, neutral), as M4's
  `AsteroidField` does, so the scan, the hit sweep, rams and avoidance see the rocks with no node per rock and nothing walked
  per tick; it releases bodies and rows when it leaves the tree. Provider `belts` (count, rocks, spheres, draw_groups).
  Since M7-T48 the bench's rock slab is built by the same code (`build_rocks`, a shape and turn per rock from its own hash,
  `seeded_look`); M4's `AsteroidField` is gone.

### §18.14 Civilian colours and hull sheen as built (T39)

- **Colours.** The civilian schemes were read off lit screen captures, so `capture_albedo` (`tools/procgen/core/color.py`)
  turns a scheme colour into paint: a measured grey ramp (key star 1.5 at 45 degrees, ambient 0.3, filmic) inverted so a lit
  face shows the capture's colour, then halved (`PAINT_DARKEN`, the maintainer's pick), hue kept. Emission is not touched. The
  Brakiri pods are painted #C8CCB4 directly. Re-measure with a probe if the key light, the ambient default or the tonemap change.
- **Ambient.** `settings.ambient_level` defaults to 0.1 (was 0.3): darker shadow sides, as in the show.
- **Sheen.** `settings.hull_sheen` (0.25, live): `MeshAssets` gives every hull's paint a clear coat (roughness 0.35;
  `StandardMaterial3D.clearcoat`, the livery shader's `sheen`), and `SpaceEnvironment` turns on the sky's reflection
  (radiance 128) while it is above 0. Glass and rocks take none; 0 is the old flat paint.
- **Plating.** The civilians paint no generic staggered grid (seams, tint patchwork, hatches, rivets); T40 draws their
  surfaces per part (§18.30). The fighters keep the grid.

### §18.15 Civilian escort as built (T30, D62, Q36 to Q42)

- **The random civilian.** A spawn and a pool may name `random_civilian`. `ScenarioLoader.resolve_random_civilian(scenario,
  seed)` (Main calls it right after loading, before any pool is built) draws one of the nine hulls from the seed, moves the pool
  to it, gives a Bokmai 1 to 3 pods, and takes a name from the scenario's `civilian_names` for that hull. The name replaces
  `{civilian}` in spawn names, the mission block and the cinematics, and `DialogBook.fill` puts it into the dialog lines;
  scripts read it with `m.filled("{civilian}")`. The menu starts each mission on a fresh seed (`FrontEnd.session_seed`); retry
  keeps it, so the same ship comes back.
- **Flee and resume needed no new native code.** The civilian flies a scenario route (`routes[]`, cruise 120 m/s, waypoints at
  25, 50 and 75 % and 1 km short of NAV BETA) instead of a pilot objective: a passive profile never takes an objective (the
  attack behaviour carries it). The native arbiter already gives retreat (0.85 while a hostile is within the civilian's 3 km or an
  alarm holds) precedence over follow-path (0.5), and follow-path picks up at its current waypoint once retreat scores 0. So
  flee-then-resume is the brains' own per-tick choice; `test_civilian_escort.gd` pins it. Routes through the progress points also
  make the wave triggers reliable: the civilian must pass within 150 m of each to go on, and the triggers use 1 km.
- **Transponder.** Every civilian hull broadcasts to 15 km (`ShipPool.CIVILIAN_BROADCAST_RANGE_M`, the encounters' value), so
  raiders sent from a jump point beyond sensor range find it. A civilian leading a route is not taken for the instructor.
- **Mission actors stay out of the tier.** `MissionStage.register` sets `Ship.tier_exempt` on every ship it knows (the pool
  clears it on parking), and `TierDirector` never demotes such a ship. Without it the civilian, once more than the tier radius
  ahead of the player, was parked in the low-attention tier, and a parked body (hidden, not processing) read as gone to the
  `destroyed` trigger, failing the escort. At most 15 ships, so the tier's savings are untouched.
- **Waves and skipping.** Each wave jumps in 6 to 12 km off the civilian (from its live position) on its own bearing and is
  sent at it with `m.send`. `m.transient(names)` (new) releases a wave's raiders when its step is skipped, so `mission goto`
  leaves no raider behind and the civilian at the step's point. `arrive` waits for all 13 to be gone, then completes `home` if
  ALPHA 2 lives and `escort` (the last primary) ends the mission.
- **Quitting cleanly.** The console's `quit` pauses the tree, silences every player and waits 0.5 s (`QUIT_SETTLE_S`) before
  quitting: a sound stopped in the same frame as the quit kept its playback alive past exit (the "leaked" lines after jump
  arrivals and comms squelches). The comms panel plays nothing once it or the audio has left the tree.

### §18.16 Rock rams by the speed into the rock (T41)

A rock is a sphere nothing moves, so the swept ram rule charged a ship its whole speed. `RamResolver.head_on` now keeps only the
part of the ship's velocity along the rock's outward normal at the contact point (`RamMath.closing_speed`): head-on hits are as
before, a glancing scrape costs its slow closing speed, and Jolt still deflects the ship. Ship-to-ship rams keep the momentum split
of their full relative speed.

### §18.17 Row flight: the flight batch without a gather for native pilots (T31, L1)

A ship whose native pilot commands it from the core's row (M4-T33) is no longer gathered in GDScript. `ScsFlightStep` keeps
each slot's body id, a row-mode flag and the assist and propellant flags (set on change), and `step_core` flies every row-mode
slot that has a live command and an active row straight from the core: the pose from the row, `face_dir_b` from the selection
column (only while braking), gravity from the core's sources. GDScript gathers the other ships, a row ship once when it takes
fresh combat commands, and any row ship whose command the core lost. Outputs are read by slot (`FlightBatch.row_of`). At
`battle` 1000 the flight stage fell from 3.89 to 2.45 ms.

### §18.18 The hit resolver walks candidate bolts only (T32, L2)

`ScsSimCore.hit_bolts` takes the broad phase's hull and rock keys, drops spent bolts and each bolt's pair with its own shooter,
and hands back only the bolts left with a pair (in launch order), their columns, and the columns of the hulls those pairs name.
`HitResolver` no longer reads every bolt's and every hull's columns per tick. The faction test and the narrow phase stay in
GDScript (a couple of pairs a tick in a battle). `last_hit` is described when read. At `battle` 1000 the hit stage fell from
1.30 to 1.01 ms.

### §18.19 The target menu and the radial framework as built (T25, Q26, Q44)

**The target buttons.** A tap (`CombatCommand.target_nearest`) toggles between the nearest and the 2nd nearest enemy
(`TargetCategories.tap_pick`, unknown contacts standing in when no enemy is identified). A hold of `settings.target_hold_s`
gives `UiCommand.target_menu_open`. `target_ahead` and `target_prev` stay actions without a default binding; the wheel
still cycles every target.

**The radial framework** (shared with T46's comms menu):

| Class | Kind | Holds |
|---|---|---|
| `RadialMenu` | pure | the page stack, the highlight, `slice_at` (slice 0 straight up, clockwise; the nearest slice's centre wins, a boundary takes the slice nearer the top, the later one on a tie; under `POINT_THRESHOLD` nothing is pointed at), `has_entry` (the D-pad's and keys' reach) and `arrange`, which puts a "none" entry at `none_slice` |
| `RadialLayout` | pure | the ring vertically centred at one side, slice polygons, spokes, label points, scaled by window height |
| `RadialMenuView` | `CanvasLayer` 45 | draws a `RadialMenu`; hidden and not processing while closed |

A slot is `{label, sub, detail, color, payload}`. The owner feeds `point`, `select` and `back` and decides what a selected
entry does.

**One slice per entry (D90, M8-T24).** A ring has exactly as many equal slices as its page has entries (1 to 8; three are 120
degrees each, five 72): `push` drops empty slots, so an unavailable entry (DOCK with no home dock in range) leaves the ring
rather than leaving a blank, and nothing blank is drawn or pickable. The first entry is at the top and the rest follow
clockwise in page order. "None" (the target menu's second ring) sits straight down on an even ring and on the first slice past
down on an odd one, where the stick pulled straight down also lands, so the other entries stay together in order. A ring of
one is the whole annulus with no spoke. Picks follow the layout: the stick (arrows, mouse) highlights the nearest slice and A
selects; keys 1-8 (`radial_entry_1`..`_8`, keyboard only, fixed in `project.godot` like the other `radial_*` actions, read by
`sample_radial` as `UiCommand.radial_entry`, seeded as held when a menu opens) pick the entry in that place of the page order
at once, as a highlight and select: keys 1 to N on a ring of N, a key past the last does nothing. The D-pad has no effect while
a radial menu is open (maintainer, 2026-11-19): `sample_radial` reads the comms action's keys only
(`InputSource.is_key_pressed`), so D-pad Right neither picks nor closes; B closes on the pad, Ctrl or Escape on the keyboard. The consoles' `pick`/`highlight <n>` take the
index in page order.

**The target menu.** `TargetMenu` (pure) builds the pages from one candidate list: the six categories with counts, then
the nearest eight of one and NONE (maintainer, 2026-11-20). The launch base heads ALLIES while it is a candidate: the node in
`TargetCategories.LAUNCH_BASES` (a station; later a carrier) whose `home_id` is the player's home (the scenario's `player.home`,
or the station whose Cobra bay launched it) is pinned first (`summarise`'s `pinned_id`), counting toward the eight; a mission
with no launch source pins nothing. Keys 1-9 pick a ring of eight and NONE by place. `select` returns `{action: target | waypoint | clear_target | clear_waypoint, id, label,
point}` and closes. `TargetMenuDirector` (a node under `Main`) reads `TargetingController.candidates()` before it pauses
the tree, since a paused marker is not in play, then carries the pick out after it resumes. `Main` calls its `step` only
while it is open, with `InputAdapter.sample_radial`'s command.

**Input while a radial menu is open.** `begin_radial` seeds the menu's select and back from what is held;
`sample_radial` reads the direction pointed (the `radial_*` actions, else the mouse's travel), select, back and Start, and
re-seeds every other edge each tick; `end_radial` re-seeds them once more and holds fire and the left stick (the menu's pointer, M7-T37) over until each
is let go (the stick must be back inside the deadzone; strafe keys are never held over). The right stick is not the menu's: flight is
paused behind it and the stick flies again the tick the menu closes. The `radial_*` actions are in `project.godot` and outside the control profiles, as the menu kit's `ui_*` are.

**Identification.** `TargetCategories.is_identified`: within 5 km, or a broadcast range above 0. An unidentified contact is
grey on the radar (`radar_kernel::plot` flags it from `ident_range_m`; `known_id` exempts a selection already identified),
sits under Unknown, and reads `UNKNOWN` as the target (`HudInput.target_unknown`). `TargetingController.selection_identified`
latches for the player's selection until it changes. `Targetable.role` (ship, civilian, beacon) feeds the categories.

**Waypoints.** `HudWaypoint` holds the pilot's pick and who spoke last. A script's waypoint carries a key that changes when
it is set anew (`mission:<serial>`, `route:NAV n`); `Hud.final_input` lets the director settle the frame's waypoint after
the mission's part. `HudInput.waypoint_id` marks the waypoint's radar contact.

**Subsystems (M10-T18, Q17; by kind since M10-T65, Q60).** Picking an identified capital on a ship ring opens a third ring
instead of targeting it: WHOLE SHIP, then BRIDGE, REACTOR, ENGINES, LAUNCH BAYS, TURRETS, BEAM EMITTERS and MISSILES for the
kinds it has (at most eight slices), each picked at once: a kind, never one part (ENGINES over "3 of 4 working"). A kind aims
at its standing part nearest the pilot, picked again every read, so a lost part or a nearer one moves the aim; with none left the
kind shows destroyed and the aim falls back to the whole ship. `CapitalSubsystems` (pure, `src/targeting/`) lists them from
the ship's `CapitalDamage` (`list`, `parts_of`, `cycled`, `state_text`, `part_label`); `TargetMenu.subsystems_of` is the
director's source (empty for an unidentified hull, so a disguised or far contact gives nothing away); `select` returns
`subsystem` (a kind, "" for the whole ship). `TargetingController.subsystem_key` holds the kind and `subsystem_part` the part
aimed at (cleared when the selection changes; `select_subsystem`, `cycle_subsystem`; `subsystem_next` on a long press of X
(`HoldInteract`, only when no interaction or abort is on offer) or key 9 steps through kinds). `selected_readout()` then carries
`subsystem` and `aim_offset`: the HUD's lead, the target box's subsystem line (kind with its count standing, the part aimed at,
its state and points), its marker on the hull and the ship's auto-track all use `aim_position()`. A part sits at its mount, an
engine's nozzle or a bay's mouth (else its section's box centre), with the rotating pieces at rest, so a turret on the drum is
marked where it sits when the drum is at rest.

**Cost.** Opening: 0.28 ms with 10 candidates, 2.56 ms with 304 (the list is most of it). Closed: nothing per tick.

### §18.20 The target preview as built (T43, Q44)

While the target menu's second ring is open, a panel at the side opposite the ring shows the highlighted entry: its hull as
a turning green wireframe, its name in the IFF colour, class and faction, and a few rows. On the first ring and when the
menu is closed the panel is hidden, its viewport is `UPDATE_DISABLED` and none of its nodes process.

| Class | Kind | Holds |
|---|---|---|
| `FeatureEdges` | pure | a mesh's creases (faces meeting at more than 25 degrees), open borders and edges of three faces or more, as line pairs; vertices within 1 mm weld, so UV seams and hard-normal splits are no border; `line_mesh` makes the `PRIMITIVE_LINES` mesh |
| `FeatureEdgeJob` | pure | the same search worked a slice at a time (`step(budget_usec)`): weld, faces, collect |
| `WireFraming` | pure | the turn (15 degrees a second from yaw 125), the 20 degree elevation, and the orthographic view height that holds the bounding box through a whole turn |
| `TargetPreviewModel` | pure | the panel's content per kind of entry; `FIELDS` lists each kind's rows, so a field is one entry to add or drop |
| `TargetPreviewLayout` | pure | the panel's rectangle (the ring's centre mirrored, scaled with the ring), the drawing's and the hull bar's |
| `WirePreview` | `SubViewport`, own `World3D` | the drawing; the edge cache |
| `TargetPreview` | `CanvasLayer` 45 | the panel; provider `target_preview` |

**The drawing.** Per part of the hull (the hull mesh; a Bokmai's mounted pods from `CargoPods.mounted_parts`) two draws:
the solid mesh in the ground colour, both sides, to fill the depth buffer (`wire_solid.gdshader`), and its feature edges
tested against that depth without writing any (`wire_lines.gdshader`), so lines on the far side are hidden, not dimmed.
Each line is pulled toward the camera by 0.6 % of the hull's radius, in view space, so it wins against the faces it lies
on; the camera is orthographic, so the pull does not move it on screen. The solid mesh is not shrunk along its normals as
first planned: split normals at hard edges would open cracks. Then one quad over the view (`wire_outline.gdshader`) draws
the outline from the depth buffer: where depth bends across a pixel (left + right - 2 x centre) by more than 3 % of the
radius, on the nearer side only. A flat face has no bend however steep, so only steps draw; this closes rounded hulls
(the Saturns' tanks) whose outline has no crease. The viewport has MSAA 4x, a transparent ground and `mesh_lod_threshold`
0, so the solid is the same full mesh the edges were found on.

**Edges are found once per mesh and kept for the session** (`WirePreview._edges`, by the mesh's instance id). The search is
GDScript, about 1 microsecond a triangle: 53 ms for the largest hull in one go. That is several frames, so `WirePreview`
gives it 2 ms a frame (`FeatureEdgeJob`); the outline shows at once and the creases appear when the search ends (4 frames
for a raider, 26 for a Saturn 8). The plan's alternative, an edge file in procgen's output contract, was not needed. The one
part that cannot be sliced is reading the mesh back from the GPU (`Mesh.surface_get_arrays`): 3 to 9 ms, once per mesh.

**Content.** `TargetMenuDirector._sync_preview` runs when the highlight lands on a new slice (never per tick: the game is
paused). The slot's `source` (its `TargetInfo` or objective) and what the list does not carry (`_facts`: the hull's asset
id, the pod count, whether its pilot is attacking the player) go to `TargetPreviewModel`:

| Kind | Title | Second line | Rows | Drawing |
|---|---|---|---|---|
| ship | name, IFF colour | class · faction | hull bar and percent, range, closing speed, cargo pods (a hull with pod mounts) | wireframe |
| beacon | name | `Nav buoy` · faction | range, closing speed | wireframe |
| objective | its actor or id | `Mission objective` | its text, range | its actor's wireframe, or a diamond for a bare place |
| unknown | `UNKNOWN`, grey | `No transponder` | range, closing speed | `NO ID`, no wireframe |
| none | `NONE`, grey | what picking it clears | | nothing |

`ATTACKING YOU` shows over the drawing when the ship's pilot has the player selected and its brain describes an attack
(`attack`, `ram`, or `aggro` in its attack state); a ship that only has the player selected does not count. An unknown
contact gets none of its facts. Closing speed is `TargetingSystem.compute_readout`'s, signed, positive closing.

**Cost (RX 6950 XT, Forward+).** Showing: 9 draw calls (3 in the viewport for a one-part hull) and 0.06 to 0.15 ms of CPU a
frame; the frame rate stays at the 144 Hz cap in the dogfight and in `bench battle 300`. Hidden: nothing.

### §18.21 The focus pull as built (T44)

While a radial menu shows, everything under it (the 3D view and the HUD) goes out of focus over 0.2 s and comes back over 0.2 s
when it closes, so the menu and the target preview are the only sharp things.

| Class | Kind | Holds |
|---|---|---|
| `FocusPull` | pure | progress toward open or closed at 1 per 0.2 s, the smoothstep amount, `at_rest`; a reversal continues from where it is |
| `FocusPullView` | `CanvasLayer` 44 | one full-screen `ColorRect` with `focus_pull.gdshader`: a mip of the screen read with nine taps, and a dim |

`RadialMenuView.set_showing` opens and closes the pull; the view creates it as its own sibling, so it eases back after the view
hides, and each radial menu (the target menu, and the comms menu since T46) carries it. It runs on real frame time, since the tree is
paused: `delta / Engine.time_scale` with process mode always. Layer 44 is above the HUD (40) and the comms panel's subtitles (41) and under the
radial menus and `TargetPreview` (45); the console, debug overlay (50) and pause menu (60) stay sharp. At rest the layer is hidden and
does not process; `settings.target_menu_blur` (0 to 1, default 0.35) scales the radius (up to 3 mip levels) and dim (up to
35 %), and 0 never shows it. T25's fixed 25 % dim is gone. Console: `target_menu.focus`.

**Cost (RX 6950 XT, Forward+).** Open: about 30 more draw calls with the ring and preview (59 to 89 in the dogfight, 102 to 132
in `bench battle 300`), 0.4 to 0.8 ms of GPU, the 144 Hz cap held. Closed: nothing.

### §18.22 The comms menu on the radial framework as built (T46, D54)

D-pad Right (Ctrl) opens the comms menu as a second user of §18.19's framework: the same ring, size and side, T44's focus pull,
and the game paused while it is open.

| Class | Kind | Holds |
|---|---|---|
| `CommsMenu` | pure | a page stack over a `RadialMenu`: `set_root_page`, `open`, `push_page`, `select` (opens an entry's `page`, or returns the entry and closes), `back`, `close`; the wing orders as the first page |
| `CommsMenuDirector` | node under `Main` | pauses on open, owns a `RadialMenuView`, sends the order through `WingDirector.give_order` after resuming, the `comms_menu` provider and the `commsmenu` command |

An entry is `{label, sub?, color?, payload?, page?: {title, entries}}`; a page has one slice per entry and holds at most eight
(M8-T24). The wing orders are listed in the order of their keys: the four of keys 1-4 first (so keys 1-4 mean the same in the ring
as in flight), then DOCK (key 6, left out while no home dock is in range), FORM UP and HOLD POSITION (keys 7 and 8). `Main` calls `adapter.sample_radial` while the comms menu is open,
so the right stick, arrows or mouse point, A selects, B backs (out of the first page it closes), Start hands over to the pause
menu, and the comms key's keyboard edge (Ctrl; `UiCommand.comms_open`, read by `sample_radial`; the opening press is seeded as held)
closes it; D-pad Right does not (M8-T24). The
4 s timer, `comms_pick`/`comms_close` and the adapter's open-menu swallowing are gone: the pad is not read for flight while a radial
menu is open. The target menu and the comms menu refuse to open over each other; a cinematic, a mission's `lock_controls`
or the pilot's death closes the comms menu. A later page of replies is `push_page` (or an entry's `page`); a page with a "none"
entry goes through `RadialMenu.arrange` so "none" takes the down slice (Q44; on an odd ring the first slice past down).

### §18.23 The ram tracker in native (T33, L3)

`ScsRamTracker` keeps what the ram resolver needs between ticks: contacts, windows and one ram per pair per collision. The
rules are §16 D32's, unchanged; the kernel is `native/src/ram_tracker.rs` (engine-free, under the guard test) and the shell is
`native/src/ram_contacts.rs`. The GDScript `RamTracker` is the reference in `tests/fixtures/`, run beside it by `test_ram_tracker`.

| Call (once a tick, in order) | Does |
|---|---|
| `contacts(core, shift, delta)` | Reads Jolt's contacts over the core's rigid hull rows, opens and measures windows, notes the pairs Jolt holds. Returns the hull count, the bodies with no acceleration from the flight step, and the hulls whose ram limits it needs |
| `set_accels`, `land(limits)` | GDScript's answers, only when asked: a hull on its own flight model; the limits of a hull with a measured window. `land` returns the contact rams as columns |
| `swept_pairs(core, delta)` | The broad phase's pairs plus Jolt's, with the columns of just the hulls they name |
| `swept_meeting`, `keep_touching` | Per pair the resolver looks at, as before |
| `end_tick` | Closes the tick |

`swept_pairs` leaves out a pair Jolt does not hold when the swept test is sure to refuse it: the bounding spheres stay apart
(`kernels::ram::clearly_apart`), or the first hull's sphere cannot reach the second's `ram_bounds` (`cannot_reach`, the box read
from the `Damageable` each tick). Both repeat `_sweep_pair`'s first two rejects in 64 bits with a few centimetres of room, so
they only ever drop a pair whose answer is no ram. A fighter inside a carrier's 614 m bounding sphere but away from its hull no
longer reaches GDScript.

The resolver copies no hull columns per tick. It reads the whole columns only on a tick where a contact ram lands or a ship is
near a rock. The shape-by-shape swept test stays in GDScript (about one pair a tick in the battle).

The rocks' grid (`sweep_cells.rs`, also the hit resolver's): a look walks only between a level's lowest and highest held cell; a
kept grid marks its held cells and lists a sparse level's hulls by x range; only pairs that pass the sphere test are sorted. The
pairs, their order and the work count `visited` are unchanged.

At `battle` 1000 the ram stage fell from 0.58 to 0.23 ms and the hit stage from 1.01 to 0.93 ms. What is left of the ram stage
is mostly the contact read: two engine calls a rigid hull.

### §18.24 The core's sync without per-row allocations (T35, L8 and L9)

The first sync (`ScsSimCore.sync_in`) builds the tick's rows. Until T35 it allocated per row and hashed every id with the
default hasher; now it copies blocks and numbers. Results are unchanged: the same rows in the same order, the recorded
fixtures hold.

| Part | Before | Now |
|---|---|---|
| Names | A lowered `String` cloned per row per sync, a `GString` beside it; names matched by string compare | A row carries `name_ids` (a `u32`); `Rows.names` is a shared `NameTable` (`rows.rs`). A wanted name is looked up once, then numbers are compared. Display names are ids too (`row_name_ids`), resolved only when asked |
| Lookups (`index_rows`) | A fresh map of ranks over every member, three default-hashed maps, a sort of every `(id, row)` pair | The rank is a column beside the rows; the maps use `IdHasher` (`IdMap`, `IdSet` in `row_commands.rs`); the rocks' and mines' pairs are sorted once and merged in (`Rows::index_ids_around`) |
| Rocks and mines | Every column pushed per static per sync | One ready block, built in `set_statics`, appended whole (`Rows::extend_from`) |
| Tier rows | Pushed row by row with a name clone | Appended column by column (`TierRows::append_to`) |
| Activity | A hull with no active marker asked four to seven engine calls every tick | Asked only when its body is touched or first seen, as the markers are since M4-T35b |
| The job's snapshot | `Rows` and `Bolts` cloned whole (new columns each tick) | `clone_from` copies into the columns the snapshot holds |
| `snapshot` | A `StringName` and a `GString` made per row per call | Both columns kept and handed out as copies; made again only when a row's faction or name changed |
| Events (L9) | `note_hull` and `note_selection` walked every member | Members listed by body (`members_by_body`, rebuilt in `set_members`), found by binary search |

Rules that follow from it:

- **Name ids are private to one table.** Compare a row's `name_ids` only with an id from the same rows' table
  (`Rows::name_id`). Id 0 is the empty name and matches nothing. A job's snapshot holds the table its rows were made with.
- **Names are dropped, never renumbered in place.** When the tables hold more than twice the bodies plus 256 names,
  `compact_names` rebuilds them at the start of a first sync, where the rows are made again anyway.
- **The id-hashed maps have no order.** Nothing may iterate `row_of_id`, `touched`, `latest_target` or the tier's `by_body`
  for a result.
- **A hull's activity needs its events.** The core hears a body hidden or shown and a hull destroyed or restored
  (`SimCore._watch`). Code that changes a hull's `destroyed` flag or a body's `process_mode` without one of those must call
  `ContactScan.touch(body)`.
- **The scan's GDScript face is unchanged.** `snapshot` still returns faction names, not indices: `ContactScan` and its
  tests keep their columns, and the kept column removes the per-call cost that indices would have.
- `latest_target` keeps a selection only for a member or a tier row; `set_members` drops the rest.

Readouts: `core.core_sync_us`, `core.snapshot_us`, `core.select_us`; `ScsSimCore.sync_parts_us()` splits the sync into the
tier's step, the bodies, the statics, the tier rows and the lookups. A bench's `summary.json` has their means under `core`.

At `battle` 1000 the native sync fell from 0.72 to 0.26 ms a tick and the tick median from 6.73 to 5.9 ms. What is left of the
sync is the bodies' pose and velocity reads (three engine calls a body in play) and the tier's own step.

### §18.25 The radar's dot buffers filled natively (T34, L5)

The radar's plot has been native since M4-T23; T34 moves the painter's per-contact loop after it.

```
RadarModel.plot            ScsRadarPlot.plot: order, ids, points, ranges, colours, rims, unit points, stalks
RadarModel.dot_buffers     ScsRadarPlot.dot_buffers: plain, rim and backing multimesh buffers (radar_kernel::fill_dots)
HudPainter._draw_radar     hands the three buffers to their multimeshes whole; draws the stalks, selection, waypoint
```

- **Buffers come sized for their multimesh.** The painter passes the multimeshes' instance counts; `grown_capacity` keeps
  the size while the dots fit, else doubles or takes the count, and `0` for no dots. The painter sets `instance_count` only
  when it differs and hands the buffer to `RenderingServer.multimesh_set_buffer` with no `resize` or `slice`.
- **Screen placement is native.** `fill_dots` places each unit point on the surface's radar (`centre`, `radius_px`), so the
  painter keeps no per-contact array. The selection and the waypoint diamond are one transform of one point each; the stalks
  are still one transform of the plot's stalk units.
- **`RadarPlot.factions` is built when read** (tests, `to_dots`): `RadarModel.plot` binds the order, the contacts' faction
  indices and the names, and nothing builds the list per frame.
- **The kernel stays engine-free.** `radar_kernel.rs` takes `Vector2` and `Color` builtins beside `Basis` and `Vector3`; the
  guard test lists them.

Readouts: `hud.radar_plot_us` and `hud.radar_paint_us` (smoothed over about twenty frames). At `battle` 1000 the plot call fell
from about 350 to about 100 us a frame and the paint from about 400 to about 110 us.

### §18.26 Flashes and shot sounds culled by range, the flash ring (T37, L6 and L7)

```
ShotCull                 FLASH_RANGE_M 2500, SOUND_RANGE_M 3000; listener(node) = the camera; within(from, at, range)
MuzzleFlashPool.trigger  skips (and counts in `culled`) a flash whose ship is beyond FLASH_RANGE_M of the camera
AudioDirector.play_shot  skips (`shots_culled`) a gun or turret shot beyond SOUND_RANGE_M; takes no voice
MuzzleFlashPool          a ring of CAPACITY slots: head, span, dead slots until the head passes, `_lit` counter
```

- **Why those ranges.** A 1.2 m flash is under a pixel past 2.5 km and its light reaches 10 m; a shot is more than 40 dB down
  past 3 km (inverse distance, 60 m unit size, a 6 km `max_distance` before). Near the player nothing changes. With no
  camera nothing is culled.
- **The ring.** Flashes start in time order, so the oldest are at the head. Full: the head's flash ends and the slot is
  reused; no `remove_at(0)` on four arrays. A flash ended mid-ring (`clear_for`, a ship that left play) leaves a dead slot
  that the head skips later. A flash's age is the pool's clock less its birth, so the pass does not write an age per flash.
  The light cap reads the `_lit` counter, not a scan of the emitters.
- **L7 was done by T19 and T28.** The engine nodes are walked only for granted voices (`engine_frame_work`), the re-rank asks the
  core for ships near the listener; `test_a_frames_engine_work_follows_the_voices_not_the_ships` and `test_engine_voices` pin it.

Readouts: `frame.flashes_culled`, `audio.shots_culled`; the pool's `advance_work` (the ring's span) and `started`/`culled`.

### §18.27 The pause backdrop as built (T42)

```
PauseOrbitPath.create(chase_distance, hull_radius)   radius = max(1.3 x chase distance, 2 x hull radius)
  position_at(phase)   (r sin a, 0.36 r sin 2a, r cos a), a = 2 pi phase: a circle that rises and dips twice, ship-local
  look_at_at(phase)    a point 0.12 r ahead of the ship, pushed 0.22 r to the camera's left (the ship frames right)
CameraRig.start_backdrop(loop_s, hull_radius)   cinematic camera, process mode always, blend 1 s from the view in use
CameraRig.stop_backdrop()                       back to the mode left, chase snapped; chosen_mode() = the mode that comes back
Main                pause_menu.opened -> start (if settings.pause_backdrop), resumed -> stop; the HUD hides while it runs
```

The path is pure and ship-local; every frame the rig puts the camera on the ship's interpolated pose times it, so it needs no
state that a rebase could move (the world is paused anyway). The phase advances on the frame's `delta`. The radial menus do not
start it. A shot playing, no ship or the setting off leave the still frame.

### §18.28 The start screen and the settings groups as built (T45)

```
FrontEnd root list   New game | Load game (disabled, tooltip) | Free flight | Settings | Quit; show_pad = show_right = false
NewGameSelect        missions of MissionCatalog, then SCENES (combat_sandbox, dogfight, instructor_route, ship_showcase);
                     scene text = "description" in data/scenarios/<id>.json; chosen -> mission or sandbox request
MenuScreen           show_pad, show_right (the frame hides those panels); push_requested(page) (the frame pushes it)
MenuFrame            _apply_layout(): panels per top page; right panel hidden -> Detail label under the list (detail_text())
SettingsSchema.GROUPS  gameplay (game, flight) | controls | camera_hud (camera, hud) | video (graphics) | audio
MenuScreens          settings() -> SettingsGroupsScreen; settings_screen(group) -> SettingsScreen; controls() -> ControlsScreen
PauseMenu            Resume | Restart | Settings | Quit to menu; Settings pushes the same SettingsGroupsScreen
```

Both hosts push one `SettingsGroupsScreen`; choosing a group emits `push_requested` with its page, so the pause menu and the
front end share the five groups with no code of their own. Controls opens `ControlsScreen`, whose list ends with "Sensitivity
and deadzones..." pushing the `controls` category's `SettingsScreen`. A test fails when a menu entry falls in no group.

### §18.29 The smaller performance items and the constants table (T36, L12 and L13)

```
ScsSimCore.bolt_quarantine(buffer, last, forward) -> [buffer with the new-occupant slots collapsed, count]   (bolt_kernels::quarantine)
ScsSimCore.constants() -> { "Class.CONST[@module][#size]": value }                                             (constants.rs)
tests/unit/test_native_constants.gd   every entry equals its GDScript twin
```

`BoltSlotQuarantine` keeps its last buffers and calls the kernel; the pass over the slots (a rule of the previous frame's
place, basis and move) is native, computed in 64 bits over the 32-bit rows in the GDScript's order so the draw is unchanged.
Constants a native file copies from GDScript are `pub` and listed in `constants.rs`; adding a mirrored constant means adding it
there. Smaller changes: the tier prunes only when the removal count changed, `AiContext`'s wing setters ignore an equal value
(so the wing director's per-tick assignment no longer pushes every member to native), the far flashes upload once per frame, the
HUD silhouettes are cached, one driver registers the `ai` console entries, `group_levels` is filled in place and the
core-attached contact view carries the broadcast reach.

### §18.30 Civilian surfaces drawn per part, and the texture detail setting (T40)

```
tools/procgen/core/seams.py     Feature (Cut, Spoke, Hoop, Path, Hatch, Plates), SeamLayout, Relief
tools/procgen/parts/layouts.py  saturn(), saturn_engine(k), skylark(), narn(), centauri(), brakiri(), brakiri_pod()
Part.seams -> HullPart.seams -> TexturedPart.seams -> Atlas.part_seams -> bake_maps (albedo, normal, ORM)
manifest mesh.surfaces[].detail.low = { albedo, normal, orm }      settings.texture_detail low | high
```

- **Features, not a grid.** A part carries a `SeamLayout`: features in the part's own frame, each a distance on the surface
  (a plane's cut, a seam along or round a barrel, a circle, a polyline, a hatch with optional louvres, plating). The layout
  keeps the frame it was drawn in and is transformed with the part, so placed, turned and mirrored copies need no second
  description. The baker asks it per texel for relief (into the normal map), seam cover (darker paint, rougher), and each
  plate's tone and roughness shift. A seam is 2.2 texels wide (`SEAM_TEXELS`), so it is as thin as each hull's atlas allows.
- **The finish (M10 Q69, T73).** A layout is drawn at full size; the bake wears it at the style's shares
  (`Style.seam_depth`, `seam_width`, `textures.worn_seams`): every groove that share as deep and as wide, ribs and paint-only
  plating as drawn, and the generic grid's grooves, hatches and lines alike. A new style takes the Hyperion's finish by default
  (`styles.SEAM_DEPTH_SHARE` 0.22, `SEAM_WIDTH_SHARE` 0.6, line darkness `SEAM_LINE_DARKNESS` 0.89); the hulls built before Q69
  pin full shares (`styles.LEGACY_SEAMS`, and `LEGACY_LINE_DARKNESS` 0.55 where a style relied on the old default) until T74.
- **Plating.** `Plates` cuts fields into rectangles by rounds of uneven splits (never under `min_m`), hashed from the seed:
  mixed sizes, no rows, no stagger. A plate's tone is a share of the paint's own value, so base colours stay T39's. Plating
  mirrors across the part's centre plane. `scatter` draws only a share of the plates, standing proud (hatches).
- **Levels.** A feature is major (1), full (2: the references' seam density, hatches, ribs, louvres) or plating (3). A civilian
  hull is baked twice from the same atlas: the full set (`<id>_albedo.png` ...) with every level, and the low set
  (`<id>_albedo_low.png`, `_normal_low`, `_orm_low`) with the major features alone. The emissive map and the mesh are shared.
  A model without layouts (the turrets) has one set.
- **The setting.** `settings.texture_detail` ("Texture detail" since M7-T24, `high` by default, in the Video group) picks the set
  for every ship, and for the station's hull (M7-T24, §20.6). The loading is general: `MeshAssets.map_file` reads a surface's `detail` entry, a hull written with one
  set ignores the setting, and the paint, livery and glass materials all take their maps through it. Only the civilians
  have both sets so far; the Starfury, the raider and later hulls join when their generator passes `detail_levels`.
  Materials with a second set are remembered and take the other set's maps when the setting changes, so it is live and
  every copy still shares one material. Only the set in use is loaded.
- **The generic grid.** `Atlas.grid` (on by default: fighters, props, rocks) replaces the styles' `panel_grid` switch; the
  civilian writers pass it off and compute no `plating_for`.
- **Cost.** No triangles and no change to video memory (one set is bound); three more PNGs a hull on disk and a second bake
  (a Saturn builds in about 60 s instead of 40 s).

### §18.31 The settings and controls menus and the audio buses as built (T03, T04)

```
SettingsSchema        every entry has a category; `menu: false` hides debug and tuning switches (test: no entry without one)
SettingsMenuModel     pure: a toggle, slider or option list per entry, unsaved rows marked `*`
SettingsScreen        Apply, Revert, Defaults, Back -> Settings.save, revert, reset; the entry's description on the right
ControlsModel         pure: the profile list (built-in and saved) and each action's bindings (InputAdapter.ACTIONS only)
BindingCapture        pure: the next pad button, stick direction, key or mouse button is the binding; B, Esc or 6 s cancels
ControlsScreen        profile picker, add | replace | unbind, save as; every refusal from ControlProfiles shown with its reason
default_bus_layout    Master -> SFX, UI, Comms; AudioBuses applies master_volume, sfx_volume, ui_volume, comms_volume live
```

- **One page per group.** T45 (§18.28) opens a `SettingsScreen` per group instead of one long page; the model and the
  screen are unchanged.
- **A press binds and does nothing else.** While the controls page waits, the press is swallowed; after a bind B has a
  0.35 s grace, so the pause action from the same press does not close the page. `MenuScreen.back_step` lets B step back
  inside the page before it leaves it.
- **`ui_*` stay.** Only `InputAdapter.ACTIONS` are listed and applied, so no change the page makes can unbind the menus.
- **Buses.** Menu sounds play on UI, the radio squelches on Comms, everything in the world on SFX.

### §18.32 The sound pass as built (T18, T19, T28, D60)

```
tools/procgen/assets/sfx_combat.py   pulse_fire, raider_fire, turret_fire, hit_hull, explosion, main_burst, rcs_burst
tools/procgen/core/audio.py          fm, hold_and_cut, hold_and_release, shaped_periodic_noise
src/audio/engine_voices.gd           EngineVoices, pure: which pod and jet cluster sounds, the cap, the envelopes
native/src/voice_kernels.rs, voice_rows.rs   ScsSimCore.ships_near(centre, radius): rigid ships near a point, nearest first
```

- **Guns and impacts (T18).** A click, then an FM cluster held flat and cut (`pulse_fire` 105 ms, `raider_fire` 150 ms,
  lower and buzzier); `hit_hull` is FM whose brightness dies faster than its level. All are designed at the written
  reference's frequencies and played at a quarter of them (`GUN_PITCH`, M3's register). The Python tests pin length, the
  flat hold, constant pitch, the energy band and the inharmonic partials.
- **Engines (T19).** The old loops are gone. `main_burst` and `rcs_burst` are seamless noise loops with nothing to speak of
  below 300 Hz. Every ship has a voice per pod at the nozzle that fires harder; the player's ship also has one per RCS
  cluster (jets grouped by their side of the centre of mass). `engine_voice_cap` (24) grants the player's voices first,
  then whole ships nearest first within 1.5 km; the frame touches only granted voices.
- **The re-rank (T28).** Four times a second the director asks the core for the ships near the listener and offers them
  until the cap is spent, so its work follows the ships in earshot, not the ships in play. The rows are the tick's, so a
  candidate's node is checked before it is offered. Without a core only the player's voices sound.
- **Our own gun (M10-T87, Q82; approved by the maintainer's A/B).** `tools/procgen/assets/sfx_gun.py` makes the Starfury's
  shot as noise shaped by level maps (`audio.spectral_noise`: 14 bands under 2 kHz, the top 2.5-11 kHz finer), a sparkle of
  short sine grains and a faint ping, fitted with `tools/procgen/core/sound_match.py` (log-mel similarity, the top in the
  middle, loudness envelope correlation, audible length) against the local reference clip. `sfx_combat` builds it as
  `pulse_fire` and its family by `sfx_gun.WEAPONS`: `raider_fire` +3 semitones, `turret_fire`, `gun_light`, `gun_medium`,
  `gun_railgun`, `gun_heavy` pitched down and lengthened; `interceptor_fire` is the old light turret pulse, kept for the
  batteries. `GunSounds` maps a weapon to its shot (particle cannons, beams, missiles: none); `CapitalGuns.shot_fired` and the
  grid's `StationGrid.SOUND_NAME` feed it. In play a ship's (a turret's, a grid mount's) next shot fades its last tail out in
  40 ms (`ShotTails`; `AudioDirector.play_shot(..., owner)`), so each holds at most two voices; every shot is ±4 % off pitch.
- **Culling (T37)** is §18.26.
- **One loudness reference and the mix (M8-T12).** Every generated sound is written at -20 LUFS (BS.1770 K-weighting, 50 ms
  blocks every 12.5 ms, gated at -70 LUFS and 10 LU under; a loop read circularly), never above -1 dBFS:
  `tools/procgen/core/loudness.py`, `write_sound_set` for all three sets. `SoundMix` (`src/audio/sound_mix.gd`) is the one table
  of levels against it and of the unit sizes; `AudioDirector.play`, `play_ui`/`play_comms`, the engines and the jump vortex add
  its level, and a caller's `volume_db` is only a variation (the grid's kinds, a buoy's smaller blast). Master ends in an
  `AudioEffectHardLimiter` at -0.5 dBFS; `state audio` reads `master_peak_db` and `sfx_peak_db`.
- **The engines' steady level (M8-T12).** A voice's envelope only places the sound; a ship's loudness is its group level, one for
  its pods (following its strongest pod's demand, 30 ms attack, 80 ms release) and one for its jets (strongest cluster, 40 ms
  attack, the jets' own release), and each voice plays the group level times its share of the group's power
  (`EngineVoices.gain`). Pods starting, stopping, overlapping or trading load at one throttle move the sound about the ship, not
  its level. Same cost as before: one unit per granted voice, plus one per voiced ship.

### §18.34 Compact menus and the pause menu's Quit as built (M7-T31)

```
MenuScreen.compact    the frame sizes every box to what the page shows: the start screen, New game, Free flight, the pause list
                      and ConfirmScreen are compact; Settings, Controls and the debrief keep the filled layout
MenuFrame             _apply_compact_layout / _apply_filled_layout; COMPACT_WIDTH (options box), COMPACT_RIGHT_WIDTH;
                      _sync_visibility(): a compact page shows no empty right panel, detail line or message
PadDiagram.set_min_width  the compact pause list's pad box is docked to the lower left corner (the margins' distance), the diagram
                      at its drawn size, shrinking in a small window so it never meets the options box; the objectives box sits
                      top aligned right of the left column and narrows down to 160 px
ConfirmScreen         "Quit to desktop?" with No (first, focused) and Yes; B and No step back, Yes emits `confirmed`
PauseMenu             Resume | Restart | Settings | Quit to menu | Quit to desktop; `quit_game` Callable (unset: get_tree().quit())
```

A compact page's description (New game's briefing or scene text, Free flight's note) sits in the right box (`MenuScreen.wide_right`: it takes
all the width from the 24 px gap to the right margin), top aligned beside the options box, as tall as its text; a longer text stops at the window's height and scrolls (`ObjectivesPanel.set_fit_content(fit,
max_height)`). `MenuFrame.detail_text()` still returns the page's own text for tests and the console. The options list is as tall as its buttons (its scroll container stops scrolling) unless the window cannot hold it. The UI is
not scaled with the window (no stretch mode), so at 4K a compact menu is small at the top left, as every menu already was.

### §18.33 Tests and CI as built (T38, L14)

`TestSteps` (`tests/fixtures/test_steps.gd`, §12) holds the steps the scene tests share. `scripts/run_tests.sh` has four tiers:
`--quick` (iteration, not a gate), `--standard` (the gate and CI: the slow files, no balance tests), `--balance` and `--full`.
Each starts with the import, since the compile check and GUT know a new `class_name` only after it (T20). The smoke runs go
through `main_run` in `scripts/lib_tests.sh`; the lock files and their order are in `scripts/godot_lock.sh`. CI runs the Python tests in a job of
their own and the GUT files in three shards, with `assets/generated` cached on a hash of `tools/procgen`.



## 21. The tutorial vertical slice (M8)

M8 as built (tasks T01 to T34 in `docs/milestones/m8-tutorial-vertical-slice.md`, decisions D79 to D90 there). The game's first
mission, the tutorial (D79), and what it needed, plus the items carried from M7 and a few features the maintainer added on the way.
This chapter holds the parts that are new systems; the rest went into the section of the system it changed, listed here.

- **The tutorial (D79, T01, T05, T33):** §21.3. Two ships fly until the raid (the instructor and the player, T33); at the alarm the
  whole wing launches in play and the player commands a flight of two wingmen. The raid is six raiders through the gate, then the
  strike carrier with eight more (settled before T05). The course remark, the qualification and `Career` are §21.3's.
- **Control checks (D80, T04):** §21.5.
- **Launches (D81, T02, T03, T30):** the sawtooth doors and the squadron launch are §20.2 (`SquadronLaunch`, `launch squadron`);
  T30 cut every launch into short takes from shot pools (§20.2, "Camera variety and the quicker hand-off").
- **Docking, repair and relaunch (D82, T06, T31):** §21.1, with home docks and the roll match before the mouth.
- **The raider capitals (D83, T07, T08, T09, T27):** the strike carrier (M10-T19, merged by T07) is §19.18, with the jump drive's
  recharge and the retreat rules (T08). The civilian escort's three waves all ride strike carriers. **The Raider Battle Wagon
  (T09) was removed by T27** (not from the show, and its source image's creator would not want it used this way): no hull, no
  missile racks, no `transit wagon`; D83's lines about it are history.
- **Approach cues and the gate at speed (D84, T18):** §20.5 (`ApproachCue`) and §19.10 ("At speed"); the gate jump's takes (T29)
  and the hold-X abort for every autopilot (T32, `AutopilotAbort`) are §19.10 too.
- **Flights of three and the hold-fire orders (D85, T19):** §21.2. Wingmen closing gaps after losses (T13) is §20.12.
- **GPU memory on the overlay (D86, T20):** `VramReading` (§3 layout, the `render` provider in §6.4).
- **Fonts (D87, T21):** `GameFonts` and `src/ui/game_theme.tres` (§18.2's layout); the console keeps a monospace font.
- **Gamepad detection (D88, T22):** the cause was the pad's receiver, not the game (D88); the `Joypads` autoload, its toasts and
  `joypads` are in §6.1 ("Which pads the game sees").
- **The escort's own system (D89, T23, T26):** Gamma Leporis, no station and no nebula (§7.5, "A system's sky"); the escort's longer
  route and Control's brief (T26) are mission data.
- **Radial menus fit their entries (D90, T24):** §18.19 ("One slice per entry") and §18.22; Babylon 5's comms page (T34,
  `StationCommands`) is §20.3 ("Control's orders").
- **Smaller items:** the interceptor muzzle (T10, §20.3), the cargo bay's flicker (T11, the section skirts in the generator,
  §20.7), the audio rework (T12, one loudness reference and the engines' steady level, §18.32), the bench in an export (T14,
  `BenchPaths`, §17.1), free flight's three encounter switches (T28, §18.12), the Linux release build (T15, `scripts/build_release.sh`
  and `release_smoke.sh`, §21.6). T25 found no frame-rate regression (a measuring mistake: `wait` counts ticks).
- **Shot lengths (maintainer, 2026-11-19):** every cinematic camera angle lasts 1 s to under 3 s, up to 5 s for a take flagged
  `feature`; the launch, gate and docking pools never repeat a take back to back (`ShotPool`, `ShotSequencer`;
  `test_cinematic_shot_lengths` reads every shot in the data).
- **No same angle after a cut (maintainer, 2026-12-03):** a cut never lands on the same or nearly the same camera angle as
  the shot before it, even from a different take: consecutive shots differ clearly in camera position and direction. Applies to
  every cinematic sequence (launches, docking, gates, missions). **The margin** (`src/camera/cut_angle.gd`, M10-T100): the view
  turns at least 30 degrees (`TURN_DEG`) **and** the camera moves at least half the nearer camera's distance to the subject
  (`MOVE_SHARE`, about 30 degrees round it), the subject being the ship when it is in the new view's picture, else the point the
  view aims at. So a pull-back along the same line, a turn on the spot and a few degrees round the ship are all the same angle.
  Each picker places a candidate take's opening pose against the camera on screen and plays only one on a new angle, across stage
  boundaries too (a cut from the pilot's own camera in free flight is exempt: it is no shot; from the free camera under an
  autopilot it is not, Q136: `CameraRig.view_before_cut`, measured where the pilot has turned it); the rule gives way only
  when no take of the stage
  (the gate: of the slice) keeps it, and it outranks the clearance test: `ShotSequencer` (docking), `GateShotDirector` (run-in, arrival, hold; the arrival
  side's first take is another place and exempt) and `LaunchDirector` (another variant of the cut's phase, a filler on a new
  angle first). `CameraRig.cuts` (`CutLog`) logs every cut with the views either side (`set camera.cut_log true` prints them,
  `set camera.cut_frames <dir>` saves the frames either side for review sheets); `test_shot_sequencer` (the margin, a toy pool's
  refusal, docking on a stand-in lane over many seeds), `test_gate_shots` (eight jumps), `test_launch_bay` (four seeded launches)
  and `test_docking` assert no logged cut is within it.
- **No camera in the inner void (maintainer, 2026-12-03):** no cinematic camera ever stands in the void behind the docking bay's
  inner doors, the hidden space where ships are loaded and unloaded. `BayVoid.take_enters` checks a take's camera over its length
  (the ship flying on) against `StationAirlock.holds`; the docking director sets it as `ShotSequencer.barred`, a rule no fallback
  relaxes; while the ship is in the void the takes film the bay from outside or the doors from the tunnel. `test_no_camera_in_void`
  checks every pool (docking, departure, Cobra launch) and cut sequences on a stand-in lane, `test_launch_by_hull` every frame.
- §21.4 has the measurements (T16).

### §21.1 Docking for repair and relaunch (D82, T06)

```
src/world/docking_director.gd    DockingDirector (Main's child, priority -44): the visits, the bay's `dock` interaction, the
                                 player's autopilot, the wingmen's docking pilot, repair, relaunch; command and provider `dock`
src/world/dock_visit.gd          DockVisit (pure): one ship's visit as a state (approach, lane, inside, repair, relaunch, launching,
                                 undock: out by the docking bay, M10-T100)
src/world/docking_bay_fit.gd     DockingBayFit (pure, M10-T100): the bay's size rule per hull and how each hull launches
src/world/docking_bay_launch.gd  DockingBayLaunch (pure, M10-T100): the start in the void, the hand-over point, the oversize start
src/world/dock_autopilot.gd      DockAutopilot (pure): the approach to the lane and the flight along it, one FlightCommand a tick
src/world/dock_keep_out.gd       DockKeepOut (pure): the station's solids near the bay as boxes, the next clear point toward the lane
src/world/dock_repair.gd         DockRepair (pure): the time in the bay from the hull, charge and reaction mass missing
src/ship/stopping_distance.gd    StoppingDistance (pure): stopping distance and the speed that still stops in a distance (shared with D84)
assets/ai/docking.tres           the docking pilot's profile: a route and nothing else (no attack, evade or retreat)
data/station/docking.json        speeds, the corridor, the keep-out boxes, the repair's times, the wingmen's hull threshold, the
                                 offer's threshold and line, the relaunch bay, the shots
data/scenarios/station_dock.json the player 1.2 km off the bay with two wingmen, all with `home: "babylon5"`
```

- **The interaction.** `DockingDirector` fills the docking bay's `TargetInteraction` (§20.5): its action is `start_player`, offered
  while the player has no visit. The reach stays `Station.BAY_REACH_M` (2 km). The cargo bay's `cargo` is still a placeholder.
- **The player's way in.** `Main.controls_locked()` holds while a visit runs, and `step_player` gives the tick's command (after the
  gate's, before the launch's). **Approach:** `DockKeepOut.next_target` in the station's frame: the goal is the lane's line
  `join_out_m` (400 m) off the mouth; the boxes (the drum and the spine, in the station's frame: the drum's pivot is 1000 m forward of the
  station's middle, so the mouth is at z -3519.6 and the ring round it lies inside the drum's box) grown by `clear_m` block lines,
  their corners grown by `via_m` are turning points with their shortest clear way to the goal worked out once (Dijkstra), and a ship
  inside a grown box is sent straight out of it. `DockAutopilot.approach` closes on the target no faster than `approach_mps` and
  than `StoppingDistance.speed_for_mps` on the mains allows, so a ship handed over at any speed is first braked (the nose turns
  onto the velocity error above 30 m/s). **Lane:** once within `corridor_m` of the line, slower than `join_max_mps` and with the
  tunnel free, `DockAutopilot.lane` holds the nose on the axis and flies every thruster: `lane_mps` to the mouth, `inner_mps`
  inside, and never faster than the retros can stop it short of the inner doors until they stand open (then short of the lane's
  end in the void). The doors are asked and let go as the traffic's ships do it (§20.4), and the ship is `inside_station` in the void.
- **Follow-ups (maintainer, 2026-11-18).** *Repair times:* an AI wingman waits a fixed `repair.wingman_s` (30 s) inside; the
  player waits `repair.player_s` (0): docked, it is restored and handed to a Cobra bay in the same tick, so the docking's
  shots run straight into the launch's (`dock_wait` plays only while no arm can take the ship). This replaces the
  damage-scaled clock below. *AI flights:* `_watch_wing` goes through every wing, so Babylon 5's own flights (M8-T19) dock
  by themselves below the threshold with their home in range; a flight's lead first hands the flight to its first wingman
  (`WingDirector.hand_lead`) and docks as one of its wingmen, so the flight flies on and its place is kept. *The evasion's
  leash:* `AiContext.leash_m` (the flights' cohesion distance, 2.5 km, for an AI flight's wingmen and a wing told to form
  up; `ScsBrains.set_leash`) makes `BehaviourEvade` and the native `EvadeState` ride their jinks on a course back toward the
  lead (its row, else the wing's link; the lead's velocity plus 150 m/s toward it) once the ship is past the leash, until it
  is within half of it, so a chaser is drawn into the wing's guns instead of dragging the wingman off. An evasion with a leash
  also keeps off its wingmates (`FormationState::kept_apart`, `BehaviourFormation.keep_apart`): it jinks among its wing now,
  where before it drifted off. With no leash the arithmetic is untouched (parity recordings unchanged; `test_brain_think_parity` flies the leashed twins).
- **Inside.** When the doors have shut the ship leaves play: hidden, no collision layers, `custom_integrator`, `clamped`,
  `inside_station` (M7-T62), held at the lane's end against the station each tick, so a rebase moves it with the station. The
  repair clock is `DockRepair.time_s` of what it came in with (`base_s` + `hull_s` x hull missing + `rearm_s` x charge missing +
  `refuel_s` x reaction mass missing, at most `max_s`); when it ends the hull and its damage zones are restored, the cannon's
  gate and capacitor reset and the tank filled. There are no missiles in the game yet: their reload joins here when they exist.
- **Relaunch.** The ship is given back its layers and handed to `LaunchDirector`: `launch_player(wing, door, false)` for the
  player (the launch's own camera, skip, hand-off and burn), `launch_ships` for a wingman; the arm in `relaunch`, else the next
  arm that is not launching, tried every `retry_s`; after `give_up_s` the ship is put off the bow at rest instead.
- **By hull (M10-T100, Q122).** Only Starfuries and Thunderbolts (the catalogue's `wing` hulls) relaunch from a Cobra bay. Any
  other hull leaves by the docking bay (`UNDOCK`): it lies in the void nose out, wholly behind the inner doors
  (`DockingBayLaunch.start_pose`), waits while the tunnel is taken (it claims the bay meanwhile, so the traffic starts nothing),
  asks the doors open, flies the lane out at `inner_mps` then `lane_mps` turning with the drum while any of it is in the mouth,
  lets the doors go once its stern is past them and is handed back 300 m out. **Size rule** (`DockingBayFit`, the one source):
  a hull's collision shapes seen from ahead, lying level, stay 2 m inside the manifest's `main_docking_bay_opening` (folded
  for a craft that folds for the station) and it lies wholly in the void with 10 m to spare at each end; a hull that fits only
  level (the Sentri, the Panama) is rolled to the drum's top or bottom, never its sides; a bigger hull (the Saturns, the Bokmai)
  may not dock: the bay's dock interaction and Control's repair offer are not offered to it, so nothing shows on the HUD (Q124:
  an expected case, not an error); `dock player` still answers why (`player_refusal`). A long hull stops deep enough for the
  doors to shut behind it (`stop_depth`). **Free flight** from the front end (`Main.start_by_hull`) starts, and respawns, with
  the hull's launch (`Main.start_with_hull_launch`): a Cobra bay (the `relaunch` arm, no wingmen), the docking bay, or off the
  docking sphere for an oversize hull (`docking.json` `outside_start`: 1.5 km off the mouth, 1.2 km aside, 300 m toward the
  spine, nose on the mouth, clear of the lanes and waiting points). The pause menu's change of ship stays in place.
- **Camera and skip.** T06's three fixed shots (`dock_approach`, `dock_entry`, `dock_wait`) were replaced by T31's takes (the
  last bullet of this section). `Main`'s shot skip (A or Start) calls `skip`: to the bay,
  then to the end of the repair, then the launch's own skip. With no shot on screen (the way to the lane, the way out past the
  mouth) A alone does the same (Q136, `skip_offered`); Start pauses there.
  A visit that has not reached the bay in `timeout_s` jumps there too.
- **Cancel.** `dock cancel` (and a respawn, whatever the state) ends a visit; from the console only while the ship is outside
  the inner doors.
- **Home docks (maintainer, 2026-11-18).** Every fighter docks only at its own home: `Combatant.home` is a dock's id, a
  station's (`Station.home_id`, `babylon5`) or its parent capital ship's name, &"" for none. It comes from the scenario
  (`home` on the player, on a wing for its members, or on a spawn, whose own word stands: `"none"` assigns it to nothing;
  `ScenarioLoader`, `home_set`), from a launch out of a station's Cobra bays (`LaunchDirector._start`; a station wing's and the
  launched player's wing get it too), or with the wing's on a replenish (`WingDirector.give_home`); the pool clears it. A dock
  is any `NavPoint` whose interaction is `dock` (`NavPoint.DOCKS_GROUP`, its `home_id`), so later stations and carriers are
  docks the same way; `DockingDirector.home_dock` finds a fighter's. `dock_refusal` is the one rule: a home, its dock in the
  scene, the dock's bay within `dock_range_m` (60 km from the fighter: the station's space out to its jumpgate), and a dock
  this director flies ships into (today the station's bay; a carrier's recall stays M8-T08's `CarrierDock`). Otherwise the
  fighter stays and fights. The bay's DOCK is offered to the player only when the bay is its home.
- **Wingmen.** `order_wing` (`UiCommand.wing_dock`, key 6; the comms menu's DOCK, the fifth entry, one equal slice since D90) sends every damaged wingman of the player's wing that may dock; the order exists only while
  `order_available()` (a wingman has its home dock in range): otherwise the comms menu leaves DOCK out of the ring
  (`CommsMenu.wing_orders(false)`, set at each opening; D90) and the key does nothing. One below `wingman.hull_below` (0.25: maintainer,
  2026-11-18; free flight included) goes by itself. The wingman's own `AiPilot` is set aside and a docking pilot flies it natively (§17.13): faster than
  `peel_above_mps` it first swings `peel_out_m` out of its formation, on along its course at the speed it has (braking where it
  flew put it in the way of the ships behind it: M8-T13's seeded fight lost a wingman to that), then a plain route with avoidance on
  to its waiting point off the bow (`entry_out_m` beyond the lane's first point, one `queue_spacing_m` farther per fighter
  waiting), a lane route that stops there, then `DockingPlan`'s lane as the civilians fly it. Inside, `Wing.set_away` marks it:
  `WingDirector.refresh` neither drops nor briefs an away member, so its slot is kept and it is not lost; `Wing.close_gaps` (M8-T13)
  never moves an away member or puts a ship in its place (the ones behind it move up past it), so it comes back to the slot it left. The rosters (`WingDirector.hud_roster`, `roster`) read `docking` while it flies in
  (`Wing.set_docking`) and `docked` while it is inside or on the rack (`Wing.dock_status`; the HUD's DOCKING and DOCKED), then
  its pilot's behaviour again. After its launch its own pilot is put back and the wing briefs it at the next refresh.
- **The wing breaks off while the player docks (maintainer, 2026-11-20).** `start_player` sets `Wing.leader_away` on the
  wing the player leads; `WingDirector.refresh` then gives its members no leader, slot or link and the order
  `Wing.away_order()`: FORM UP, HOLD FIRE under either hold-fire order (no shot), ENGAGE AT WILL under any other. Each
  wingman not docking itself gets a route to its own stand-off (`wing_wait` in the data: 1.5 km to its side of the lane,
  700 m below it, 800 m off the mouth, 150 m apart), which it holds; under a fighting order the route stands aside for an
  attack (`Route.yield_to_attack`). The rosters read `holding` or `standing_by` meanwhile. When the visit ends (the launch's
  hand-off, an abort, a respawn) `_drop` clears the flag and the routes and the wing is briefed as before, in the same tick.
- **One at a time, fighters first (maintainer, 2026-11-19).** A fighter cleared to dock claims the bay
  (`DockingDirector.claims_bay`: on the lane or through the doors, or on its approach within `priority.claim_within_m`, 3 km,
  of the mouth). While one does, no civilian takes the lane from its entry point (`StationTraffic._bay_busy`), and a docking
  civilian on the lane farther out than `commit_out_m` (700 m) leaves it for a point `yield_off_m` (300 m) to its own side
  and waits (`yield`, each at its own distance), then goes round to an entry point off the lane's start and comes in again
  in its turn, as any arrival does (resuming the lane from the middle flew it badly); nobody stalls for good. A wingman at
  its waiting point lets the player take the lane first. A fighter waits only for a ship it cannot ask aside (`StationTraffic.bay_busy()`: a
  civilian on the lane's last stretch, in the tunnel or the void, or one coming out, and another fighter on the lane), and it
  waits `wait_off_m` (150 m) below the lane, never on it; the wingmen's waiting points off the bow lie below the lane's line
  too. Before this the waiting fighter stood on the lane's line at the join point: a transport already on the lane could
  not pass it, wandered off the lane and was lost beside the mouth, while the fighter waited for that same transport
  (the play-test's failed second dock).
- **Control's offer (D79 beat 13).** A player whose hull falls below `offer.hull_below` gets `dock_offered` once per damage
  (re-armed above the threshold) and, unless a mission turns `offer_line` off to speak its own, the data's line on the HUD's
  acknowledgement line (`notice_text`, which also carries the wing's docking answers).
- **Tests.** `test_stopping_distance`, `test_dock_keep_out` (a grid of starts through the 2 km sphere arrives without entering a
  solid), `test_dock_autopilot`, `test_dock_repair`, `test_dock_visit`, `test_wing_away`, `test_docking` (the hold, the flight in,
  the state inside, repair, relaunch, a 450 m/s start, skip, cancel, respawn, rebase, the reach, wingmen by order and threshold).
- **Camera variety and the roll match (M8-T31, maintainer and a show-likeness review, 2026-11-19).** The player's docking is cut
  into short takes from `data/station/docking_shots.json` by the shared `ShotPool` and `ShotSequencer` (`src/camera/`: stages that
  last as long as the action, each take held to its longest, a new stage once the take on screen has had its second, a feature
  take its 2.5 s; seeded per visit, never the same take twice in a row, never the last visit's opening): `lane`, `roll`,
  `entry`, `wait`. They start as the ship takes the lane (Q135: the autopilot's jog to it is the pilot's free look, M10-T110; the
  `approach` takes went), and stop again if it is pushed off the lane. A take must keep its camera 12 m off the station's hull
  with the ship in sight (`_take_clear`, physics
  queries per pick); the actors are `player`, `bay` (the mouth, station frame) and `drum` (the mouth turning with the drum). The
  Fury carries the shared `CinematicKeyLight`; `stop_shots()` aborts the takes in one call. The autopilot holds the Fury 300 m
  short of the mouth (`ROLL_GATE_M`) and only there turns it with the drum: `DockAutopilot.roll_with` feeds the drum's turn forward
  about the nose and rolls it onto the nearest of the bay's four square sides at no more than 0.4 rad/s, so the match is seen; it
  goes on in once `rolls_with` has held for 0.5 s and it has waited at least 3.5 s, and keeps turning with the drum down the tunnel.
- **The departure's shots (M10-T100, Q124).** A hull that leaves by the docking bay (`UNDOCK`: free flight's start, or a relaunch
  after docking) is filmed from the same pool and sequencer in two more stages: `undock` while it lies in the void and comes
  up to the opening inner doors (the doors from the tunnel, the sphere from outside: no camera in the void, §21), `exit` once its
  origin is past the doors' plane, until its stern is out of the mouth. There, once the take on screen has had its second
  (`ShotSequencer.take_held`), `stop_shots()` gives the camera to the pilot's free look, aimed out along the lane, until the
  hand-over 300 m out (Q135; the `away` takes went); the shot skip (A or Start) jumps to the hand-over as before (`skip`,
  `_undock_done`). The new-angle rule holds across them (§21, "No same angle after a cut"):
  `test_shot_sequencer` flies them on its stand-in lane over many seeds, `test_launch_by_hull` checks four departures' logged cuts.

### §21.2 Flights of three and the hold-fire orders (D85, T19)

```
data/wings/flights.json          a flight's size, the cohesion and rejoin distances, the spacing of a squadron's flight leads
src/ai/flight_rules.gd           FlightRules (pure): the file's numbers, `split` (which flight and place the nth fighter takes),
                                 `first_number` (1, 4, 7, 10)
src/ai/wing.gd                   + flight (0: not a flight; 1, 2, ...), first_number (the lead's callsign number), two order phrases
src/game/wing_director.gd        + command_flight, flights_of, flight_strength, next_flight_place, place_callsign, take_place,
                                 drop_empty_flights, squadron_lead; refresh briefs a flight's pilots; `wing.flights`
src/ai/ai_context.gd             + Order.FORM_HOLD_FIRE, HOLD_POSITION (`form_hold`, `hold`); cover, cohesion_m, rejoined_m, strayed
native/src/brain_behaviours.rs   the same in the brains: ORDER_FORM_HOLD_FIRE, ORDER_HOLD_POSITION, Context.cover / cohesion_m /
                                 rejoined_m / strayed, ATTACK_W_COVER, ATTACK_W_GROUP, FormationState::shot and its hold
native/src/brain.rs              + ScsBrains.set_flight
```

- **A squadron of flights is several wings of one name.** `Wing.flight` numbers them from 1 and `Wing.first_number` carries the
  callsigns on (the second flight of ALPHA is ALPHA 4, 5 and 6), so everything that works on a wing (slots, `close_gaps`, the lead
  handed to the lowest slot, away members, home docks, rosters, replenish) works on a flight unchanged, and a loss in one flight
  moves nobody in another. `WingDirector.next_flight_place` gives the next newcomer its place: the first flight without a living
  lead (slot 0), then its empty slots, then a new flight; `take_place` puts the ship there and `place_callsign` names it.
- **The player's flight.** A scenario's `wings[].flight: true` on the wing the player leads (`WingDirector.command_flight`) keeps
  that wing at a flight's two slots. The wing orders, the comms menu, DOCK, the roster and the replenish all work on
  `player_wing()`, so they reach those two only. Further members of the scenario's wing, and the ships `launch wing` sends for
  it (nine: twelve less the player's three), fly as flights from 2 on, engaging at will whatever the player orders. Without the
  key a wing the player leads is as before (Alpha grown to eleven slots, M7-T58).
- **A station's own wings** launch as four flights of three (`LaunchDirector.launch_wing`), where they were one wing of twelve.
  A scenario's AI wing declared `flight` is split the same way as its ships join (it names no leader: each flight's first ship
  leads it). A launch is capped at the places not flown (`flight_strength`).
- **Briefing (`WingDirector.refresh`).** The wingmen of an AI-led flight get `cover` and the data's `cohesion_m` and
  `rejoined_m`; its lead gets `cover` alone. The lead of a squadron's later flight also holds a slot on the squadron's lead (the
  lead of its first AI-led flight with a living lead): the wing's shape at `lead_spacing` times its spacing, so with nothing to
  fight a squadron forms up as vics of three behind the first; with a hostile in sight its order (engage at will) takes it
  into the fight. The player's own wingmen get neither: they follow the orders.
- **In the brains (native, mirrored in the GDScript reference; §17.13).** A think is still a pure function of the frozen rows
  and the pilot's own state, so one thread equals six and the threaded step its delayed reference.
  - **Cover.** With `cover`, the attack's target value adds `ATTACK_W_COVER` (1.0, as much as the raid's answer rule) for a
    hostile that has a flight-mate selected (`rows.target_ids` among `wing_ids`), so whoever attacks one of the flight outranks
    every other target; a wingman (a `cohesion_m` above 0) also adds `ATTACK_W_GROUP` (0.5) for its lead's target, so with
    nobody under attack the three fight one enemy.
  - **Cohesion.** A wingman farther than `cohesion_m` from its lead (its row, or the wing's link while it is out of sight) has
    `strayed` until it is back within `rejoined_m`: `may_attack` and `has_attackable` say no, so the attack scores nothing,
    the formation behaviour takes over and flies it back to its slot. An evasion is still allowed.
  - **Shooting from the slot.** In the formation behaviour, within 150 m of its slot (where the nose is the leader's and
    every thruster keeps the slot), a pilot that attacks at all turns its nose on the nearest hostile ship inside its guns'
    range and within 40 degrees of the leader's nose, leads it as an attack does, and holds the trigger on the attack's own
    gate (the lead inside the cone, no friend in the fire lane); its targeting computer shows that hostile. Before T19 no rule
    let a ship in formation fire: FORM ON ME gated every attack and the formation behaviour never pulled the trigger. A
    passive pilot does not shoot from its slot, a big hull is left to an attack run on its mounts, and avoidance still
    filters the wish.
  - **Weapons free under FORM ON ME (M8-T13, maintainer 2026-11-21).** The arc rule alone left a formation silent at anything
    off the player's nose. Under FORM ON ME (`WingDirector` sets `AiContext.form_engage_m`, `form_leash_m`, `form_off_slot_s`
    from data/wings/flights.json: 1 500 m, 400 m, 6 s; 0 under any other order and while the wing follows the player through a
    gate, `Wing.jumping`) a ship in formation also takes the nearest hostile within `form_engage_m` of its leader, from any
    bearing, turning its guns on it while its thrusters keep the slot. Once the slot slips past the leash or stays off longer
    than the limit it flies back to it first (`FormationState::weapons_free`). Never during a long catch-up. HOLD FIRE never
    shoots: no gunner, and attack stands down under both form orders.
  - **The hold-fire orders.** `ORDER_FORM_HOLD_FIRE` is FORM ON ME without the shot from the slot. `ORDER_HOLD_POSITION` makes
    the formation behaviour score with or without a leader and command the brake, so the flight model stops the ship against
    the reference (§19.5) and keeps it there; rally stands down. Both gate attack and retreat as FORM ON ME does. Any other
    order replaces `Wing.order`, which is all it takes to lift them.
- **Input.** `wing_form_hold` (key 7) and `wing_hold` (key 8) are keyboard-only edge actions like keys 1-4 and 6; the comms
  menu's page lists FORM UP and HOLD POSITION after ATTACK and after FORM ON ME, and the ring lays the page out (nothing names
  an angle, so a ring sized to its entries moves them without a change here). `wing order form_hold|hold`. The acknowledgements
  are `Wing.ORDER_PHRASES`' `FORMING UP, HOLDING FIRE` and `HOLDING POSITION, HOLDING FIRE`; a held wingman's roster row reads HOLD.
- **Measured (`test_flight_fight`, two flights of three against six raiders, 120 s, seeded).** With the rules a wingman was never
  farther than 1.1 km from its lead and a pilot in an attack whose flight-mate was under attack was on one of the flight's
  attackers 98 % of the time; the same ships as plain wings of three strayed to 5.3 km and covered 79 % of the time. With a
  700 m cohesion distance (the default is 2.5 km) wingmen overran it five times, turned back within 350 m and were in an
  attack on under 1 % of their strayed ticks.
- **Tests.** Rust `brain_behaviours::tests` (the shot from the slot and its limits, the two holds, cover and the lead's target,
  straying and rejoining); `test_brain_think_parity` (the native brain and its GDScript twin, bit for bit, on every new rule);
  `test_flight_rules`, `test_wing`, `test_comms_menu`, `test_input_map`; `test_flights` (the split in a scenario and from a Cobra
  arm, orders reaching two wingmen); `test_wing_orders` (keys 7 and 8, the console, shots from the slot, both holds lifted);
  `test_comms_menu_input` (the pad ring); `test_flight_fight` (cohesion, cover, a short leash, threads).

### §21.3 The tutorial mission and the seams it added (D79, T05)

```
data/missions/tutorial.gd             the script: 13 steps, launch to debrief; the places and the raid's shape as constants
data/scenarios/tutorial.json          Babylon 5 at the origin, the jumpgate, five nav buoys, the instructor, the flight, objectives
data/dialog/tutorial.json             every line (voice ids `tu_*`); `{instructor}` is the instructor's callsign from speakers.json
data/missions/tutorial_rules.json     TutorialRules (pure): the course's times, the squadron-leader rule, the raid's numbers
assets/ai/training_drone.tres         an AiProfile that never fires: the gunnery drones are raider hulls flown by it
src/game/career.gd, career_store.gd   Career (pure: the rank, only ever raised; the best course rating) and its file, user://career.json
src/mission/mission_facts.gd          MissionFacts: numbers counted from the scene's signals, written into the MissionWorld each tick
src/mission/trigger_fact.gd           TriggerFact (`TriggerSpec.fact`, JSON kind "fact"): a fact reached a number, or fell below it
```

- **Steps.** `launch` (the opening cinematic: two ships with the exterior shots, the instructor, then the player; it cuts to
  both at rest 8 km off the station, M8-T33's play-test), `flight_checks` (turns, thrust, strafes, assist, brake),
  `camera_lights`, `x_button`, `course`, `combat`, `wing_orders`,
  `tour`, `jumpgate`, `raid` (six raiders out of the gate; the checkpoint; the whole wing launches in play), `defense` (the strike carrier with eight more),
  `debrief`. The opening ends at `flight_checks`; the pause menu's **Skip training** goes from any step of `flight_checks` to
  `wing_orders` straight to `tour` (`MissionScript.skip_block`, `MissionApi.skip_offered` / `take_skip`, `PauseMenu.entries`).
- **What a mission script gained** (all on `MissionApi`, world changes journaled, a skipped step still makes them):
  `launch_squadron(wing, door, flights)`; `tour(stop)` (one stop of `TourDirector`, awaited); `traffic(on)` (the station's run);
  `scramble(wing, count)` (false while the arm is busy: ask again); `fly(ship, points, cruise_mps, paced)` and `demo(ship, name)`
  (a fresh `Route` for an AI ship; a demo is a one-point route where the ship is, so the native follow-path flies it at once);
  `gate_point(ahead_m)`; `gather(names, at)` (in a skipped step only: where flying the step would have left those ships);
  `fact(name)` with `TriggerSpec.fact`; `when(trigger, action)` (an action run once when its trigger first holds, while the
  steps go on: Control's docking offer, a launch asked again while the arm is busy); `note` / `noted`; `checkpoint(step, label)`;
  `debrief_line(text)`; `award_rank(rank)`; `own_dock_offer()`; `dock_at(craft, ship, collar)` and `undock(craft)` (M10-T53:
  an AI craft to a ship's docking collar and off it again, §22.12).
- **Two ships until the alarm (M8-T33).** `m.pilot(ship, profile)` gives an AI ship another pilot (`MissionStage` keeps
  the one it had and `m.pilot(ship)` gives it back); `m.join_flight(ship)` and `m.leave_flight(ship)` put it in the player's
  flight and take it out. The instructor joins the flight for the launch (the squadron launch with one flight carries the
  player's flight, then the player) and for the wing-orders drill, there under a pilot that fights. At the alarm
  `m.scramble("alpha", 11)` launches the whole wing at once: the player's two slots first (ALPHA 2 and 3), then three flights of their own.
- **Controls in lines.** The tutorial's lines name controls by action placeholder only (§18.5's rule, `ControlText`).
- **After the play-test (2026-11-21).** `m.put(ship, at, facing)` places a ship at rest (a cut between scenes: it ends a shot
  on the player and a launch's burn); `m.dismiss(names)` takes ships out with no explosion; `m.tour(stop, captions)`;
  `m.player_target()` and the trigger `targeted` (`TriggerSpec.targeted(actor)`, forced: the actor is selected for the
  pilot); the facts `auto_track`, `cockpit_view` and `gate_offer` read the player's state each tick, so a script can ask
  for what fits it (auto-track off before a turn lesson, the other view, the hold of X once the gate takes the request)
  without reading input. `HudLayout` shows one label when the waypoint is the selected target.
- **Facts** (`MissionFacts.NAMES`): gate jumps flown, bolts raiders landed (`hostile_hits`), Starfuries, civilians and buoys
  lost, raider capitals destroyed and in play, docking offers, repairs, tour stops shown, the player's hull. A step waits on
  one with `m.until(TriggerSpec.fact(...))`; a forced fact trigger only latches, so the script places what the step would
  have moved (`gather`, a proximity trigger's `place_at`).
- **The checkpoint.** `m.checkpoint(step, label)` puts `{step, label, notes}` in the mission's result. A lost mission with
  one makes the debrief offer **Restart from <label>** before **Restart whole mission** (`DebriefModel.options`,
  `GameFlow.has_checkpoint`); `Game.retry(true)` / `retry checkpoint` copies it into the request, `Main.mission_checkpoint`
  hands it to the runner, and the runner starts the script on the same seed with the notes restored and every step before
  the checkpoint skipped (`goto`). So the world is rebuilt by the skip rules, not saved: a skipped squadron launch now ends
  before its step goes on (`MissionApi._skip_launch`), or it would take the player back from where a later step put it.
  The course step leaves a note that is already there alone, which is how the flown rating survives. A course that was
  skipped (the pause menu, a `goto`) counts as par: the step notes it and owes the remark, which the tour step says.
- **The career.** The script's rank (`award_rank`) rides in a successful result; `Game.end_mission` gives it to `Career`
  (`Game.earn`, with the course rating from the notes) and saves it. Only a mission the flow started saves, so a test's Main
  never writes the pilot's file. Console: `career`, provider `career`.
- **The list.** A mission block's `order` (default 100) sorts the New game list (`MissionCatalog`); the tutorial's is 0.
- **Tests.** `test_tutorial` (menu to debrief by console commands, the two-ship launch, the drones left alone, the
  skip, the four course remarks, the tour's stops in order, the raid out of the gate and off the carrier with the scramble,
  both ways of losing the pilot and the restart from the raid, the squadron leader; a fought raid as a balance test),
  `test_career`, `test_tutorial_rules`, `test_mission_seams`, and additions to `test_game_flow`, `test_debrief_model`,
  `test_mission_catalog`.

### §21.4 Measurements (AC11; T16)

- On the RX 6950 XT through the tutorial: `forward_plus` throughout. Windowed (the monitor at 60 Hz) the launch, the tour and
  the raid hold 56 to 60 fps at 1920x1080 and 3840x2160, GPU 0.7 to 2.8 ms, 17 to 201 draw calls, 1 189 to 1 482 MB in the
  renderer (the game about 1.0 to 1.9 GB of 16). Uncapped (X11 fullscreen 6144x3456) 106 to 242 fps, GPU 3.1 to 6.7 ms, 2 249 MB,
  except about 60 fps for the launch's first 4 s inside the bay (tick and GPU both well under the frame there).
- The raid at its busiest (14 raiders, 22 to 32 ships, up to 71 bolts, the grid and station traffic): tick p50 2.1 to 2.4 ms,
  p99 5.0 to 6.0 ms, max 10.9 ms; inside the 60 Hz budget, close to M7's p50 2.9, p99 6.8 ms (§20.13).

### §21.5 Control checks (D80, T04)

```
src/mission/control_check.gd          ControlCheck (pure): one check's actions, pass condition, hint line and demo
src/mission/control_check_runner.gd   ControlCheckRunner (pure): hint, repeat after `repeat_s`, demo after a second miss, never fails
src/mission/control_check_book.gd     ControlCheckBook: the checks in data/checks/controls.json (27, D79's beats 4 to 9)
src/mission/control_check_sample.gd   ControlCheckSample: the measured state a check reads, and the tick's command events
src/mission/control_check_probe.gd    ControlCheckProbe: measures the real ship for MissionRunner while a check is open
src/mission/control_hint_text.gd      ControlHintText: the live pad and keyboard bindings in the prompt line's naming
```

- **Pass conditions** read measured state, never `Input`: `velocity` (speed gained along a ship axis while the check's actions
  were held), `rotation` (degrees about pitch, yaw or roll), `brake` (held and slowed) and `state` (assist, camera, look,
  lights, tracking, target, fire mode, interactions, wing orders, target menus). Events come from the tick's `PilotCommand`.
- **Never fails (Q3).** The hint shows as the check opens and again after 20 s; after a second miss the mission is asked for the
  demo (`MissionApi.demo_requested`), which the tutorial has the instructor fly (`m.demo`). A check with no bound action is left
  out with a journal note.
- **Mission side.** `await m.check(id)`, `await m.run_checks([ids])`; a skipped step passes its checks. The HUD's `ControlHint`
  shows the label, the live buttons (a rebind changes them) and a progress bar. Console `checks [status|list|pass|start|stop]`.
- `target_ahead` has no default binding and `target_prev` only the mouse wheel, so the tutorial does not teach them (D79 beat 8).

### §21.6 The release builds (T15, AC10; M9-T07, T17)

- `scripts/build_release.sh` fetches the pinned export templates by SHA-512 (`setup_export_templates.sh`), builds the native
  library and the assets, imports and exports `Linux release` from the committed `export_presets.cfg` (reports, tests, docs,
  tools, scripts, GUT, references and `native/` left out) into `build/release/` (gitignored): one binary with the pack embedded
  plus `libscs_native.so`. Nearly all of its 15 minutes is the asset build.
- `scripts/release_smoke.sh` runs the binary headless with `--console-strict`, plays the tutorial's opening (`SMOKE_SCENARIO` for another scenario) for 600 ticks and quits: exit 0,
  no `ERROR:` lines. It is not part of `run_tests.sh` (it needs the build). The bench writes to `user://reports` in an export
  (T14, `BenchPaths`).
- **Windows (M9-T07, Q3):** under Git Bash the same script exports the `Windows release` preset into `build/windows/`: `B5-Space-Combat-Sim.exe`,
  `B5-Space-Combat-Sim.console.exe` (the wrapper the smoke runs, since the game exe prints nothing to a pipe), `B5-Space-Combat-Sim.pck` (the pack
  is not embedded) and `scs_native.dll`, then zips those four, flat, as `B5-Space-Combat-Sim-<version>-windows-x86_64.zip` (version from
  `application/config/version`). Godot edits the exe's icon and version info itself (no `rcedit`; `docs/research-notes.md`); the icon
  is the generated `app_icon` asset. `build_release.sh --no-gen` skips the asset build when `assets/generated/` is current.
- **Releases from a tag (M9-T17, D9.8):** `scripts/pack_linux_release.sh` packs the Linux export as
  `B5-Space-Combat-Sim-<version>-linux-x86_64.tar.gz` (the executable and `libscs_native.so` side by side in one folder).
  A pushed tag `v<version>` runs `.github/workflows/release.yml`: `scripts/check_release_tag.sh` insists the tag is `v` plus
  `application/config/version`, both packages are built and smoked, `scripts/check_glibc_floor.sh` holds the Linux binaries to
  glibc 2.35 (the build runner's), `scripts/release_checksums.sh` refuses a file of 2 GB or more and writes `SHA256SUMS`, and a
  **draft** release collects the files for the maintainer to publish (`docs/playtest.md`, "Making a release"). A normal push
  never runs it.
