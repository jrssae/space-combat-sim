# Architecture: Mission framework

The mission framework's sections (§18.5, §18.8, §18.15, §21.3, §21.5). The rest of §18 and §21 moved to topic pages.

### Pages

- [M5's decisions and layout](missions/m5-decisions.md): §18, §18.1, §18.2, §18.9.
- [The front end, menus, debrief and sound](missions/front-end.md): §18.3, §18.4, §18.6, §18.7, §18.27, §18.28, §18.31, §18.32,
  §18.34.
- [The M8 tutorial slice](missions/m8-tutorial-slice.md): §21, §21.4.
- [Civilians, encounters and asteroids](world/civilians-and-encounters.md): §18.11 to §18.14, §18.16.
- [Turrets, the target menu and the radial menus](combat/turrets-and-target-menu.md): §18.10, §18.19 to §18.22.
- [M5's performance block](performance/m5-performance-block.md): §18.17, §18.18, §18.23 to §18.26, §18.29.
- [The textured mesh pipeline](performance/textured-meshes.md): §18.30.
- [Testing](testing.md): §18.33.
- [Docking for repair and relaunch](station/docking.md): §21.1.
- [AI and wingmen](ai.md): §21.2.
- [Platforms](platforms.md): §21.6.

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
