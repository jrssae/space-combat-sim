extends GutTest
## ScenarioLoader (architecture §14.6, §14.9): the free-flight file parses into typed spawn entries with 64-bit
## universe positions, and broken files come back as errors (returned, never pushed).

const ONE_AU_M: float = 1.5e11

## The five buoys the milestone specifies (M1-T14 notes), as [name, position, velocity].
const EXPECTED_BUOYS: Array = [
	["NAV ALPHA", [0.0, 0.0, -500.0], [0.0, 0.0, 0.0]],
	["NAV BRAVO", [300.0, 50.0, -1200.0], [0.0, 0.0, 0.0]],
	["NAV CHARLIE", [-800.0, -200.0, -2000.0], [0.0, 0.0, 0.0]],
	["NAV DELTA", [1500.0, 400.0, 800.0], [0.0, 0.0, -3.0]],
	["NAV ECHO", [-200.0, 900.0, -4800.0], [0.0, 0.0, 0.0]],
]


func _minimal(props: Array = []) -> Dictionary:
	return {"scenario_id": "test", "system_id": "local",
			"player": {"position": [0, 0, 0], "forward": [0, 0, -1]}, "props": props}


func _buoy(buoy_name: String, position: Array = [0, 0, -100]) -> Dictionary:
	return {"type": "nav_buoy", "name": buoy_name, "position": position}


func _assert_fails(data: Variant, fragment: String) -> void:
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_false(result["ok"], "rejected: %s" % fragment)
	assert_string_contains(result["error"], fragment)
	assert_true((result["error"] as String).begins_with("case"), "the error names its source")
	assert_eq((result["props"] as Array).size(), 0, "a failed load spawns nothing")


# --- the shipped scenario ----------------------------------------------------------------------------------------


func test_free_flight_has_exactly_the_five_buoys() -> void:
	var result: Dictionary = ScenarioLoader.load(ScenarioLoader.FREE_FLIGHT_PATH)
	assert_true(result["ok"], result["error"])
	assert_eq(result["error"], "")
	assert_eq(result["scenario_id"], &"free_flight")
	assert_eq(result["system_id"], &"local")
	var props: Array[Dictionary] = result["props"]
	assert_eq(props.size(), EXPECTED_BUOYS.size())
	for i: int in EXPECTED_BUOYS.size():
		var expected: Array = EXPECTED_BUOYS[i]
		var entry: Dictionary = props[i]
		assert_eq(entry["type"], &"nav_buoy")
		assert_eq(entry["name"], expected[0])
		var pos: UniversePos = entry["position"]
		var want: Array = expected[1]
		assert_eq([pos.x, pos.y, pos.z], want, "%s position" % expected[0])
		assert_eq(pos.system_id, &"local")
		var vel: Array = expected[2]
		assert_eq(entry["velocity"], Vector3(vel[0], vel[1], vel[2]), "%s velocity" % expected[0])


func test_free_flight_buoys_are_half_a_kilometre_to_five_kilometres_out() -> void:
	var result: Dictionary = ScenarioLoader.load(ScenarioLoader.FREE_FLIGHT_PATH)
	var player_pos: UniversePos = result["player"]["position"]
	for entry: Dictionary in result["props"]:
		var d: float = player_pos.distance_to(entry["position"])
		assert_between(d, 500.0, 5000.0, "%s at %.0f m (architecture §6.3)" % [entry["name"], d])


func test_free_flight_player_starts_at_the_origin_facing_minus_z() -> void:
	var result: Dictionary = ScenarioLoader.load(ScenarioLoader.FREE_FLIGHT_PATH)
	var player: Dictionary = result["player"]
	var pos: UniversePos = player["position"]
	assert_eq([pos.x, pos.y, pos.z], [0.0, 0.0, 0.0])
	assert_eq(player["forward"], Vector3.FORWARD)
	var basis: Basis = player["basis"]
	assert_almost_eq(-basis.z, Vector3.FORWARD, Vector3.ONE * 1e-6, "the basis faces forward (-Z)")
	assert_almost_eq(basis.y, Vector3.UP, Vector3.ONE * 1e-6)


# --- parsing -----------------------------------------------------------------------------------------------------


func test_positions_are_parsed_as_64_bit_universe_coordinates() -> void:
	var text: String = JSON.stringify(_minimal([_buoy("FAR", [ONE_AU_M + 0.123, -ONE_AU_M, 7.25])]), "", false, true)
	var result: Dictionary = ScenarioLoader.parse(text, "far.json")
	assert_true(result["ok"], result["error"])
	var pos: UniversePos = result["props"][0]["position"]
	assert_almost_eq(pos.x, ONE_AU_M + 0.123, 1e-4, "a float32 would be off by kilometres here")
	assert_eq(pos.y, -ONE_AU_M)
	assert_eq(pos.z, 7.25)


func test_system_id_is_applied_to_every_position() -> void:
	var data: Dictionary = _minimal([_buoy("A")])
	data["system_id"] = "epsilon"
	var result: Dictionary = ScenarioLoader.from_data(data)
	assert_true(result["ok"], result["error"])
	assert_eq(result["system_id"], &"epsilon")
	assert_eq((result["player"]["position"] as UniversePos).system_id, &"epsilon")
	assert_eq((result["props"][0]["position"] as UniversePos).system_id, &"epsilon")


func test_optional_fields_default() -> void:
	var data: Dictionary = {"scenario_id": "bare", "player": {"position": [1, 2, 3]}}
	var result: Dictionary = ScenarioLoader.from_data(data)
	assert_true(result["ok"], result["error"])
	assert_eq(result["system_id"], &"local")
	assert_eq(result["player"]["forward"], Vector3.FORWARD)
	assert_eq((result["props"] as Array).size(), 0)
	var with_buoy: Dictionary = ScenarioLoader.from_data(_minimal([_buoy("STILL")]))
	assert_eq(with_buoy["props"][0]["velocity"], Vector3.ZERO, "velocity defaults to zero")


func test_forward_is_normalised_and_the_basis_follows_it() -> void:
	var data: Dictionary = _minimal()
	data["player"]["forward"] = [10, 0, 0]
	var result: Dictionary = ScenarioLoader.from_data(data)
	assert_eq(result["player"]["forward"], Vector3.RIGHT)
	var basis: Basis = result["player"]["basis"]
	assert_almost_eq(-basis.z, Vector3.RIGHT, Vector3.ONE * 1e-6)
	var straight_up: Basis = ScenarioLoader.basis_facing(Vector3.UP)
	assert_almost_eq(-straight_up.z, Vector3.UP, Vector3.ONE * 1e-6, "facing straight up needs another up vector")
	assert_almost_eq(straight_up.determinant(), 1.0, 1e-6)


