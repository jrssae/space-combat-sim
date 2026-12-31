class_name MissionApi
extends MissionApiCore
## Everything a mission script sees (architecture §18 D51): the verbs on `m` in `step_<name>(m)`, and nothing else. The state,
## the result rules and the runner side live in `MissionApiCore`; each verb's body lives in the helper of its kind
## (`MissionWaits`, `MissionStageVerbs`, `MissionObjectives`, `MissionTriggers`), so a verb here is a forwarder.
##
## Script surface: `docs/missions/api.md`, generated from the doc comments below by `scripts/gen_mission_api.sh`
## (`MissionApiDoc` says which methods are verbs).


# --- awaits ------------------------------------------------------------------------------------------------------------


## Shows the comms line `line_id` and waits until it has finished showing.
func say(line_id: StringName, interrupt: bool = false) -> void:
	await _waits.say(line_id, interrupt, dialog_book)


## Says `line_id` about steps still to come and waits until it is out; once the player has done any of them the line is dropped and
## a remark takes its place. `about`: the ids of the steps' control checks (an `Array`), or a condition as `until` takes.
func brief(line_id: StringName, about: Variant) -> void:
	await _waits.brief(line_id, about, dialog_book, check_book)


## The player has done what the lines `line_ids` tell him to: those still showing or waiting are dropped and a remark takes their
## place. For lines said without `await`.
func catch_up(line_ids: Array) -> void:
	_waits.catch_up(line_ids, dialog_book)


## Waits `seconds` of sim time.
func wait(seconds: float) -> void:
	await _waits.wait(seconds)


## Waits until `condition` holds: a `Trigger`, or its JSON dictionary (`TriggerSpec`).
func until(condition: Variant) -> void:
	await _waits.until(condition)


## Waits until objective `id` is done or failed.
func until_objective(id: StringName) -> void:
	await _waits.until_objective(id)


## Waits until the player performs `action` (a `PlayerActions.NAMES` word).
func player_did(action: StringName) -> void:
	await _waits.player_did(action)


## Plays the scenario's shot `shot_id` and waits until it ends or the player skips it.
func cinematic(shot_id: StringName) -> void:
	await _waits.cinematic(shot_id)


## Runs control check `check_id` and waits until the player has passed it.
func check(check_id: StringName) -> void:
	await run_checks([check_id])


## Runs the control checks `ids` in order and waits until the last has passed.
func run_checks(ids: Array) -> void:
	await _waits.run_checks(ids, check_book, dialog_book)


## From now on what the player does counts toward the checks `ids` before they open: one whose `already` is `shown` then passes
## unasked. An empty list ends the watch.
func watch_checks(ids: Array) -> void:
	_waits.watch_checks(ids, check_book)


# --- world changes -----------------------------------------------------------------------------------------------------


## Takes a ship from its pool: a scenario spawn plus `arrival`, `via`, `carrier` and `invulnerable`
## (keys: `docs/missions/scenario-schema.md`).
func spawn(entry: Dictionary) -> Combatant:
	return _verbs.spawn(entry)


## Sends the AI ship `ship_name` out through the scene's jumpgate: the orange vortex opens as it nears and it leaves play
## once through.
func depart(ship_name: String) -> bool:
	return _verbs.depart(ship_name)


## Sends `ship_name`'s pilot at `target_name`.
func send(ship_name: String, target_name: String) -> bool:
	return _verbs.send(ship_name, target_name)


## Sends the AI craft `craft_name` to dock at the ship `ship_name`, at collar `port_name` ("" its nearest free one).
func dock_at(craft_name: String, ship_name: String = "", port_name: String = "") -> bool:
	return _verbs.dock_at(craft_name, ship_name, port_name)


## Sends the craft `craft_name`, mated on a ship's collar, on its way again.
func undock(craft_name: String) -> bool:
	return _verbs.undock(craft_name)


## Ships that matter only while this step plays (a wave): a skip releases them at once, so it leaves no wave behind.
func transient(names: PackedStringArray) -> void:
	if _verbs.transient(names, _seq.skipping):
		settle()


