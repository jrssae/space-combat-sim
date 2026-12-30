# Architecture: the front end, menus, debrief and sound

Part of [the mission framework](../missions.md): boot and scene changes (§18.3), M5's console and settings (§18.4), the front end
and pause menu (§18.6, §18.27, §18.28, §18.34), the debrief (§18.7), the settings and controls menus (§18.31) and the sound pass
(§18.32).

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
- Shader warm-up (M9-T22, M10-T120): after Main's build, while the loading screen is still the frame on screen, and once per run
  before the menu first shows, `ShaderWarmup` draws every distinct mesh and material set in the viewport (`WarmupGather`) and the
  HUD's 2D shape kinds (`WarmupCanvas`), so play's first frames compile no pipelines. It is a queue: `WarmupHold` keeps the scene's
  own models from the renderer (their visibility dependents, a hull under its far mesh, are untied while they come back: else
  the engine logs an error for each), `WarmupStage` draws a few items at a time with `RenderingServer.force_draw` under the scenario's
  light rig, and the next few wait until the engine has started those (`WorkerMarker`). Each batch asks for about one shader per
  core. The first pass compiles the shaders nothing draws without, the second their variants. A node that builds what it draws
  lazily gets a `prepare_warmup()` method. The setting `shader_warmup` turns it off for measuring, and the `pipelines` command
  measures it.
- What the player sees of it (M10-T120): nothing when the driver already has the shaders. On the first launch `ShaderPlate` covers
  the window with a bar and a percentage, and after 2 s adds that this is needed only once. `ShaderLedger`
  (`user://shaders_built.cfg`) remembers what was built for this engine, system version and graphics card, so the first launch says
  so at once; without a first launch on record the plate comes up only when the build is slow (over 0.7 s and 8 ms per shader).