# --- errors ------------------------------------------------------------------------------------------------------


func test_missing_file_and_bad_json_are_errors() -> void:
	var missing: Dictionary = ScenarioLoader.load("res://data/scenarios/does_not_exist.json")
	assert_false(missing["ok"])
	assert_string_contains(missing["error"], "does_not_exist.json")
	var broken: Dictionary = ScenarioLoader.parse("{\"scenario_id\": ", "broken.json")
	assert_false(broken["ok"])
	assert_string_contains(broken["error"], "broken.json: invalid JSON")


func test_structural_errors() -> void:
	_assert_fails([1, 2, 3], "root must be an object")
	_assert_fails({"player": {"position": [0, 0, 0]}}, "scenario_id")
	_assert_fails({"scenario_id": "x"}, "player must be an object")
	_assert_fails({"scenario_id": "x", "player": {"position": [0, 0]}}, "player.position")
	_assert_fails({"scenario_id": "x", "player": {"position": [0, 0, "a"]}}, "player.position")
	_assert_fails({"scenario_id": "x", "player": {"position": [0, 0, 0], "forward": [0, 0, 0]}}, "player.forward")
	var bad_system: Dictionary = _minimal()
	bad_system["system_id"] = 3
	_assert_fails(bad_system, "system_id")
	var bad_props: Dictionary = _minimal()
	bad_props["props"] = {"type": "nav_buoy"}
	_assert_fails(bad_props, "props must be an array")


func test_prop_errors_name_the_entry() -> void:
	_assert_fails(_minimal([_buoy("A"), "nope"]), "props[1] must be an object")
	_assert_fails(_minimal([{"type": "space_whale", "name": "W", "position": [0, 0, 0]}]), "props[0]: type must be one of")
	_assert_fails(_minimal([{"type": "nav_buoy", "position": [0, 0, 0]}]), "props[0]: name")
	_assert_fails(_minimal([_buoy("  ")]), "props[0]: name")
	_assert_fails(_minimal([_buoy("A", [0, 0])]), "props[0]: position")
	var bad_velocity: Dictionary = _buoy("A")
	bad_velocity["velocity"] = [0, "fast", 0]
	_assert_fails(_minimal([bad_velocity]), "props[0]: velocity")
	_assert_fails(_minimal([_buoy("NAV ALPHA"), _buoy("nav alpha")]), "props[1]: duplicate name")


# --- the combat sandbox, pools, waves and loop (M2-T09) ------------------------------------------------------------


func _sandbox_with(extra: Dictionary) -> Dictionary:
	var data: Dictionary = _minimal()
	data["pools"] = {"raider_fighter": 4}
	data.merge(extra, true)
	return data


func _wave_data(spawn: Dictionary = {}) -> Dictionary:
	var base: Dictionary = {"type": "raider_fighter", "anchor": "player", "offset": [0, 0, -1000], "behaviour": {"type": "idle"}}
	base.merge(spawn, true)
	return {"name": "WAVE", "delay_s": 3, "spawns": [base]}


func test_the_combat_sandbox_file_validates() -> void:
	var result: Dictionary = ScenarioLoader.load(ScenarioLoader.SANDBOX_PATH)
	assert_true(result["ok"], result["error"])
	assert_eq(result["scenario_id"], &"combat_sandbox")
	assert_eq((result["props"] as Array).size(), 5, "the buoys stay as scenery")
	assert_eq(result["pools"], {&"raider_fighter": 9, &"starfury_ally": 4, &"starfury_renegade": 3},
			"nine raiders, four allied Starfuries (M3-T10) and three renegades (M10-T02)")
	assert_eq(result["loop"], {"from_wave": 3, "add_per_loop": 1, "skill_step": 0.1})
	var waves: Array[Dictionary] = result["waves"]
	assert_eq(waves.size(), 3)
	assert_eq([waves[0]["name"], waves[1]["name"], waves[2]["name"]], ["TARGET PRACTICE", "PATROL", "STRIKE"])
	assert_eq([waves[0]["delay_s"], waves[1]["delay_s"], waves[2]["delay_s"]], [5.0, 8.0, 8.0])
	assert_eq([(waves[0]["spawns"] as Array).size(), (waves[1]["spawns"] as Array).size(), (waves[2]["spawns"] as Array).size()], [4, 5, 6])
	var strike_times: Array[float] = []
	for spawn: Dictionary in waves[2]["spawns"]:
		strike_times.append(spawn["at_s"])
		assert_eq(spawn["behaviour"]["type"], "ai", "STRIKE flies the AI")
	assert_eq(strike_times, [0.0, 0.0, 0.0, 4.0, 4.0, 4.0], "two groups of three, the second 4 s later")
	for spawn: Dictionary in waves[0]["spawns"]:
		assert_eq(spawn["behaviour"]["type"], "idle")
		assert_gt((spawn["velocity"] as Vector3).length(), 4.9)
		assert_lt((spawn["velocity"] as Vector3).length(), 20.1, "drifting at 5-20 m/s")
		assert_true(absf((spawn["offset"] as Vector3).z) >= 1200.0 and absf((spawn["offset"] as Vector3).z) <= 2000.0, "1.2-2 km ahead")
	var leaders: int = 0
	for spawn: Dictionary in waves[1]["spawns"]:
		assert_eq(spawn["behaviour"]["type"], "ai", "PATROL flies the AI")
		if (spawn["behaviour"] as Dictionary).has("patrol"):
			leaders += 1
			assert_eq(spawn["behaviour"]["patrol"]["cruise_mps"], 80.0)
			assert_eq((spawn["behaviour"]["patrol"]["waypoints"] as Array).size(), 3)
	assert_eq(leaders, 2, "each group's first ship flies the patrol route, the others follow it")
	assert_eq((result["spawns"] as Array).size(), 3, "wing ALPHA's three wingmen at load")


func test_pools_take_the_allied_starfury_beside_the_raider() -> void:
	var result: Dictionary = ScenarioLoader.from_data(_sandbox_with({"pools": {"raider_fighter": 4, "starfury_ally": 3}}))
	assert_true(result["ok"], result["error"])
	assert_eq(result["pools"], {&"raider_fighter": 4, &"starfury_ally": 3})
	var allies_only: Dictionary = ScenarioLoader.from_data(_sandbox_with({"pools": {"starfury_ally": 2}}))
	assert_true(allies_only["ok"], allies_only["error"])
	var bad: Dictionary = ScenarioLoader.from_data(_sandbox_with({"pools": {"starfury_ally": -1}}))
	assert_string_contains(bad["error"], "pools.starfury_ally must be a whole number")


