class_name MissionWaits
extends RefCounted
## The waiting verbs of `MissionApi` (lines, cinematics, control checks, launches, the tour) and the comms they drive. It
## shares the API's journal, dialog queue, check runner and shots, and reads the stage through the world (`MissionWorld.stage`).
##
## Lines: `dialog` is the queue the comms panel shows; a line is recorded in the `MissionWorld` as finished when it ends,
## shown out or cut (an interrupt, a skip, the mission's end). Without a book (a mission with no dialog file) `say` is logged and
## finished at once; a line the book lacks is an error and also finishes. Ending cuts what is showing; a closing line for the
## result is then said and runs out its hold while the runner holds the debrief for it, so a mission lost at a stroke (the buoy,
## the player) still gets its last word.
##
## Cinematics: the stage plays a shot on the camera rig, which hides the HUD and zeroes the player's commands; `cinematic`
## resolves when the shot ends, when the player skips it (A or Start), and at once in a skipped step. Without a stage a shot lasts
## its length of sim time. A mission that ends during a shot cuts it.
##
## Control checks: the checks run on the sample the runner measures each tick. A hint is said as its dialog line when the
## book has it, without holding the check up; a demo is announced on `demo_requested` for whoever flies the instructor. In a
## skipped step every check passes at once. A check none of whose actions is bound is left out with a note, so it cannot hold
## the mission up. A step done before the voice has said it out drops its line and gets a short remark (`MissionTeaching`).
##
## Skipping: in a skipped step every wait returns at once; `until` first makes its trigger true (`Trigger.make_true`),
## `until_objective` completes the objective through its forced success trigger, and the objectives are evaluated right after,
## so the world ends where the step would have left it. Nothing runs once the mission has ended: a step that waits after `end`
## never resumes. A skipped step that keeps waiting (`SKIP_SPIN_LIMIT` returns in one skip) is reported and then waits a tick
## at a time instead of spinning.

## Slack when comparing summed tick times with a wait's end (120 ticks of 1/60 s must reach 2 s).
const TIME_EPS_S: float = 1e-6
## Waits that may return at once in one skip before the step counts as polling (a script that waits in a loop).
const SKIP_SPIN_LIMIT: int = 1000
## Ticks a skipped squadron launch may take to hand the player over.
const SKIP_LAUNCH_TICKS: int = 240

## Tells the levels of the menus on the way to an entry a line or a check's label names (`MenuPath.resolve`); unset outside a game.
var menu_path: Callable = Callable()

var _seq: MissionSequencer
var _world: MissionWorld
var _book: ObjectiveBook
var _journal: PackedStringArray
var _dialog: DialogQueue
var _checks: ControlCheckRunner
var _cinematics: Dictionary
var _triggers: MissionTriggers
var _demo_requested: Signal
var _teaching: MissionTeaching
# Whether the mission has ended, and the API's evaluation of the objectives (bound methods, so the API can still be freed).
var _ended: Callable
var _settle: Callable
# The shot `cinematic` is waiting on, or null.
var _shot: CinematicShot = null


func _init(seq: MissionSequencer, world: MissionWorld, book: ObjectiveBook, journal: PackedStringArray, dialog: DialogQueue,
		checks: ControlCheckRunner, cinematics: Dictionary, triggers: MissionTriggers, demo_requested: Signal, ended: Callable,
		settle: Callable) -> void:
	_seq = seq
	_world = world
	_book = book
	_journal = journal
	_dialog = dialog
	_checks = checks
	_teaching = MissionTeaching.new(dialog)
	_cinematics = cinematics
	_triggers = triggers
	_demo_requested = demo_requested
	_ended = ended
	_settle = settle


## Shows the comms line `line_id` from `book` and waits until it has finished showing. With `interrupt` it cuts the line
## showing and takes its place. In a skipped step, or when the book lacks the line, it is logged and not shown.
func say(line_id: StringName, interrupt: bool, book: DialogBook) -> void:
	await _speak(line_id, interrupt, book, Callable())


