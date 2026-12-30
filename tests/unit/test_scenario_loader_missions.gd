extends GutTest
## ScenarioLoader, the mission-facing fields: wings, the mission block and its cinematics, a start velocity, closing lines,
## the random civilian, a launch-bay start, station traffic, HUD options and capitals.


func _minimal(props: Array = []) -> Dictionary:
	return {"scenario_id": "test", "system_id": "local",
			"player": {"position": [0, 0, 0], "forward": [0, 0, -1]}, "props": props}


func _assert_fails(data: Variant, fragment: String) -> void:
	var result: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_false(result["ok"], "rejected: %s" % fragment)
	assert_string_contains(result["error"], fragment)
	assert_true((result["error"] as String).begins_with("case"), "the error names its source")
	assert_eq((result["props"] as Array).size(), 0, "a failed load spawns nothing")


# --- wings ---------------------------------------------------------------------------------------------------------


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
	wave["waves"] = [{"name": "W", "spawns": [{"type": "raider_fighter", "wing": "RED", "behaviour": {"type": "idle"}}]}]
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


# The wing-hull rule: only Starfuries and Thunderbolts fly in a Starfury wing.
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


# --- the mission block ---------------------------------------------------------------------------------------------------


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


# --- the start velocity and closing lines ------------------------------------------------------------------------------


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
	# The belt across the middle and three pockets on the way, each with a lane along the route (`lane_m`), so the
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


# --- the random civilian --------------------------------------------------------------------------------------------------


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
	# `player.launch_bay` names the bay; `player.launch` {wing, door} is written as the same name.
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


# The station showcase starts in a bay with the cargo ferry's bots; the traffic key is checked.
func test_station_traffic_at_the_start() -> void:
	var file: Dictionary = ScenarioLoader.load("res://data/scenarios/station_showcase.json")
	assert_true(bool(file["ok"]), str(file.get("error", "")))
	assert_eq(file["player"]["launch_bay"], "cobra_bay_alpha_3", "the showcase starts in a bay, so the launch plays")
	assert_eq(file["station"], {"cargo_ferry": 5, "reserve_traffic": true})
	var data: Dictionary = {"scenario_id": "t", "player": {"position": [0, 0, 0]}, "station": {"cargo_ferry": 20}}
	_assert_fails(data, "station.cargo_ferry must be a whole number from 0 to 12")
	data["station"] = {"patrols": 2}
	_assert_fails(data, "station: unknown key 'patrols'")
	data["station"] = []
	_assert_fails(data, "station must be an object")
	for wrong: Variant in ["season_9", 1, ""]:
		data["station"] = {"defense_grid": wrong}
		_assert_fails(data, "station.defense_grid must be one of season_2, season_1")
	data["station"] = {"defense_grid": "season_1"}
	assert_eq(ScenarioLoader.from_data(data)["station"], {"defense_grid": "season_1"})
	data["station"] = {"cargo_ferry": 0}
	assert_eq(ScenarioLoader.from_data(data)["station"], {"cargo_ferry": 0})
	data["station"] = {"reserve_traffic": 1}
	_assert_fails(data, "station.reserve_traffic must be true or false")
	data["station"] = {"reserve_traffic": true}
	assert_eq(ScenarioLoader.from_data(data)["station"], {"reserve_traffic": true})


# A scenario may switch the far capitals' HUD markers on; no shipped scenario does.
func test_hud_options() -> void:
	var data: Dictionary = {"scenario_id": "t", "player": {"position": [0, 0, 0]}}
	assert_eq(ScenarioLoader.from_data(data)["hud"], {}, "none given: the data file decides")
	data["hud"] = {"capital_markers": true}
	assert_eq(ScenarioLoader.from_data(data)["hud"], {"capital_markers": true})
	data["hud"] = {"capital_markers": 1}
	_assert_fails(data, "hud.capital_markers must be true or false")
	data["hud"] = {"brackets": true}
	_assert_fails(data, "hud: unknown key 'brackets'")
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
			{"type": "raider_strike_carrier", "name": "CARRIER", "forward": [1, 0, 0]}]
	var made: Array = ScenarioLoader.from_data(data)["capitals"]
	assert_eq(made.size(), 2)
	assert_eq(made[0]["offset"], Vector3(4000, -1200, -3000))
	assert_eq(made[0]["forward"], Vector3(0, 0, -1), "the bow faces -Z unless told")
	assert_false((made[0] as Dictionary).has("standin"))
	for old: bool in [true, false]:
		data["capitals"] = [{"type": "ea_omega", "standin": old}]
		_assert_fails(data, "capitals[0]: the standin option is gone: a capital is always its type's own ship; remove the key")
	data["capitals"] = [{"type": "starfury_ally"}]
	_assert_fails(data, "type must be a capital in the catalogue")
	data["capitals"] = [{"type": "ea_omega", "forward": [0, 0, 0]}]
	_assert_fails(data, "forward not zero")
	data["capitals"] = {}
	_assert_fails(data, "capitals must be an array")


func test_a_scenario_says_how_many_fighters_a_capital_carries() -> void:
	var data: Dictionary = {"scenario_id": "t", "player": {"position": [0, 0, 0]}, "capitals": [{"type": "narn_gquan"},
			{"type": "narn_gquan", "fighters": 12}, {"type": "narn_gquan", "fighters": "chance"}]}
	var made: Array = ScenarioLoader.from_data(data)["capitals"]
	assert_eq(made.map(func(entry: Dictionary) -> Variant: return entry["fighters"]), [FleetData.ALL_FIGHTERS, 12, "chance"], "all it carries unless told")
	for wrong: Variant in [25, -1, 1.5, "many", true]:
		data["capitals"] = [{"type": "narn_gquan", "fighters": wrong}]
		_assert_fails(data, "fighters must be a whole number from 0 to 24")


func test_a_scenario_capital_is_held_unless_its_helm_is_free() -> void:
	var data: Dictionary = {"scenario_id": "t", "player": {"position": [0, 0, 0]}, "capitals": [{"type": "ea_omega"},
			{"type": "ea_omega", "helm": "free"}]}
	var made: Array = ScenarioLoader.from_data(data)["capitals"]
	assert_eq(made[0]["helm"], ScenarioLoader.HELM_HOLD, "held where it stands by default (the line-up)")
	assert_eq(made[1]["helm"], ScenarioLoader.HELM_FREE, "its brain fights it")
	data["capitals"] = [{"type": "ea_omega", "helm": "loose"}]
	_assert_fails(data, "helm must be one of hold, free")