## Shows objective `id`: a declared one, or a new one when `text` is given.
func objective_add(id: StringName, text: String = "", primary: bool = true) -> bool:
	if not _goals.add(id, text, primary):
		return false
	if stage != null:
		stage.refresh(world, watched())  # the snapshot learns about its actors as soon as it shows, not a tick later
	return true


## From now on objective `id` leads to what `names` says (ships, buoys, the gate, the station), each one in play a row of the
## target menu; an empty list goes back to what its triggers name.
func objective_subject(id: StringName, names: PackedStringArray) -> bool:
	return _goals.lead(id, names)


## Completes objective `id`.
func objective_complete(id: StringName) -> bool:
	return _finish_objective(id, true)


## Fails objective `id`.
func objective_fail(id: StringName) -> bool:
	return _finish_objective(id, false)


## Sends the AI ship `ship_name` on along the scenario's route `route_name`.
func fly_route(ship_name: String, route_name: String) -> bool:
	return _verbs.fly_route(ship_name, route_name)


## From now on the AI ship `ship_name` returns to its route's end whenever something takes it away after it has flown it.
func hold_route_end(ship_name: String) -> bool:
	return _verbs.hold_route_end(ship_name)


## Marks an actor with the HUD's waypoint (its name), or clears it (null or "").
func waypoint(target: Variant) -> void:
	if has_ended():
		return
	waypoint_name = "" if target == null else String(target).strip_edges()
	waypoint_serial += 1
	journal.append("waypoint %s" % (waypoint_name if not waypoint_name.is_empty() else "none"))


## Starts a timed run on the HUD: the time to the hundredth of a second, with the best mark up to `best_s` seconds, the good one up to `good_s` and a
## plain one past it. Nothing shows in a skipped step.
func clock_start(best_s: float, good_s: float) -> void:
	if has_ended():
		return
	clock.start(best_s, good_s)
	if _seq.skipping:
		clock.clear()


## The timed run is spoiled: a red cross stands beside its time from now on, also while the stopped time is held.
func clock_strike() -> void:
	clock.strike()


## Stops the timed run and returns its time, s. The HUD holds the time and its mark for a few seconds.
func clock_stop() -> float:
	return clock.stop()


## Launches the player from wing `wing`'s Cobra bay door `door` and waits for the hand-off: its door opens, it drops from its
## rack with the launch camera's shots and is let go with the drum's surface velocity; its wingmen take the arm's other racks.
func launch_from(wing: String, door: int) -> void:
	await _waits.launch_from(wing, door)


## Plays the squadron-launch cinematic and waits for the player's hand-off: the squadron's flights launch from wing `wing`'s
## arm (empty: the player's wing, else alpha), flip and form up filmed from outside, then the player launches alone from door
## `door` (0: the data's).
func launch_squadron(wing: String = "", door: int = 0, flights: int = 0) -> void:
	await _waits.launch_squadron(wing, door, flights)


## Plays the station tour's stop `stop` on the cinematic camera and waits until it ends or the player skips it.
func tour(stop: String = "", captions: bool = true) -> void:
	await _waits.tour(stop, captions)


## Puts the ship `ship_name` at `at` (metres from the scenario's origin), nose along `facing`, at rest: a cut between scenes,
## made as a cinematic ends or with the controls held.
func put(ship_name: String, at: Vector3, facing: Vector3 = Vector3.FORWARD) -> void:
	_verbs.put(ship_name, at, facing)


## Takes the ships `names` out of play with no explosion and no kill credit (drones recalled when a drill is over).
func dismiss(names: Array) -> void:
	_verbs.dismiss(names)


## The name of the player's selected target ("" for none, or without a stage).
func player_target() -> String:
	return stage.player_target() if stage != null else ""


## Starts or stops the station's run of civilians between the jumpgate and the bays.
func traffic(on: bool) -> void:
	_verbs.traffic(on)


## Launches `count` more Starfuries of the station's wing `wing` (the places not flown, at most).
func scramble(wing: String, count: int = 12) -> bool:
	return _verbs.scramble(wing, count)


