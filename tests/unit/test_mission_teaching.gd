extends GutTest
## A player ahead of the instructor's voice (`MissionApi.brief`, `catch_up`, `MissionTeaching`): the lines about what is done already are
## dropped, showing or waiting; one remark takes their place, once for each jump and never the same twice running; other lines come all
## the same; a skipped step says neither.

const DT: float = 1.0 / 60.0
const AHEAD: Array[StringName] = [&"ahead_1", &"ahead_2", &"ahead_3"]


class Lessons extends MissionScript:
	var trace: Array[String] = []

	func steps() -> Array[StringName]:
		return [&"lessons", &"trip"]

	func ahead_lines() -> Array[StringName]:
		return AHEAD

	func step_lessons(m: MissionApi) -> void:
		m.watch_checks([&"assist_off", &"lights_off"])
		await m.brief(&"intro", [&"assist_off", &"lights_off"])
		await m.brief(&"more", [&"assist_off", &"lights_off"])
		trace.append("briefed")
		await m.run_checks([&"assist_off", &"lights_off"])
		await m.say(&"safety")
		trace.append("safe")

	func step_trip(m: MissionApi) -> void:
		m.say(&"go")
		m.say(&"go_on")
		await m.until(TriggerSpec.fact(&"there", 1.0))
		m.catch_up([&"go", &"go_on"])
		await m.say(&"arrived")
		trace.append("arrived")


var world: MissionWorld
var api: MissionApi
var state: Dictionary
var shown: Array[StringName] = []
var lessons: Lessons


func before_each() -> void:
	world = MissionWorld.new()
	api = MissionApi.new(world, ObjectiveBook.new())
	api.run_seed = 7
	api.dialog_book = _dialog()
	api.check_book = _checks()
	state = {"assist": true, "lights": true}
	shown = []
	api.dialog.started.connect(func(_ticket: int, line: DialogBook.Line) -> void: shown.append(line.id))
	lessons = Lessons.new()
	assert_eq(api.begin(lessons), "")


func after_each() -> void:
	api.release()


func _dialog() -> DialogBook:
	var book := DialogBook.new()
	book.add_speakers({"speakers": [{"id": "teacher", "name": "T", "callsign": "T", "faction": "earth_alliance"}]}, "t")
	var lines: Array = []
	for id: String in ["intro", "more", "safety", "go", "go_on", "arrived", "say_assist", "say_lights", "ahead_1", "ahead_2", "ahead_3"]:
		lines.append({"id": id, "speaker": "teacher", "text": id, "voice": "v", "hold_s": 2.0})
	assert_eq(book.add_lines({"lines": lines}, "t"), "")
	return book


func _checks() -> ControlCheckBook:
	var book := ControlCheckBook.new()
	var made: Array = []
	for pair: Array in [["assist_off", "assist"], ["lights_off", "lights"]]:
		made.append({"id": pair[0], "label": "X", "actions": ["brake"], "events": [], "kind": "state", "already": "holds",
				"when": [{"field": pair[1], "op": "equals", "value": false}], "hint_line": "say_%s" % pair[1]})
	assert_eq(book.add({"checks": made}, "t"), "")
	return book


func _run(seconds: float) -> void:
	for _i: int in roundi(seconds / DT):
		var sample := ControlCheckSample.new()
		sample.state = state.duplicate()
		api.check_sample = sample
		api.tick(DT, {})


func test_a_player_who_waits_hears_every_line_and_no_remark() -> void:
	_run(5.0)
	assert_eq(shown, [&"intro", &"more", &"say_assist"] as Array[StringName])
	assert_eq(api.remarks_said(), [] as Array[StringName])


func test_two_steps_done_during_the_first_line_drop_all_that_was_to_come_for_one_remark() -> void:
	_run(1.0)
	state = {"assist": false, "lights": false}
	_run(0.1)
	assert_eq(lessons.trace, ["briefed"], "the step goes on at once")
	assert_eq(api.remarks_said().size(), 1, "one for the jump, not one for each step")
	_run(0.3)
	assert_eq(shown, [&"intro", api.remarks_said()[0]] as Array[StringName], "in the place of the line he was at")
	_run(6.0)
	assert_eq(shown.slice(2, 3), [&"safety"] as Array[StringName], "a line that is about no step comes all the same")


func test_a_hint_followed_before_it_is_out_is_cut_and_the_next_step_is_asked_for() -> void:
	_run(5.0)
	assert_eq(api.dialog.current.id, &"say_assist")
	state["assist"] = false
	_run(DT * 2.0)
	assert_ne(api.dialog.current.id, &"say_assist", "not the step behind")
	assert_eq(api.checks.current.id, &"lights_off", "the title is the next step's")
	assert_eq(api.remarks_said().size(), 1)
	_run(3.0)
	assert_eq(api.dialog.current.id, &"say_lights", "and so is the voice")


func test_a_hint_followed_after_it_is_out_gets_no_remark() -> void:
	_run(8.0)
	assert_null(api.dialog.current)
	state["assist"] = false
	_run(1.0)
	assert_eq(api.dialog.current.id, &"say_lights")
	assert_eq(api.remarks_said(), [] as Array[StringName], "he did as he was told")


func test_the_remarks_come_by_the_runs_seed_and_never_the_same_twice_running() -> void:
	var orders: Dictionary = {}
	for run_seed: int in 6:
		var queue := DialogQueue.new()
		var teaching := MissionTeaching.new(queue)
		teaching.remarks = AHEAD
		teaching.seed_value = run_seed
		var again := MissionTeaching.new(queue)
		again.remarks = AHEAD
		again.seed_value = run_seed
		for _i: int in 12:
			for one: MissionTeaching in [teaching, again]:
				assert_not_null(one.remark(api.dialog_book))
				assert_null(one.remark(api.dialog_book), "the same jump")
			queue.say(api.dialog_book.line(&"safety"))
			queue.tick(5.0)  # a line heard to its end
		for i: int in range(1, 12):
			assert_ne(teaching.said[i], teaching.said[i - 1], "seed %d" % run_seed)
		assert_eq(teaching.said, again.said, "the same run says the same")
		for id: StringName in AHEAD:
			assert_has(teaching.said, id, "each has its turn")
		orders[str(teaching.said)] = true
	assert_gt(orders.size(), 1, "another run says others")


func test_catch_up_drops_the_lines_behind_the_player_for_one_remark() -> void:
	assert_true(api.goto(&"trip").is_empty())
	_run(1.0)
	assert_eq(api.dialog.current.id, &"go")
	world.set_fact(&"there", 1.0)
	_run(0.5)
	assert_eq(api.remarks_said().size(), 1)
	_run(5.0)
	assert_does_not_have(shown, &"go_on")
	assert_eq(shown[-1], &"arrived")


func test_catch_up_after_the_lines_are_out_says_nothing() -> void:
	assert_true(api.goto(&"trip").is_empty())
	_run(6.0)
	world.set_fact(&"there", 1.0)
	_run(1.0)
	assert_eq(api.remarks_said(), [] as Array[StringName])
	assert_eq(shown[-1], &"arrived")


func test_a_skipped_step_says_no_remark() -> void:
	_run(1.0)
	assert_eq(api.skip(), "")
	_run(0.2)
	assert_eq(api.remarks_said(), [] as Array[StringName])
	assert_eq(api.dialog.current.id, &"go", "the next step speaks")
