extends GutTest
## The numbers of a ship's run through its own jump point (`JumpRun`), hull by hull, without a game around them.

const OWN: Array[StringName] = [&"ea_omega", &"ea_hyperion", &"centauri_primus", &"centauri_primus_driver", &"centauri_vorchan_ii", &"minbari_sharlin", &"brakiri_avioki",
		&"raider_strike_carrier", &"varn_exile"]


func test_each_hull_holds_its_point_twenty_to_thirty_seconds() -> void:
	for type: StringName in OWN:
		var held: float = CapitalData.jump_hold_s(type, StringName(ShipCatalog.entry_text(type, "capital_class")))
		assert_between(held, 20.0, 30.0, String(type))
	assert_gt(CapitalData.jump_hold_s(&"minbari_sharlin", &"capital"), CapitalData.jump_hold_s(&"raider_strike_carrier", &"cruiser"), "a big drive holds it longer")
	assert_eq(CapitalData.jump_hold_s(&"no_such_hull", &"dreadnought"), 30.0, "by its class")


func test_from_rest_its_point_has_closed_behind_it_by_then() -> void:
	for type: StringName in OWN:
		var cap: CapitalShip = CapitalShip.create(type, Factions.RAIDERS, "One", Vector3.ZERO)
		if cap == null:
			assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
			continue
		var in_s: float = JumpRun.cross_s(JumpRun.mouth_m(cap), 0.0, JumpRun.accel_mps2(cap))
		var closed_s: float = in_s - VortexTiming.point_forming_s() + CapitalWithdraw.PASSAGE_S + VortexTiming.POINT_AFTER_S
		assert_almost_eq(closed_s, JumpRun.hold_most_s(cap), 0.01, String(type))
		assert_lt(JumpRun.accel_mps2(cap), 25.0, "%s: a hard push, no shot" % type)
		assert_lt(JumpRun.cross_s(JumpRun.mouth_m(cap), 150.0, JumpRun.accel_mps2(cap)), in_s, "one under way is through sooner")
		assert_gt(JumpRun.cross_s(JumpRun.mouth_m(cap) - cap.half_extents().z, 0.0, JumpRun.accel_mps2(cap)), VortexTiming.point_forming_s(),
				"%s: its bow reaches an open mouth" % type)
		cap.free()


func test_the_way_ahead_takes_as_long_as_the_push_and_the_speed_say() -> void:
	assert_almost_eq(JumpRun.cross_s(2000.0, 0.0, 10.0), 20.0, 0.001)
	assert_almost_eq(JumpRun.cross_s(2000.0, 100.0, 0.0), 20.0, 0.001)
	assert_eq(JumpRun.cross_s(2000.0, 0.0, 0.0), INF, "no push, no speed: never")
	assert_eq(JumpRun.cross_s(-5.0, 0.0, 0.0), 0.0, "there already")