func test_a_scenario_without_waves_has_empty_pools_waves_and_no_loop() -> void:
	var result: Dictionary = ScenarioLoader.load(ScenarioLoader.FREE_FLIGHT_PATH)
	assert_true(result["ok"])
	assert_eq((result["pools"] as Dictionary).size(), 0)
	assert_eq((result["waves"] as Array).size(), 0)
	assert_eq(result["loop"]["from_wave"], 0)


func test_spawn_fields_are_typed() -> void:
	var data: Dictionary = _sandbox_with({"waves": [_wave_data({"velocity": [1, 2, 3], "at_s": 2.5, "anchor": "origin", "name": "BANDIT"})]})
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(result["ok"], result["error"])
	var spawn: Dictionary = (result["waves"] as Array)[0]["spawns"][0]
	assert_eq(spawn["type"], &"raider_fighter")
	assert_eq(spawn["anchor"], &"origin")
	assert_eq(spawn["offset"], Vector3(0.0, 0.0, -1000.0))
	assert_eq(spawn["velocity"], Vector3(1.0, 2.0, 3.0))
	assert_eq(spawn["at_s"], 2.5)
	assert_eq(spawn["name"], "BANDIT")


func test_wave_errors_name_the_json_path() -> void:
	var cases: Array[Array] = [
		[_sandbox_with({"pools": []}), "pools must be an object"],
		[_sandbox_with({"pools": {"battleship": 2}}), "pools.battleship: unknown ship type"],
		[_sandbox_with({"pools": {"raider_fighter": -1}}), "pools.raider_fighter must be a whole number"],
		[_sandbox_with({"pools": {"raider_fighter": 2.5}}), "pools.raider_fighter must be a whole number"],
		[_sandbox_with({"loop": {"from_wave": -2}}), "loop.from_wave"],
		[_sandbox_with({"loop": {"add_per_loop": "x"}}), "loop.add_per_loop"],
		[_sandbox_with({"waves": "no"}), "waves must be an array"],
		[_sandbox_with({"waves": [5]}), "waves[0] must be an object"],
		[_sandbox_with({"waves": [{"delay_s": 1, "spawns": [{}]}]}), "waves[0]: name must be a non-empty string"],
		[_sandbox_with({"waves": [{"name": "W", "delay_s": -1, "spawns": [{}]}]}), "waves[0]: delay_s"],
		[_sandbox_with({"waves": [{"name": "W", "spawns": []}]}), "waves[0]: spawns must be a non-empty array"],
		[_sandbox_with({"waves": [_wave_data({"type": "dreadnought"})]}), "waves[0].spawns[0]: type must be one of"],
		[_sandbox_with({"waves": [_wave_data({"anchor": "moon"})]}), "waves[0].spawns[0]: anchor must be one of"],
		[_sandbox_with({"waves": [_wave_data({"offset": [1, 2]})]}), "waves[0].spawns[0]: offset must be [x, y, z]"],
		[_sandbox_with({"waves": [_wave_data({"velocity": "fast"})]}), "waves[0].spawns[0]: velocity must be [x, y, z]"],
		[_sandbox_with({"waves": [_wave_data({"at_s": -1})]}), "waves[0].spawns[0]: at_s"],
		[_sandbox_with({"waves": [_wave_data({"behaviour": {"type": "dance"}})]}), "waves[0].spawns[0]: behaviour.type must be one of"],
		[_sandbox_with({"waves": [_wave_data({"behaviour": {"type": "patrol", "waypoints": [[0, 0, 0]]}})]}), "waves[0].spawns[0]: behaviour.waypoints"],
		[_sandbox_with({"waves": [_wave_data(), _wave_data()], "loop": {"from_wave": 5}}), "loop.from_wave 5 is beyond the 2 waves"],
	]
	for case: Array in cases:
		var result: Dictionary = ScenarioLoader.from_data(case[0], "case")
		assert_false(result["ok"], "should be rejected: %s" % case[1])
		assert_string_contains(String(result["error"]), String(case[1]))
		assert_eq((result["waves"] as Array).size(), 0, "a failed load returns no waves")


func test_a_wave_cannot_spawn_more_than_its_pool_holds() -> void:
	var spawns: Array = []
	for i: int in 5:
		spawns.append(_wave_data()["spawns"][0])
	var data: Dictionary = _sandbox_with({"waves": [{"name": "TOO MANY", "delay_s": 1, "spawns": spawns}]})
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_false(result["ok"])
	assert_string_contains(result["error"], "waves[0]: 5 spawns of raider_fighter but pools.raider_fighter holds 4")


# --- routes and ships at load (M3-T09) -----------------------------------------------------------------------------


const INSTRUCTOR_ROUTE_PATH: String = "res://data/scenarios/instructor_route.json"


func _route_data(extra: Dictionary = {}) -> Dictionary:
	var base: Dictionary = {"name": "LESSON", "waypoints": [{"position": [0, 0, -500]}, {"position": [100, 0, -1500], "demo": "roll"}]}
	base.merge(extra, true)
	return base


func _lesson_with(extra: Dictionary) -> Dictionary:
	var data: Dictionary = _minimal()
	data["pools"] = {"starfury_ally": 1}
	data["routes"] = [_route_data()]
	data.merge(extra, true)
	return data


func _ship_data(extra: Dictionary = {}) -> Dictionary:
	var base: Dictionary = {"type": "starfury_ally", "name": "INSTRUCTOR", "offset": [0, 0, -200], "invulnerable": true,
			"route": "LESSON", "behaviour": {"type": "ai", "profile": "instructor"}}
	base.merge(extra, true)
	return base


func test_the_instructor_route_file_validates() -> void:
	var result: Dictionary = ScenarioLoader.load(INSTRUCTOR_ROUTE_PATH)
	assert_true(result["ok"], result["error"])
	assert_eq(result["scenario_id"], &"instructor_route")
	var props: Array[Dictionary] = result["props"]
	assert_eq(props.size(), EXPECTED_BUOYS.size(), "the five buoys")
	for i: int in EXPECTED_BUOYS.size():
		assert_eq(props[i]["name"], EXPECTED_BUOYS[i][0])
	assert_eq((result["waves"] as Array).size(), 0, "no waves")
	assert_eq(result["pools"], {&"starfury_ally": 1}, "one allied Starfury: the instructor")
	var routes: Array[Route] = result["routes"]
	assert_eq(routes.size(), 1)
	var route: Route = routes[0]
	assert_eq(route.cruise_mps, 60.0)
	assert_eq(route.pace, Route.PACE_PLAYER)
	assert_false(route.loop)
	var demos: Array[StringName] = []
	for w: Route.Waypoint in route.waypoints:
		if w.demo != &"":
			demos.append(w.demo)
	assert_eq(route.count(), 6)
	assert_eq(route.waypoint(0).demo, &"", "a first leg to settle in")
	assert_eq(demos.size(), Manoeuvres.NAMES.size(), "one demo each ...")
	for demo: StringName in Manoeuvres.NAMES:
		assert_true(demos.has(demo), "... including %s" % demo)
	var player_pos: UniversePos = result["player"]["position"]
	for i: int in route.count():
		var w: Route.Waypoint = route.waypoint(i)
		for prop: Dictionary in props:
			assert_gt(w.position.distance_to(prop["position"]), 140.0, "NAV %d keeps clear of %s" % [i + 1, prop["name"]])
		assert_lt(player_pos.distance_to(w.position), 5000.0, "NAV %d within sensor range of the start" % [i + 1])
	var spawns: Array[Dictionary] = result["spawns"]
	assert_eq(spawns.size(), 1)
	var instructor: Dictionary = spawns[0]
	assert_eq(instructor["type"], &"starfury_ally")
	assert_eq(instructor["name"], "INSTRUCTOR")
	assert_true(instructor["invulnerable"])
	assert_eq(instructor["route"], route.name)
	assert_eq(instructor["anchor"], &"player")
	assert_eq(instructor["offset"], Vector3(0.0, 0.0, -200.0), "200 m ahead of the player")
	assert_eq(instructor["behaviour"], {"type": "ai", "profile": "instructor"})


