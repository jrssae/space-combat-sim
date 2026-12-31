extends TutorialSteps
## The instructor's warning at the raider carrier's own jump point: as she sets out to leave by it, to a pilot within the distance of
## `data/missions/tutorial_rules.json`, or as he comes that near while it forms or stands open; once, and not of a carrier shot down.

const FAR: Vector3 = Vector3(0.0, 9000.0, 0.0)
const NEAR: Vector3 = Vector3(0.0, 4000.0, 0.0)

var heard: int = 0


func _jumps() -> CarrierJumps:
	return CarrierJumps.attach(main.world)


func _carrier_run() -> CarrierRun:
	return _jumps().runs()[-1] if not _jumps().runs().is_empty() else null


# The raid up to the carrier holding off the station, the pilot `off` from her.
func _to_the_carrier(off: Vector3) -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	await goto(&"defense")
	await wait_for("the carrier in play", func() -> bool: return _carrier_run() != null and _carrier_run().state == CarrierRun.State.HOLDING, 3600)
	heard = 0
	api().dialog.started.connect(func(_ticket: int, line: DialogBook.Line) -> void:
		if line.id == &"instructor_carrier_point":
			heard += 1)
	_stay(off)
	await _ticks(2)


# Keeps the pilot beside the carrier, or the point she left by.
func _stay(off: Vector3) -> void:
	var run_: CarrierRun = _carrier_run()
	if run_ != null and is_instance_valid(run_.carrier):
		main.ship.global_position = run_.carrier.global_position + off
	main.ship.linear_velocity = main.world.rest_velocity()


func _send_her_off() -> void:
	assert_true(run("carrier charge").ok)
	assert_true(run("carrier recall").ok)


func test_he_warns_a_pilot_near_her_once_and_before_the_point_is_open() -> void:
	await _to_the_carrier(NEAR)
	await _ticks(60)
	assert_eq(heard, 0, "she stays: nothing to warn of")
	_send_her_off()
	var early: Array[bool] = [false]
	for _i: int in 5400:
		_stay(NEAR)
		await _ticks(1)
		if heard == 1 and not early[0]:
			early[0] = _carrier_run() != null and (_carrier_run().departure == null or not _carrier_run().departure.is_open_for(_carrier_run().departure.direction))
		if heard > 0 and _jumps().carriers_departed > 0:
			break
	assert_eq(heard, 1)
	assert_true(early[0], "in time to act on it")
	await _ticks(300)
	assert_eq(heard, 1, "once for one escape")


func test_beyond_the_distance_he_says_nothing_until_the_pilot_comes_near() -> void:
	assert_almost_eq(_grading().carrier_point_warn_m, 5000.0, 0.1)
	await _to_the_carrier(FAR)
	_send_her_off()
	await wait_for("her way out", func() -> bool:
		_stay(FAR)
		return api().fact(&"carrier_leaving") >= 1.0, 5400)
	await _ticks(90)
	assert_eq(heard, 0, "nine kilometers off")
	_stay(NEAR)
	await wait_for("the warning", func() -> bool:
		_stay(NEAR)
		return heard == 1, 300)


func test_a_carrier_shot_down_gets_no_warning() -> void:
	await _to_the_carrier(NEAR)
	assert_true(run("carrier kill").ok)
	for _i: int in 600:
		await _ticks(1)
	assert_eq(heard, 0)
	assert_eq(api().fact(&"carrier_leaving"), 0.0)
