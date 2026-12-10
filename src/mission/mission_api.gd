class_name MissionApi
extends RefCounted
## Everything a mission script sees (architecture §18 D51), and the mission's bookkeeping behind it: the objectives, the
## result rules and the per-tick evaluation. Pure apart from the optional `MissionStage`, which carries world changes into the
## game; without one (tests) they land in the `MissionWorld` snapshot only. A facade: the waits and the comms live in
## `MissionWaits` (lines, cinematics, control checks, and how a skip treats each), the other world changes in
## `MissionStageVerbs`, the objective verbs in `MissionObjectives`, the triggers beside the objectives' in `MissionTriggers`.
##
## Script surface (`m` in `step_<name>(m)`): `docs/missions/api.md`, generated from the doc comments below by
## `scripts/gen_mission_api.sh` (`MissionApiDoc` says which methods are verbs). `m.needs_station = false` lets the station fall:
## by default losing Babylon 5 ends the mission as lost. Runner side: `begin`, `tick` (once per physics tick, after the world
## moved), `skip`, `goto`, `is_skipping`, `opening_skippable`, `skip_opening`, `player_destroyed`, `release`. The opening
## (M7-T54): a script that names where its opening ends (`MissionScript.opening_until`) lets the player hold X through it while
## the controls are held; the hold skips every step before that one, as `goto` does.

## The mission is over: `result` holds how.
signal ended(result: Dictionary)
## The player missed check `check_id` twice: the instructor should fly `demo` (a `Manoeuvres` name).
signal demo_requested(check_id: StringName, demo: StringName)

## Waits that may return at once in one skip before the step counts as polling (a script that waits in a loop).
const SKIP_SPIN_LIMIT: int = MissionWaits.SKIP_SPIN_LIMIT
const SHARED: String = "MissionApi.%s is shared with its helpers: change it in place, never reassign it"

var world: MissionWorld = null
var book: ObjectiveBook = null
## The game side, or null. The snapshot holds it, so the helpers see every change.
var stage: MissionStage:
	get: return world.stage
	set(value): world.stage = value
var scenario_id: StringName = &""
var title: String = ""
## Every world change the script made, in order (`spawn RAIDER 1 raider_fighter`, `objective raiders done`...). The console
## prints it; tests compare a skipped run's with a played one's. The helpers append to this array, so it cannot be reassigned.
var journal: PackedStringArray:
	get: return _journal
	set(_value): push_error(SHARED % "journal")
## `{success, reason, scenario_id, title, objectives, time_s}` once ended; empty before.
var result: Dictionary = {}
## Units of work (`MissionWorld.work`) in the last tick: snapshot refresh, objective triggers and the awaited trigger.
var tick_work: int = 0
## The actor the HUD's waypoint marks ("" for none).
var waypoint_name: String = ""
## Counts the script's `waypoint` calls (M5-T25): the HUD shows the later of the script's waypoint and the pilot's own pick.
var waypoint_serial: int = 0
## `lock_controls` asked for the player's controls to be held: `Main` zeroes their commands while it is set.
var controls_locked: bool = false
## Losing the station fails the mission (M10-T65, Q72); a script whose story lets it fall sets this false.
var needs_station: bool = true
## The scenario's camera shots by id (`load_cinematics`), shared with the waits, so it cannot be reassigned.
var cinematics: Dictionary:  # StringName -> CinematicShot
	get: return _cinematics
	set(_value): push_error(SHARED % "cinematics")
## The mission's dialog file (the runner loads it), or null: `say` then resolves at once.
var dialog_book: DialogBook = null
## The comms lines in play: the comms panel reads and draws it, `tick` moves it on sim time.
var dialog: DialogQueue = DialogQueue.new()
## The line said as the mission ends: by the result's reason ("player destroyed", "objective failed: protect"), else by
## "success" or "failure" (the scenario's `mission.closing_lines`).
var closing_lines: Dictionary = {}  # String -> StringName
## The scenario's placeholders (`ScenarioLoader.resolve_random_civilian`): "{civilian}" -> the drawn civilian's name.
var placeholders: Dictionary = {}  # String -> String
## The ships whose hull the HUD shows as a bar (`show_hull`), in the order the script named them.
var hull_bars: PackedStringArray = PackedStringArray()
## Whether each faction's capitals take the player's orders, as the script set it (M10-T77, Q100; `CapitalOrderRule`).
var capital_orders: Dictionary = {}  # StringName -> bool
## The step the opening ends at (`MissionScript.opening_until`), or &"" for none.
var opening_until: StringName = &""
## The control checks a script may run, or null (the runner loads them), and the runner of the open ones.
var check_book: ControlCheckBook = null
var checks: ControlCheckRunner = ControlCheckRunner.new()
## This tick's measured state for the open check: the runner fills it before `tick` while `checks.is_active()`.
var check_sample: ControlCheckSample = null

