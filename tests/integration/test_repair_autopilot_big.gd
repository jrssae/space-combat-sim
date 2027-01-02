extends RepairAutopilotCase
## The autopilot takes the longest ship there is to her repair berth, however fast she comes.


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func test_the_drakh_carrier_comes_in_from_the_side() -> void:
	if not await _start(&"drakh_carrier"):
		pending(NOT_BUILT)
		return
	_wreck()
	await _comes_in(Vector3(-1900.0, 0.0, 0.0), Vector3(60.0, 0.0, 0.0))


func test_the_drakh_carrier_is_stopped_from_any_speed() -> void:
	if not await _start(&"drakh_carrier"):
		pending(NOT_BUILT)
		return
	_wreck()
	await _comes_in(Vector3(0.0, 0.0, -1900.0), Vector3(0.0, 0.0, 200.0), 0.0, 300.0)