func test_routes_parse_into_universe_waypoints_with_defaults() -> void:
	var data: Dictionary = _lesson_with({"system_id": "epsilon"})
	(data["routes"][0]["waypoints"] as Array).append({"position": [0, 0, -2500], "hold_s": 2})
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(result["ok"], result["error"])
	var route: Route = (result["routes"] as Array)[0]
	assert_eq(route.name, "LESSON")
	assert_eq(route.cruise_mps, Route.DEFAULT_CRUISE_MPS)
	assert_eq(route.pace, Route.PACE_PLAYER)
	assert_false(route.loop)
	assert_eq(route.pace_id, 0, "the spawner sets the pace ship")
	assert_eq(route.count(), 3)
	var w: Route.Waypoint = route.waypoint(1)
	assert_eq([w.position.x, w.position.y, w.position.z], [100.0, 0.0, -1500.0])
	assert_eq(w.position.system_id, &"epsilon")
	assert_eq(w.demo, &"roll")
	assert_eq(route.waypoint(0).demo, &"")
	assert_eq(route.waypoint(2).hold_s, 2.0)
	var custom: Dictionary = _lesson_with({"routes": [_route_data({"cruise_mps": 80, "pace": "none", "loop": true})]})
	var custom_route: Route = (ScenarioLoader.from_data(custom)["routes"] as Array)[0]
	assert_eq(custom_route.cruise_mps, 80.0)
	assert_eq(custom_route.pace, Route.PACE_NONE)
	assert_true(custom_route.loop)


func test_ships_at_load_take_the_spawn_fields_plus_invulnerable_and_route() -> void:
	var result: Dictionary = ScenarioLoader.from_data(_lesson_with({"spawns": [_ship_data(), _ship_data({"name": "SPARE",
			"invulnerable": false, "route": null, "behaviour": {"type": "idle"}})], "pools": {"starfury_ally": 2}}), "case")
	assert_true(result["ok"], result["error"])
	var spawns: Array[Dictionary] = result["spawns"]
	assert_eq(spawns[0]["route"], "LESSON")
	assert_true(spawns[0]["invulnerable"])
	assert_eq(spawns[1]["route"], "", "no route")
	assert_false(spawns[1]["invulnerable"])
	var plain: Dictionary = ScenarioLoader.load(ScenarioLoader.FREE_FLIGHT_PATH)
	assert_eq((plain["spawns"] as Array).size(), 0, "a scenario without ships at load")
	assert_eq((plain["routes"] as Array).size(), 0)


func test_route_and_ship_errors_name_the_json_path() -> void:
	var cases: Array[Array] = [
		[_lesson_with({"routes": {}}), "case: routes must be an array"],
		[_lesson_with({"routes": [3]}), "case: routes[0] must be an object"],
		[_lesson_with({"routes": [_route_data({"name": ""})]}), "routes[0].name must be a non-empty string"],
		[_lesson_with({"routes": [_route_data(), _route_data()]}), "routes[1].name: duplicate route 'LESSON'"],
		[_lesson_with({"routes": [_route_data({"cruise_mps": 0})]}), "routes[0].cruise_mps must be a number above 0"],
		[_lesson_with({"routes": [_route_data({"pace": "wingman"})]}), "routes[0].pace must be one of"],
		[_lesson_with({"routes": [_route_data({"loop": "yes"})]}), "routes[0].loop must be true or false"],
		[_lesson_with({"routes": [_route_data({"waypoints": []})]}), "routes[0].waypoints must be a non-empty array"],
		[_lesson_with({"routes": [_route_data({"waypoints": [{"position": [0, 0, 0]}, 7]})]}), "routes[0].waypoints[1] must be an object"],
		[_lesson_with({"routes": [_route_data({"waypoints": [{"position": [0, 0]}]})]}), "routes[0].waypoints[0].position must be [x, y, z]"],
		[_lesson_with({"routes": [_route_data({"waypoints": [{"position": [0, 0, 0], "demo": "barrel_roll"}]})]}),
				"routes[0].waypoints[0].demo must be one of roll, flip_and_burn, strafe_box, pod_turn, all_stop"],
		[_lesson_with({"routes": [_route_data({"waypoints": [{"position": [0, 0, 0], "hold_s": -1}]})]}),
				"routes[0].waypoints[0].hold_s must be a number, 0 or more"],
		[_lesson_with({"spawns": {}}), "case: spawns must be an array"],
		[_lesson_with({"spawns": [_ship_data({"type": "battleship"})]}), "spawns[0]: type must be one of"],
		[_lesson_with({"spawns": [_ship_data({"behaviour": {"type": "ai"}})]}), "spawns[0]: behaviour.profile"],
		[_lesson_with({"spawns": [_ship_data({"invulnerable": 1})]}), "spawns[0].invulnerable must be true or false"],
		[_lesson_with({"spawns": [_ship_data({"route": "NOWHERE"})]}), "spawns[0].route 'NOWHERE' is not a route of this scenario (LESSON)"],
		[_lesson_with({"spawns": [_ship_data({"behaviour": {"type": "idle"}})]}), "spawns[0].route needs an \"ai\" behaviour"],
		[_lesson_with({"spawns": [_ship_data(), _ship_data({"name": "TWO"})]}), "spawns: 2 ships of starfury_ally but pools.starfury_ally holds 1"],
	]
	for case: Array in cases:
		var result: Dictionary = ScenarioLoader.from_data(case[0], "case")
		assert_false(result["ok"], "should be rejected: %s" % case[1])
		assert_string_contains(String(result["error"]), String(case[1]))
		assert_eq((result["spawns"] as Array).size(), 0, "a failed load spawns nothing")
		assert_eq((result["routes"] as Array).size(), 0)


