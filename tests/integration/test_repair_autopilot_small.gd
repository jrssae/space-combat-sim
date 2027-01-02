extends RepairAutopilotCase
## The autopilot takes a small capital ship to her repair berth from every side and at speed, and holds her there until she is whole.


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func test_in_from_ahead_and_holds_her_until_she_is_whole() -> void:
	if not await _start(&"isa_whitestar"):
		pending(NOT_BUILT)
		return
	_wreck()
	await _comes_in(Vector3(0.0, 0.0, -1900.0), Vector3(0.0, 0.0, 200.0))
	var fastest: Array = [0.0]
	await _fly(130.0, _over, func() -> void: fastest[0] = maxf(fastest[0], _speed()) if repairs.is_on() else fastest[0])
	assert_eq(repairs.ended, &"repairs_done")
	assert_lt(float(fastest[0]), 5.0, "held still")
	assert_false(_autopilot().flies(), "it ends with the repairs")


func test_in_from_the_side_and_from_behind() -> void:
	if not await _start(&"isa_whitestar"):
		pending(NOT_BUILT)
		return
	_wreck()
	await _comes_in(Vector3(-1900.0, 0.0, 0.0), Vector3(200.0, 0.0, 0.0), -PI / 2.0)
	repairs.ask()
	await _comes_in(Vector3(0.0, 300.0, 1800.0), Vector3.ZERO, 2.0)


func test_a_hull_that_is_its_own_drive_comes_in_too() -> void:
	if not await _start(&"shadow_scout"):
		pending(NOT_BUILT)
		return
	assert_true(cap.damage.own_drive)
	cap.damageable.hull.hp *= 0.5
	cap.damage.hull_hp = cap.damageable.hull.hp
	await _comes_in(Vector3(-1000.0, 0.0, -900.0), Vector3(80.0, 0.0, 40.0))