## Says `line_id` as `say` does, about steps still to come: `about` is the ids of their control checks, or a trigger. Once the
## player has done any of them the line is dropped, or never begun, with a remark on it.
func brief(line_id: StringName, about: Variant, book: DialogBook, check_book: ControlCheckBook) -> void:
	if _ended.call() or _seq.skipping:
		await _speak(line_id, false, book, Callable())
		return
	if about is Array:
		_checks.expect(_checks_of(about, check_book, "brief"))
		await _seq.wake  # the first look at the ship
		await _speak(line_id, false, book, func() -> bool: return _checks.expected_done)
		_checks.expect([])
		return
	var trigger: Trigger = _triggers.trigger_of(about, _world)
	if trigger == null:
		return
	trigger.arm(_world)
	_triggers.live.append(trigger)
	if _world.stage != null:
		_world.stage.refresh(_world, trigger.actors())
	await _speak(line_id, false, book, trigger.check.bind(_world))
	_triggers.live.erase(trigger)


## The player has done what the lines `ids` are about: those still showing or waiting are dropped, with a remark on it.
func catch_up(ids: Array, book: DialogBook) -> void:
	if _dialog.drop(ids):
		_record_finished_lines()
		_remark(book)


## The remarks on a player ahead of the voice, and the seed that picks among them.
func use_remarks(ids: Array[StringName], seed_value: int) -> void:
	_teaching.remarks = ids
	_teaching.seed_value = seed_value


## The remarks said so far, in order.
func remarks_said() -> Array[StringName]:
	return _teaching.said.duplicate()


# The body of `say` and `brief`: `over`, when valid, says the line is no longer needed.
func _speak(line_id: StringName, interrupt: bool, book: DialogBook, over: Callable) -> void:
	if _ended.call():
		return
	if over.is_valid() and not _seq.skipping and over.call():
		_journal.append("say %s dropped" % line_id)
		_world.finish_line(line_id)
		_remark(book)
		return
	_journal.append("say %s" % line_id)
	if _seq.skipping and not _seq.stopped and _spinning():
		await _seq.wake
	var line: DialogBook.Line = book.line(line_id) if book != null else null
	if book != null and line == null:
		push_error("Mission: say: no line '%s' in the dialog (%d lines)" % [line_id, book.line_count()])
	if line == null or _seq.skipping:
		print("[mission] %ssay %s" % ["(skipped) " if _seq.skipping else "", line_id])
		_world.finish_line(line_id)
		return
	var ticket: int = _dialog.say(_named(line), interrupt)
	_teaching.keep(ticket)
	_record_finished_lines()
	while not _seq.stopped and not _seq.skipping and _dialog.is_pending(ticket):
		if over.is_valid() and over.call():
			_dialog.cancel(ticket)
			_record_finished_lines()
			_remark(book)
			return
		await _seq.wake
	if _dialog.cancel(ticket):  # skipped or ended while showing: the line is cut, not shown out
		_record_finished_lines()
	while _seq.stopped:
		await _seq.wake  # ended meanwhile: this step goes no further


## Waits `seconds` of sim time.
func wait(seconds: float) -> void:
	var until_s: float = _world.time_s + seconds
	if _seq.skipping and not _seq.stopped and _spinning():
		await _seq.wake
	while not _seq.stopped and not _seq.skipping and _world.time_s < until_s - TIME_EPS_S:
		await _seq.wake
	while _seq.stopped:
		await _seq.wake  # ended meanwhile: this step goes no further


## Waits until `condition` holds: a `Trigger`, or its JSON dictionary (`TriggerSpec`). In a skipped step it is made true.
func until(condition: Variant) -> void:
	var trigger: Trigger = _triggers.trigger_of(condition, _world)
	if trigger == null:
		return
	trigger.arm(_world)
	_triggers.live.append(trigger)
	if _world.stage != null:
		_world.stage.refresh(_world, trigger.actors())
	while not _seq.stopped and not trigger.check(_world):
		if _seq.skipping:
			if _spinning():
				await _seq.wake
				continue
			trigger.make_true(_world)
			print("[mission] skip: forced %s" % trigger.describe())
			_settle.call()
			break
		await _seq.wake
	_triggers.live.erase(trigger)
	while _seq.stopped:
		await _seq.wake


