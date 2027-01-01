class_name MissionApiCore
extends RefCounted
## The mission's state and bookkeeping behind the script's verbs (architecture §18 D51): the objectives, the result rules, the
## per-tick evaluation and the runner side. `MissionApi` extends it with the verbs alone, so a new verb never crowds this file.
## Pure apart from the optional `MissionStage`, which carries world changes into the game; without one (tests) they land in the
## `MissionWorld` snapshot only. The helpers: `MissionWaits` (lines, cinematics, control checks, and how a skip treats each),
## `MissionStageVerbs` (the other world changes), `MissionObjectives`, `MissionTriggers`.
##
## Runner side: `begin`, `tick` (once per physics tick, after the world moved), `skip`, `goto`, `is_skipping`,
## `opening_skippable`, `skip_opening`, `player_destroyed`, `station_destroyed`, `release`. The opening: a script that names where its opening ends
## (`MissionScript.opening_until`) lets the player hold X through it while the controls are held; the hold skips every step
## before that one, as `goto` does.

## The mission is over: `result` holds how.
signal ended(result: Dictionary)
## The player missed check `check_id` twice: the instructor should fly `demo` (a `Manoeuvres` name).
signal demo_requested(check_id: StringName, demo: StringName)

## The script saved a checkpoint: `checkpoint_data` holds it.
signal checkpoint_saved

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
## The console skipped a part of this run, before the checkpoint it started from too: its win does not count for the Campaign list.
var shortened: bool = false
## `{success, reason, scenario_id, title, objectives, time_s, shortened, ...}` once ended; empty before.
var result: Dictionary = {}
## Units of work (`MissionWorld.work`) in the last tick: snapshot refresh, objective triggers and the awaited trigger.
var tick_work: int = 0
## The actor the HUD's waypoint marks ("" for none).
var waypoint_name: String = ""
## Counts the script's `waypoint` calls: the HUD shows the later of the script's waypoint and the pilot's own pick.
var waypoint_serial: int = 0
## `lock_controls` asked for the player's controls to be held: `Main` zeroes their commands while it is set.
var controls_locked: bool = false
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
## Whether each faction's capitals take the player's orders, as the script set it (`CapitalOrderRule`).
var capital_orders: Dictionary = {}  # StringName -> bool
## The mission's word whether hits on ships that are not the player's enemies count against him (`set_player_standing`).
var player_standing: bool = false
## The timed run on the HUD (`clock_start`).
var clock: MissionClock = null
## The step the opening ends at (`MissionScript.opening_until`), or &"" for none.
var opening_until: StringName = &""
## The control checks a script may run, or null (the runner loads them), and the runner of the open ones.
var check_book: ControlCheckBook = null
var checks: ControlCheckRunner = ControlCheckRunner.new()
## This tick's measured state for the open check: the runner fills it before `tick` while `checks.is_active()`.
var check_sample: ControlCheckSample = null

## The run's seed: what is drawn at random in the mission's telling (the remarks on a player ahead of the voice) follows it.
var run_seed: int = 0

## The script's own facts (`note`); a checkpoint restart starts with the ones the checkpoint held.
var notes: Dictionary = {}
## `{step, label, notes, world}` once the script set one (`checkpoint`; `world` is `MissionCheckpoint.keep`'s); empty before.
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
# The checkpoint this run restarts from, until its step begins; empty for none.
var _resuming: Dictionary = {}


func _init(p_world: MissionWorld = null, p_book: ObjectiveBook = null, p_stage: MissionStage = null) -> void:
	world = p_world if p_world != null else MissionWorld.new()
	book = p_book if p_book != null else ObjectiveBook.new()
	stage = p_stage
	clock = MissionClock.new(world)
	_waits = MissionWaits.new(_seq, world, book, journal, dialog, checks, cinematics, _triggers, demo_requested, has_ended, settle)
	_verbs = MissionStageVerbs.new(world, journal, has_ended)
	_goals = MissionObjectives.new(book, world, journal, has_ended)


## The closing line for `result` in `lines`: its reason's, else its outcome's ("success" or "failure"), else none.
static func closing_line_for(lines: Dictionary, result: Dictionary) -> StringName:
	return MissionWaits.closing_line_for(lines, result)


## Reads the scenario's `cinematics` (shot id -> shot). Returns "" or why a shot is not one.
func load_cinematics(raw: Dictionary) -> String:
	return _waits.load_cinematics(raw)


## Starts the script's first step. Returns "" or why it cannot run.
func begin(script: MissionScript) -> String:
	var problem: String = MissionSequencer.script_problem(script)
	if not problem.is_empty():
		return problem
	_started = true
	opening_until = script.opening_until()
	skip_block = script.skip_block()
	_waits.use_remarks(script.ahead_lines(), run_seed)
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
	clock.clear()
	return _seq.skip()


## The current step is being skipped (the console; not for scripts, which must not branch on a skip).
func is_skipping() -> bool:
	return _seq.skipping