func test_ships_at_load_and_a_wave_share_the_pool() -> void:
	var data: Dictionary = _sandbox_with({"spawns": [{"type": "raider_fighter", "offset": [0, 0, -900]}],
			"waves": [{"name": "FULL", "delay_s": 1, "spawns": [_wave_data()["spawns"][0], _wave_data()["spawns"][0],
				_wave_data()["spawns"][0], _wave_data()["spawns"][0]]}]})
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_false(result["ok"])
	assert_string_contains(result["error"], "waves[0]: 4 spawns of raider_fighter and 1 ship at load but pools.raider_fighter holds 4")


# --- wings (M3-T10) ------------------------------------------------------------------------------------------------


func _ai_member(ship_name: String, type: String = "raider_fighter") -> Dictionary:
	return {"type": type, "name": ship_name, "offset": [0, 0, -1000],
			"behaviour": {"type": "ai", "profile": "raider" if type == "raider_fighter" else "ally_starfury"}}


func _wing_data(wings: Array, pools: Dictionary = {"raider_fighter": 6, "starfury_ally": 4}) -> Dictionary:
	var data: Dictionary = _minimal()
	data["pools"] = pools
	data["wings"] = wings
	return data


func test_the_dogfight_file_validates_with_its_three_wings() -> void:
	var result: Dictionary = ScenarioLoader.load("res://data/scenarios/dogfight.json")
	assert_true(result["ok"], str(result["error"]))
	var wings: Array[Dictionary] = result["wings"]
	assert_eq(wings.size(), 3)
	assert_eq(wings[0]["name"], "ALPHA")
	assert_eq(wings[0]["leader"], "ALPHA 2")
	assert_eq(wings[0]["order"], AiContext.Order.ENGAGE_AT_WILL)
	assert_eq(wings[1]["formation"], Formation.Shape.WEDGE)
	assert_eq((result["spawns"] as Array).size(), 10, "every member is placed at load")
	for spawn: Dictionary in result["spawns"]:
		assert_false(String(spawn["wing"]).is_empty(), "%s flies in a wing" % spawn["name"])


func test_the_sandbox_declares_the_players_wing_and_wave_groups() -> void:
	var result: Dictionary = ScenarioLoader.load(ScenarioLoader.SANDBOX_PATH)
	assert_true(result["ok"], str(result["error"]))
	var wings: Array[Dictionary] = result["wings"]
	assert_eq(wings[0]["leader"], "player")
	assert_eq(wings[0]["order"], AiContext.Order.COVER_ME)
	var patrol: Array = (result["waves"] as Array)[1]["spawns"]
	var groups: Dictionary = {}
	for spawn: Dictionary in patrol:
		groups[spawn["wing"]] = int(groups.get(spawn["wing"], 0)) + 1
	assert_eq(groups, {"RED": 3, "BLUE": 2})


func test_wing_errors_name_the_json_path() -> void:
	_assert_fails(_wing_data([{"members": []}]), "case: wings[0].name must be a non-empty string")
	_assert_fails(_wing_data([{"name": "RED"}, {"name": "red"}]), "case: wings[1].name 'red' is declared twice")
	_assert_fails(_wing_data([{"name": "RED", "faction": "klingons"}]), "case: wings[0].faction must be a known faction")
	_assert_fails(_wing_data([{"name": "RED", "formation": "diamond"}]), "case: wings[0].formation must be one of finger_four")
	_assert_fails(_wing_data([{"name": "RED", "order": "charge"}]), "case: wings[0].order must be one of engage")
	_assert_fails(_wing_data([{"name": "RED", "leader": "RAIDER 9", "members": [_ai_member("RAIDER 1")]}]),
			"case: wings[0].leader 'RAIDER 9' is not a spawn of this scenario")
	_assert_fails(_wing_data([{"name": "RED", "members": [{"type": "raider_fighter", "behaviour": {"type": "idle"}}]}]),
			"case: wings[0].members[0].wing needs an \"ai\" behaviour")
	_assert_fails(_wing_data([{"name": "RED", "faction": "raiders", "members": [_ai_member("ALPHA 2", "starfury_ally")]}]),
			"case: wings[0].members[0]: a starfury_ally flies for earth_alliance, not the wing's faction raiders")
	_assert_fails(_wing_data([{"name": "RED", "members": [_ai_member("RAIDER 1")]}], {"raider_fighter": 0}),
			"case: spawns and wings: 1 ships of raider_fighter at load but pools.raider_fighter holds 0")
	var wave: Dictionary = _minimal()
	wave["pools"] = {"raider_fighter": 2}
	wave["waves"] = [{"name": "W", "spawns": [{"type": "raider_fighter", "wing": "RED", "behaviour": {"type": "attack"}}]}]
	_assert_fails(wave, "case: waves[0].spawns[0].wing needs an \"ai\" behaviour")


func test_a_wave_spawn_names_its_wing() -> void:
	var data: Dictionary = _minimal()
	data["pools"] = {"raider_fighter": 2}
	data["waves"] = [{"name": "W", "spawns": [{"type": "raider_fighter", "wing": " RED ",
			"behaviour": {"type": "ai", "profile": "raider"}}]}]
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(result["ok"], str(result["error"]))
	assert_eq((result["waves"] as Array)[0]["spawns"][0]["wing"], "RED", "trimmed")
	assert_eq(result["wings"], [] as Array[Dictionary], "an undeclared group needs no declaration")


# The wing-hull rule (M10 Q120): only Starfuries and Thunderbolts fly in a Starfury wing.
func test_a_wing_that_mixes_wing_hulls_with_others_is_refused() -> void:
	var pools: Dictionary = {"raider_fighter": 6, "starfury_ally": 4, "ea_shuttle": 2, "ea_thunderbolt": 2}
	var shuttle: Dictionary = _ai_member("SHUTTLE 1", "ea_shuttle")
	(shuttle["behaviour"] as Dictionary)["profile"] = "civilian"
	_assert_fails(_wing_data([{"name": "ALPHA", "leader": "player", "members": [_ai_member("ALPHA 2", "starfury_ally"), shuttle]}],
			pools), "case: wing ALPHA mixes ea_shuttle with the player, starfury_ally: only Starfuries and Thunderbolts")
	_assert_fails(_wing_data([{"name": "ALPHA", "leader": "player", "members": [shuttle]}], pools), "wing ALPHA mixes ea_shuttle")
	_assert_fails(_wing_data([{"name": "RED", "members": [_ai_member("RAIDER 1"), _ai_member("ALPHA 2", "starfury_ally")]}], pools),
			"case: wing RED mixes raider_fighter with starfury_ally")
	var wave: Dictionary = _wing_data([{"name": "BLUE", "members": [_ai_member("ALPHA 2", "starfury_ally")]}], pools)
	wave["waves"] = [{"name": "W", "spawns": [{"type": "raider_fighter", "wing": "blue", "behaviour": {"type": "ai", "profile": "raider"}}]}]
	_assert_fails(wave, "case: wing BLUE mixes raider_fighter with starfury_ally")
	var led: Dictionary = _wing_data([{"name": "ALPHA", "leader": "player"}], pools)
	(led["player"] as Dictionary)["type"] = "ea_shuttle"
	_assert_fails(led, "case: wing ALPHA is led by the player in a ea_shuttle: only a Starfury or a Thunderbolt leads a wing")