## Waits until objective `id` is done or failed. In a skipped step its success trigger is made true and it completes.
func until_objective(id: StringName) -> void:
	if not _book.has(id):
		push_error("Mission: until_objective: no objective '%s'" % id)
		return
	if _book.state_of(id) == ObjectiveBook.HIDDEN:
		push_warning("Mission: until_objective: '%s' is hidden; it waits until it is shown (objective_add) and finished" % id)
	while not _seq.stopped and _open(id):
		if _seq.skipping:
			if _spinning():
				await _seq.wake
				continue
			_book.force_success(id, _world)
			_journal.append("objective %s %s" % [id, _book.state_of(id)])
			print("[mission] skip: forced objective %s" % id)
			_settle.call()
			break
		await _seq.wake
	while _seq.stopped:
		await _seq.wake


## Waits until the player performs `action` (a `PlayerActions.NAMES` word).
func player_did(action: StringName) -> void:
	if not PlayerActions.NAMES.has(action):
		push_error("Mission: player_did: unknown action '%s'" % action)
		return
	await until(TriggerSpec.input_performed(action))


## Plays shot `shot_id` and waits until it ends or the player skips it. In a skipped step it is logged, not shown.
func cinematic(shot_id: StringName) -> void:
	if _ended.call():
		return
	_journal.append("cinematic %s" % shot_id)
	var shot: CinematicShot = _cinematics.get(shot_id)
	if shot == null:
		push_error("Mission: cinematic: no shot '%s' in the scenario's cinematics" % shot_id)
		return
	if _seq.skipping and not _seq.stopped and _spinning():
		await _seq.wake
	if _seq.skipping:
		print("[mission] (skipped) cinematic %s" % shot_id)
		return
	var stage: MissionStage = _world.stage
	if stage == null:
		await wait(shot.duration_s)
		return
	_shot = shot
	stage.play_cinematic(shot)
	while not _seq.stopped and not _seq.skipping and stage.cinematic_playing(shot):
		await _seq.wake
	stage.stop_cinematic(shot)  # a skip cuts it
	_shot = null
	while _seq.stopped:
		await _seq.wake


## Runs the control checks `ids` from `check_book` in order and waits until the last has passed. In a skipped step they pass
## at once.
func run_checks(ids: Array, check_book: ControlCheckBook, dialog_book: DialogBook) -> void:
	if _ended.call():
		return
	var list: Array[ControlCheck] = []
	for raw: Variant in ids:
		var made: ControlCheck = check_book.make(StringName(str(raw))) if check_book != null else null
		if made == null:
			push_error("Mission: run_checks: no control check '%s'" % raw)
		elif not ControlHintText.is_bound(made):
			_journal.append("check %s left out: not bound" % made.id)
			print("[mission] check %s left out: none of its actions is bound" % made.id)
		else:
			list.append(made)
	if _seq.skipping and not _seq.stopped and _spinning():
		await _seq.wake
	_checks.start(list)
	while not _seq.stopped and not _seq.skipping and _checks.is_active():
		await _seq.wake
	if not _seq.stopped and _checks.is_active():  # skipped: the step ends where the player would have left it
		_checks.pass_all()
		serve_checks(dialog_book)
	while _seq.stopped:
		await _seq.wake


## From now on the player's flying counts toward the checks `ids` before they open (`ControlCheckRunner.watch`).
func watch_checks(ids: Array, check_book: ControlCheckBook) -> void:
	_checks.watch(_checks_of(ids, check_book, "watch_checks"))


## Launches the player from wing `wing`'s Cobra bay door `door` and waits for the hand-off: its door opens, it drops from its
## rack with the launch camera's shots and is let go with the drum's surface velocity; its wingmen take the arm's other racks.
## In a skipped step the player's part jumps to the hand-off (the wingmen go on with theirs) and it returns at once.
func launch_from(wing: String, door: int) -> void:
	if _ended.call():
		return
	_journal.append("launch_from %s %d" % [wing, door])
	var stage: MissionStage = _world.stage
	if stage == null:
		return
	var why: String = stage.launch_from(wing, door)
	if not why.is_empty():
		push_error("Mission: launch_from: %s" % why)
		return
	if _seq.skipping:
		stage.skip_launch()
		return
	while not _seq.stopped and not _seq.skipping and stage.launching():
		await _seq.wake
	if _seq.skipping:
		stage.skip_launch()
	while _seq.stopped:
		await _seq.wake