- Every way out goes through `AppQuit.request()` (M10-T119): the menus' Quit, the console's `quit`, the close button and Cmd+Q
  (`auto_accept_quit` is off). Godot 4.8 hangs at shutdown while shaders wait to be compiled (GH-126038), so it stops all drawing,
  waits until no shader waits (4 s at most), then quits; `ScsProcessExit` ends the process if the engine's shutdown takes over 8 s.
  A second request ends it at once. The warm-up looks at `AppQuit.asked()` after each batch and stops. Headless keeps Godot's quit.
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
| `pause_menu` | PauseMenu (T02) | `open`, `page` (the title of the page on top: `PAUSED`, `Settings`, a group's name such as `Controls`, `Controller mapping`, `Keyboard and mouse mapping`), `depth` (pages open, 1 is the pause list) |
| `dialog` | CommsPanel (T06), only while a mission runs | whether a line shows, its id, callsign and text, lines queued, time left, lines shown |
| `belts` | Main (T29) | `count`, `rocks`, `spheres`, `draw_groups` |
| `target_menu` | TargetMenuDirector (T25) | open, the ring and its entries, the highlight, the target and waypoint as the HUD names them, the last pick, `focus` (T44) |
| `comms_menu` | CommsMenuDirector (T46) | open, the page, the highlight, the ring's entries, orders picked, the last order, why it last closed |
| `audio` | AudioDirector (M2; M5 adds) | `engine_voices`, `engine_sounding`, `engine_frame_work`, `engine_rank_work` (T19, T28), `shots_culled` (T37) |
| `target_preview` | TargetPreview (T43) | `visible`, `entity`, `kind` (`none`, `ship`, `beacon`, `objective`, `unknown`), `hull` (the asset drawn, `+n pods`), `edges`, `building`, `rendering`, `lines`, `flag`, `cache`, `last_build_ms`, `last_build_slice_ms`, `last_build_frames`, `shows`, `frame_ms` |

Commands: `retry` (T09: in the debrief, play the same mission again, same scenario and seed, through the loading screen; refused anywhere else); `menu` (back to the front end); `play <scenario_id> [seed] [ship]` (any `data/scenarios/*.json`, through the loading screen
as the menu does; seed 0 by default, encounters off). Setting: `skip_front_end` (bool, false). Command line: `--scenario=<id>`
(goes straight to Main with that scenario for the session), `--menu-text-size=<px>` (the setting `menu_text_size` for the session; any
setting whose schema entry has an `arg` can be set so, `SettingsSchema.from_args`). T05: `mission [status|skip|goto <step>|objectives|journal]`, registered only while a mission runs (elsewhere `mission` is an unknown command); a bad action, `goto` without a step or with an unknown or past one, and a step given to anything but `goto` are refused. T43: `targetmenu highlight <entry>` points at an entry of the open ring without picking it. T25 and T46: `targetmenu` and `commsmenu` (`open|pick <entry>|highlight <entry>|back|close`); T42: `pausemenu [on|off]`; T17: `encounters` (§18.12).

`info.md` at the repository root is the full list of commands and providers, held to the game by
`tests/integration/test_console_command_list.gd`; the keys above are the ones a script is likely to read. M5's settings:
`skip_front_end`, `encounters`, `encounter_interval_s`, `encounter_max_ships` (§18.12), `master_volume`, `sfx_volume`,
`ui_volume`, `comms_volume`, `engine_voice_cap` (§18.31, §18.32), `target_hold_s`, `target_menu_blur` (§18.19, §18.21),
`menu_text_size` (§18.31), `pause_backdrop`, `pause_backdrop_loop_s` (§18.27), `hull_sheen`, `ambient_level` (§18.14) and `texture_detail` (§18.30). M10's: `capital_shadows` ([rendering](../rendering.md)).

### §18.6 Front end and pause menu as built (T02)

- **Input.** Menus are UI and use Godot's `ui_*` actions; gameplay still never reads them. Godot 4.7's defaults put the D-pad and the
  left stick on `ui_up/down/left/right` but only keys on `ui_accept` and `ui_cancel`, so `project.godot` adds pad A and B to those two.
  `ControlProfile` covers `InputAdapter.ACTIONS` only, so applying a profile leaves every `ui_*` action alone (test).
- **Held directions repeat (M10-T98).** `MenuRepeat` (pure) times the auto-repeat of a held `ui_up/down/left/right` (first move on
  the press, 0.35 s delay, 0.1 s steps, 0.05 s after 1.5 s); `MenuFrame` feeds it from the events it sees (key, d-pad, left stick
  alike), swallows OS echoes and stick jitter, and injects the repeats from `_process`, so every page in the frame gets them.
- **Lists wrap (M10-T165, Q177).** Down from a list's last row is its first, and up from the first the last, by key, pad, stick
  and wheel. `ListWrap.move` is the one rule: `MenuScreen.link_rows` points each row's up and down focus neighbors by it on
  every focus move (`focus_column`, `focus_alike`; the settings page's button bar is one row above the first), and the
  target menu's list steps by it. A wheel notch over the options box is the same up or down (`MenuFrame` injects it, the box
  scrolls with the focus), but not while a page waits for a press (`takes_wheel`); a setting's choice list steps by the wheel
  too (`MenuScreen.wheel_steps`; its keys wrap in the engine). The ship list's pages stop at an end, then wrap.
- **Esc and Start.** In flight Esc is both `ui_cancel` and the `pause` action, so one press would go back twice. The pause menu's pages
  ignore the key (`MenuScreen.cancel_ignores_keys`); `Main` hands the pause edge (Start, Esc) to `PauseMenu.on_pause_action`, which
  opens the menu, goes back a page, or at the list resumes. B on the pad is `ui_cancel`: the page asks the frame to go back, and at
  the list that closes the menu. In the front end Esc and B both go back.
- **Sounds.** `AudioDirector` loads the picks (`ui_move` on a focus move, `ui_accept` on a press, `ui_back` on going back) and plays it
  with `play_ui`; its UI voices always process, so the sounds play behind the paused World. The front end carries an `AudioDirector`
  of its own. They play on the UI bus at `ui_volume` (T03, §18.31).
- **Objectives.** `Main` sets `pause_menu.objectives_source` to its `objectives()` (`ObjectiveBook.snapshot()`, empty outside a mission), so the right panel lists the running mission's objectives with a mark per state and `(optional)` on the secondary ones.
- **Behind the menu.** While the menu is open `PlayerControls.step` (called from `Main._physics_process`) calls `InputAdapter.sample_menu` instead of `sample`: only the pause edge is read, every other button is re-seeded from what is held and the mouse and wheel are drained, so Back, Y, D-pad left and X (and T03's D-pad sliders) move the menu and do nothing in the game, and nothing fires when the menu closes. Closing drops the menu's pages (no hidden button keeps the focus), and a page with no focus takes it back on the next D-pad or A press.
- **Resume.** `Main` re-seeds the adapter's edges when the menu closes (`InputAdapter.resync_edges`), so the button that closed it (B is also the target button) does not also tap a target when it is released.
- **Missions.** `MissionCatalog.entries(dir, read)` lists the scenario files whose loader result has a non-empty `mission` block (its
  `title`, else the id made readable, and `briefing`); the shipped ones are the tutorial and the civilian escort.
- **Test scenarios (M10-T138).** `MissionCatalog.test_scenarios(dir, read)` lists every other scenario file that loads, but
  `free_flight` (only Free flight starts it), by id: a root `title` (else the id made readable) and `description`. The split is
  data: a new scenario is a test scenario until it carries a `mission` block. The main menu's entry sits below Free flight and
  opens `TestScenarioSelect`, built like New game (the description in the box beside the list); a pick starts a `sandbox` request
  for that id. Every scenario still loads by id (`play`, `settings.scenario`, tests).
- **Free flight.** `encounters` lives in `Game`'s request (true when any of free flight's three switches is on, M8-T28; `play` and boot keep it
  off); T17 (§18.12) added the setting and a fresh session seed for each menu start. Restart is `Game.restart()`: the request that started the run, else the scenario setting.
- **Ship choice (M10-T98, Q116, Q122).** The Free flight page's first row, `Ship: <name>`, opens the ship list
  (`ShipListScreen`): every ship in `FreeFlightShips.SHIPS` (a new ship is one line there; every finished capital too, [§22.18](../capital-ships/flown-capital.md)) under its faction's name, the factions
  in the line-up's order, civilians before military (`ShipListModel`, pure); up/down and the wheel walk it, LB/RB and PageUp/PageDown jump a
  page (with Shift the keys scroll the ship's text), Home/End go to the ends, A chooses, B keeps the old ship. A choice is kept in `free_flight_ship` (a saved id not in the
  list flies the Starfury). The right panel (`ShipWireView.panel_content`) is the ship's name, its turning `ShipWireView` (the
  target menu's `WirePreview`, so the same turn; an `ObjectivesPanel` line with a `view`; it takes the panel's width and up to half the page's height, as much as the
  text leaves, and is framed by the hull's own reach over the turn, `WireFraming.reach_of`) and the page's text: the chosen ship on
  the Free flight page, the highlighted one in the list. The list also says what the ship is and, slanted, how it flies, each with room above and below it
  (a line's `pad`): `ShipDescriptions`
  reads the reviewed texts from `data/ships/descriptions.json`, one entry a type. A text is in-universe only, has no line break in it,
  and sets a list of items with a comma before the last. The request carries
  the hull (`make_request(..., ship)`, `Main.player_ship` over the scenario's `player.type`); respawns reset that hull. In free
  flight only (`ShipSwapHost.offered_in`), the pause menu adds after Restart Change ship and then the Free flight page's three encounter
  switches (the same settings; what is in play stays, only later encounters follow them, and turning one on starts the director of a
  flight that began with all off). Change ship is the same `ShipListScreen`, opened on the
  ship flying. Choosing a ship there (`ShipSwapHost.swap_to`, console `changeship`) keeps the setting and the request's ship (so Restart
  flies it), takes the old hull out of the tree and frees it, builds the new one through `GameServices.build_player` at the same pose,
  velocity and spin with a full hull, and turns the camera, HUD screens, World focus, flight reference, wing lead, destruction
  and wave directors, sounds and the AI think rate to it. The menu asks while the game is paused, and a paused ship reads as out of play, so
  `swap_to` lifts the pause for the change itself; AI ships that had the old hull targeted select the new one on the next
  running tick. Refused while dead or while an autopilot or launch holds the controls. Provider `ship_choice`.
- **Livery choice (M10-T107, Q126, Q311).** In both ship lists left and right (arrow keys, D-pad, left stick, or a click on the panel's
  arrows; `ShipListScreen.LIVERY_STEPS`) go through the highlighted ship's liveries, round at the ends. A ship has the choice when
  its manifest's `mesh.livery` names more than one (`FreeFlightLivery.choices`): the wings of a Starfury or a Thunderbolt, for those two also
  `unaffiliated` (the plain paint; the player flies alone), and the homes of the crew shuttle after its standard paint. The panel then shows `ShipLiveryView`: the painted hull from above
  (`ShipPaintView`, a world of its own, one frame a change) left of the wireframe, the livery's name, and CHANGE LIVERY with its
  controls. A pick belongs to the page until its ship is chosen, so going back drops it; then `free_flight_liveries` keeps it, one
  for each hull, and an unknown one falls back to the hull's usual. The player's number stays 1. `GameServices.livery_choice`
  (free flight only) lets `build_player` paint the ship; the fleet sandbox's list and every mission have no choice. On a fighter
  the livery is the wing: `WingDirector.player_wing_name` names it, and its Cobra arm launches the player (`launch_arm`).
  Choosing the ship already flying repaints it in place.
- **Another wing in flight (M10-T315, `WingChange`).** A livery of another wing takes the player to that wing. The one left keeps
  its name, paint and callsigns: its first wingman leads it, engaging at will on a patrol ring round the docking bay's mouth
  (`Wing.patrol`, which whoever leads it flies), or holding where it is with no station. The one picked (also the one left for a hull with no wing) forms on the player if it
  is in space, its flights made one wing, a ship numbered 1 taking a free number; else the player leads it alone until it
  launches. `unaffiliated` leaves the wing the same way and joins none: no wingmen, no parked wing, the usual Cobra arm. A wing
  that left a renegade player takes them back in no ship. A new hull never appears on a ship (`HullEntry`: its hit volumes, a margin and the ships' next second): a wing of
  the player's it would touch goes back to its Cobra arm, unharmed and ready to launch (with no such arm it moves clear), and
  past any other ship the new hull starts at the nearest place with room. Once the player leads that wing again (M10-T334, Q655), `WingChange` gives
  Babylon 5 the order the comms menu gives (`StationCommands.run`): Control answers, and those that went home (`WingDirector.sent_home`)
  launch from their arm under their callsigns and form up. A refused launch is not tried again by itself; a hostile station is not asked.
- **The wing in the launch bay (M10-T313).** In free flight a lone launch from a Cobra arm leaves the arm's other carriages holding
  the rest of the wing (`LaunchRackWing`): Starfuries in wing paint, numbered 2 to 12, unlit, whatever the player flies
  (`LaunchWings.craft_of` picks the station wings' hull). They are meshes only (no ship, no
  target), stay when the player leaves, are redrawn on a change of ship or livery, and go when real fighters launch from that arm.
- **Loading.** Leaving the loading screen mid-load collects the threaded request; a failed load is collected too. `Game` refuses a scene
  it cannot build instead of failing on a null.
- **Sky.** The front end's camera has the rig's far plane (50 km): the sky sphere is 20 km across and a default far plane clips the stars.
- **Pad diagram.** The legend lists each side's rows top to bottom by where the button sits, pushed apart where several are close
  (`PadDiagram.stack_rows`); the face buttons carry their letter and need no leader line. The controller's mapping page lights the buttons of the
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
FrontEnd root list   New game | Load game (disabled, tooltip) | Free flight | Test scenarios | Settings | Quit; show_pad = show_right = false
NewGameSelect        the missions of MissionCatalog.entries (a `mission` block); briefing beside the list; chosen -> mission request;
                     a mission with a kept checkpoint has "Continue from <label>" under it -> Game.continue_mission
TestScenarioSelect   MissionCatalog.test_scenarios (every other scenario but free_flight); text = "description" in
                     data/scenarios/<id>.json, name = its "title"; chosen -> sandbox request
MenuScreen           show_pad, show_right (the frame hides those panels); push_requested(page) (the frame pushes it)
MenuFrame            _apply_layout(): panels per top page; right panel hidden -> Detail label under the list (detail_text())
SettingsSchema.GROUPS  gameplay (game, flight) | controls | camera_hud (camera, hud) | video (graphics) | audio
                     controls also has `pages`: pad (Controller mapping), keys (Keyboard and mouse mapping)
MenuScreens          settings() -> SettingsGroupsScreen; settings_screen(group) -> SettingsScreen; mapping(device) -> ControlsScreen
PauseMenu            Resume | Restart from <label> (a mission with a checkpoint; Restart then reads Restart whole mission) | Restart | Settings | Quit to menu; Settings pushes the same SettingsGroupsScreen
```

Both hosts push one `SettingsGroupsScreen`; choosing a group emits `push_requested` with its page, so the pause menu and the
front end share the five groups with no code of their own. A group's `pages` are rows above its settings that push pages of their
own: Controls opens on Controller mapping and Keyboard and mouse mapping, then the mouse sensitivity, the two inversions, the
deadzones, and the hold times. A test fails when a menu entry falls in no group.

### §18.31 The settings and controls menus and the audio buses as built (T03, T04)

```
SettingsSchema        every entry has a category; `menu: false` hides debug and tuning switches (test: no entry without one)
SettingsMenuModel     pure: a toggle, slider or option list per entry
                      `unit` follows a number (`0.35 s`); `exp` lets the slider and the D-pad's steps grow with the value
SettingsScreen        Back at the left, Reset settings to defaults at the right (asks first; up from the first row is Back);
                      the entry's description on the right. A menu's change is written by itself: Settings.change, flush
MenuText              the menus' type size: `menu_text_size` is the body text's, STEPS every other variation's distance from it
ControlsModel         pure: the profile list (built-in and saved) and each action's bindings (InputAdapter.ACTIONS only)
BindingCapture        pure: the next pad button, stick direction, key or mouse button is the binding; B, Esc or 6 s cancels
ControlsScreen        one mapping page (`device` pad or keys): profile picker, add | replace | unbind, save as; every refusal from ControlProfiles shown with its reason
default_bus_layout    Master -> SFX, UI, Comms; AudioBuses applies master_volume, sfx_volume, ui_volume, comms_volume live
```

- **One page per group.** T45 (§18.28) opens a `SettingsScreen` per group instead of one long page; the model and the
  screen are unchanged.
- **Type size.** `MenuText` writes the setting into the menus' one theme (`src/frontend/theme.tres`), so it is live on every page; menu
  text takes a theme variation, never a size of its own, and the HUD never uses this theme. Text is never set
  smaller than the setting to make it fit. `test_menu_text_size.gd` walks every page at the smallest, default and largest size in 1280x720 and
  1920x1080: a new page goes in its walk.
- **A long text scrolls.** What the right panel has no room for, with its growing view (`fit_height`) at its smallest, scrolls in its own
  area (`ObjectivesPanel`); the heading, the headline and the views (the wireframe, the painted hull with its livery line) stand
  still above it. `MenuFrame` scrolls it by the pad's right stick, the wheel anywhere over the panel, and Page Up and Page Down,
  which reach the frame only when the page has no use for them: the ship list turns its own pages with them, so there it is Shift
  with them (`MenuScreen.text_keys` names the keys in the hint; Shift works on every page). A thin bar in the box's margin, which
  can be dragged, and the hint show only while there is more. Another entry or page starts at the top; a livery step does not
  move it. Tests: `test_menu_text_scroll`.
- **Two mapping pages, one profile.** The controller's page has the layout row and the diagram; each page lists every action with
  its own side's bindings and binds only that side's presses (the other side's gets a hint, its held B or Esc still cancels). A
  profile holds both sides, so choosing or saving one on either page concerns both; the right panel says so. The four actions the
  mouse's movement does read "Mouse movement" on the keyboard's page.
- **A press binds and does nothing else.** While a mapping page waits, the press is swallowed; after a bind B has a
  0.35 s grace, so the pause action from the same press does not close the page. `MenuScreen.back_step` lets B step back
  inside the page before it leaves it.
- **`ui_*` stay.** Only `InputAdapter.ACTIONS` are listed and applied, so no change the page makes can unbind the menus.
- **Buses.** Menu sounds play on UI, the radio squelches on Comms, everything in the world on SFX.

### §18.32 The sound pass as built (T18, T19, T28, D60)

```
tools/procgen/assets/sfx_picks.py    the 77 sounds picked by ear, from tools/procgen/sources/sound_picks/ (its README names them)
tools/procgen/assets/sfx_combat.py   the Starfury's gun and its family, weld_arc, main_burst, rcs_burst, mine_detonate
tools/procgen/core/audio.py          fm, hold_and_cut, hold_and_release, shaped_periodic_noise
src/audio/engine_voices.gd           EngineVoices, pure: which pod and jet cluster sounds, the cap, the envelopes
native/src/voice_kernels.rs, voice_rows.rs   ScsSimCore.ships_near(centre, radius): rigid ships near a point, nearest first
```

- **Guns and impacts (T18).** A click, then an FM cluster held flat and cut (`pulse_fire` 105 ms, `raider_fire` 150 ms,
  lower and buzzier). All are designed at the written reference's frequencies and played at a quarter of them (`GUN_PITCH`,
  M3's register). The Python tests pin length, the flat hold, constant pitch and the energy band.
- **Picked sounds (M10-T44).** `sfx_picks` holds the maintainer's 77 picks, most of them clips of the show
  (`docs/third-party.md`, "Content"), for engines, guns, beams, launches, bay doors, jump points, the station, the claw and the
  menus. A hull names its own in `data/ships/catalogue.json`; the station's are `StationGrid`'s; `VortexSound` plays a gate's
  lamps, a jump point opening, held open and closing, and ships passing through; `LaunchSounds` plays the Cobra bays' doors, arm and
  launch; a fighter's missiles are heard as they leave (`MissileRack.launched`).
- **ElevenLabs sounds (M9.6-T15).** `mine_detonate` (a mine blast, played at pitch 1.0 in place of `explosion`) and
  the squelches `radio_open` and `radio_close` (`sfx_ui`) are read from `tools/procgen/sources/elevenlabs_sfx/` and only
  brought to the reference loudness.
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
- **Capitals' event sounds (M10-T156).** `CapitalSounds` (`src/audio/capital_sounds.gd`, the director's) plays a hull's
  `launch`, `bay_doors` and `breakup` slots (`HullSounds`): a craft flying free of its bay or cradle (`CarrierDock.launched`),
  at the craft; a roll-up door starting to open or shut (`BayDoorNode.moving`, once a move), at the door; a wreck's section
  blowing (`CapitalWrecks.blast_set_off`), at the blast. The first section's blast is the death's: a hull with a `death`
  sound plays that there and `breakup` from the second on. It hears a capital from `DestructionDirector.capital_watched`.
  Launches and doors are culled as shots are (3 km) and a hangar's or door's next sound fades its last; a blast is heard to
  6 km and rings out. A hull without a sound for a slot names `none`, which is silent.
- **Capitals' weapons and drives (M10-T44).** `CapitalSounds` owns both; each hull names them in its `sounds` block (`guns`, `engine.main`,
  `main_gun_charge`); `none` is silent.
  - `CapitalWeaponSounds`: a beam from its start to its end (`CapitalBeams.events`, a `BeamEvents`: a ship's emitters of a weapon are one beam,
    a blink under 0.15 s is no end), a missile or torpedo as it leaves (`CapitalGuns.missile_launched`), a mine as it is laid
    (`MineLayers.dropped`), a salvo as one sound. A beam's sound goes along with its ship; one that outlasts its file repeats the file's
    middle (a file under 1 s sounds once: repeated it buzzes), one cut early fades in 0.12 s. Within 3 km, at most 5 of the 16 pooled voices: a nearer one takes the farthest's, the player's
    own ship always gets one. A big gun's charge (`CapitalBeams.main_gun_charging`) starts so that its sound ends at the shot. No other sound steals these voices (`ShotVoices.keep`).
  - `CapitalDrives`: one looping voice a ship in the middle of its engines, following the flight step's thrust: the player's own ship, then the
    nearest within 3 km, at most 4, taken out of `engine_voice_cap`. A parted ship sounds as its pieces do (`JoinedPieces.heard_as`). Re-ranked four times a second over the ships that name a drive.
  - The unit sizes are `SoundMix`'s `capital_weapon` and `capital_drive`; the player's own capital is heard at its level from the chase
    camera, which stands far off a big hull. Readouts: `state audio`, `capital_weapon_voices` and `capital_drives`.
- **Culling (T37)** is §18.26.
- **One loudness reference and the mix (M8-T12).** Every generated sound is written at -20 LUFS (BS.1770 K-weighting, 50 ms
  blocks every 12.5 ms, gated at -70 LUFS and 10 LU under; a loop read circularly), never above -1 dBFS:
  `tools/procgen/core/loudness.py`, `write_sound_set` for all three sets. `SoundMix` (`src/audio/sound_mix.gd`) is the one table
  of levels against it and of the unit sizes; `AudioDirector.play`, `play_ui`/`play_comms`, the engines and the jump vortex add
  its level, and a caller's `volume_db` is only a variation (the grid's kinds, a buoy's smaller blast). A pooled voice has a
  shot's unit size (60 m) but for `SoundMix.VOICE_KIND`'s sounds and a capital's weapons, bolts too (`CapitalWeaponSounds.shot`): they and its blast
  carry from 180 m. Guns (+4 to +10) and beams (+7) sit over the engines (+4); `SoundMix.most_db` lifts a voice's `max_db`, which caps level and nearness
  together, to its level. Master ends in an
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
                      at its drawn size, shrinking in a small window so it never meets the options box, and gone where its legend
                      could not be read (COMPACT_PAD_MIN_WIDTH); the objectives box sits top aligned right of the left
                      column and narrows down to 180 px
ConfirmScreen         "Quit to desktop?" with No (first, focused) and Yes; B and No step back, Yes emits `confirmed`
PauseMenu             Resume | Restart | (free flight: Change ship, three encounter switches) | Settings | Quit to menu | Quit to desktop; `quit_game` Callable (unset: AppQuit.request())
```

A compact page's description (New game's briefing or scene text, Free flight's note) sits in the right box (`MenuScreen.wide_right`: it takes
all the width from the 24 px gap to the right margin), top aligned beside the options box, as tall as its text; a longer text stops at the window's height and scrolls there (`ObjectivesPanel.set_fit_content(fit,
max_height)`). `MenuFrame.detail_text()` still returns the page's own text for tests and the console. The options list is as tall as its buttons (its scroll container stops scrolling) unless the window cannot hold it. The UI is
not scaled with the window (no stretch mode), so at 4K a compact menu is small at the top left, as every menu already was.
