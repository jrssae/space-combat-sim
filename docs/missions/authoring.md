# Writing a mission

How to add a mission without knowing the rest of the codebase. A mission is three data files and one test. Keys, verbs and
ship ids live in the generated references, so this page links to them instead of copying them:

- [api.md](api.md): every verb a script calls on `m`, and the trigger kinds.
- [scenario-schema.md](scenario-schema.md): every key a scenario file may hold, and every word it may name.
- [../catalogue/ships.md](../catalogue/ships.md): the ship ids, their factions, roles and sizes.
- [../catalogue/ai-profiles.md](../catalogue/ai-profiles.md) and [../catalogue/factions.md](../catalogue/factions.md): the pilot
  profile ids with their key numbers, and the faction ids with their ships and who is hostile to whom.

Start from a template (below) and `MissionKit` (`src/mission/mission_kit.gd`). The `write-mission` skill
(`.claude/skills/write-mission/SKILL.md`) orders this reading and the steps.

## Start from a template

Two missions under `tests/fixtures/missions/templates/`, each the four files of a mission in one folder, played by the suite
and never listed under Campaign or Test scenarios:

- `escort/`: Alpha 1 and a wingman see a freighter along its route; a raider wave rides in on a carrier as it passes each of
  two marks; it ends when the freighter has arrived.
- `defend_point/`: Alpha 1 takes station at a buoy and keeps a parked tanker alive through two waves, a breather between.

Copy the folder's files to their places: `<id>.json` to `data/scenarios/<id>.json`, `<id>.gd` to `data/missions/<id>.gd`,
`<id>_dialog.json` to `data/dialog/<id>.json` and `test_<id>.gd` to `tests/integration/test_<id>.gd`. Rename the id in each
(`scenario_id`, the block's `script` and `dialog` paths, the test's `ID`) and set `title`, `briefing` and `order`. Then change
what each script's comments marked "Change" point at; the scenario's names, places and pools must agree with them.

`MissionKit` holds what scripts share, static and through `m`: `at(m, point)` (a point from the origin as a place for a
trigger or `m.gather`), `names("RAIDER", 5, 6)` (RAIDER 5 to RAIDER 10), `line_up(centre, side, spacing_m, count)`,
`carried(template, carrier_name)` (the spawn entry riding docked on a named carrier) and `spawn_wave(m, template, names,
centre, side, spacing_m, target)` (each name spawned on the line and sent at `target`). Both shipped missions use it.

## The files

| File | What it holds |
|---|---|
| `data/scenarios/<id>.json` | The world at load (player, props, pools, wings, capitals, minefields, routes, shots) and the `mission` block. |
| `data/missions/<id>.gd` | The script: `extends MissionScript`, the steps in order, one `step_<name>(m: MissionApi)` each. |
| `data/dialog/<id>.json` | Every line said, `{lines: [{id, speaker, text, voice}]}`; speakers come from `data/dialog/speakers.json`. |
| `tests/integration/test_<id>.gd` | The mission's own test, `extends MissionTestCase`. |

`MissionCatalog` (`src/frontend/mission_catalog.gd`) splits `data/scenarios/` in two. Every file that loads and has a non-empty
`mission` block is a mission, listed under Campaign by the block's `order` (lowest first, default 100; the tutorial is 0). Every
other file that loads (but `free_flight`, which only Free flight starts) is a test scenario, listed under the main menu's Test
scenarios by its root `title` (else its id made readable) with its root `description` beside the list: so a new scenario is a
test scenario until it gets a `mission` block, and a real mission opts in by having one. A scenario loads by id either way
(`play <id>`, `settings.scenario`, the tests). The mission's id is the file's basename; keep `scenario_id` the same. Nothing
else registers a mission: no list to edit, no scene. The block names the
other two files by `res://` path (`script`, `dialog`). Godot writes `data/missions/<id>.gd.uid` and `test_<id>.gd.uid` at
`--import`; commit them with the scripts.

`tests/integration/test_every_mission.gd` already runs every listed mission twice: a dry run of the script alone, every step
skipped, must end in success with no error; a skip run in the real game (`mission goto` the last step, then `mission skip`)
must reach the debrief in success with no error and no pool run dry. Your own test adds what is particular to your mission.

