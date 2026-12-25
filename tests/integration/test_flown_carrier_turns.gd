extends HangarRecallCase
## The carrier the player flies, its helm hard over: it comes round among its own fighters, at rest and on its mains, and loses none.


func test_a_flown_omega_turns_hard_over_and_back_among_its_wings() -> void:
	await _start(&"ea_omega")
	CarrierTurnCase.man(cap, 4)
	CarrierTurnCase.seat(cap)
	await _fly(2.0)
	CarrierTurnCase.seat(cap)
	await _fly(1.0)
	var full: int = cap.hangar.out_count()
	assert_eq(full, 32)
	rams.clear()
	main.debug_throttle = 1.0
	for key: StringName in [&"yaw_right", &"pitch_up", &"yaw_left"]:
		(main.input_source as FakeInputSource).hold(key)
		var before: Vector3 = cap.global_basis.z
		await _swing(key)
		assert_lt(before.dot(cap.global_basis.z), -0.5, "%s: about half round" % key)
		await _fly(10.0)
	assert_eq(cap.hangar.out_count(), full, "every one is still there")
	assert_eq(rams, PackedStringArray())
	assert_false(cap.hangar.wings.list.any(func(w: CarrierWing) -> bool: return w.lost > 0))


# The helm hard over by `key` for a half turn.
func _swing(key: StringName) -> void:
	var input := main.input_source as FakeInputSource
	for t: int in 390:
		input.hold(key)
		await get_tree().physics_frame
	input.release_all()
