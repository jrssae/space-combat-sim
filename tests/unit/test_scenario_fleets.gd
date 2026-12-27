extends GutTest
## A scenario's `fleets`, the flag of one of its capitals and the player's own: read as written, and refused with the reason.


func _load(extra: Dictionary) -> Dictionary:
	var data: Dictionary = {"scenario_id": "test", "system_id": "local",
			"player": {"position": [0, 0, 0], "forward": [0, 0, -1]}, "props": []}
	data.merge(extra, true)
	return ScenarioLoader.from_data(data, "case")


func _refused(extra: Dictionary, fragment: String) -> void:
	var result: Dictionary = _load(extra)
	assert_false(result["ok"], "refused: %s" % fragment)
	assert_string_contains(String(result["error"]), fragment)


func test_a_fleet_line_reads_as_written() -> void:
	var result: Dictionary = _load({"fleets": [{"fleet": "ea_picket", "faction": "renegades", "at": [1000, 2, -3], "forward": [0, 0, 1],
			"arrive": "jump", "at_s": 12, "helm": "hold", "closing": true}]})
	assert_true(result["ok"], result["error"])
	var line: Dictionary = result["fleets"][0]
	assert_eq(line["fleet"]["id"], &"ea_picket")
	assert_eq(line["faction"], &"renegades")
	assert_eq((line["at"] as UniversePos).x, 1000.0)
	assert_eq(line["forward"], Vector3.BACK)
	assert_eq([line["arrive"], line["at_s"], line["helm"], line["closing"]], [FleetData.JUMP, 12.0, &"hold", true])


func test_a_bare_fleet_line_is_there_at_once_under_its_own_flag() -> void:
	var line: Dictionary = _load({"fleets": [{"fleet": "minbari_guard", "at": [0, 0, -9000]}]})["fleets"][0]
	assert_eq([line["faction"], line["arrive"], line["at_s"], line["helm"]], [&"minbari", FleetData.PLACED, 0.0, &"free"])
	assert_false(line["closing"], "at rest unless the line says so")


func test_a_scenario_without_fleets_has_none() -> void:
	assert_eq((_load({})["fleets"] as Array).size(), 0)


func test_wrong_fleet_lines_are_refused() -> void:
	_refused({"fleets": {}}, "fleets must be an array")
	_refused({"fleets": [{"fleet": "nobody", "at": [0, 0, 0]}]}, "no fleet 'nobody'")
	_refused({"fleets": [{"fleet": "ea_line"}]}, "fleets[0].at")
	_refused({"fleets": [{"fleet": "ea_line", "at": [0, 0, 0], "arrive": "swim"}]}, "fleets[0].arrive")
	_refused({"fleets": [{"fleet": "ea_line", "at": [0, 0, 0], "faction": "nobody"}]}, "fleets[0].faction")
	_refused({"fleets": [{"fleet": "ea_line", "at": [0, 0, 0], "at_s": -1}]}, "fleets[0].at_s")
	_refused({"fleets": [{"fleet": "ea_line", "at": [0, 0, 0], "closing": 1}]}, "fleets[0].closing")
	_refused({"fleets": [{"fleet": "ea_line", "at": [0, 0, 0], "colour": 1}]}, "colour")
	_refused({"fleets": [{"fleet": "ea_line", "at": [0, 0, 0], "jump_call": 1}]}, "fleets[0].jump_call")


func test_a_fleet_and_a_capital_may_say_whether_they_call_their_jumps(says: Variant = use_parameters([true, false, null])) -> void:
	var fleet: Dictionary = {"fleet": "ea_line", "at": [0, 0, 0]}
	var capital: Dictionary = {"type": "ea_hyperion", "offset": [0, 0, -5000]}
	if says != null:
		fleet["jump_call"] = says
		capital["jump_call"] = says
	var result: Dictionary = _load({"fleets": [fleet], "capitals": [capital]})
	assert_true(result["ok"], result["error"])
	assert_eq([result["fleets"][0]["jump_call"], result["capitals"][0]["jump_call"]], [says, says], "null: the scene's rule")
	_refused({"capitals": [capital.merged({"jump_call": "yes"}, true)]}, "jump_call must be true or false")


func test_a_scenarios_capital_may_die_as_in_a_cutscene() -> void:
	var capital: Dictionary = {"type": "ea_hyperion", "offset": [0, 0, -5000]}
	assert_false(_load({"capitals": [capital]})["capitals"][0]["cutscene_death"])
	assert_true(_load({"capitals": [capital.merged({"cutscene_death": true})]})["capitals"][0]["cutscene_death"])
	_refused({"capitals": [capital.merged({"cutscene_death": 1})]}, "cutscene_death must be true or false")


func test_a_mission_may_keep_an_enemys_transponder_on() -> void:
	var fleet: Dictionary = {"fleet": "ea_line", "at": [0, 0, 0]}
	var capital: Dictionary = {"type": "ea_hyperion", "offset": [0, 0, -5000]}
	var result: Dictionary = _load({"fleets": [fleet], "capitals": [capital]})
	assert_eq([result["fleets"][0]["transponder"], result["capitals"][0]["transponder"]], [false, false])
	result = _load({"fleets": [fleet.merged({"transponder": true})], "capitals": [capital.merged({"transponder": true})]})
	assert_eq([result["fleets"][0]["transponder"], result["capitals"][0]["transponder"]], [true, true])
	_refused({"fleets": [fleet.merged({"transponder": 1})]}, "fleets[0].transponder must be true or false")
	_refused({"capitals": [capital.merged({"transponder": "yes"})]}, "transponder must be true or false")


func test_a_capital_and_the_player_fly_another_flag() -> void:
	var capital: Dictionary = {"type": "ea_hyperion", "offset": [0, 0, -5000], "forward": [0, 0, 1], "faction": "renegades"}
	var result: Dictionary = _load({"capitals": [capital], "player": {"position": [0, 0, 0], "forward": [0, 0, -1], "faction": "minbari"}})
	assert_true(result["ok"], result["error"])
	assert_eq(result["capitals"][0]["faction"], &"renegades")
	assert_eq(result["player"]["faction"], &"minbari")
	capital["faction"] = "nobody"
	_refused({"capitals": [capital]}, "faction")
	_refused({"player": {"position": [0, 0, 0], "forward": [0, 0, -1], "faction": "nobody"}}, "faction")