## The loop

1. **Scenario.** Start from a template (above). Place the player, the buoys (`props`, type
   `nav_buoy`), the wing, and size `pools` for every ship the script will ever spawn. Write the `mission` block: `title`,
   `briefing`, `script`, `dialog`, `objectives`, `closing_lines`, `order`. The loader (`ScenarioLoader` in
   `src/game/scenario_loader.gd` and its block readers `ScenarioPlaces`, `ScenarioShips`, `ScenarioWings` beside it)
   refuses a key a block does not list, with the file, the block path and the allowed keys.
2. **Dialog.** One line per `m.say`, ids unique; a closing line for each result reason you name in `closing_lines`. A new
   speaker goes into `data/dialog/speakers.json` (`id`, `name`, `callsign`, `faction`).
3. **Script.** List the steps in `steps()`; write each as a coroutine that waits only through `m`. The last step must leave the
   mission ended (below).
4. **Test.** `extends MissionTestCase` (`tests/fixtures/mission_test_case.gd`); fly it, `goto` the steps that matter, read
   the journal, `skip_to_end`, `assert_ended`.
5. **Check.** `scripts/mission_check.sh <id>` (below) must end in `PASS`; then play it (`play <id>` in the console).

## The mission block

```json
"mission": {
  "title": "Picket duty",
  "briefing": "Hold NAV ALPHA until the convoy is through.",
  "script": "res://data/missions/<id>.gd",
  "dialog": "res://data/dialog/<id>.json",
  "order": 50,
  "closing_lines": {"player destroyed": "alpha_2_leader_down"},
  "objectives": [
    {"id": "raiders", "text": "Destroy the raiders", "primary": true, "subject": ["RAIDER 1", "RAIDER 2", "RAIDER 3"]},
    {"id": "home", "text": "Bring ALPHA 2 home", "primary": false,
      "fail": {"kind": "destroyed", "names": ["ALPHA 2"], "all": false}}
  ]
}
```

The result rules (`ObjectiveBook`) read primaries only (a hidden primary counts: it is not done, so the mission cannot succeed
until it is shown and done, or completed while hidden): every primary done is a success (reason `every primary objective
done`), any primary failed is a failure (`objective failed: <id>`), and the player's death fails it (`player destroyed`).
`closing_lines` maps such a reason to the line said as the mission ends (the lint refuses a reason the mission cannot end
with). An objective is hidden until `active: true` or
`m.objective_add(id)`; its `success` and `fail` triggers (`fail` checked first) run on their own once shown, or the script
calls `m.objective_complete` / `m.objective_fail`.

**Every objective leads somewhere.** The target menu lists an active objective only when it can mark something for it. Name
that in `subject`: an actor, or a list of them for one row each (`["{civilian}", "NAV BETA"]`), among the ships, the buoys, the
gate and `BABYLON 5`. Without a `subject` it leads to the first actor in play its triggers name, else to their fixed place.
`m.objective_subject(id, names)` changes it while the mission runs; give it once the named thing is the one to go to. A name
that is not in play has no row, so a ship that comes later shows once it is there. The lint notes an objective that names
nothing.

## The script

A step is `step_<name>(m: MissionApi) -> void`, awaited to its end before the next starts. `MissionScript`
(`src/mission/mission_script.gd`) also offers `opening_until()` (the first step after a held-controls opening; holding X skips
to it) and `skip_block()` (steps the pause menu may skip together). `check_steps()` refuses a step with no method.

A worked example, cut down from `data/missions/civilian_escort.gd`:

```gdscript
extends MissionScript
## Picket duty: Alpha 1 and ALPHA 2 hold NAV ALPHA against one raid.

const RAIDER: Dictionary = {"type": "raider_fighter", "anchor": "origin", "behaviour": {"type": "ai", "profile": "raider"},
		"arrival": "jump", "via": "carrier"}
const POST: Vector3 = Vector3(0.0, 0.0, -2000.0)


func steps() -> Array[StringName]:
	return [&"brief", &"raid", &"done"]


func step_brief(m: MissionApi) -> void:
	await m.say(&"control_brief")
	m.objective_add(&"raiders")
	m.objective_add(&"home")
	m.waypoint("NAV ALPHA")
	await m.until(TriggerSpec.near_point("player", MissionKit.at(m, POST), 1000.0))


func step_raid(m: MissionApi) -> void:
	var names: PackedStringArray = MissionKit.names("RAIDER", 1, 3)
	# docked on the carrier, they are in play at once, so they can be sent
	MissionKit.spawn_wave(m, MissionKit.carried(RAIDER, "RAIDER CARRIER"), names, Vector3(-6000.0, 500.0, -4000.0),
			Vector3.RIGHT, 150.0, "player")
	m.say(&"control_raid")  # not awaited: it plays while they come in
	await m.until(TriggerSpec.destroyed(names))


func step_done(m: MissionApi) -> void:
	await m.say(&"control_success")
	m.objective_complete(&"raiders")  # the last primary: this ends the mission in success
```

This scenario needs `"pools": {"raider_fighter": 3, "starfury_ally": 1}` (the carrier is not pooled), a `nav_buoy` prop named
`NAV ALPHA`, a wing with `ALPHA 2`, and four dialog lines (`control_brief`, `control_raid`, `control_success`,
`alpha_2_leader_down`). Things to copy from the shipped missions:

- `civilian_escort.gd`: waves of raiders riding in on a carrier (a `carrier` `name` is an actor an objective can ask for
  destroyed), a civilian drawn by the seed (`m.filled(ScenarioLoader.CIVILIAN_PLACEHOLDER)`), `m.transient` so a
  skipped wave leaves nothing behind, `m.show_hull`, `m.hold_route_end`, an opening cinematic with the controls held.
- `tutorial.gd`: the station launch (`m.launch_from`, `m.launch_squadron`), control checks (`m.run_checks`), routes flown
  with an instructor (`m.fly_route`), `m.note` / `m.noted`, `m.checkpoint(label)` as the first line of a step a restart may begin at, `m.award_rank`, and its grading
  data in `data/missions/tutorial_rules.json`.

## Teaching a player who is ahead

- Say a line about steps to come with `await m.brief(&"line", [&"check", ...])` (or a trigger in place of the checks), everything else with
  `m.say`: a brief is dropped once the player has done any of it. After an `until`, `m.catch_up([lines])` drops lines you did not await.
- Give the mission its remarks for that with `func ahead_lines()`; without them the lines are dropped without a word.
- Never write a menu's words in a text. `{target:JUMPGATE}`, `{objective:NAV 1}`, `{order:form}`, and `{command:grid}` become the whole way through
  the menu; `{action:...}` becomes the control. A word that is filled in may start a sentence: it gets its capital.
- Point the objective at what the step is about: `m.objective_subject(&"id", ["NAME"])`, an empty list for nothing.
- `m.clock_start(best_s, good_s)`, `m.clock_strike()`, and `m.clock_stop()` show a timed run; `m.station_grid(on)` switches Babylon 5's defense grid.

## Capitals and minefields

- **A parked capital:** a `capitals[]` entry in the scenario (`type` a capital id from the catalogue, `name`, `offset`,
  `forward`, `helm` `hold` or `free`, `hangar`). It needs no pool and is not in `main.scenario_ships` (tests reach it through `main.scenario_capitals`, an array of
  `CapitalBody`). It is not a mission actor: the stage knows the player, the
  buoys, the jumpgates, pooled ships and carriers only, so a `destroyed` or `proximity` trigger, `m.alive` or a shot framing
  it never sees it. Ask for its loss with the fact `capitals_destroyed` (`{"kind": "fact", "fact": "capitals_destroyed",
  "at_least": 1}`) and for an approach with a point, not its name.