func test_wings_of_wing_hulls_and_groups_of_other_hulls_pass() -> void:
	var pools: Dictionary = {"raider_fighter": 6, "starfury_ally": 4, "ea_thunderbolt": 2}
	var data: Dictionary = _wing_data([
		{"name": "ALPHA", "leader": "player", "members": [_ai_member("ALPHA 2", "starfury_ally"), _ai_member("ALPHA 3", "ea_thunderbolt")]},
		{"name": "RED", "members": [_ai_member("RAIDER 1"), _ai_member("RAIDER 2")]}], pools)
	(data["player"] as Dictionary)["type"] = "ea_thunderbolt"
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(result["ok"], str(result["error"]))


func test_every_committed_scenario_keeps_the_wing_hull_rule() -> void:
	for file_name: String in DirAccess.get_files_at("res://data/scenarios"):
		if file_name.ends_with(".json"):
			var file: Dictionary = ScenarioLoader.load("res://data/scenarios/" + file_name)
			assert_true(file["ok"], "%s: %s" % [file_name, file.get("error", "")])


# --- the mission block (M5-T05, D51) -------------------------------------------------------------------------------------


func test_a_scenario_without_a_mission_block_has_an_empty_one() -> void:
	var result: Dictionary = ScenarioLoader.from_data(_minimal(), "case")
	assert_true(result["ok"], str(result["error"]))
	assert_eq(result["mission"], {})
	assert_eq(result["cinematics"], {})
	assert_eq(ScenarioLoader.load(ScenarioLoader.FREE_FLIGHT_PATH)["mission"], {}, "free flight runs as before")


func test_the_mission_block_and_cinematics_are_passed_through() -> void:
	var data: Dictionary = _minimal()
	data["mission"] = {"title": " Buoy defense ", "briefing": "Hold the relay.\n", "script": "res://data/missions/x.gd",
			"dialog": "res://data/dialog/x.json",
			"objectives": [{"id": "protect", "text": "Protect NAV ALPHA", "fail": {"kind": "destroyed", "name": "NAV ALPHA"}}]}
	data["cinematics"] = {"intro": {"keys": []}}
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(result["ok"], str(result["error"]))
	var mission: Dictionary = result["mission"]
	assert_eq(mission["title"], "Buoy defense", "trimmed")
	assert_eq(mission["briefing"], "Hold the relay.\n", "kept as written")
	assert_eq(mission["script"], "res://data/missions/x.gd")
	assert_eq(mission["dialog"], "res://data/dialog/x.json")
	assert_eq((mission["objectives"] as Array).size(), 1)
	assert_eq_deep(result["cinematics"], {"intro": {"keys": []}})


func test_a_mission_block_may_leave_out_everything_but_what_it_has() -> void:
	var data: Dictionary = _minimal()
	data["mission"] = {"briefing": "No title here."}
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(result["ok"], str(result["error"]))
	assert_eq(result["mission"]["title"], "")
	assert_eq(result["mission"]["script"], "", "the runner, not the loader, needs a script")


func test_mission_errors_name_the_json_path() -> void:
	var data: Dictionary = _minimal()
	data["mission"] = "buoy"
	_assert_fails(data, "case: mission must be an object")
	data["mission"] = {"title": 5}
	_assert_fails(data, "case: mission.title must be a string")
	data["mission"] = {"objectives": [{"id": "a", "success": {"kind": "timer", "seconds": -1}}]}
	_assert_fails(data, "case: mission.objectives[0].success: timer: seconds must be a number, 0 or more")
	data["mission"] = {"objectives": [{"id": "a"}, {"id": "a"}]}
	_assert_fails(data, "case: mission.objectives[1].id 'a' is declared twice")
	data.erase("mission")
	data["cinematics"] = []
	_assert_fails(data, "case: cinematics must be an object")


func test_the_test_mission_fixture_loads() -> void:
	var result: Dictionary = ScenarioLoader.load("res://tests/fixtures/missions/test_mission.json")
	assert_true(result["ok"], str(result["error"]))
	assert_eq(result["mission"]["title"], "Test Mission")
	assert_eq((result["mission"]["objectives"] as Array).size(), 4)


# --- the start velocity and closing lines (M5-T10) ---------------------------------------------------------------------


func test_the_player_may_start_moving() -> void:
	var data: Dictionary = _minimal()
	assert_eq(ScenarioLoader.from_data(data, "case")["player"]["velocity"], Vector3.ZERO, "at rest by default")
	data["player"]["velocity"] = [0, 0, -40]
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(result["ok"], str(result["error"]))
	assert_eq(result["player"]["velocity"], Vector3(0.0, 0.0, -40.0))
	data["player"]["velocity"] = [0, "fast", 0]
	_assert_fails(data, "case: player.velocity must be [x, y, z]")


func test_closing_lines_pass_through_and_are_checked() -> void:
	var data: Dictionary = _minimal()
	data["mission"] = {"title": "T", "closing_lines": {"player destroyed": "down", "failure": "lost"}}
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(result["ok"], str(result["error"]))
	assert_eq_deep(result["mission"]["closing_lines"], {"player destroyed": &"down", "failure": &"lost"})
	data["mission"] = {"title": "T"}
	assert_eq(ScenarioLoader.from_data(data, "case")["mission"]["closing_lines"], {}, "none by default")
	data["mission"] = {"closing_lines": ["lost"]}
	_assert_fails(data, "case: mission.closing_lines must be an object")
	data["mission"] = {"closing_lines": {"failure": 5}}
	_assert_fails(data, "case: mission.closing_lines.failure must be a line id")


