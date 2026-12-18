extends GutTest
## Holding X aborts an autopilot (M8-T32, maintainer 2026-11-19), on the real main scene: the gate jump while it lines up and runs
## in, docking while it approaches and flies the lane. A full hold (data: 1 s) ends it with the ship free at its velocity, the
## shots stopped and the controls back; half a hold does nothing; a tap toggles nothing; past the point of no return (the gate's
## funnel, the docking bay's inner doors) nothing aborts and the prompt is gone; the gate's abort ends with its prompt a second
## before the mouth (Q152, Q154): a hold under way then lapses, and one begun after does nothing. Docking flies with the physics rate and the time
## scale raised together.

const DT: float = 1.0 / 60.0
const SPEED_UP: float = 8.0

var main: Main
var source: FakeInputSource
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false
	ContactScan.invalidate()


func _start(scenario: String) -> void:
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = scenario
	main.raider_pool_size = 0
	main.ally_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(3)


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func _normal() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup


# Holds X for `seconds` (as the pad, or as Tab when `keyboard`), then lets go for a tick.
func _hold_x(seconds: float, keyboard: bool = false) -> void:
	source.hold(InputAdapter.AUTOTRACK, 1.0, keyboard)
	await _ticks(roundi(seconds / DT))
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)


func _until(done: Callable, limit_ticks: int) -> bool:
	for i: int in limit_ticks:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


# Seconds until the player's ship reaches the gate's mouth at its closing speed now (INF when it is not closing).
func _to_mouth_s(gate: Jumpgate) -> float:
	var closing_mps: float = (main.ship.linear_velocity - main.world.rest_velocity()).dot(gate.global_basis * gate.departure_forward)
	return -gate.local_of(main.ship.global_position).z / closing_mps if closing_mps > 0.0 else INF


