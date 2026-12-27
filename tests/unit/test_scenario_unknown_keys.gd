extends GutTest
## A stray key in a scenario fails the load at every level, naming the key and the keys that are allowed; every shipped
## scenario and fixture loads without one.

const SCENARIO_DIRS: Array[String] = ["res://data/scenarios", "res://tests/fixtures"]
## Fixtures that are broken on purpose, for tests of their own.
const BROKEN_ON_PURPOSE: Array[String] = ["test_comms_broken.json", "loads.json"]


## A scenario that uses every block and nested level the loader reads.
func _rich() -> Dictionary:
	var shot_keys: Array = [
		{"t": 0.0, "position": {"actor": "player", "offset": [0, 0, 10]}, "look_at": {"origin": [0, 0, 0]},
				"up": {"actor": "player", "direction": [0, 1, 0]}},
		{"t": 2.0, "position": {"actor": "player", "offset": [0, 5, 10]}, "look_at": {"origin": [0, 0, 0]}}]
	return {"scenario_id": "rich", "system_id": "local",
		"player": {"position": [0, 0, 0], "launch": {"wing": "alpha", "door": 1}},
		"props": [{"type": "nav_buoy", "name": "B", "position": [0, 0, -100]}],
		"jumpgates": [{"name": "G", "position": [0, 0, 100]}],
		"pools": {"raider_fighter": 8, "starfury_ally": 4},
		"loop": {"from_wave": 1, "add_per_loop": 1},
		"routes": [{"name": "R", "waypoints": [{"position": [0, 0, 0]}, {"position": [0, 0, 100]}]}],
		"spawns": [{"type": "raider_fighter", "name": "S", "behaviour": {"type": "ai", "profile": "instructor",
				"patrol": {"waypoints": [[0, 0, 0], [0, 0, 100]]}, "guard": {"post": [0, 0, 0]}}}],
		"wings": [{"name": "ALPHA", "leader": "player", "members": [{"type": "starfury_ally", "name": "A1",
				"behaviour": {"type": "ai", "profile": "instructor"}}]}],
		"waves": [{"name": "W", "spawns": [{"type": "raider_fighter", "behaviour": {"type": "idle"}}]}],
		"capitals": [{"type": "ea_omega"}],
		"platforms": [{"type": "centauri_blockade_platform", "count": 4}],
		"asteroid_belts": [{"centre": [0, 0, 0], "size": [100, 100, 100], "count": 3, "radius_m": [1, 2]}],
		"minefields": [{"centre": [0, 0, 0], "faction": "raiders", "pattern": "box", "count": 3, "size": [10, 10, 10]}],
		"relations": [{"a": "raiders", "b": "narn", "relation": "hostile"}],
		"station": {"cargo_ferry": 1}, "hud": {"capital_markers": true},
		"anchor": {"place": "babylon5"},
		"mission": {"title": "T", "objectives": [{"id": "a", "success": {"kind": "timer", "seconds": 5}}],
				"closing_lines": {"success": "x"}},
		"cinematics": {"one": {"keys": shot_keys}, "two": {"takes": [{"keys": shot_keys}]}}}


func _inject(data: Dictionary, path: Array) -> Dictionary:
	var copy: Dictionary = data.duplicate(true)
	var at: Variant = copy
	for step: Variant in path:
		at = at[step]
	(at as Dictionary)["zzz"] = 1
	return copy


func test_the_rich_scenario_loads() -> void:
	var made: Dictionary = ScenarioLoader.from_data(_rich(), "rich")
	assert_true(bool(made["ok"]), str(made["error"]))
	var orbit: Dictionary = _rich()
	orbit["anchor"] = {"orbit": {"body": "epsilon_iii", "a_m": 1.0e7}}
	assert_true(bool(ScenarioLoader.from_data(orbit, "rich")["ok"]), "the orbit form too")


