extends GutTest
## BrainFactory (M2-T07): scenario behaviour dictionaries -> brains, with path-qualified errors.

var anchor := UniversePos.new(1000.0, 200.0, -3000.0)


func _make(data: Variant) -> Dictionary:
	return BrainFactory.from_behaviour(data, anchor, 7)


func test_idle_and_hold() -> void:
	var made: Dictionary = _make({"type": "idle"})
	assert_true(made["ok"])
	assert_true(made["brain"] is IdleBrain)
	assert_false((made["brain"] as IdleBrain).hold)
	assert_true(((_make({"type": "idle", "hold": true})["brain"]) as IdleBrain).hold)


func test_patrol_waypoints_are_offsets_from_the_anchor() -> void:
	var made: Dictionary = _make({"type": "ai", "profile": "raider",
			"patrol": {"waypoints": [[0, 0, -500], [300, 50, -900]], "cruise_mps": 60}})
	assert_true(made["ok"], made["error"])
	var route: Route = (made["brain"] as AiPilot).context.route
	assert_eq(route.cruise_mps, 60.0)
	assert_eq(route.count(), 2)
	assert_eq(route.waypoint(0).position.z, -3500.0)
	assert_eq(route.waypoint(1).position.x, 1300.0)
	assert_eq(route.waypoint(1).position.y, 250.0)
	assert_eq(route.waypoint(0).position.system_id, anchor.system_id)


func test_errors_name_the_offending_key() -> void:
	var cases: Array[Array] = [
		["x", "behaviour must be an object"],
		[{"type": "dance"}, "behaviour.type must be one of idle, ai, got 'dance'"],
		[{}, "behaviour.type"],
		[_patrol({}), "behaviour.patrol.waypoints must be an array of at least two"],
		[_patrol({"waypoints": [[0, 0, 0]]}), "behaviour.patrol.waypoints must be an array of at least two"],
		[_patrol({"waypoints": [[0, 0, 0], [1, 2]]}), "behaviour.patrol.waypoints[1] must be [x, y, z]"],
		[_patrol({"waypoints": [[0, 0, 0], [1, "a", 3]]}), "behaviour.patrol.waypoints[1] must be [x, y, z] (numbers)"],
		[_patrol({"waypoints": [[0, 0, 0], [1, 2, 3]], "cruise_mps": 0}), "behaviour.patrol.cruise_mps"],
	]
	for case: Array in cases:
		_assert_fails(case[0], case[1])


func _patrol(block: Dictionary) -> Dictionary:
	return {"type": "ai", "profile": "raider", "patrol": block}


func _assert_fails(data: Variant, error: String) -> void:
	var made: Dictionary = _make(data)
	assert_false(made["ok"], "case %s should fail" % str(data))
	assert_string_contains(String(made["error"]), error)
	assert_null(made["brain"])


func test_a_retired_type_says_what_to_write_instead() -> void:
	for type: String in ["attack", "patrol", "aggro"]:
		assert_true(BrainFactory.RETIRED_BEHAVIOURS.has(StringName(type)))
		var full: Dictionary = {"type": type, "waypoints": [[0, 0, -1], [0, 0, -2]], "aggro_range_m": 900}
		for data: Dictionary in [{"type": type}, full] as Array[Dictionary]:
			_assert_fails(data, "behaviour.type '%s' is gone: use an ai behaviour" % type)
			_assert_fails(data, "(types: idle, ai)")


func test_every_behaviour_name_builds() -> void:
	for behaviour: StringName in BrainFactory.BEHAVIOURS:
		var data: Dictionary = {"type": String(behaviour)}
		if behaviour == &"ai":
			data["profile"] = "raider"
		assert_true(_make(data)["ok"], String(behaviour))


func test_ai_builds_a_pilot_with_the_named_profile_and_orders() -> void:
	var made: Dictionary = _make({"type": "ai", "profile": "ally_starfury"})
	assert_true(made["ok"], made["error"])
	var pilot: AiPilot = made["brain"]
	assert_eq(pilot.base_profile, AiProfile.load_named(&"ally_starfury"))
	assert_eq(pilot.context.order, AiContext.Order.ENGAGE_AT_WILL, "the default order")
	var covering: AiPilot = _make({"type": "ai", "profile": "raider", "orders": "cover"})["brain"]
	assert_eq(covering.context.order, AiContext.Order.COVER_ME)
	assert_eq(covering.base_profile, AiProfile.load_named(&"raider"))
	assert_eq(covering.profile.tactics.closing_far_mps, covering.base_profile.tactics.closing_far_mps)


func test_ai_with_the_same_seed_makes_the_same_aim() -> void:
	assert_eq(_aim(7), _aim(7))
	assert_ne(_aim(7), _aim(8))


# How a raider seeded with `seed_value` turns with a hostile at rest dead ahead: only its aim error turns it.
func _aim(seed_value: int) -> Vector3:
	var pilot: AiPilot = BrainFactory.from_behaviour({"type": "ai", "profile": "raider"}, anchor, seed_value)["brain"]
	var target := Contact.new()
	target.id = 5
	target.relation = Factions.Relation.HOSTILE
	target.position = Vector3(0.0, 0.0, -1000.0)
	target.is_ship = true
	target.bounding_radius = 8.0
	var p := Perception.new()
	p.capability = ShipCapability.new()
	p.capability.a_main = 25.0
	p.capability.rate_max_rad = Vector3.ONE
	p.contacts = [target]
	p.velocity = Vector3(0.0, 0.0, -pilot.profile.tactics.closing_near_mps)
	var cmd: PilotCommand = NativeThink.new().think(pilot, p, 1.0 / 60.0)
	assert_eq(pilot.wanted_target_id, 5)
	return cmd.flight.rot


func test_ai_errors_name_the_offending_key() -> void:
	var cases: Array[Array] = [
		[{"type": "ai"}, "behaviour.profile must be one of ally_starfury, raider, instructor, civilian, training_drone, civilian_armed, narn_fighter, centauri_fighter, minbari_fighter, drazi_fighter, brakiri_fighter, vorlon_fighter, shadow_fighter, got null"],
		[{"type": "ai", "profile": "pirate"}, "behaviour.profile must be one of"],
		[{"type": "ai", "profile": 3}, "behaviour.profile must be one of"],
		[{"type": "ai", "profile": "raider", "orders": "dance"}, "behaviour.orders must be one of engage, attack, form, cover, form_hold, hold, got \"dance\""],
		[{"type": "ai", "profile": "raider", "orders": 1}, "behaviour.orders must be one of"],
	]
	for case: Array in cases:
		var made: Dictionary = _make(case[0])
		assert_false(made["ok"], "case %s should fail" % str(case[0]))
		assert_string_contains(String(made["error"]), String(case[1]))
		assert_null(made["brain"])
