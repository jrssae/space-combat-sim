# Mission script API

What a mission script calls on `m` in `step_<name>(m)` (`data/missions/*.gd`), and the trigger kinds `m.until` and `m.when`
accept. The lists below are generated from the doc comments of `src/mission/mission_api.gd`, `TriggerSpec` and
`MissionKit`: do not edit between the markers; run `scripts/gen_mission_api.sh` after changing any of them, and
`test_mission_api_doc.gd` fails while the page is stale. A method is a verb when `MissionApiDoc.GROUPS` names it; the runner's own methods (`begin`, `tick`, `skip`, `goto`...)
are listed in `MissionApiDoc.RUNNER_ONLY` and left out, and the test refuses a public method in neither list. `await` marks a
verb that takes sim time. `m.needs_station = false` lets Babylon 5 fall without losing the mission. Scenario keys:
`scenario-schema.md`.

<!-- generated:api -->

### Waits

- `await m.say(line_id: StringName, interrupt: bool = false)`: Shows the comms line `line_id` and waits until it has finished showing.
- `await m.brief(line_id: StringName, about: Variant)`: Says `line_id` about steps still to come and waits until it is out; once the player has done any of them the line is dropped and a remark takes its place.
- `m.catch_up(line_ids: Array)`: The player has done what the lines `line_ids` tell him to: those still showing or waiting are dropped and a remark takes their place.
- `await m.wait(seconds: float)`: Waits `seconds` of sim time.
- `await m.until(condition: Variant)`: Waits until `condition` holds: a `Trigger`, or its JSON dictionary (`TriggerSpec`).
- `await m.until_objective(id: StringName)`: Waits until objective `id` is done or failed.
- `await m.player_did(action: StringName)`: Waits until the player performs `action` (a `PlayerActions.NAMES` word).
- `await m.cinematic(shot_id: StringName)`: Plays the scenario's shot `shot_id` and waits until it ends or the player skips it.
- `await m.check(check_id: StringName)`: Runs control check `check_id` and waits until the player has passed it.
- `await m.run_checks(ids: Array)`: Runs the control checks `ids` in order and waits until the last has passed.
- `m.watch_checks(ids: Array)`: From now on what the player does counts toward the checks `ids` before they open: one whose `already` is `shown` then passes unasked.

### World