## The script's own facts (`note`); a checkpoint restart starts with the ones the checkpoint held.
var notes: Dictionary = {}
## `{step, label, notes}` once the script set one (`checkpoint`); empty before.
var checkpoint_data: Dictionary = {}
## Lines the script adds to the debrief, and the rank the mission earns (&"" for none).
var debrief_lines: PackedStringArray = PackedStringArray()
var rank: StringName = &""
## `{from, to, label}` when the script offers a skip of some of its steps from the pause menu (`MissionScript.skip_block`).
var skip_block: Dictionary = {}

var _journal: PackedStringArray = PackedStringArray()
var _cinematics: Dictionary = {}
var _seq: MissionSequencer = MissionSequencer.new()
var _triggers: MissionTriggers = MissionTriggers.new()
# `when`: {trigger, action}, each dropped once it has run (the helper's own list).
var _reactions: Array[Dictionary] = _triggers.reactions
var _waits: MissionWaits = null
var _verbs: MissionStageVerbs = null
var _goals: MissionObjectives = null
var _started: bool = false


func _init(p_world: MissionWorld = null, p_book: ObjectiveBook = null, p_stage: MissionStage = null) -> void:
	world = p_world if p_world != null else MissionWorld.new()
	book = p_book if p_book != null else ObjectiveBook.new()
	stage = p_stage
	_waits = MissionWaits.new(_seq, world, book, journal, dialog, checks, cinematics, _triggers, demo_requested, has_ended, settle)
	_verbs = MissionStageVerbs.new(world, journal, has_ended)
	_goals = MissionObjectives.new(book, world, journal, has_ended)


# --- awaits ------------------------------------------------------------------------------------------------------------


## Shows the comms line `line_id` and waits until it has finished showing.
func say(line_id: StringName, interrupt: bool = false) -> void:
	await _waits.say(line_id, interrupt, dialog_book)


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


## From now on, a lost mission's debrief offers a restart from step `step` (`label` names it: "the raid's start"): the same
## seed, every step before it skipped, the notes as they are now.
func checkpoint(step: StringName, label: String) -> void:
	checkpoint_data = {"step": step, "label": label, "notes": notes.duplicate(true)}
	journal.append("checkpoint %s" % step)


## Adds a line to the debrief's panel.
func debrief_line(text: String) -> void:
	debrief_lines.append(text)


## The rank this mission earns (`Career.RANKS`); the game saves it when the mission ends in success.
func award_rank(p_rank: StringName) -> void:
	rank = p_rank
	journal.append("rank %s" % p_rank)


## Whether the pause menu may offer the script's skip now: one of the block's steps is running.
func skip_offered() -> bool:
	return not skip_block.is_empty() and is_running() and _seq.runs_between(skip_block["from"], skip_block["to"])


## Takes the pause menu's skip: straight to the step after the block. Returns "" or why not.
func take_skip() -> String:
	if not skip_offered():
		return "nothing to skip now"
	journal.append("skip block to %s" % skip_block["to"])
	return goto(skip_block["to"])


## Sends `count` raiders at the station: they come out of the scene's jumpgate when it has one and go for the grid's mounts
## and whoever fires at them; `scramble` launches the station's wings named in `data/station/traffic.json` against them.
func raid_station(count: int, scramble: bool = true) -> void:
	_verbs.raid_station(count, scramble)


## Lays a minefield: `entry` is a `MineFieldPlan` entry (`faction`, `kind`, `pattern` and its numbers, `seed`) plus `anchor`
## ("origin", the scenario's, or "player", where the player is now) and `at` ([x, y, z] metres from the anchor, default 0).
func lay_minefield(entry: Dictionary) -> bool:
	return _verbs.lay_minefield(entry)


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


## Holds or frees the player's controls: while held, `Main` zeroes their flight and combat commands and the ship flies on.
func lock_controls(on: bool) -> void:
	if has_ended():
		return
	controls_locked = on
	journal.append("lock_controls %s" % ("on" if on else "off"))


## Ends the mission now.
func end(success: bool, reason: String = "") -> void:
	if has_ended():
		return
	result = {"success": success, "reason": reason, "scenario_id": scenario_id, "title": title,
			"objectives": book.snapshot(), "time_s": world.time_s, "debrief_lines": debrief_lines.duplicate(),
			"checkpoint": checkpoint_data.duplicate(true), "rank": rank if success else &"", "notes": notes.duplicate(true)}
	_triggers.clear()
	_seq.stop()
	checks.stop()
	_waits.cut_comms()
	journal.append("end %s%s" % ["success" if success else "failure", ": " + reason if not reason.is_empty() else ""])
	print("[mission] ended: %s" % GameFlow.describe_result(result))
	_waits.say_closing_line(closing_lines, result, dialog_book)
	ended.emit(result)


## The closing line for `result` in `lines`: its reason's, else its outcome's ("success" or "failure"), else none.
static func closing_line_for(lines: Dictionary, result: Dictionary) -> StringName:
	return MissionWaits.closing_line_for(lines, result)