## Skips every step before `step`. Returns "" or why not.
func goto(step: StringName) -> String:
	if has_ended():
		return "the mission has ended"
	clock.clear()
	return _seq.goto(step)


## Restarts from `checkpoint` (`checkpoint_data` of an earlier run): the notes it held, every step before its own skipped on this fresh
## world, and as its step begins the world put right (`MissionCheckpoint`). Returns "" or why not.
func resume(checkpoint: Dictionary) -> String:
	notes = (checkpoint.get("notes", {}) as Dictionary).duplicate(true)
	shortened = checkpoint.get("shortened") == true
	_resuming = checkpoint
	_seq.step_started.connect(_on_step_started)
	var problem: String = goto(StringName(str(checkpoint.get("step", ""))))
	if not problem.is_empty():
		_stop_resuming()
	return problem


## Whether the pause menu may offer the script's skip now: one of the block's steps is running.
func skip_offered() -> bool:
	return not skip_block.is_empty() and is_running() and _seq.runs_between(skip_block["from"], skip_block["to"])


## Takes the pause menu's skip: straight to the step after the block. Returns "" or why not.
func take_skip() -> String:
	if not skip_offered():
		return "nothing to skip now"
	journal.append("skip block to %s" % skip_block["to"])
	return goto(skip_block["to"])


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


## The player's ship was destroyed: the mission is lost.
func player_destroyed() -> void:
	_end_mission(false, "player destroyed")


## Babylon 5 was destroyed: every mission is lost with it, whatever its objectives say, even one just won.
func station_destroyed() -> void:
	if result.has(GameFlow.STATION_LOST):
		return
	result = {}
	_end_mission(false, GameFlow.STATION_LOST_REASON)


## Drops the waiting step and the links back to the game (the runner leaves the tree).
func release() -> void:
	_seq.release()
	_stop_resuming()
	# A script's own listeners and `when` actions hold this API (a lambda that captures `m`): let go, or it is never freed.
	_triggers.clear()
	for connection: Dictionary in demo_requested.get_connections():
		demo_requested.disconnect(connection["callable"] as Callable)
	stage = null


# The body of `checkpoint`. A step restarted from its own checkpoint keeps the one it came from.
func _keep_checkpoint(label: String) -> void:
	var step: StringName = step_name()
	if has_ended() or _seq.skipping or StringName(str(checkpoint_data.get("step", ""))) == step:
		return
	if stage != null:
		stage.refresh(world, watched())
	checkpoint_data = {"step": step, "label": label, "notes": notes.duplicate(true), "world": MissionCheckpoint.keep(self),
			"shortened": shortened}
	checkpoint_saved.emit()


# The checkpoint's own step begins: the steps before it are skipped, so the world is put right before the step looks at it.
func _on_step_started(_index: int, step: StringName) -> void:
	if step != StringName(str(_resuming.get("step", ""))):
		return
	checkpoint_data = _resuming
	_stop_resuming()
	MissionCheckpoint.put_back(self, checkpoint_data.get("world", {}))
	settle()


func _stop_resuming() -> void:
	_resuming = {}
	if _seq.step_started.is_connected(_on_step_started):
		_seq.step_started.disconnect(_on_step_started)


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


## Has the menu entries that lines and labels speak of named by `menu_path` (`GameServices.menu_path`).
func name_menus_with(menu_path: Callable) -> void:
	_waits.menu_path = menu_path


## The remarks said so far to a player ahead of the voice, in order.
func remarks_said() -> Array[StringName]:
	return _waits.remarks_said()


## Triggers evaluated each tick: the one the step awaits and those of the active objectives.
func live_trigger_count() -> int:
	return _triggers.live.size() + book.live_triggers().size()


## The actor names the live triggers read (lower case, once each), plus the waypoint's.
func watched() -> PackedStringArray:
	return _triggers.watched(book.live_triggers(), waypoint_name)


# The body of `end`: the result, the comms cut and its closing line, then the signal.
func _end_mission(success: bool, reason: String) -> void:
	if has_ended():
		return
	result = {"success": success, "reason": reason, "scenario_id": scenario_id, "title": title,
			"objectives": book.snapshot(), "time_s": world.time_s, "debrief_lines": debrief_lines.duplicate(),
			"checkpoint": checkpoint_data.duplicate(true), "rank": rank if success else &"", "notes": notes.duplicate(true), "shortened": shortened}
	if reason == GameFlow.STATION_LOST_REASON:
		result[GameFlow.STATION_LOST] = true
	_triggers.clear()
	_seq.stop()
	checks.stop()
	_waits.cut_comms()
	clock.clear()
	journal.append("end %s%s" % ["success" if success else "failure", ": " + reason if not reason.is_empty() else ""])
	print("[mission] ended: %s" % GameFlow.describe_result(result))
	if not result.has(GameFlow.STATION_LOST) or closing_lines.has(reason):
		_waits.say_closing_line(closing_lines, result, dialog_book)
	ended.emit(result)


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
		_end_mission(false, "objective failed: %s" % failed)
	elif book.all_primaries_done():
		_end_mission(true, "every primary objective done")