## Sends the AI ship `ship_name` along `points` (Vector3, metres from the scenario's origin) at `cruise_mps`; `paced`, it waits
## for the player as an instructor does.
func fly(ship_name: String, points: Array, cruise_mps: float, paced: bool = false) -> void:
	_verbs.fly(ship_name, points, cruise_mps, paced)


## The AI ship `ship_name` flies the demo `demo_name` (`Manoeuvres.NAMES`) where it is.
func demo(ship_name: String, demo_name: StringName) -> void:
	_verbs.demo(ship_name, demo_name)


## Gives the AI ship `ship_name` a pilot of `profile` (`AiProfile.PATHS`); "" gives it back the pilot it had.
func pilot(ship_name: String, profile: String = "") -> void:
	_verbs.pilot(ship_name, profile)


## Puts the AI ship `ship_name` in the player's flight, where it takes the player's wing orders.
func join_flight(ship_name: String) -> void:
	_verbs.join_flight(ship_name)


## Takes the AI ship `ship_name` out of the player's flight: its slot is free and it flies for itself again.
func leave_flight(ship_name: String) -> void:
	_verbs.leave_flight(ship_name)


## Switches Babylon 5's defense grid on or off (it starts on), without a word from Control.
func station_grid(on: bool) -> void:
	_verbs.station_grid(on)


## Control's docking offer (M8-T06) is this mission's to say (`TriggerSpec.fact(&"dock_offers")`): the HUD's own line stays off.
func own_dock_offer() -> void:
	if stage != null:
		stage.own_dock_offer()


## The place `ahead_m` in front of the scene's jumpgate, where its arrivals come out; null with no gate (or no stage).
func gate_point(ahead_m: float) -> UniversePos:
	return stage.gate_point(ahead_m) if stage != null else null


## Where a step that was flown leaves these ships together (the player and its flight at the jumpgate): in a skipped step
## they are put at `at`, `spacing_m` apart, their velocity kept.
func gather(names: Array, at: UniversePos, spacing_m: float = 150.0) -> void:
	_verbs.gather(names, at, spacing_m, _seq.skipping)


## The hold of the mining ship `ship_name`: `{open (0 shut to 1), ordered, at (UniversePos), radius_m, way_in_m}`, a ball about `at` that
## is clear while it stands open and the widest rock that gets in; {} for a ship with none or out of play.
func hold_of(ship_name: String) -> Dictionary:
	return stage.hold_of(ship_name) if stage != null else {}


## A number the game counts about the run (`MissionFacts.NAMES`), as of the last tick.
func fact(fact_name: StringName) -> float:
	return world.fact(fact_name)


## Runs `action` once, at the first tick `condition` holds (a `Trigger` or its dictionary), while the steps go on: for what may
## happen at any time (a docking offer, the first shot of a raid). It does not hold a step up and a skip does not force it.
func when(condition: Variant, action: Callable) -> void:
	_triggers.when(condition, action, world, has_ended)


## Keeps one of the script's own facts (a course time, a rating): `noted` reads it back, and a checkpoint restart keeps it.
func note(key: StringName, value: Variant) -> void:
	notes[key] = value
	journal.append("note %s %s" % [key, value])


## Reads back a fact `note` kept, or `fallback` when there is none.
func noted(key: StringName, fallback: Variant = null) -> Variant:
	return notes.get(key, fallback)


## Saves a checkpoint, as the first thing the running step does: from now on the pause menu, a lost mission's debrief and the
## mission's page under Campaign offer a restart from this step (`label` names it: "the raid's start"), with the ships, the losses, the objectives,
## the notes and the time as they are now. A skipped step saves none.
func checkpoint(label: String) -> void:
	journal.append("checkpoint %s" % step_name())
	_keep_checkpoint(label)


## Adds a line to the debrief's panel.
func debrief_line(text: String) -> void:
	debrief_lines.append(text)