- **A capital that arrives:** `m.spawn` with `"via": "carrier"` and a `carrier` block (the carrier tactics options are listed
  in scenario-schema.md's words). Give the carrier a `name` and it is an actor.
- **A minefield at load:** a `minefields[]` entry (`faction`, `kind`, `pattern` and its size keys, `centre`, `count`,
  `seed`). **During the mission:** `m.lay_minefield(entry)`, the same entry plus `anchor` (`origin` or `player`) and `at`.
- **A whole fleet:** a `fleets[]` entry in the scenario, with `at_s` for one that comes later: its ships are built behind the loading
  screen. **During the mission:** `m.spawn_fleet(entry)`, the same entry plus `anchor`; it builds the ships then and there, which holds
  the game up for a moment, so keep it for a cinematic's start. `m.send_fleet_away(id)` sends one off. See
  [fleets.md](fleets.md).
- Whose orders a faction's capitals take: `capital_orders` in the scenario, or `m.set_capital_orders(faction, takes)`.
- Shots at ships that are not the player's enemies: nothing comes of them until `m.set_player_standing(true)`; then, as in free flight,
  warnings and in the end their side against him. With it come the calls to join a fight of his ship's people and civilians' calls for help.

## Pitfalls

Each rule names the code or test that holds it.

- **Wait, never poll.** A step waits only through `m` (`until`, `wait`, `say`, `player_did`, `until_objective`, `cinematic`,
  `check`), never on its own timers or signals: that is how `mission skip` fast-forwards a step and `mission goto` reaches a
  later one. In a skipped step every wait returns at once, so `while m.alive("X"): await m.wait(1.0)` spins; after
  `MissionApi.SKIP_SPIN_LIMIT` (1 000) such returns the step is reported with `push_error` and waits a tick at a time
  (`test_mission_sequencer.gd`: `test_a_polling_step_under_skip_is_reported_and_does_not_spin`).
- **A skip forces what it waits for.** A skipped `until` makes its trigger true: a proximity, area or `arrived` puts the
  actor at the goal, a `destroyed` takes the named ships out of play. World changes (`spawn`, `send`, objectives) still run.
  So a skipped run must leave the world as a flown one would: `m.transient` for ships that only matter in one step,
  `m.gather` for where a flown step leaves a group (`test_triggers.gd`: the `test_forced_*` tests).
- **The script ending does not end the mission.** Only `m.end`, the result rules or the player's death do. The last step
  completes the last primary or calls `m.end(true, ...)`; otherwise the mission runs on with no step (`test_every_mission.gd`:
  the dry run must end in success).
- **Not yet arrived is not destroyed.** `destroyed` counts a name only once it was seen in play and is gone, so an objective
  or an `until` may be live before its ships spawn. A name the game never had stays "not arrived", and forcing it releases
  nothing (`MissionWorld`; `test_triggers.gd`: `test_a_name_never_seen_in_play_is_not_destroyed`,
  `test_forcing_a_never_seen_name_releases_nothing_and_latches`). A typo in a name waits for ever.
- **Replacements reuse wing names.** `WingDirector.replenish` flies a replacement under the lost wingman's callsign when the
  next wave starts, so a `destroyed` on wing names is safe only as an objective's `fail` with `all` false (Civilian escort's
  `home`): it fails at the loss, before any replacement, and failure is final. A success trigger or an `until` on wing names
  can be met, or undone, by a replacement. Civilian escort runs no `waves` (which replenish) and pools exactly its two
  wingmen (`test_wing_replenish.gd`: `test_a_downed_wingman_is_replaced_by_its_callsign_when_the_next_wave_starts`).