## Plays the squadron-launch cinematic and waits for the player's hand-off: the squadron's flights launch from wing `wing`'s
## arm (empty: the player's wing, else alpha), flip and form up filmed from outside, then the player launches alone from door
## `door` (0: the data's). In a skipped step it lands in the end state at once and returns.
func launch_squadron(wing: String, door: int, flights: int) -> void:
	if _ended.call():
		return
	_journal.append("launch_squadron %s %d" % [wing, door])
	var stage: MissionStage = _world.stage
	if stage == null:
		return
	var why: String = stage.launch_squadron(wing, door, flights)
	if not why.is_empty():
		push_error("Mission: launch_squadron: %s" % why)
		return
	while not _seq.stopped and not _seq.skipping and stage.launching():
		await _seq.wake
	await _skip_launch()
	while _seq.stopped:
		await _seq.wake


## Plays the station tour's stop `stop` on the cinematic camera ("" for the whole tour) and waits until it ends or the player
## skips it. In a skipped step it is logged, not shown.
func tour(stop: String, captions: bool) -> void:
	if _ended.call():
		return
	_journal.append("tour %s" % stop)
	var stage: MissionStage = _world.stage
	if stage == null or _seq.skipping:
		return
	var why: String = stage.tour(stop, captions)
	if not why.is_empty():
		push_error("Mission: tour: %s" % why)
		return
	while not _seq.stopped and not _seq.skipping and stage.touring():
		await _seq.wake
	stage.stop_tour()
	while _seq.stopped:
		await _seq.wake


## The closing line for `result` in `lines`: its reason's, else its outcome's ("success" or "failure"), else none. Pure.
static func closing_line_for(lines: Dictionary, result: Dictionary) -> StringName:
	var reason: String = str(result.get("reason", ""))
	if lines.has(reason):
		return StringName(lines[reason])
	var outcome: String = "success" if bool(result.get("success", false)) else "failure"
	return StringName(lines.get(outcome, &""))


## Reads the scenario's `cinematics` (shot id -> shot). Returns "" or why a shot is not one.
func load_cinematics(raw: Dictionary) -> String:
	_cinematics.clear()
	for shot_id: Variant in raw:
		var made: Dictionary = CinematicShot.from_dict(StringName(str(shot_id)), raw[shot_id])
		if not bool(made["ok"]):
			_cinematics.clear()
			return String(made["error"])
		_cinematics[StringName(str(shot_id))] = made["shot"]
	return ""


## The comms as the mission ends: nothing keeps talking over the debrief, and the result shows on the HUD, not under a shot.
func cut_comms() -> void:
	_dialog.clear()
	if _shot != null and _world.stage != null:
		_world.stage.stop_cinematic(_shot)
	_shot = null
	_record_finished_lines()


## The mission's last word: its closing line for `result` from `lines`, if it has one.
func say_closing_line(lines: Dictionary, result: Dictionary, book: DialogBook) -> void:
	var line_id: StringName = closing_line_for(lines, result)
	if line_id == &"":
		return
	var line: DialogBook.Line = book.line(line_id) if book != null else null
	if line == null:
		push_error("Mission: closing line '%s' is not in the dialog" % line_id)
		return
	_journal.append("say %s" % line_id)
	_dialog.say(line)


## One tick of the comms: the showing line moves on sim time and the lines that ended are finished in the world.
func tick_lines(delta: float) -> void:
	_dialog.tick(delta)
	_record_finished_lines()


## One tick of the open control checks on `sample`, then what they asked for.
func tick_checks(delta: float, sample: ControlCheckSample, dialog_book: DialogBook) -> void:
	if not _ended.call() and _checks.wants_samples():
		_checks.tick(delta, sample)
		serve_checks(dialog_book)