## Each case: the path to the block that gets the stray key, where the error says it is, and one key that must be listed.
func test_a_stray_key_fails_at_every_level() -> void:
	var cases: Array = [
		[[], "case: unknown key", "scenario_id"],
		[["player"], "case: player", "position"],
		[["player", "launch"], "case: player.launch", "door"],
		[["props", 0], "case: props[0]", "asset"],
		[["jumpgates", 0], "case: jumpgates[0]", "bearing"],
		[["loop"], "case: loop", "add_per_loop"],
		[["routes", 0], "case: routes[0]", "cruise_mps"],
		[["routes", 0, "waypoints", 1], "case: routes[0].waypoints[1]", "hold_s"],
		[["spawns", 0], "case: spawns[0]", "invulnerable"],
		[["spawns", 0, "behaviour"], "case: spawns[0]: behaviour", "aggression"],
		[["spawns", 0, "behaviour", "patrol"], "case: spawns[0]: behaviour.patrol", "cruise_mps"],
		[["spawns", 0, "behaviour", "guard"], "case: spawns[0]: behaviour.guard", "radius_m"],
		[["wings", 0], "case: wings[0]", "formation"],
		[["wings", 0, "members", 0], "wings[0].members[0]", "cargo_pods"],
		[["waves", 0], "case: waves[0]", "delay_s"],
		[["waves", 0, "spawns", 0], "waves[0].spawns[0]", "at_s"],
		[["capitals", 0], "case: capitals[0]", "helm"],
		[["asteroid_belts", 0], "case: asteroid_belts[0]", "lane_m"],
		[["minefields", 0], "case: minefields[0]", "pattern"],
		[["platforms", 0], "case: platforms[0]", "spacing_m"],
		[["relations", 0], "case: relations[0]", "relation"],
		[["station"], "case: station", "cargo_ferry"],
		[["hud"], "case: hud", "capital_markers"],
		[["anchor"], "case: anchor", "standin"],
		[["mission"], "case: mission", "objectives"],
		[["mission", "objectives", 0], "case: mission.objectives[0]", "subject"],
		[["mission", "objectives", 0, "success"], "mission.objectives[0].success: trigger timer", "seconds"],
		[["cinematics", "one"], "case: cinematics.one", "feature"],
		[["cinematics", "one", "keys", 0], "cinematics.one.keys[0]", "look_at"],
		[["cinematics", "one", "keys", 0, "position"], "cinematics.one.keys[0].position", "offset"],
		[["cinematics", "one", "keys", 0, "up"], "cinematics.one.keys[0].up", "direction"],
		[["cinematics", "two", "takes", 0], "cinematics.two.takes[0]", "keys"],
	]
	for c: Array in cases:
		var made: Dictionary = ScenarioLoader.from_data(_inject(_rich(), c[0]), "case")
		var where: String = str(c[0])
		assert_false(bool(made["ok"]), "%s refuses a stray key" % where)
		var error: String = str(made["error"])
		assert_string_contains(error, "unknown key 'zzz'", where)
		assert_string_contains(error, c[1], where)
		assert_string_contains(error, "allowed: ", where)
		assert_string_contains(error, str(c[2]), where)


func test_the_orbit_block_refuses_a_stray_key() -> void:
	var data: Dictionary = _rich()
	data["anchor"] = {"orbit": {"body": "epsilon_iii", "a_m": 1.0e7, "zzz": 1}}
	var made: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_string_contains(str(made["error"]), "case: anchor.orbit: unknown key 'zzz' (allowed: ")


func test_every_trigger_kind_refuses_a_stray_key() -> void:
	for kind: StringName in TriggerSpec.KINDS:
		var made: Dictionary = TriggerSpec.from_dict({"kind": String(kind), "zzz": 1})
		assert_false(bool(made["ok"]), String(kind))
		assert_string_contains(str(made["error"]), "unknown key 'zzz'", String(kind))
		assert_string_contains(str(made["error"]), "allowed: kind", String(kind))


func test_a_stray_key_in_a_mission_spawn_is_refused() -> void:
	var entry: Dictionary = {"type": "raider_fighter", "arrival": "jump", "via": "gate", "carrier": {}, "invulnerable": true}
	assert_false(ScenarioLoader.parse_spawn(entry, "spawn", &"local") is String, "the mission's own keys pass")
	entry["zzz"] = 1
	assert_string_contains(str(ScenarioLoader.parse_spawn(entry, "spawn", &"local")), "spawn: unknown key 'zzz' (allowed: ")


func test_a_misspelled_carrier_key_or_word_in_a_mission_spawn_is_refused() -> void:
	var api := MissionApi.new()
	var entry: Dictionary = {"type": "raider_fighter", "name": "R", "anchor": "origin", "via": "carrier",
			"carrier": {"arrival": "docked", "name": "X", "class": "strike_carrier", "then": "stay", "standoff_m": 3000.0}}
	api.spawn(entry)
	assert_eq(api.journal, PackedStringArray(["spawn R raider_fighter"]), "every key and word the carrier's readers know passes")
	entry["carrier"] = {"arival": "docked", "nam": "X"}
	api.spawn(entry)
	assert_push_error("spawn.carrier: unknown key 'arival' (allowed: class, name, then, arrival, ")
	for bad: Dictionary in [{"arrival": "dockd"}, {"then": "leave"}, {"class": "cruser"}]:
		assert_string_contains(CarrierTactics.problem(bad, "spawn.carrier"), "spawn.carrier.%s must be one of " % bad.keys()[0])
	assert_eq(CarrierTactics.problem([], "spawn.carrier"), "spawn.carrier must be an object")
	assert_eq(api.journal.size(), 1, "the refused spawn placed nothing")


func _json_files(dir: String, out: Array[String]) -> void:
	for file_name: String in DirAccess.get_files_at(dir):
		if file_name.ends_with(".json") and not BROKEN_ON_PURPOSE.has(file_name):
			out.append("%s/%s" % [dir, file_name])
	for sub: String in DirAccess.get_directories_at(dir):
		_json_files("%s/%s" % [dir, sub], out)


## Every scenario file the project ships or tests with loads, so none carries a stray key.
func test_every_shipped_scenario_and_fixture_loads() -> void:
	var paths: Array[String] = []
	for dir: String in SCENARIO_DIRS:
		_json_files(dir, paths)
	var checked: int = 0
	for path: String in paths:
		var text: String = FileAccess.get_file_as_string(path)
		if not text.contains("\"scenario_id\""):
			continue
		checked += 1
		var made: Dictionary = ScenarioLoader.load(path)
		assert_true(bool(made["ok"]), "%s: %s" % [path, made["error"]])
	assert_gt(checked, 20, "the scan found the scenarios")