func test_the_civilian_escort_file_validates() -> void:
	var result: Dictionary = ScenarioLoader.load("res://data/scenarios/civilian_escort.json")
	assert_true(result["ok"], str(result["error"]))
	var props: Array = result["props"]
	assert_eq(props.size(), 2)
	assert_eq(props[0]["name"], "NAV ALPHA")
	assert_almost_eq((props[0]["position"] as UniversePos).distance_to(props[1]["position"]), 60000.0, 1.0, "60 km apart (M8-T26; 45 and 30 before)")
	assert_eq_deep(result["pools"], {&"raider_fighter": 24, &"starfury_ally": 2, &"random_civilian": 1})
	assert_eq((result["belts"] as Array).size(), 4, "the belt across the middle of the route and three pockets of rock (M8-T26)")
	var routes: Array = result["routes"]
	assert_eq(routes.size(), 2, "the route to its holding point, and the last leg to NAV BETA")
	var script: GDScript = load("res://data/missions/civilian_escort.gd")
	var hold: Vector3 = script.get("HOLD_AT")
	var first: Route = routes[0]
	var origin := UniversePos.new(0.0, 0.0, 0.0, first.waypoint(0).position.system_id)
	assert_almost_eq(origin.offset_to(first.waypoint(first.count() - 1).position).distance_to(hold), 0.0, 1.0, "its route ends where the script says it waits")
	assert_lt(hold.z, (script.get("POINT_75") as Vector3).z - 2.0 * MissionStage.HOLD_END_M, "past the 75 % mark by more than it may stop short")
	assert_eq((routes[1] as Route).name, script.get("LAST_LEG"))
	assert_eq((result["civilian_names"] as Dictionary).size(), ShipCatalog.civilian_types().size(), "names for all nine hulls")
	var mission: Dictionary = result["mission"]
	assert_eq(mission["script"], "res://data/missions/civilian_escort.gd")
	var ids: Array = []
	for objective: Dictionary in mission["objectives"]:
		ids.append(objective["id"])
	assert_eq(ids, ["escort", "home", "carrier"], "and, optional, a raider carrier destroyed (M8-T08)")


func test_the_escorts_fields_of_rock_leave_the_route_clear() -> void:
	# M8-T26: the belt across the middle and three pockets on the way, each with a lane along the route (`lane_m`), so the
	# straight line is clear whatever the seed. A Saturn 8 is about 100 m round.
	var result: Dictionary = ScenarioLoader.load("res://data/scenarios/civilian_escort.json")
	var rocks: int = 0
	var spans: Array[Vector2] = []
	for belt: Dictionary in result["belts"]:
		var layout: BeltLayout = BeltLayout.place(belt, 16)
		assert_eq(layout.shortfall, 0, "every rock asked for fits")
		rocks += layout.rocks.size()
		var centre: UniversePos = belt["centre"]
		var at: Vector3 = UniversePos.new(0.0, 0.0, 0.0, centre.system_id).offset_to(centre)
		assert_almost_eq(Vector2(at.x, at.y).length(), 0.0, 1e-3, "centred on the route, which runs along -Z")
		assert_gte(float(belt["lane_m"]), 250.0, "with a lane")
		spans.append(Vector2(at.z - 0.5 * (belt["size"] as Vector3).z, at.z + 0.5 * (belt["size"] as Vector3).z))
		for rock: Dictionary in layout.rocks:
			var o: Vector3 = rock["offset"]
			assert_gte(Vector2(o.x, o.y).length() - float(rock["radius"]), float(belt["lane_m"]) - 1e-3,
					"no rock within the lane round the straight route")
	assert_between(rocks, 900, 1200, "about a thousand rocks in all: the middle belt's 600 and the pockets'")
	for i: int in range(1, spans.size()):
		assert_lt(spans[i].y, spans[i - 1].x, "the fields lie apart along the route, open space between them")
	var marks: GDScript = load("res://data/missions/civilian_escort.gd")
	assert_between(spans[0].y, (marks.get("POINT_25") as Vector3).z - 5000.0, (marks.get("POINT_25") as Vector3).z,
			"the first begins just after the 25 % mark, where the first wave comes")
	assert_between((marks.get("HOLD_AT") as Vector3).z, spans[2].x, spans[2].y, "the third is where the civilian waits for the last wave")
	assert_lt(spans[3].y, (marks.get("HOLD_AT") as Vector3).z, "the fourth lies on the last leg, where the last wave is fought")
	assert_gt(spans[-1].x, (marks.get("BETA_AT") as Vector3).z + 3000.0, "and ends short of NAV BETA")


# --- the random civilian (M5-T30, D62) ------------------------------------------------------------------------------------


func _escort(seed_value: int) -> Dictionary:
	var result: Dictionary = ScenarioLoader.load("res://data/scenarios/civilian_escort.json")
	ScenarioLoader.resolve_random_civilian(result, seed_value)
	return result


func test_the_seed_draws_every_civilian_hull_and_only_that_hull_is_pooled() -> void:
	var seen: Dictionary = {}
	for seed_value: int in 200:
		var result: Dictionary = _escort(seed_value)
		var pools: Dictionary = result["pools"]
		assert_false(pools.has(ScenarioLoader.RANDOM_CIVILIAN), "resolved before the pools are built")
		var spawn: Dictionary = result["spawns"][0]
		assert_true(ShipCatalog.is_civilian(spawn["type"]))
		assert_eq(int(pools.get(spawn["type"], 0)), 1, "only the drawn hull is pooled")
		var hulls: int = 0
		for type: StringName in pools:
			hulls += 1 if ShipCatalog.is_civilian(type) else 0
		assert_eq(hulls, 1)
		seen[spawn["type"]] = true
		if spawn["type"] == &"brakiri_bokmai":
			assert_between(int(spawn["cargo_pods"]), 1, 3, "a Bokmai flies 1 to 3 pods")
	assert_eq(seen.size(), ShipCatalog.civilian_types().size(), "all nine hulls come up")


func test_a_retry_with_the_same_seed_flies_the_same_ship() -> void:
	var a: Dictionary = _escort(77)
	var b: Dictionary = _escort(77)
	assert_eq(a["spawns"][0]["type"], b["spawns"][0]["type"])
	assert_eq(a["spawns"][0]["name"], b["spawns"][0]["name"])


func test_the_drawn_name_fills_the_placeholder_everywhere() -> void:
	var result: Dictionary = _escort(5)
	var ship_name: String = result["spawns"][0]["name"]
	assert_false(ship_name.contains("{"), ship_name)
	assert_has(result["civilian_names"][result["spawns"][0]["type"]], ship_name, "from its hull's list")
	assert_eq(result["placeholders"], {ScenarioLoader.CIVILIAN_PLACEHOLDER: ship_name})
	var text: String = JSON.stringify(result["mission"]) + JSON.stringify(result["cinematics"])
	assert_false(text.contains(ScenarioLoader.CIVILIAN_PLACEHOLDER), "no placeholder left")
	assert_true(text.contains(ship_name))


