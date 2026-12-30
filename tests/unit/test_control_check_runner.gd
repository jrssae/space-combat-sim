extends GutTest
## `ControlCheckRunner` (M8 D80, D79, Q3): the checks run in order; a missed check is never failed: its hint is said again
## after its delay, its demo asked for after a second one, and then it waits for as long as the player takes.

const DT: float = 0.5

var runner: ControlCheckRunner
var state: Dictionary


func before_each() -> void:
	runner = ControlCheckRunner.new()
	state = {"lights": true, "assist": true}


func _check(id: String, field: String, demo: String = "") -> ControlCheck:
	var made: Dictionary = ControlCheck.from_dict({"id": id, "label": id.to_upper(), "actions": ["brake"], "events": [],
			"kind": "state", "when": [{"field": field, "op": "changed"}], "hint_line": "say_" + id, "demo": demo, "repeat_s": 10.0})
	assert_true(bool(made["ok"]), str(made["error"]))
	return made["check"] as ControlCheck


func _tick(seconds: float = DT) -> void:
	var sample := ControlCheckSample.new()
	sample.state = state.duplicate()
	var left: float = seconds
	while left > 1e-6:
		runner.tick(DT, sample)
		left -= DT


func _kinds() -> Array:
	return runner.take_requests().map(func(request: Dictionary) -> String: return "%s %s" % [request["kind"], request["check"]])


func test_checks_run_in_order_each_with_its_hint() -> void:
	runner.start([_check("lights", "lights"), _check("assist", "assist")] as Array[ControlCheck])
	assert_true(runner.is_active())
	_tick()
	assert_eq(_kinds(), ["hint lights"], "the hint is said as the check opens")
	assert_eq(runner.remaining(), [&"assist"] as Array[StringName])
	state["assist"] = false
	_tick()
	assert_eq(runner.current.id, &"lights", "the second check's control does not pass the first")
	state["lights"] = false
	_tick()
	assert_eq(_kinds(), ["passed lights"])
	assert_eq(runner.current.id, &"assist", "and what was done before a check opened does not pass it")
	_tick()
	assert_eq(_kinds(), ["hint assist"])
	state["assist"] = true
	_tick()
	assert_eq(_kinds(), ["passed assist"])
	assert_false(runner.is_active())
	assert_eq(runner.passed_ids, [&"lights", &"assist"] as Array[StringName])
	assert_eq(runner.phase(), &"idle")


func test_a_missed_check_repeats_its_hint_then_asks_for_the_demo_then_waits() -> void:
	runner.start([_check("roll", "lights", "roll")] as Array[ControlCheck])
	_tick()
	var first: Array[Dictionary] = runner.take_requests()
	assert_eq(first.size(), 1)
	assert_eq(first[0], {"kind": &"hint", "check": &"roll", "line": &"say_roll", "demo": &"roll"})
	assert_eq(runner.phase(), &"hint")
	_tick(9.0)
	assert_eq(_kinds(), [], "inside the delay nothing is said")
	_tick(1.0)
	assert_eq(_kinds(), ["hint roll"], "missed once: the hint again")
	assert_eq(runner.phase(), &"repeat")
	assert_eq(runner.misses, 1)
	_tick(10.0)
	assert_eq(_kinds(), ["demo roll"], "missed twice: the instructor shows it")
	assert_eq(runner.phase(), &"demo")
	_tick(120.0)
	assert_eq(_kinds(), [], "then it waits: no third reminder, and no failure")
	assert_true(runner.is_active())
	assert_eq([runner.hints, runner.demos, runner.misses], [2, 1, 2])
	state["lights"] = false
	_tick()
	assert_eq(_kinds(), ["passed roll"], "however late, it passes")
	assert_false(runner.is_active())


func test_a_check_without_a_demo_gets_its_hint_a_third_time() -> void:
	runner.start([_check("lights", "lights")] as Array[ControlCheck])
	_tick(20.5)
	assert_eq(_kinds(), ["hint lights", "hint lights", "hint lights"])
	assert_eq(runner.phase(), &"waiting")
	assert_eq(runner.demos, 0)
	_tick(60.0)
	assert_eq(_kinds(), [])


func test_the_delay_starts_over_with_each_check() -> void:
	runner.start([_check("lights", "lights"), _check("assist", "assist")] as Array[ControlCheck])
	_tick(8.0)
	state["lights"] = false
	_tick()
	runner.take_requests()
	_tick(9.0)
	assert_eq(_kinds(), ["hint assist"], "9 s into the second check: only its opening hint")
	assert_eq(runner.misses, 0)


