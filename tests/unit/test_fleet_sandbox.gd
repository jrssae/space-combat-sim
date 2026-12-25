extends GutTest
## The fleet sandbox's choice: the file holds the same fight as the default choice, every pair of fleets is a fight between two
## enemies, and the player starts clear of both fleets and of the jump point.


func after_each() -> void:
	Factions.reset()


func _choice(extra: Dictionary = {}) -> Dictionary:
	return FleetSandbox.defaults().merged(extra, true)


func _filled(choice: Dictionary, hull: StringName = ShipCatalog.PLAYER_TYPE) -> Dictionary:
	var scenario: Dictionary = ScenarioLoader.load(GameFlow.scenario_path(FleetSandbox.SCENARIO))
	assert_true(scenario["ok"], scenario["error"])
	assert_eq(FleetSandbox.fill(scenario, choice, hull), "")
	return scenario


func test_the_file_holds_the_default_choice() -> void:
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GameFlow.scenario_path(FleetSandbox.SCENARIO)))
	assert_eq(JSON.stringify(file["fleets"]), JSON.stringify(JSON.parse_string(JSON.stringify(FleetSandbox.lines(FleetSandbox.defaults())))))


func test_every_pair_is_two_enemies() -> void:
	for own: StringName in FleetData.ids():
		for enemy: StringName in FleetData.ids():
			for arrive: StringName in FleetSandbox.ARRIVALS:
				var scenario: Dictionary = _filled(_choice({"own": own, "enemy": enemy, "arrive": arrive}))
				Factions.apply_overrides(scenario["relations"], 1)
				var fleets: Array[Dictionary] = scenario["fleets"]
				assert_eq(scenario["player"]["faction"], fleets[0]["faction"], "the player flies for its own fleet")
				assert_true(Factions.is_hostile(fleets[0]["faction"], fleets[1]["faction"]), "%s against %s" % [own, enemy])
				assert_true(Factions.is_hostile(fleets[1]["faction"], fleets[0]["faction"]), "%s against %s" % [enemy, own])
				assert_eq([Factions.table().transponder(fleets[0]["faction"]), Factions.table().transponder(fleets[1]["faction"])], [&"", &""],
						"and each sees who the other is")
				Factions.end_overrides(1)
	assert_eq(Factions.table().transponder(&"renegades"), &"earth_alliance", "in this fight only")


func test_the_fleets_stand_as_far_apart_as_chosen() -> void:
	for range_m: float in FleetSandbox.RANGES_M:
		var fleets: Array[Dictionary] = _filled(_choice({"range_m": range_m}))["fleets"]
		assert_eq((fleets[0]["at"] as UniversePos).z - (fleets[1]["at"] as UniversePos).z, range_m)


func test_no_fight_is_near_the_station() -> void:
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GameFlow.scenario_path(FleetSandbox.SCENARIO)))
	var at: Array = file["anchor"]["at"]
	var centre := Vector3(at[0], at[1], at[2])
	for range_m: float in FleetSandbox.RANGES_M:
		assert_gt((centre + Vector3(0.0, 0.0, -range_m)).length(), 20000.0 + 5000.0, "the enemy, %d m off" % int(range_m))


func test_the_player_starts_clear_of_its_fleet_and_its_point(hull: StringName = use_parameters([&"starfury_aurora", &"ea_shuttle", &"ea_omega"])) -> void:
	var half: Vector3 = 0.5 * FleetData.size_of(hull)
	for own: StringName in FleetData.ids():
		var fleet: Dictionary = FleetData.load_fleet(own)
		for arrive: StringName in FleetSandbox.ARRIVALS:
			var start: Vector3 = FleetSandbox.player_start(fleet, arrive, hull)
			var mine := AABB(start - half, 2.0 * half).grow(0.5 * FleetSandbox.CLEAR_M)
			for box: AABB in FleetData.boxes(fleet):
				assert_false(mine.intersects(box) and arrive == FleetData.PLACED, "%s in %s: clear of every ship" % [hull, own])
			var plan: Dictionary = FleetSandbox.fleet_point(fleet) if arrive == FleetData.JUMP else {}
			if not plan.is_empty():
				var off: Vector3 = start - (plan["mouth"] as Vector3)
				assert_gt(Vector2(off.x, off.y).length() - half.length(), (plan["fit"] as VortexFit).mouth_half_width_m, "%s: beside the point" % own)


func test_wrong_choices_are_refused() -> void:
	assert_eq(FleetSandbox.problem(_choice()), "")
	assert_string_contains(FleetSandbox.problem(_choice({"own": &"nobody"})), "nobody")
	assert_string_contains(FleetSandbox.problem(_choice({"range_m": 9.0})), "range_m")
	assert_string_contains(FleetSandbox.problem(_choice({"arrive": &"gate"})), "arrive")
	assert_string_contains(FleetSandbox.problem(_choice({"more": 1})), "more")
	assert_false(FleetSandbox.problem({}).is_empty())


func test_the_minefields_can_be_left_out() -> void:
	var picket: Dictionary = _choice({"own": &"ea_picket"})
	assert_true(FleetSandbox.has_mines(picket))
	assert_true(_filled(picket)["fleets"][0]["mines"])
	assert_false(_filled(picket.merged({"mines": false}, true))["fleets"][0]["mines"])
	assert_false(FleetSandbox.has_mines(picket.merged({"arrive": FleetData.JUMP}, true)), "a fleet that has just come in has laid none")
	assert_false(FleetSandbox.has_mines(_choice({"own": &"raider_band", "enemy": &"minbari_guard"})))
	assert_string_contains(FleetSandbox.problem(_choice({"mines": 3})), "mines")


func test_a_request_carries_the_choice() -> void:
	var request: Dictionary = GameFlow.make_request(&"sandbox", FleetSandbox.SCENARIO, false, 3, &"ea_omega", _choice())
	assert_eq(GameFlow.validate_request(request), "")
	assert_eq(request["fleets"], _choice())
	assert_string_contains(GameFlow.validate_request(GameFlow.make_request(&"sandbox", FleetSandbox.SCENARIO, false, 3, &"", {"own": &"a"})), "fleets")