func test_civilian_names_are_checked() -> void:
	var data: Dictionary = _minimal()
	data["civilian_names"] = {"raider_fighter": ["X"]}
	_assert_fails(data, "case: civilian_names.raider_fighter is not a civilian hull")
	data["civilian_names"] = {"skylark_transport": []}
	_assert_fails(data, "case: civilian_names.skylark_transport must be a non-empty list of names")


func test_a_launch_bay_start_is_read_either_way() -> void:
	# M7-T08: `player.launch_bay` names the bay; `player.launch` {wing, door} is written as the same name.
	var data: Dictionary = _minimal()
	assert_eq(ScenarioLoader.from_data(data)["player"]["launch_bay"], "", "in flight by default")
	data["player"] = {"launch_bay": "cobra_bay_alpha_3"}
	var named: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(bool(named["ok"]), str(named.get("error", "")))
	assert_eq(named["player"]["launch_bay"], "cobra_bay_alpha_3", "no position needed")
	data["player"] = {"launch": {"wing": "Zeta", "door": 6}, "position": [10, 0, 0]}
	assert_eq(ScenarioLoader.from_data(data)["player"]["launch_bay"], "cobra_bay_zeta_6")
	data["player"] = {"launch_bay": "bay_3"}
	_assert_fails(data, "player.launch_bay must name a bay")
	data["player"] = {"launch_bay": "cobra_bay_alpha_3", "launch": {"wing": "alpha", "door": 3}}
	_assert_fails(data, "player takes launch_bay or launch, not both")
	data["player"] = {"launch": {"wing": "alpha"}}
	_assert_fails(data, "player.launch must be")
	for door: Variant in [0, 7, 2.5, -1, "3"]:
		data["player"] = {"launch": {"wing": "alpha", "door": door}}
		_assert_fails(data, "player.launch must be")
	for door: Variant in [1, 6, 3.0]:
		data["player"] = {"launch": {"wing": "alpha", "door": door}}
		assert_true(bool(ScenarioLoader.from_data(data, "case")["ok"]), "door %s is accepted" % str(door))
	var file: Dictionary = ScenarioLoader.load("res://data/scenarios/station_launch.json")
	assert_true(bool(file["ok"]), str(file.get("error", "")))
	assert_eq(file["player"]["launch_bay"], "cobra_bay_alpha_3", "the station launch scenario starts in Alpha 3")
	assert_eq(file["station"], {"reserve_traffic": true}, "no cargo ferry unless it is asked for; the raids' ships are built at load")


# M7-T12: the station showcase starts in a bay with the cargo ferry's bots; the traffic key is checked.
func test_station_traffic_at_the_start() -> void:
	var file: Dictionary = ScenarioLoader.load("res://data/scenarios/station_showcase.json")
	assert_true(bool(file["ok"]), str(file.get("error", "")))
	assert_eq(file["player"]["launch_bay"], "cobra_bay_alpha_3", "the showcase starts in a bay, so the launch plays")
	assert_eq(file["station"], {"cargo_ferry": 5, "reserve_traffic": true})
	var data: Dictionary = {"scenario_id": "t", "player": {"position": [0, 0, 0]}, "station": {"cargo_ferry": 20}}
	_assert_fails(data, "station.cargo_ferry must be a whole number from 0 to 12")
	data["station"] = {"patrols": 2}
	_assert_fails(data, "station.patrols is not a known key")
	data["station"] = []
	_assert_fails(data, "station must be an object")
	data["station"] = {"cargo_ferry": 0}
	assert_eq(ScenarioLoader.from_data(data)["station"], {"cargo_ferry": 0})
	data["station"] = {"reserve_traffic": 1}
	_assert_fails(data, "station.reserve_traffic must be true or false")
	data["station"] = {"reserve_traffic": true}
	assert_eq(ScenarioLoader.from_data(data)["station"], {"reserve_traffic": true})


# M8-T08: a scenario may switch the far capitals' HUD markers on; no shipped scenario does.
func test_hud_options() -> void:
	var data: Dictionary = {"scenario_id": "t", "player": {"position": [0, 0, 0]}}
	assert_eq(ScenarioLoader.from_data(data)["hud"], {}, "none given: the data file decides")
	data["hud"] = {"capital_markers": true}
	assert_eq(ScenarioLoader.from_data(data)["hud"], {"capital_markers": true})
	data["hud"] = {"capital_markers": 1}
	_assert_fails(data, "hud.capital_markers must be true or false")
	data["hud"] = {"brackets": true}
	_assert_fails(data, "hud.brackets is not a known key")
	data["hud"] = []
	_assert_fails(data, "hud must be an object")
	for file_name: String in DirAccess.get_files_at("res://data/scenarios"):
		if file_name.ends_with(".json"):
			var file: Dictionary = ScenarioLoader.load("res://data/scenarios/" + file_name)
			assert_false(bool((file["hud"] as Dictionary).get("capital_markers", false)), "%s keeps the markers off" % file_name)


func test_capitals_are_read_for_the_line_up() -> void:
	var data: Dictionary = {"scenario_id": "t", "player": {"position": [0, 0, 0]}}
	assert_eq(ScenarioLoader.from_data(data)["capitals"], [], "none given")
	data["capitals"] = [{"type": "ea_omega", "offset": [4000, -1200, -3000]},
			{"type": "raider_strike_carrier", "name": "CARRIER", "forward": [1, 0, 0], "standin": true}]
	var made: Array = ScenarioLoader.from_data(data)["capitals"]
	assert_eq(made.size(), 2)
	assert_eq(made[0]["offset"], Vector3(4000, -1200, -3000))
	assert_eq(made[0]["forward"], Vector3(0, 0, -1), "the bow faces -Z unless told")
	assert_false(bool(made[0]["standin"]))
	assert_true(bool(made[1]["standin"]))
	data["capitals"] = [{"type": "starfury_ally"}]
	_assert_fails(data, "type must be a capital in the catalogue")
	data["capitals"] = [{"type": "ea_omega", "forward": [0, 0, 0]}]
	_assert_fails(data, "forward not zero")
	data["capitals"] = {}
	_assert_fails(data, "capitals must be an array")


func test_a_scenario_capital_is_held_unless_its_helm_is_free() -> void:
	var data: Dictionary = {"scenario_id": "t", "player": {"position": [0, 0, 0]}, "capitals": [{"type": "ea_omega"},
			{"type": "ea_omega", "helm": "free"}]}
	var made: Array = ScenarioLoader.from_data(data)["capitals"]
	assert_eq(made[0]["helm"], ScenarioLoader.HELM_HOLD, "held where it stands by default (the line-up)")
	assert_eq(made[1]["helm"], ScenarioLoader.HELM_FREE, "its brain fights it")
	data["capitals"] = [{"type": "ea_omega", "helm": "loose"}]
	_assert_fails(data, "helm must be one of hold, free")