func test_passing_from_outside_and_stopping() -> void:
	runner.start([_check("lights", "lights"), _check("assist", "assist")] as Array[ControlCheck])
	assert_false(runner.pass_current(&"assist"), "another check is open")
	assert_true(runner.pass_current(&"lights"))
	assert_eq(runner.current.id, &"assist")
	assert_eq(_kinds(), ["passed lights"])
	runner.pass_all()
	assert_false(runner.is_active())
	assert_false(runner.pass_current(), "nothing open")
	assert_eq(_kinds(), ["passed assist"])
	runner.start([_check("lights", "lights")] as Array[ControlCheck])
	_tick()
	runner.stop()
	assert_false(runner.is_active())
	assert_eq(_kinds(), [], "a stopped list asks for nothing more")
	assert_eq(runner.passed_ids, [&"lights", &"assist"] as Array[StringName], "what was passed stays on the record")


func test_a_tick_without_a_sample_changes_nothing() -> void:
	runner.start([_check("lights", "lights")] as Array[ControlCheck])
	runner.tick(100.0, null)
	assert_eq(_kinds(), [])
	assert_eq(runner.misses, 0)


# --- done before it is asked for ----------------------------------------------------------------------------------------


func _turn(id: String, already: String) -> ControlCheck:
	var made: Dictionary = ControlCheck.from_dict({"id": id, "label": id.to_upper(), "actions": ["%s_left" % id], "kind": "rotation", "turn": id,
			"min_deg": 45.0, "hint_line": "say_" + id, "already": already})
	assert_true(bool(made["ok"]), str(made["error"]))
	return made["check"] as ControlCheck


# Turns about the yaw axis at 45 deg/s for `seconds`, the control held, then lets go.
func _yaw(seconds: float) -> void:
	var sample := ControlCheckSample.new()
	sample.state = state.duplicate()
	sample.angular_velocity = Vector3.UP * deg_to_rad(45.0)
	sample.events = {&"yaw_left": true}
	var left: float = seconds
	while left > 1e-6:
		runner.tick(DT, sample)
		left -= DT
	_tick(2.0)


func test_checks_done_already_pass_as_they_open_with_no_hint_and_the_next_opens_at_once() -> void:
	var off: Dictionary = {"id": "off", "label": "OFF", "actions": ["brake"], "events": [], "kind": "state",
			"when": [{"field": "assist", "op": "equals", "value": false}], "hint_line": "say_off", "already": "holds"}
	var again: Dictionary = off.duplicate()
	again["id"] = "again"
	state["assist"] = false
	runner.start([ControlCheck.from_dict(off)["check"], ControlCheck.from_dict(again)["check"], _check("lights", "lights")] as Array[ControlCheck])
	_tick()
	assert_eq(_kinds(), ["already off", "already again", "hint lights"], "in one tick, and only the last is asked for")
	assert_eq(runner.already_labels, ["OFF", "OFF"] as Array[String])
	assert_eq(runner.passed_ids, [&"off", &"again"] as Array[StringName])
	assert_eq(runner.hints, 1)


func test_a_turn_made_in_one_go_while_watched_is_not_asked_for_and_small_corrections_do_not_add_up() -> void:
	runner.watch([_turn("yaw", "shown")] as Array[ControlCheck])
	assert_true(runner.wants_samples(), "watched between the checks")
	assert_false(runner.is_active())
	for _i: int in 4:
		_yaw(0.5)
	assert_false(runner.has_shown(&"yaw"), "four small turns are no show")
	_yaw(1.5)
	assert_true(runner.has_shown(&"yaw"))
	assert_false(runner.wants_samples(), "seen: nothing left to watch")
	runner.start([_turn("yaw", "shown")] as Array[ControlCheck])
	_tick()
	assert_eq(_kinds(), ["already yaw"])
	runner.start([_turn("yaw", "")] as Array[ControlCheck])
	_tick()
	assert_eq(_kinds(), ["hint yaw"], "a check that does not say so is asked for all the same")


func test_the_watch_ends_with_an_empty_list_and_with_the_mission() -> void:
	runner.watch([_turn("yaw", "shown")] as Array[ControlCheck])
	runner.watch([] as Array[ControlCheck])
	assert_false(runner.wants_samples())
	runner.watch([_turn("yaw", "shown")] as Array[ControlCheck])
	runner.stop()
	assert_false(runner.wants_samples())