## The rank this mission earns (`Career.RANKS`); the game saves it when the mission ends in success.
func award_rank(p_rank: StringName) -> void:
	rank = p_rank
	journal.append("rank %s" % p_rank)


## Sends `count` raiders at the station: they come out of the scene's jumpgate when it has one and go for the grid's mounts
## and whoever fires at them; `scramble` launches the station's wings named in `data/station/traffic.json` against them.
func raid_station(count: int, scramble: bool = true) -> void:
	_verbs.raid_station(count, scramble)


## Lays a minefield: `entry` is a `MineFieldPlan` entry (`faction`, `kind`, `pattern` and its numbers, `seed`) plus `anchor`
## ("origin", the scenario's, or "player", where the player is now) and `at` ([x, y, z] metres from the anchor, default 0).
func lay_minefield(entry: Dictionary) -> bool:
	return _verbs.lay_minefield(entry)


## Brings a whole fleet in: `entry` is a line of the scenario's `fleets` (docs/missions/scenario-schema.md) plus `anchor` ("origin",
## or "player": `at` is from where the player is now). Its ships are built now, which holds the game up for a moment: a fleet known
## beforehand belongs in the scenario with its `at_s`.
func spawn_fleet(entry: Dictionary) -> bool:
	return _verbs.spawn_fleet(entry)


## Sends a fleet away, by its file's id or name: each warship by its own way out, its wings after it.
func send_fleet_away(fleet_name: String) -> bool:
	return _verbs.send_fleet_away(fleet_name)


## Puts `ship_name`'s name and hull on the HUD as a bar while the mission runs (the ship being escorted).
func show_hull(ship_name: String) -> void:
	if has_ended() or ship_name.strip_edges().is_empty() or hull_bars.has(ship_name):
		return
	hull_bars.append(ship_name)
	journal.append("show_hull %s" % ship_name)


## Whether `faction`'s capitals take the player's orders from the comms menu (M10-T77, Q100), over the scenario's word and its
## relation to the player. Renegades never do and the Earth Alliance always does, whatever is set here.
func set_capital_orders(faction: StringName, takes: bool) -> void:
	if has_ended():
		return
	capital_orders[faction] = takes
	journal.append("set_capital_orders %s %s" % [faction, "on" if takes else "off"])


## Has the capital `ship_name` die as in a cutscene, its blasts throwing the full spray of glowing bits and scraps, or (`on` false)
## as in any battle. False when it is not in play.
func set_cutscene_death(ship_name: String, on: bool = true) -> bool:
	if has_ended():
		return false
	journal.append("set_cutscene_death %s %s" % [ship_name, "on" if on else "off"])
	return stage != null and stage.set_cutscene_death(ship_name, on)


## Whether the player's hits on ships that are not his enemies count against him, as in free flight: warnings, then their side hostile to
## him (`PlayerStanding`). Off in a mission until it asks.
func set_player_standing(counts: bool) -> void:
	if has_ended():
		return
	player_standing = counts
	journal.append("set_player_standing %s" % ("on" if counts else "off"))


## Holds or frees the player's controls: while held, `Main` zeroes their flight and combat commands and the ship flies on.
func lock_controls(on: bool) -> void:
	if has_ended():
		return
	controls_locked = on
	journal.append("lock_controls %s" % ("on" if on else "off"))


## Ends the mission now.
func end(success: bool, reason: String = "") -> void:
	_end_mission(success, reason)


# --- reads -------------------------------------------------------------------------------------------------------------


## Sim seconds since the mission began.
func time_s() -> float:
	return world.time_s


## Whether the actor `actor` is still in play.
func alive(actor: String) -> bool:
	if stage != null:
		stage.refresh(world, PackedStringArray([actor]))
	return world.is_alive(actor)


## The state of objective `id`: `hidden`, `active`, `done` or `failed` (`&""` for an id with no objective).
func objective_state(id: StringName) -> StringName:
	return book.state_of(id)


## `text` with the scenario's placeholders filled in ("{civilian}" becomes the drawn ship's name).
func filled(text: String) -> String:
	return String(ScenarioLoader.fill_placeholders(text, placeholders))