- **Pools cover the worst case.** `m.spawn` takes a ship from the scenario's `pools`; a spawn past its pool is an error and
  the ship never comes. Count every ship any path through the script can spawn, at once or over time (Civilian escort:
  6 + 8 + 10 raiders, pool 24). Ships placed at load (`spawns`, `wings`) come out of the same pools
  (`test_mission_runner.gd`: `test_a_spawn_past_its_pool_is_an_error`; `test_every_mission.gd`'s skip run).
- **A place, not a buoy.** A buoy can be shot away in a fight beside it, and a trigger on its name then never holds. Test the
  ship against the buoy's point (`TriggerSpec.near_point(ship, point, radius)`, or `"to": [x, y, z]` in JSON), not
  `proximity` to the buoy (`civilian_escort.gd`'s `_near_beta`; `test_civilian_escort.gd`:
  `test_the_waves_and_the_arrival_do_not_need_nav_beta_in_one_piece`).
- **Never write a control's name.** A line, briefing, objective text or script string that means a control writes
  `{action:<name>}` (`Tap {action:autotrack}.`), or `{action:a,b}` when the pad and the keyboard use different actions;
  the radio panel draws the binding in use now as a button, key or mouse (`ControlSymbols`). `tests/unit/test_text_names_no_control.gd` reads `data/dialog/`,
  `data/missions/` and `data/scenarios/` and fails on a control named in prose or a placeholder that names no action of the
  input map (`project.godot`'s `[input]` section).
- **Say which control, once.** A line that asks for a control names it, unless a control check is open while it is said: the green line at the
  top shows the control then. `tests/unit/test_instructions_show_their_control.gd` reads `data/dialog/`; a line that only speaks of a control
  gets its reason there (`TELLS`).
- **A fighter cannot jump alone.** `"arrival": "jump"` opens the ship's own jump point only for a jump-capable hull (the
  catalogue's "jump capable" column); any other needs `"via": "gate"` (a scenario with a jumpgate) or `"via": "carrier"`,
  else the spawn is an error and the ship stays where it was placed (`MissionArrivals._jump_in`).
- **Send a ship once it is in play.** `m.send` refuses a ship not yet in play with an error: a `gate` arrival is out of play
  until it is through. A fighter riding docked on its carrier (`"carrier": {"arrival": "docked"}`) is in play at once.
- **Nothing after the end.** After `end` a step that waits never resumes and world changes are ignored.
- **`until_objective` on a hidden objective** warns and waits until it is shown and finished: `objective_add` it first.
- **Babylon 5 falling loses every mission** at once (`station destroyed`), with its own cut scene and screen; no script can prevent it.

## The check

`scripts/mission_check.sh <id>` (several ids, or `all`; a template's id checks the template) is the gate: the lint, then the dry
run and the skip run of `test_every_mission.gd` and your `tests/integration/test_<id>.gd`, each under the read lock, ending in
one `PASS` or `FAIL` line (logs in `reports/mission_check/`). `--fast` leaves out your test: about 15 s for both shipped
missions, whose own tests take some 5 and 7 minutes. The runs wait until the lint passes. The lint (`MissionLint`,
`src/mission/mission_lint.gd`) prints each problem as `<file>:<line>: <check>: <what is wrong>`: `loads` (the scenario loads;
`scenario_id` is the file's name; a template's id is no shipped mission's), `steps` (the script compiles, a method per step),
`dialog` (every `m.say`, `dialog_finished` and closing line is in the dialog file; speakers known; every closing reason is one
the mission can end with), `words` (the script's ship types, behaviour types, AI profiles, orders, formations, facts and
actions), `cinematics` (take lengths, actors in play at the start, every shot played exists), `actors` (an objective's actor is
a spawn, prop, jumpgate, wing callsign, or a name the script spawns) and `anchor` (its place is in `data/star_systems.json`).
It reads the script as text, so an id built at run time (`"course_%s" % rating`) is left to the dry run. A spawn name counts
only in an entry given to `m.spawn`, `MissionKit.carried` or `spawn_wave`, or in a `carrier` block, and only as a literal, a
constant, a local `var`, a loop over literals, a format string or a `MissionKit.names` run; a `"name"` in any other dictionary
names no ship. A spawn name built another way (a function's result, a parameter) turns an unmatched objective name into a
`note` left to the dry run, not a problem.

## Testing

`MissionTestCase` helpers, one each: `fly(id, seed)` starts the mission in the real Main (`main`); `goto(step)` and
`skip_to_end()` move it; `run(line)` is a console line; `api()` the running `MissionApi` (`api().has_ended()`, `api().step_name()`,
`api().objective_state(id)`); `wait_for(what, func() -> bool, max_ticks)` waits for a state; `journal_has(prefix)`,
`assert_ended(success, reason)`, `debrief()` read the result; `main.scenario_ships` are the scenario's load-time `spawns` (not
capitals, see above, and not ships from `m.spawn`: check those with `api().alive(name)`; `run("kill all")` destroys only `raider_fighter` ships);
`dry_run(id, seed)` plays the script alone in milliseconds. The journal lists world changes in order
(`spawn RAIDER 1 raider_fighter`, `end success: ...`). Objectives write `objective_add <id>` when the script shows one (an
`active: true` objective writes nothing), `objective_complete <id>` / `objective_fail <id>` when the script calls the verb,
and `objective <id> done` / `objective <id> failed` when its own trigger fires or a skip forces it (so after `skip_to_end`
an objective held by an `until_objective` wait shows the `objective <id> done` form). Assert a script-completed objective
with `objective_state` or `journal_has("objective_complete <id>")`; `journal_has` matches a prefix, so `<id>` also matches `<id>_2`:

```gdscript
extends MissionTestCase


func test_the_raid_comes_and_it_ends_in_success() -> void:
	await fly(&"picket_duty", 1)
	await goto(&"raid")
	assert_true(journal_has("spawn RAIDER 1"))
	await skip_to_end()
	assert_ended(true)
```

Run one file, under the read lock (`docs/agent-workflow.md`, "Locks"), against HEAD plus your staged changes
(`docs/agent-workflow.md`, "Scratch copies"):

```
SCS_LOCK_LABEL=<task> scripts/godot_lock.sh read -- .tools/godot/godot --headless --path . \
  -s addons/gut/gut_cmdln.gd -gtest=res://tests/integration/test_<id>.gd -gexit
```

Then the same with `-gtest=res://tests/integration/test_every_mission.gd`, and `tests/unit/test_text_names_no_control.gd`.

Seeded win-rate runs for a milestone's balance criterion live in `tests/fixtures/balance_tests.gd`; `tests/balance_suite.txt` lists the files (`scripts/run_tests.sh --balance`).

## Console commands a mission needs

Open the console with the ` key (full list: `info.md`).

| Command | Does |
|---|---|
| `play <id> [seed]` | Plays the mission through the loading screen; the same seed plays the same run. |
| `mission status` | Id, title, state, step n/N, time, result. |
| `mission goto <step>` | Skips every step before `<step>`. |
| `mission skip` | Fast-forwards the current step, making what it waits for true. |
| `mission objectives` / `mission journal` | Every objective's state; the tail of the journal. |
| `state mission`, `state dialog`, `state debrief` | The mission, the comms panel, the last debrief as key = value. |
| `god on`, `kill all`, `kill target` | Invulnerable player; destroy every raider or the target. |
| `retry [start\|checkpoint]` | From the debrief, the same mission and seed again. |

## Checklist

- [ ] `data/scenarios/<id>.json` loads (`play <id>` or the dry run); `scenario_id` is `<id>`; `order` set.
- [ ] Every ship the script spawns is in `pools`, counted for the worst case.
- [ ] Every `m.say` id and every `closing_lines` value is in `data/dialog/<id>.json`, with a known speaker.
- [ ] No control named in prose; `{action:<name>}` only.
- [ ] Every step waits through `m` only; no polling loop.
- [ ] Triggers on places, not buoys; no success trigger or `until` on wing names.
- [ ] The last step ends the mission; `scripts/mission_check.sh <id>` ends in `PASS`.
- [ ] `tests/integration/test_<id>.gd` passes; the `.uid` files are committed.

## When the API is not enough

A new verb or trigger kind is framework work: read "Adding a verb or trigger" in `docs/architecture/missions.md`; add the
verb to the facade `src/mission/mission_api.gd` with a doc comment (its body goes in the helper of its kind: `MissionWaits`,
`MissionStageVerbs`, `MissionObjectives` or `MissionTriggers`) and to `MissionApiDoc.GROUPS`, then run
`scripts/gen_mission_api.sh`; a new scenario key goes into the key list of its block's reader (`ScenarioLoader`,
`ScenarioPlaces`, `ScenarioShips` or `ScenarioWings`; `docs/missions/scenario-schema.md` says which) and
`scripts/gen_scenario_schema.sh`.