## Carries out what the open checks asked for: the hint's line, the demo, the journal.
func serve_checks(dialog_book: DialogBook) -> void:
	for request: Dictionary in _checks.take_requests():
		var check_id: StringName = request["check"]
		match request["kind"] as StringName:
			ControlCheckRunner.HINT:
				_journal.append("check %s hint" % check_id)
				var line: DialogBook.Line = dialog_book.line(request["line"]) if dialog_book != null else null
				if line != null:
					_teaching.keep(_dialog.say(_named(line)), check_id)
				if _checks.current != null and _checks.current.id == check_id:
					_checks.current.asked = MenuPath.resolve(_checks.current.label, MenuPath.LABEL, menu_path)
			ControlCheckRunner.DEMO:
				_journal.append("check %s demo %s" % [check_id, request["demo"]])
				_teaching.own(check_id)  # what the script says over the demo goes with the step
				_demo_requested.emit(check_id, request["demo"])
				_teaching.own(&"")
			ControlCheckRunner.PASSED:
				_journal.append("check %s passed" % check_id)
				print("[mission] check %s passed" % check_id)
				if _teaching.drop(check_id) and int(request["misses"]) == 0:
					_remark(dialog_book)
			ControlCheckRunner.ALREADY:
				_journal.append("check %s already done" % check_id)
				print("[mission] check %s was done already" % check_id)
				if request["act"]:
					_remark(dialog_book)


# `line` with the menu entries it speaks of named as the menus have them now; long names give it longer.
func _named(line: DialogBook.Line) -> DialogBook.Line:
	if not MenuPath.has_any(line.text):
		return line
	var text: String = MenuPath.resolve(line.text, MenuPath.SAID, menu_path)
	var out := DialogBook.Line.new(line.id, line.speaker, text, line.voice, maxf(line.hold_s, DialogBook.hold_for(text)))
	out.by = line.by
	return out


# The player is ahead of the voice: one remark on it for each jump, none in a skipped step.
func _remark(book: DialogBook) -> void:
	if _seq.skipping or _ended.call():
		_teaching.hush()
		return
	var line: DialogBook.Line = _teaching.remark(book)
	if line != null:
		_teaching.remarked(_dialog.say(line))


# The control checks `ids` made from `check_book`; one it lacks is an error of the verb `what`.
func _checks_of(ids: Array, check_book: ControlCheckBook, what: String) -> Array[ControlCheck]:
	var out: Array[ControlCheck] = []
	for raw: Variant in ids:
		var made: ControlCheck = check_book.make(StringName(str(raw))) if check_book != null else null
		if made == null:
			push_error("Mission: %s: no control check '%s'" % [what, raw])
		else:
			out.append(made)
	return out


# A skipped squadron launch is over before its step goes on: a later step may place the player, and a launch still holding the
# ship would take it back to the station (a restart from the raid's checkpoint). It takes the launch's few ticks.
func _skip_launch() -> void:
	var ticks: int = 0
	while _seq.skipping and not _seq.stopped and _world.stage != null and _world.stage.launching() and ticks < SKIP_LAUNCH_TICKS:
		_world.stage.skip_launch()
		ticks += 1
		await _seq.wake


# The lines that ended since the last look are finished in the world, so `dialog_finished` triggers see them this tick.
func _record_finished_lines() -> void:
	for line_id: StringName in _dialog.take_finished():
		_world.finish_line(line_id)


# A skipped step that keeps waiting is polling: it is reported once and from then on waits a tick at a time.
func _spinning() -> bool:
	_seq.skip_returns += 1
	if _seq.skip_returns == SKIP_SPIN_LIMIT + 1:
		push_error("Mission: step %s waited %d times in one skip: it polls; wait with until instead" % [_seq.step_name(),
				SKIP_SPIN_LIMIT])
	return _seq.skip_returns > SKIP_SPIN_LIMIT


func _open(id: StringName) -> bool:
	var state: StringName = _book.state_of(id)
	return state == ObjectiveBook.HIDDEN or state == ObjectiveBook.ACTIVE
