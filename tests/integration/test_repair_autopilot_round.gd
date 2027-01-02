extends RepairAutopilotCase
## The autopilot takes a capital ship to her repair berth past another big ship that lies in the way.


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func test_round_another_ship() -> void:
	if not await _start(&"ea_warlock"):
		pending(NOT_BUILT)
		return
	_wreck()
	assert_eq(repairs.ask(), &"repairs_come")
	assert_true(_exec("capital spawn ea_hyperion 4000").ok)
	await _ticks(3)
	var other: CapitalShip = CapitalFlight.of(main.world).ships()[-1]
	assert_eq(other.type_id, &"ea_hyperion")
	other.global_transform = Transform3D(main.far_props.station.global_basis, main.far_props.station.global_transform * (repairs.berth + Vector3(-950.0, 0.0, 0.0)))
	other.linear_velocity = main.world.rest_velocity()
	other.set_course(Vector3.ZERO, main.world.rest_velocity(), true)
	await _comes_in(Vector3(-1900.0, 0.0, 0.0), Vector3(15.0, 0.0, 0.0), 0.0, 200.0)