- `m.spawn(entry: Dictionary) -> Combatant`: Takes a ship from its pool: a scenario spawn plus `arrival`, `via`, `carrier` and `invulnerable` (keys: `docs/missions/scenario-schema.md`).
- `m.depart(ship_name: String) -> bool`: Sends the AI ship `ship_name` out through the scene's jumpgate: the orange vortex opens as it nears and it leaves play once through.
- `m.send(ship_name: String, target_name: String) -> bool`: Sends `ship_name`'s pilot at `target_name`.
- `m.transient(names: PackedStringArray)`: Ships that matter only while this step plays (a wave): a skip releases them at once, so it leaves no wave behind.
- `m.fly_route(ship_name: String, route_name: String) -> bool`: Sends the AI ship `ship_name` on along the scenario's route `route_name`.
- `m.hold_route_end(ship_name: String) -> bool`: From now on the AI ship `ship_name` returns to its route's end whenever something takes it away after it has flown it.
- `m.put(ship_name: String, at: Vector3, facing: Vector3 = Vector3.FORWARD)`: Puts the ship `ship_name` at `at` (metres from the scenario's origin), nose along `facing`, at rest: a cut between scenes, made as a cinematic ends or with the controls held.
- `m.dismiss(names: Array)`: Takes the ships `names` out of play with no explosion and no kill credit (drones recalled when a drill is over).
- `m.fly(ship_name: String, points: Array, cruise_mps: float, paced: bool = false)`: Sends the AI ship `ship_name` along `points` (Vector3, metres from the scenario's origin) at `cruise_mps`; `paced`, it waits for the player as an instructor does.
- `m.demo(ship_name: String, demo_name: StringName)`: The AI ship `ship_name` flies the demo `demo_name` (`Manoeuvres.NAMES`) where it is.
- `m.pilot(ship_name: String, profile: String = "")`: Gives the AI ship `ship_name` a pilot of `profile` (`AiProfile.PATHS`); "" gives it back the pilot it had.
- `m.join_flight(ship_name: String)`: Puts the AI ship `ship_name` in the player's flight, where it takes the player's wing orders.
- `m.leave_flight(ship_name: String)`: Takes the AI ship `ship_name` out of the player's flight: its slot is free and it flies for itself again.
- `m.gather(names: Array, at: UniversePos, spacing_m: float = 150.0)`: Where a step that was flown leaves these ships together (the player and its flight at the jumpgate): in a skipped step they are put at `at`, `spacing_m` apart, their velocity kept.
- `m.gate_point(ahead_m: float) -> UniversePos`: The place `ahead_m` in front of the scene's jumpgate, where its arrivals come out; null with no gate (or no stage).
- `m.dock_at(craft_name: String, ship_name: String = "", port_name: String = "") -> bool`: Sends the AI craft `craft_name` to dock at the ship `ship_name`, at collar `port_name` ("" its nearest free one).
- `m.undock(craft_name: String) -> bool`: Sends the craft `craft_name`, mated on a ship's collar, on its way again.
- `m.lay_minefield(entry: Dictionary) -> bool`: Lays a minefield: `entry` is a `MineFieldPlan` entry (`faction`, `kind`, `pattern` and its numbers, `seed`) plus `anchor` ("origin", the scenario's, or "player", where the player is now) and `at` ([x, y, z] metres from the anchor, default 0).
- `m.spawn_fleet(entry: Dictionary) -> bool`: Brings a whole fleet in: `entry` is a line of the scenario's `fleets` (docs/missions/scenario-schema.md) plus `anchor` ("origin", or "player": `at` is from where the player is now).
- `m.send_fleet_away(fleet_name: String) -> bool`: Sends a fleet away, by its file's id or name: each warship by its own way out, its wings after it.

### Objectives and HUD

- `m.objective_add(id: StringName, text: String = "", primary: bool = true) -> bool`: Shows objective `id`: a declared one, or a new one when `text` is given.
- `m.objective_subject(id: StringName, names: PackedStringArray) -> bool`: From now on objective `id` leads to what `names` says (ships, buoys, the gate, the station), each one in play a row of the target menu; an empty list goes back to what its triggers name.
- `m.objective_complete(id: StringName) -> bool`: Completes objective `id`.
- `m.objective_fail(id: StringName) -> bool`: Fails objective `id`.
- `m.waypoint(target: Variant)`: Marks an actor with the HUD's waypoint (its name), or clears it (null or "").
- `m.show_hull(ship_name: String)`: Puts `ship_name`'s name and hull on the HUD as a bar while the mission runs (the ship being escorted).
- `m.clock_start(best_s: float, good_s: float)`: Starts a timed run on the HUD: the time to the hundredth of a second, with the best mark up to `best_s` seconds, the good one up to `good_s` and a plain one past it.
- `m.clock_strike()`: The timed run is spoiled: a red cross stands beside its time from now on, also while the stopped time is held.
- `m.clock_stop() -> float`: Stops the timed run and returns its time, s.
- `m.lock_controls(on: bool)`: Holds or frees the player's controls: while held, `Main` zeroes their flight and combat commands and the ship flies on.
- `m.end(success: bool, reason: String = "")`: Ends the mission now.

### Station

- `await m.launch_from(wing: String, door: int)`: Launches the player from wing `wing`'s Cobra bay door `door` and waits for the hand-off: its door opens, it drops from its rack with the launch camera's shots and is let go with the drum's surface velocity; its wingmen take the arm's other racks.
- `await m.launch_squadron(wing: String = "", door: int = 0, flights: int = 0)`: Plays the squadron-launch cinematic and waits for the player's hand-off: the squadron's flights launch from wing `wing`'s arm (empty: the player's wing, else alpha), flip and form up filmed from outside, then the player launches alone from door `door` (0: the data's).
- `await m.tour(stop: String = "", captions: bool = true)`: Plays the station tour's stop `stop` on the cinematic camera and waits until it ends or the player skips it.
- `m.traffic(on: bool)`: Starts or stops the station's run of civilians between the jumpgate and the bays.
- `m.scramble(wing: String, count: int = 12) -> bool`: Launches `count` more Starfuries of the station's wing `wing` (the places not flown, at most).
- `m.raid_station(count: int, scramble: bool = true)`: Sends `count` raiders at the station: they come out of the scene's jumpgate when it has one and go for the grid's mounts and whoever fires at them; `scramble` launches the station's wings named in `data/station/traffic.json` against them.
- `m.station_grid(on: bool)`: Switches Babylon 5's defense grid on or off (it starts on), without a word from Control.
- `m.own_dock_offer()`: Control's docking offer is this mission's to say (`TriggerSpec.fact(&"dock_offers")`): the HUD's own line stays off.

### Capitals

- `m.set_capital_orders(faction: StringName, takes: bool)`: Whether `faction`'s capitals take the player's orders from the comms menu, over the scenario's word and its relation to the player.
- `m.set_cutscene_death(ship_name: String, on: bool = true) -> bool`: Has the capital `ship_name` die as in a cutscene, its blasts throwing the full spray of glowing bits and scraps, or (`on` false) as in any battle.
- `m.set_player_standing(counts: bool)`: Whether the player's hits on ships that are not his enemies count against him, as in free flight: warnings, then their side hostile to him (`PlayerStanding`).

### Queries

- `m.time_s() -> float`: Sim seconds since the mission began.
- `m.alive(actor: String) -> bool`: Whether the actor `actor` is still in play.
- `m.objective_state(id: StringName) -> StringName`: The state of objective `id`: `hidden`, `active`, `done` or `failed` (`&""` for an id with no objective).
- `m.filled(text: String) -> String`: `text` with the scenario's placeholders filled in ("{civilian}" becomes the drawn ship's name).
- `m.fact(fact_name: StringName) -> float`: A number the game counts about the run (`MissionFacts.NAMES`), as of the last tick.
- `m.hold_of(ship_name: String) -> Dictionary`: The hold of the mining ship `ship_name`: `{open (0 shut to 1), ordered, at (UniversePos), radius_m, way_in_m}`, a ball about `at` that is clear while it stands open and the widest rock that gets in; {} for a ship with none or out of play.
- `m.player_target() -> String`: The name of the player's selected target ("" for none, or without a stage).
- `m.noted(key: StringName, fallback: Variant = null) -> Variant`: Reads back a fact `note` kept, or `fallback` when there is none.

### Bookkeeping

- `m.when(condition: Variant, action: Callable)`: Runs `action` once, at the first tick `condition` holds (a `Trigger` or its dictionary), while the steps go on: for what may happen at any time (a docking offer, the first shot of a raid).
- `m.note(key: StringName, value: Variant)`: Keeps one of the script's own facts (a course time, a rating): `noted` reads it back, and a checkpoint restart keeps it.
- `m.checkpoint(label: String)`: Saves a checkpoint, as the first thing the running step does: from now on the pause menu, a lost mission's debrief and the mission's page under Campaign offer a restart from this step (`label` names it: "the raid's start"), with the ships, the losses, the objectives, the notes and the time as they are now.
- `m.debrief_line(text: String)`: Adds a line to the debrief's panel.
- `m.award_rank(p_rank: StringName)`: The rank this mission earns (`Career.RANKS`); the game saves it when the mission ends in success.

### Trigger kinds

Built from JSON (`kind` plus the keys) or by a builder below; key details in `scenario-schema.md`.

- `proximity`: actor, to, radius_m
- `area`: actor, centre, radius_m
- `timer`: seconds
- `destroyed`: names, name, all
- `dialog_finished`: line
- `input_performed`: action
- `arrived`: actor, at, radius_m
- `fact`: fact, at_least, below
- `targeted`: actor

### Trigger builders

`proximity` and `near_point` return a `TriggerProximity`: set its `place_at` (a `UniversePos`) to choose where a skip
puts the actor (a mark on the way, not the goal itself).

- `TriggerSpec.proximity(actor: String, other: String, radius_m: float) -> TriggerProximity`: `actor` within `radius_m` of the actor `other`.
- `TriggerSpec.near_point(actor: String, point: UniversePos, radius_m: float) -> TriggerProximity`: `actor` within `radius_m` of a universe point.
- `TriggerSpec.area(actor: String, centre: UniversePos, radius_m: float) -> TriggerArea`: `actor` inside the sphere of `radius_m` around `centre`; forced, it is placed at the centre.
- `TriggerSpec.timer(seconds: float) -> TriggerTimer`: `seconds` of sim time have passed since the trigger began.
- `TriggerSpec.destroyed(names: Variant, all: bool = true) -> TriggerDestroyed`: Every one of `names` out of play (`all`), or any one of them.
- `TriggerSpec.dialog_finished(line_id: StringName) -> TriggerDialogFinished`: The comms line `line_id` has finished showing.
- `TriggerSpec.input_performed(action: StringName) -> TriggerInputPerformed`: The player has performed `action` (a `PlayerActions.NAMES` word).
- `TriggerSpec.arrived(actor: String, point: UniversePos = null, radius_m: float = Route.ARRIVAL_M) -> TriggerArrived`: An AI actor at a point (within `radius_m`), or with no point at the end of the route it leads.
- `TriggerSpec.fact(fact_name: StringName, at_least: float = 1.0, below: bool = false) -> TriggerFact`: A number the game keeps about the run has reached `at_least` (with `below`: has fallen under it).
- `TriggerSpec.targeted(actor: String) -> TriggerTargeted`: The player has `actor` selected as the target.

### MissionKit

- `MissionKit.at(m: MissionApi, point: Vector3) -> UniversePos`: The point `point` (metres from the scenario's origin) as a place in the mission's star system, for a trigger or `m.gather`.
- `MissionKit.names(prefix: String, first: int, count: int) -> PackedStringArray`: `count` names numbered on from `first`: `names("RAIDER", 7, 3)` is RAIDER 7, RAIDER 8, RAIDER 9.
- `MissionKit.line_up(centre: Vector3, side: Vector3, spacing_m: float, count: int) -> PackedVector3Array`: `count` points `spacing_m` apart along `side`, centred on `centre`: where a wave's ships appear side by side.
- `MissionKit.carried(template: Dictionary, carrier_name: String) -> Dictionary`: A copy of the spawn entry `template` that rides in docked on a carrier named `carrier_name`: the carrier jumps in, launches it, and as a named actor can be asked for destroyed.
- `MissionKit.spawn_wave(m: MissionApi, template: Dictionary, wave_names: PackedStringArray, centre: Vector3, side: Vector3, spacing_m: float, target: String = "")`: Spawns one ship of `template` per name in `wave_names`, lined up across `side` at `centre` (`line_up`), and sends each at `target` when one is given.

<!-- /generated:api -->
