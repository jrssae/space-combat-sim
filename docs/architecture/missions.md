# Architecture: Mission framework

How the mission system is put together, for someone who changes it: a new verb, trigger kind, fact or player action, or the
runner itself. Writing a mission needs none of this: [authoring.md](../missions/authoring.md) has the steps and the rules,
[api.md](../missions/api.md) the verbs and triggers (generated), [scenario-schema.md](../missions/scenario-schema.md) the keys and
words (partly generated). This page does not repeat them.

### Pages

The rest of §18 and §21 is on topic pages, headings unchanged:

- [M5's decisions and layout](missions/m5-decisions.md): §18, §18.1, §18.2, §18.9.
- [The front end, menus, and debrief](missions/front-end.md): §18.3, §18.4, §18.6, §18.7, §18.27, §18.28, §18.31, §18.34.
- [The sound](missions/sound.md): §18.32.
- [The M8 tutorial slice](missions/m8-tutorial-slice.md): §21, §21.4.
- [Civilians, encounters and asteroids](world/civilians-and-encounters.md): §18.11 to §18.14, §18.16.
- [Turrets, the target menu and the radial menus](combat/turrets-and-target-menu.md): §18.10, §18.19 to §18.22.
- [M5's performance block](performance/m5-performance-block.md): §18.17, §18.18, §18.23 to §18.26, §18.29.
- [The textured mesh pipeline](performance/textured-meshes.md): §18.30.
- [Testing](testing.md): §18.33.
- [Docking for repair and relaunch](station/docking.md): §21.1.
- [AI and wingmen](ai.md): §21.2.
- [Platforms](platforms.md): §21.6.

## The parts

A mission is a scenario with a `mission` block (D51, `docs/missions/scenario-schema.md`). `MainHostSetup`
(`src/game/main_host_setup.gd`) creates a `MissionRunner` when the block is there, after the pools, props and placed ships.
Everything below is in `src/mission/` unless named otherwise.

| File | Class | What it is for |
|---|---|---|
| `mission_runner.gd` | `MissionRunner` (Node) | The mission's node under Main: loads the script, dialog, shots and checks, builds the API over a world, a book and a stage, ticks it, hands the result to `Game` and opens the debrief after `DEBRIEF_DELAY_S` (3 s of sim time). |
| `mission_api.gd` | `MissionApi` | The facade: every verb a script calls on `m`, and nothing else. Its doc comments are the source of `api.md`. |
| `mission_api_core.gd` | `MissionApiCore` | The facade's base class: the state, the result rules and the runner-side calls (`begin`, `tick`, `skip`, `release`...). |
| `mission_waits.gd` | `MissionWaits` | The verbs that take time (`say`, `wait`, `until`, `cinematic`, `run_checks`, the launches, the tour) and how a skip treats each. |
| `mission_stage_verbs.gd` | `MissionStageVerbs` | The world changes that do not wait (`spawn`, `send`, `depart`, `dock_at`, `transient`...). |
| `mission_objectives.gd` | `MissionObjectives` | The objective verbs and the journal of state changes. |
| `mission_triggers.gd` | `MissionTriggers` | The trigger the waiting step watches and the `when` reactions. |
| `mission_sequencer.gd` | `MissionSequencer` | Runs the steps as coroutines on its `wake` signal; skip and goto. Pure. |
| `mission_script.gd` | `MissionScript` | The base of `data/missions/<id>.gd`: `steps()`, `step_<name>(m)`, `opening_until()`, `skip_block()`, `check_steps()`. |
| `mission_stage.gd` | `MissionStage` | The game side: actors by name, the snapshot refresh, spawns, forced triggers, shots. Helpers `MissionArrivals` (pools, jumps, the gate), `MissionPilots` (orders, routes, pilot swaps), `MissionStageParts` (the scene parts they share) and `MissionFacts`. |
| `mission_world.gd` | `MissionWorld` | The snapshot the triggers read: actors, sim time, finished lines, this tick's actions, facts, targets. Pure data. |
| `trigger.gd`, `trigger_*.gd`, `trigger_spec.gd` | `Trigger`, one class per kind, `TriggerSpec` | Pure predicates with their `force`; `TriggerSpec` builds them from JSON and holds the script builders. |
| `objective_book.gd` | `ObjectiveBook` | Objectives: hidden, active, done, failed; success and fail triggers, fail first. Pure. |
| `player_actions.gd` | `PlayerActions` | This tick's actions from the sampled `PilotCommand` (`NAMES`). |
| `dialog_book.gd`, `dialog_queue.gd` | `DialogBook`, `DialogQueue` | Lines as data and the one-line queue; `src/hud/comms_panel.gd` shows them (D53). |
| `mission_checkpoint.gd` | `MissionCheckpoint` | The world a checkpoint keeps, and putting it back ("Checkpoints" below). |
| `mission_carriers.gd` | `MissionCarriers` | A raid's carrier across a checkpoint. |
| `debrief_recorder.gd`, `mission_tally.gd`, `debrief_model.gd` | | The player's counters added to the result, and the debrief's content (D56). |
| `control_check_*.gd`, `control_hint_text.gd` | | Control checks (§21.5). |
| `mission_console.gd`, `control_check_console.gd` | | Provider and command `mission`, `checks`; registered only while a mission runs. |
| `mission_kit.gd` | `MissionKit` | Static helpers scripts share (places, name runs, waves); listed in `api.md`. |
| `mission_lint.gd`, `mission_script_reader.gd` | `MissionLint`, `MissionScriptReader` | The lint `scripts/mission_check.sh` runs first; reads the script as text. |
| `src/game/mission_api_doc.gd`, `src/game/scenario_schema_doc.gd` | `MissionApiDoc`, `ScenarioSchemaDoc` | Write the generated parts of `api.md` and `scenario-schema.md`. |

The API owns one `MissionSequencer`, one `MissionTriggers` and the three helpers; it hands them the shared world, book,
journal, dialog queue, check runner and shots at `_init`. `journal` and `cinematics` are shared arrays and cannot be
reassigned (a setter refuses). The helpers read the stage through `MissionWorld.stage`, so without one (the dry run, unit
tests) every verb still runs and journals, and lands in the snapshot only.

## One tick

`MissionRunner` runs at physics priority 400 (`PRIORITY`): after `HitResolver` (200), `RamResolver` (210), `WingDirector` (290)
and `WaveDirector` (300), and before the world frame's `RebaseSettler`. It is pausable, so nothing ticks behind the pause menu.
Each tick it samples the open check (`ControlCheckProbe`, only while a check is open) and calls `MissionApi.tick` with
`PlayerActions.from_command(adapter.last)`. `tick` then:

1. adds the delta to `MissionWorld.time_s` and stores the actions;
2. moves the comms lines on;
3. `settle`: the stage refreshes the snapshot for the watched names only (`watched()`: the actors of the awaited trigger, the
   active objectives' triggers and the `when` reactions, plus the waypoint), the objectives are evaluated and the result rules
   applied;
4. moves the open control checks on;
5. emits the sequencer's `wake`, where the waiting step tests its trigger;
6. runs the `when` reactions whose trigger holds.

Cost is counted, not timed (D52): each lookup adds one to `MissionWorld.work`, and `tick_work` reports the tick's total. The
stage finds ships through a name map `ShipPool.acquired` keeps current, never a scan.

### §18.5 Missions as built (T05)

- **Start and stop.** The runner defers the first step from `_ready`, so it runs before the first tick and before any console
  startup script. Its `_exit_tree` calls `MissionApi.release`, which drops every wait (and with it the step and the script), and
  `MissionStage.teardown`.
- **Skip and goto.** `MissionSequencer.skip` marks the step skipped and emits `wake` at once. Every wait in a skipped step
  returns at once, an awaited trigger first forced (`Trigger.make_true`) and the objectives settled, so the step runs to its
  end inside the command and the next step runs to its first wait. `goto` does that for every step before the named one. A
  signal emission calls only the waits it began with, so a step that starts waiting during the skip waits for the next tick.
  `MissionWaits._spinning` counts waits that return in one skip; past `SKIP_SPIN_LIMIT` (1 000) it reports the step and waits a
  tick at a time.
- **Result.** `_check_result` ends the mission as lost on a failed primary, as won when every primary is done; the runner
  adds `player destroyed` and `station destroyed` (whatever else the script says, even after a win not yet shown; `StationLoss`). `end` builds `result`, stops the
  sequencer, triggers and checks, cuts the comms, says the closing line for the result and emits `ended`. After it a step that
  waits never resumes and world changes are ignored (each helper checks `has_ended`).
- **Journal.** `MissionApi.journal` lists every world change in order; `mission journal` prints the tail. Tests compare a
  skipped run's journal with a played one's (`test_mission_skip.gd`).
- **Not yet arrived is not destroyed.** `MissionWorld` counts a name as destroyed only once it was seen alive. The stage
  records a name it knows (placed at load or handed out by a pool) but finds gone as seen and gone, a carrier that
  jumped out as left (one destroyed or left a hulk is a kill, Q155), and a name the game never had as not arrived.
- **Forced triggers** go through `MissionWorld.place`, `release`, `finish_line`, `finish_route` and `target`, which change the
  snapshot and, through the stage, the game: a placed ship goes through `Ship.reset_to` (tank refilled, assist restarted,
  velocity and spin kept); a released one leaves its wing slots first (not lost), and a wing it led hands the lead on.
- **HUD and menus.** The runner fills `GameServices.objectives` (`ObjectiveSource`), which the HUD's list, the target menu and the pause menu read (in free flight its events do), and sets `Hud.extra_input` to its `fill_hud_input`: the hull bars of
  `show_hull`, the mission's waypoint when no route marks one, and the result line. `Main.objectives()` gives the pause menu
  the whole book.
- **What an objective leads to.** `MissionRunner.objective_targets` gives the target menu a row for each name of the
  objective's `subject` (`m.objective_subject` changes it) that is in play; with none, one for the first actor in play its
  triggers name, else their fixed place. The stage knows Babylon 5 by its name for this. A scenario with no mission script may
  have one objective of its own, `enemy_objective` (`EnemyObjective`: the dogfight's), which leads to the nearest enemy, is done
  when none is left and ends nothing.
- **Game.** `GameFlow.kind_for` makes a scenario with a mission block a `mission` request. `Game.end_mission` moves the flow
  to `DEBRIEF` only for a run the flow started (a test's Main keeps the result through `GameFlow.keep_result`). In a mission the
  runner cancels the player's respawn, and the console's `respawn` is refused.
- The rules a script must keep (wait, never poll; wing names; pools; places, not buoys; no control names) are in
  `authoring.md`'s "Pitfalls".

### §18.8 Cinematics and locked controls as built (T08)

- **Hook-in.** The runner loads the scenario's `cinematics` through `MissionApi.load_cinematics` (a bad shot is the mission's
  start error). `m.cinematic` journals, then calls `MissionStage.play_cinematic`, which calls `CameraRig.play_shot` with the
  stage's `actor_pose` and `origin_to_local`, and waits on `wake` until `cinematic_playing` is false. A skip or the mission's
  end cuts the shot (`stop_cinematic`). Without a stage a shot lasts its length of sim time.
- **The frame.** The rig advances the shot's clock in `_physics_process` and places the camera in `_process` between the last
  two ticks from the actors' interpolated poses (`update_cinematic(fraction)`, public for tests). A key whose actor is gone
  holds the camera where it is.
- **Locked controls.** `GameServices.controls_locked()` is true while `MissionApi.controls_locked` is set (or a gate run, a launch,
  a docking or the cargo bay holds them). `PlayerControls.step` passes each tick's command through `ControlLock.apply` (`src/input/control_lock.gd`), which zeroes
  the flight and combat parts and holds the wing orders. During a shot, Start or a fresh A asks to skip; an A held since before
  the shot does not count. The input-performed triggers read `InputAdapter.last` after the lock, so an action held during a
  lock does not count.
- **Console.** `camera` provider keys `shot`, `shot_time_s`; no command plays a shot, and `mission skip` cuts one.

### §18.15 Civilian escort as built (T30, D62, Q36 to Q42)

The demo mission (`data/missions/civilian_escort.gd`) brought these framework parts:

- **Placeholders.** `ScenarioLoader.resolve_random_civilian(scenario, seed)` draws `random_civilian` pools and spawns to one
  hull and a name from `civilian_names` before any pool is built. The name fills `{civilian}` in spawn names, the mission
  block and the shots; `DialogBook.fill` puts it into the lines and scripts read it with `m.filled("{civilian}")`. The menu
  starts each mission on a fresh seed (`FrontEnd.session_seed`); retry keeps it.
- **Transient ships.** `m.transient(names)` releases a step's ships when the step is skipped, so `mission goto` leaves no wave
  behind.
- **Mission actors stay out of the tier.** `MissionStage.register` sets `Ship.tier_exempt` on every ship it knows, and
  `TierDirector` never demotes one: a parked tier body reads as gone to `destroyed`.
- **No new native code for flee and resume.** The civilian flies a scenario route; the native arbiter's retreat (0.85) outranks
  follow-path (0.5), which resumes at its waypoint. Civilians broadcast to 15 km (`ShipPool.CIVILIAN_BROADCAST_RANGE_M`), so
  raiders sent from far off find them. The escort's own ship is heard 100 km out (its spawn's `beacon_m`): nobody can target a ship
  beyond its beacon, and the player must be able to pick the one they guard from anywhere (`test_civilian_escort_objective`).
- **Quitting cleanly.** The console's `quit` pauses the tree, silences every player and waits `QUIT_SETTLE_S` (0.5 s) first, or a
  sound stopped in the quit's frame leaks past exit.

### §21.3 The tutorial mission and the seams it added (D79, T05)

The tutorial (`data/missions/tutorial.gd`, 14 steps; `data/scenarios/tutorial.json`; `data/dialog/tutorial.json`;
`data/missions/tutorial_rules.json` read by `TutorialRules`) added the seams every later mission uses. Its verbs (`when`,
`note`, `checkpoint`, `pilot`, `join_flight`, `put`, `dismiss`, `scramble`, `tour`, `gather`...) are in `api.md`.

- **Facts.** `MissionFacts` (owned by the stage) counts numbers from the scene's signals and writes them into the snapshot each
  tick; the names in `READ` are read from the scene instead. `TriggerSpec.fact` (`trigger_fact.gd`) and `m.fact` read them. A
  forced fact only latches, so a script places what the step would have moved (`m.gather`, a proximity's `place_at`).
- **A player ahead of the voice** (Q712). `m.brief(line, about)` says a line that is only about steps to come: `about` is the
  checks it leads up to, or a trigger. Once the player has done any of that the line is dropped, showing or not yet, and the script goes on; a check's own
  hint goes the same way, and `m.catch_up(lines)` drops lines that were not awaited. In their place comes one of the mission's
  remarks (`MissionScript.ahead_lines`), by a hash of the run's seed, never the last one again, and only one until a line has been heard to
  its end: a jump of five steps gets one. `MissionTeaching` keeps which line belongs to which step. Plain `m.say` is never
  dropped, so the story and the pilot's safety use it.
- **A timed run** (Q714). `m.clock_start(best_s, good_s)`, `m.clock_strike()`, and `m.clock_stop()` drive `MissionClock`: sim seconds, and a mark
  that says at each moment what the run would be rated (`best`, `good`, `slow`, `struck`). `HudClock` draws it at the top in both views, a shape
  for each mark (trophy, check mark, open circle, X). It stays off while a control hint shows, holds its end for 6 s, and a skip clears it.
- **What the objectives lead to** (Q713). `m.objective_subject(id, names)` changes it from step to step; with none the objective is not in the
  target menu. The tutorial's `_lead_to` names what each step is about.
- **Checkpoints.** `m.checkpoint(label)`, a step's first line, keeps `{step, label, notes, world, counters}` (the running step) in
  `checkpoint_data` and the result; `world` is `MissionCheckpoint.keep`'s: the places and routes of the ships the scenario
  places (`MissionStage.cast`), who of them and which buoys are lost, the objectives' states, the counted losses, the wing's order,
  the mission's clock and a raid's named carriers still in play. A skipped step keeps none. The HUD says CHECKPOINT SAVED
  (`MissionRunner`) only once `Game.keep_checkpoint` has written it.
  - **Where it is offered.** A lost mission's debrief (`GameFlow.has_checkpoint`, `Game.retry(true)`), the pause menu
    (`MissionRunner.checkpoint`, `Game.restart`) and the mission's own page under Campaign (`MissionStartSelect`, `Game.continue_mission`): `Game.checkpoints`
    has each checkpoint a mission reached, one a step in the order of its steps, until it is won, saved in `user://checkpoints.json`
    (`CheckpointStore`), so they outlive the game. Starting over or from an earlier one drops none: a step reached again replaces its own.
    A file with a single entry a mission, as older games wrote, still loads.
  - **What is dropped.** An entry carries a version: `CheckpointStore.FORMAT` (raise it when what `world` holds changes) with the
    checksums of the mission's script and scenario. As the file is read, one of another version, or one whose values are not whole
    (`MissionCheckpoint.problem`), goes: it would be put back only in part.
  - **The restart.** The request carries it, `GameServices.mission_checkpoint` hands it to the runner, and `MissionApi.resume`
    `goto`s the step on the same seed: the skip rules rebuild what the steps before it set up, and as the step begins
    `MissionCheckpoint.put_back` puts right what a skip cannot know. That is why a skipped squadron launch ends before its step
    goes on (`MissionWaits._skip_launch`). The mission's own ships start at rest with whole hulls and full magazines.
    A ship an autopilot has (docking, in the bay, launching, in a gate) is not kept in place: it stands where the skipped steps left
    it. A raid's carrier outlives its raiders and may be an objective, so it is back in place with its damage and its drive as far
    recharged as it was, fleeing (`MissionCarriers`). Other ships a script spawned are not kept: a step with a checkpoint begins
    where none of them matters.
- **The skip block.** `MissionScript.skip_block()` names steps the pause menu may skip as one block (`skip_offered`,
  `take_skip`). `opening_until()` lets the player hold X through the opening while the controls are held (`skip_opening`).
- **The career.** A won result carries the rank from `award_rank`; `Game.end_mission` gives it to `Career`
  (`src/game/career.gd`, saved in `user://career.json`) only for a run the flow started. A win also adds the objectives done to
  `Career.won` (Q710), but for a run the console shortened (`MissionApi.shortened`); `MissionProgress` makes the Campaign pages' texts of it.
- **The list.** A mission block's `order` sorts the Campaign list (`MissionCatalog`); the tutorial's is 0. A scenario with no block is a test scenario, listed under the main menu's Test scenarios
  (`MissionCatalog.test_scenarios`, `docs/architecture/missions/front-end.md`).
- **Tests.** `test_tutorial`, `test_career`, `test_tutorial_rules`, `test_checkpoints*` (each checkpoint of both missions played on), `test_mission_seams` (facts, `when`, notes, the checkpoint
  and the skip block without a stage).

### §21.5 Control checks (D80, T04)

```
control_check.gd          ControlCheck (pure): one check's actions, pass condition, hint line and demo
control_check_runner.gd   ControlCheckRunner (pure): hint, repeat after repeat_s, demo after a second miss, never fails
control_check_book.gd     ControlCheckBook: the checks in data/checks/controls.json
control_check_sample.gd   ControlCheckSample: the measured state a check reads, and the tick's command events
control_check_probe.gd    ControlCheckProbe: measures the real ship for MissionRunner while a check is open
```

- Pass conditions read measured state, never `Input`: `velocity`, `rotation`, `brake` and `state`. Events come from the tick's
  `PilotCommand`.
- A check never fails. The hint shows as it opens and again after `repeat_s` (20 s by default); after a second miss the API
  emits `demo_requested`, which the tutorial answers with `m.demo`. A check with no bound action is left out with a journal note.
- **Done already.** A check's `already` says how it passes unasked as it opens, with no hint and no line of its own (the instructor's
  remark stands for it, §21.3): `holds` (the state it asks for stands now), `shown` (the pilot has done the move since
  `m.watch_checks([ids])`, which runs those checks unseen), or a list of conditions. Without `already` it is always asked.
- **Menu entries.** A label or line writes `{target:JUMPGATE}`, `{objective:X}`, `{order:form}`, or `{command:grid}` (`MenuPath`), and the
  player reads every level on the way as the menu has it now: "NAVIGATION, then JUMPGATE", with MORE where the ring has no room.
  `TargetMenu.path_to` and `CommsMenu.path_to` give the way.
- **Sentences.** What fills a place in a text goes through `Sentences.piece`, which starts it with a capital where a sentence starts.
- `await m.check(id)` and `await m.run_checks([ids])`; a skipped step passes its checks. `ControlHint` (`src/hud/`) shows the
  label, the live controls' symbols (`ControlSymbols.for_check`) and a progress bar. Console `checks [status|list|pass|start|stop]`.

## How tests and the gate see it

- **The dry run** (`MissionTestCase.dry_run`, `tests/fixtures/mission_test_case.gd`) builds a `MissionApi` with no stage,
  `goto`s the last step and skips it: every verb runs with the stage null, in milliseconds.
- **The skip run** (`tests/integration/test_every_mission.gd`) does the same in the real Main and must reach the debrief in
  success with no pool run dry. Both runs cover every `MissionCatalog` mission and every template.
- **A mission's own test** extends `MissionTestCase` (`fly`, `goto`, `skip_to_end`, `journal_has`, `assert_ended`).
- **The gate.** `scripts/mission_check.sh <id>` runs `MissionLint` (checks `loads`, `steps`, `dialog`, `words`, `cinematics`,
  `actors`, `anchor`; each has a broken fixture in `tests/fixtures/missions/broken/`), then the dry and skip runs, then the
  mission's test. The lint reads the script as text; an unknown verb is caught by `steps` because a script that calls one does
  not compile (`m` is typed `MissionApi`).

## Adding a verb or trigger

First check whether the mission needs one: a new number to wait on is a fact, a new input is a player action (below), and
both need no new trigger kind.

### A verb

1. **The body** goes in the helper of its kind: `MissionWaits` if it takes sim time, `MissionStageVerbs` if it changes the
   world, `MissionObjectives` for objectives, `MissionTriggers` for watching. Begin with `if _ended.call(): return`, journal the
   change, and make it work with `_world.stage` null. A waiting verb returns at once while `_seq.skipping` and leaves the world
   where playing the step would have (force it, or place what it moves); one that waits in a loop calls `_spinning()`.
2. **The game side**, if any, is a `MissionStage` method (or one of its helpers'), found by actor name through the stage's map.
3. **The facade.** Add a forwarder to `mission_api.gd` with a `##` doc comment directly above the `func` line.
   `MissionApiDoc.methods()` reads that comment's first sentence (ids in parentheses dropped) and marks the verb `await` when
   the body contains `await `. The facade holds only verbs (about 320 lines); state and runner-only methods go in its base
   class `MissionApiCore`. `scripts/size_ratchet.py` holds each GDScript file to 600 lines, so about 40 more verbs fit.
4. **The doc.** Add the name to a group in `MissionApiDoc.GROUPS` (`src/game/mission_api_doc.gd`), or to `RUNNER_ONLY` if
   scripts must not call it, and run `scripts/gen_mission_api.sh`.
5. **The lint**, if the verb takes a literal the lint can check: a dialog line id (extend `_SAY` in `mission_lint.gd`), a shot id
   (`_CINEMATIC`), a word from a fixed list (a rule in `MissionLint._word_rules`, plus a misspelled use in
   `tests/fixtures/missions/broken/words.gd` and its line in `test_every_misspelled_word_of_the_script_is_caught_on_its_line`,
   whose problem count moves), or a spawn entry (`_VERBS` in `mission_script_reader.gd`). A new reason the API ends with goes
   into `MissionLint.REASONS`.

### A trigger kind

1. **The class**: `trigger_<kind>.gd`, `class_name Trigger<Kind> extends Trigger`. Set `kind` in `_init`; override `actors()`
   (the snapshot refreshes only those names, and the lint's `actors` check reads them), `test`, `force` (change the world through
   `MissionWorld` so the condition holds; latch-only if nothing can change), `describe`, and `arm` or `place` if it needs them.
2. **The state it reads** lives in `MissionWorld` (a setter, a getter that adds to `work`) and is filled by `MissionStage.refresh`.
3. **`TriggerSpec`** (`src/mission/trigger_spec.gd`): the name in `KINDS`, its keys in `KIND_KEYS`, a `match` branch in
   `from_dict` that checks each key and returns `_fail(...)` with the reason, and a static builder with a `##` doc comment.
4. **The docs.** `scripts/gen_mission_api.sh` lists the kind and the builder in `api.md`; `scripts/gen_scenario_schema.sh`
   lists the kind with its keys in `scenario-schema.md`. That page's test caps it at 5 500 tokens
   (`test_the_page_stays_under_the_reading_budget`, now about 5 000): room for about ten more kinds or keys.
5. **The lint**, if a key takes a word from a list: a rule in `_word_rules` for both the builder call and the JSON key, as
   `fact` and `input_performed` have.

### A fact or a player action

- **A fact**: its name in `MissionFacts.NAMES` (and in `READ` if it is read from the scene each tick, not counted), counted
  from a signal or read in `MissionFacts`. `TriggerSpec.fact`, `m.fact`, the lint and the schema's word list all read `NAMES`;
  run `scripts/gen_scenario_schema.sh`.
- **A player action**: its name in `PlayerActions.NAMES` and its reading in `PlayerActions.from_command`. The
  `input_performed` trigger, `m.player_did`, the lint and the word list follow; run `scripts/gen_scenario_schema.sh`.

### The sync tests

- `tests/unit/test_mission_api_doc.gd`: every public method of the facade is in `GROUPS` or `RUNNER_ONLY`, every verb has a doc
  sentence, every kind, builder and `MissionKit` helper is on the page, the generated section is in sync, the page is under 4k
  tokens.
- `tests/unit/test_scenario_schema_doc.gd`: every key each loader accepts has a row, the word lists are in sync, the page is
  under 5 500 tokens.
- `tests/unit/test_scenario_unknown_keys.gd`: every kind in `KINDS` refuses a stray key (so each needs its `KIND_KEYS` row).
- `tests/unit/test_mission_lint.gd`: every reason `MissionApi` ends with is in `MissionLint.REASONS`; each check's fixture.

### The tests to add

- A new kind: in `tests/unit/test_triggers.gd`, its test on a hand-filled `MissionWorld`, its forced test, and a case in
  `test_from_dict_builds_every_kind` and `test_from_dict_refuses_bad_specs_and_says_why`.
- A new verb: a unit test without a stage (as `tests/unit/test_mission_seams.gd` does: journal, skip, after `end`), and, when
  it reaches the game, an integration test through `MissionStage` (`tests/integration/test_mission_runner.gd` or the mission's
  own). A verb with a skip rule gets a case in `tests/integration/test_mission_skip.gd` that compares a skipped run with a
  played one.
- `scripts/tests_for.py <files>` lists the tests that cover the files you touched; new test files that are fast go in
  `tests/quick_suite.txt`.