## Reads the scenario's `cinematics` (shot id -> shot). Returns "" or why a shot is not one.
func load_cinematics(raw: Dictionary) -> String:
	return _waits.load_cinematics(raw)


# --- reads -------------------------------------------------------------------------------------------------------------


## Sim seconds since the mission began.
func time_s() -> float:
	return world.time_s


## Whether the actor `actor` is still in play.
func alive(actor: String) -> bool:
	if stage != null:
		stage.refresh(world, PackedStringArray([actor]))
	return world.is_alive(actor)


## The state of objective `id`: its `ObjectiveBook` word.
func objective_state(id: StringName) -> StringName:
	return book.state_of(id)


## `text` with the scenario's placeholders filled in ("{civilian}" becomes the drawn ship's name).
func filled(text: String) -> String:
	return String(ScenarioLoader.fill_placeholders(text, placeholders))


# --- runner side -------------------------------------------------------------------------------------------------------


## Starts the script's first step. Returns "" or why it cannot run.
func begin(script: MissionScript) -> String:
	var problem: String = MissionSequencer.script_problem(script)
	if not problem.is_empty():
		return problem
	_started = true
	opening_until = script.opening_until()
	skip_block = script.skip_block()
	_seq.start(script, self)
	return ""


## One physics tick, after the world moved: time, the player's actions, the snapshot, the objectives, the result, then the
## waiting step looks at its trigger.
func tick(delta: float, actions: Dictionary) -> void:
	if _started and has_ended():
		_waits.tick_lines(delta)  # the closing line runs out
		return
	if not _started:
		return
	world.work = 0
	world.time_s += delta
	world.set_actions(actions)
	_waits.tick_lines(delta)
	settle()
	_waits.tick_checks(delta, check_sample, dialog_book)
	if not has_ended():
		_seq.tick()
	_triggers.react(world, has_ended)
	tick_work = world.work


## Brings the snapshot up to date for every watched name, evaluates the objectives and applies the result rules.
func settle() -> void:
	if stage != null:
		stage.refresh(world, watched())
	_goals.evaluate()
	_check_result()


## Fast-forwards the current step. Returns "" or why not.
func skip() -> String:
	if has_ended():
		return "the mission has ended"
	return _seq.skip()


## The current step is being skipped (the console; not for scripts, which must not branch on a skip).
func is_skipping() -> bool:
	return _seq.skipping


## Skips every step before `step`. Returns "" or why not.
func goto(step: StringName) -> String:
	if has_ended():
		return "the mission has ended"
	return _seq.goto(step)


## The player may skip the opening now: it runs, with the controls held, before the step it ends at, and no skip is under way.
func opening_skippable() -> bool:
	return opening_until != &"" and controls_locked and is_running() and _seq.runs_before(opening_until)


## Skips the rest of the opening (the player's hold of X). Returns "" or why not.
func skip_opening() -> String:
	if not opening_skippable():
		return "no opening to skip now"
	journal.append("skip opening to %s" % opening_until)
	print("[mission] opening skipped to %s" % opening_until)
	return goto(opening_until)


## The player's ship was destroyed: the mission is lost (D51).
func player_destroyed() -> void:
	end(false, "player destroyed")


## The station was destroyed: a mission that needs it (`needs_station`, the default) is lost.
func station_destroyed() -> void:
	if needs_station:
		end(false, "station destroyed")


## Drops the waiting step and the links back to the game (the runner leaves the tree).
func release() -> void:
	_seq.release()
	# A script's own listeners and `when` actions hold this API (a lambda that captures `m`): let go, or it is never freed.
	_triggers.clear()
	for connection: Dictionary in demo_requested.get_connections():
		demo_requested.disconnect(connection["callable"] as Callable)
	stage = null


func has_ended() -> bool:
	return not result.is_empty()


func is_running() -> bool:
	return _started and not has_ended() and _seq.is_running()


func step_name() -> StringName:
	return _seq.step_name()


func step_index() -> int:
	return _seq.index


func steps() -> Array[StringName]:
	return _seq.steps


## Triggers evaluated each tick: the one the step awaits and those of the active objectives.
func live_trigger_count() -> int:
	return _triggers.live.size() + book.live_triggers().size()


## The actor names the live triggers read (lower case, once each), plus the waypoint's.
func watched() -> PackedStringArray:
	return _triggers.watched(book.live_triggers(), waypoint_name)


# --- internals ---------------------------------------------------------------------------------------------------------


func _finish_objective(id: StringName, done: bool) -> bool:
	if not _goals.finish(id, done):
		return false
	_check_result()
	return true


func _check_result() -> void:
	if has_ended():
		return
	var failed: StringName = book.failed_primary()
	if failed != &"":
		end(false, "objective failed: %s" % failed)
	elif book.all_primaries_done():
		end(true, "every primary objective done")