func test_the_gate_jump_aborts_on_a_full_hold_only_and_not_from_the_funnel() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var gate: Jumpgate = main.gates.gate()
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.9"}).ok)
	await _ticks(3)
	assert_eq(main.gates.start_jump(gate), "")
	await _ticks(30)
	assert_eq(main.autopilot_abort.offered(), AutopilotAbort.GATE, "lining up: the abort is offered")
	assert_eq(main.autopilot_abort.prompt_line(), "HOLD X / TAB / MOUSE 4: ABORT", "the prompt names the live bindings")
	source.hold(InputAdapter.AUTOTRACK)
	await _ticks(2)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_false(main.adapter.autotrack_on, "a tap of X toggles nothing while the autopilot flies")
	await _hold_x(0.5)
	assert_true(main.gates.jump.is_active(), "half a hold does nothing")
	source.hold(InputAdapter.AUTOTRACK)
	await _ticks(45)
	assert_gt(main.autopilot_abort.progress(), 0.5, "the bar fills")
	await _ticks(20)
	var velocity: Vector3 = main.ship.linear_velocity
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_false(main.gates.jump.is_active(), "a 1 s hold aborted the jump")
	assert_eq(main.gates.jump.ended_why, "aborted by the pilot")
	assert_false(main.controls_locked(), "the controls are back")
	assert_false(main.camera_rig.is_playing_shot(), "the cinematic cut")
	assert_lt(main.ship.linear_velocity.distance_to(velocity), 5.0, "the ship flies on as it was")
	assert_eq(main.autopilot_abort.aborts, 1)
	assert_eq(main.autopilot_abort.prompt_line(), "", "the prompt is gone")
	assert_false(main.adapter.autotrack_on, "and auto-track stayed off")
	# Q154: the abort ends with its prompt, `ABORT_QUIET_S` before the mouth. A hold begun with the prompt up and still running
	# as it goes lapses there: no abort, and the ship goes on through.
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.9"}).ok)
	await _ticks(3)
	assert_eq(main.gates.start_jump(gate), "")
	var transits: VortexTransits = VortexTransits.of(main.world)
	var quiet_s: float = JumpgateHost.ABORT_QUIET_S
	var begin_s: float = quiet_s + 0.5 * AutopilotAbort.hold_s()  # half a hold before the prompt goes
	assert_true(await _until(func() -> bool: return _to_mouth_s(gate) < begin_s, 60 * 40), "the run-in neared the mouth")
	source.hold(InputAdapter.AUTOTRACK)
	var held: Array[String] = []  # each tick of the hold to the jump's end: the prompt, and the bar once the prompt is gone
	var through: bool = await _until(func() -> bool:
		var prompt: String = main.autopilot_abort.prompt_line()
		if prompt.is_empty() and main.autopilot_abort.progress() > 0.0:
			held.append("bar %.2f with no prompt" % main.autopilot_abort.progress())
		elif held.is_empty() or held.back() != prompt:
			held.append(prompt)
		return not main.gates.jump.is_active(), 60 * 30)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_true(through)
	assert_ne(held[0], "", "the prompt was up as the hold began")
	assert_eq(held, ["HOLD X / TAB / MOUSE 4: ABORT", ""] as Array[String], "the hold lapsed with the prompt, its bar gone too")
	assert_eq(main.autopilot_abort.aborts, 1, "no abort")
	assert_eq(main.gates.jump.completed, 1, "the ship went through (%s)" % main.gates.jump.ended_why)
	# Again, run to the mouth: the prompt shows until a second before it, then never again. A hold begun in that last second does
	# nothing, and nothing aborts from the funnel on.
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.9"}).ok)
	await _ticks(3)
	assert_eq(main.gates.start_jump(gate), "")
	var prompts: Array[String] = []  # the prompt each tick before the mouth
	var console_try: Array = []  # the console's abort about half a second out, still outside the funnel: ok, offered, jump active
	var in_funnel: bool = await _until(func() -> bool:
		if transits != null and transits.is_passing(main.ship):
			return true
		if console_try.is_empty() and _to_mouth_s(gate) < 0.6:
			console_try.append(DebugConsole.registry.execute("autopilot abort")[0].ok)
			console_try.append(main.autopilot_abort.offered())
			console_try.append(main.gates.jump.is_active())
		if prompts.size() > 0 and _to_mouth_s(gate) < quiet_s * 0.7 and not source.is_pressed(InputAdapter.AUTOTRACK):
			source.hold(InputAdapter.AUTOTRACK)
		prompts.append(main.autopilot_abort.prompt_line())
		return false, 60 * 40)
	assert_true(in_funnel, "the ship reached the funnel (%s)" % main.gates.jump.state_name())
	var last: int = prompts.size()
	assert_gt(last, 180, "a run-in to watch")
	var quiet_ticks: int = roundi(quiet_s * 60.0)
	for i: int in range(last - maxi(quiet_ticks - 6, 0), last):
		assert_eq(prompts[i], "", "%.2f s before the mouth: no prompt" % ((last - i) / 60.0))
	for i: int in range(last - quiet_ticks - 60, last - quiet_ticks - 6):
		assert_ne(prompts[i], "", "%.2f s before the mouth: the prompt shows" % ((last - i) / 60.0))
	assert_eq(console_try, [false, &"", true], "half a second before the mouth, still outside: the console's abort is refused")
	assert_eq(main.autopilot_abort.offered(), &"", "in the funnel: no abort")
	assert_false(DebugConsole.registry.execute("autopilot abort")[0].ok, "the console's abort obeys the same rule")
	var shown: Array[String] = []  # every tick from the funnel to the end: no prompt, no abort and no skip on offer
	var finished: bool = await _until(func() -> bool:
		if main.autopilot_abort.prompt_line() != "" or main.autopilot_abort.offered() != &"" or main.gates.skip_offered():
			shown.append("%s: '%s'" % [main.gates.jump.state_name(), main.autopilot_abort.prompt_line()])
		return not main.gates.jump.is_active(), 60 * 30)
	source.release(InputAdapter.AUTOTRACK)
	assert_true(finished)
	assert_eq(shown, [] as Array[String], "past the mouth the prompt never comes back, not even for a tick at the ring")
	assert_eq(main.gates.jump.completed, 2, "the jump went on to the end, the late hold spent (%s)" % main.gates.jump.ended_why)
	assert_eq(main.autopilot_abort.aborts, 1)


func test_docking_aborts_from_the_approach_by_keyboard_and_not_past_the_inner_doors() -> void:
	await _start("res://data/scenarios/station_dock.json")
	if main.far_props.station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_eq(main.docking.start_player(), "")
	await _ticks(20)
	assert_eq(main.autopilot_abort.offered(), AutopilotAbort.DOCK, "approaching: the abort is offered")
	var velocity: Vector3 = main.ship.linear_velocity
	await _hold_x(1.1, true)  # Tab: the keyboard's X (M10-T104)
	assert_null(main.docking.player_visit(), "a 1 s hold of Tab aborted the docking")
	assert_eq(main.docking.last_visit.state, DockVisit.State.CANCELLED, "the visit ended where it was")
	assert_false(main.controls_locked(), "the controls are back")
	assert_false(main.camera_rig.is_playing_shot(), "the docking's shots stopped")
	assert_false(main.docking.shots.is_running())
	assert_lt(main.ship.linear_velocity.distance_to(velocity), 30.0, "the ship flies on, released at its velocity")
	# Again, through the inner doors: no abort from there on.
	assert_eq(main.docking.start_player(), "")
	_fast()
	var inside: bool = await _until(func() -> bool:
		return main.docking.player_visit() != null and main.docking.player_visit().state >= DockVisit.State.INSIDE, 60 * 8 * 200)
	_normal()
	assert_true(inside, "the ship went through the inner doors (%s)" % main.docking.describe())
	assert_eq(main.autopilot_abort.offered(), &"", "past the inner doors: no abort")
	assert_eq(main.autopilot_abort.prompt_line(), "", "and no prompt")
	assert_false(DebugConsole.registry.execute("autopilot abort")[0].ok)
	main.docking.cancel_player("test over")
