extends FleetCase
## A mission's whole fleets: brought in by the same line a scenario writes, from the origin or the player, and sent away again.


func _stage() -> MissionStage:
	var stage := MissionStage.new()
	stage.setup(main.services, null)
	return stage


func test_a_mission_brings_a_fleet_in_and_sends_it_away() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var stage: MissionStage = _stage()
	assert_eq(MissionFleets.spawn(stage, {"fleet": "ea_picket", "anchor": "player", "at": [0, 9000, -20000], "forward": [0, 0, 1], "helm": "hold"}), "")
	assert_eq(spawner.groups.size(), 1)
	var group: FleetGroup = spawner.groups[0]
	assert_almost_eq(group.local_of(main.world, Vector3.ZERO), main.ship.global_position + Vector3(0, 9000, -20000), Vector3.ONE * 50.0)
	assert_eq(group.minefields.size(), 1)
	assert_eq(MissionFleets.send_away(stage, "ea_picket"), "")
	assert_true(group.leaving)
	assert_string_contains(MissionFleets.send_away(stage, "raider_band"), "raider_band")
	stage.teardown()


func test_a_wrong_line_is_refused() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var stage: MissionStage = _stage()
	assert_string_contains(MissionFleets.spawn(stage, {"fleet": "armada", "at": [0, 0, 0]}), "armada")
	assert_string_contains(MissionFleets.spawn(stage, {"fleet": "ea_picket", "anchor": "moon", "at": [0, 0, 0]}), "anchor")
	assert_eq(spawner.groups.size(), 0)
	stage.teardown()
