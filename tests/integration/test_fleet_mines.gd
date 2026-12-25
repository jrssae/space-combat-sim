extends FleetCase
## A picket's minefield in the real scene: laid ahead of it for its own side, marked for its friends, hidden from the enemy until
## the radar shows a mine.

const AT: Vector3 = Vector3(30000.0, 9000.0, 0.0)
const PICKET: Dictionary = {"capitals": [{"type": "ea_hyperion", "offset": [0, 0, 0], "fighters": 0}],
		"minefields": [{"id": "p", "pattern": "box", "centre": [2000, 0, -3000], "size": [600, 600, 400], "count": 12, "min_gap_m": 100}]}


func test_a_picket_lies_behind_its_mines() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var before: int = MineField.fields.size()
	var full: Dictionary = {"id": "t", "name": "Picket", "text": "A line.", "faction": "earth_alliance", "wings": []}
	full.merge(PICKET)
	var group: FleetGroup = spawner.add({"fleet": FleetData.from_data(full), "at": main.world.to_universe(AT), "forward": Vector3.RIGHT,
			"helm": &"hold"})
	assert_eq(group.minefields.size(), 1)
	assert_eq(MineField.fields.size(), before + 1)
	var field: MineField = group.minefields[0]
	assert_eq(field.alive_count(), 12)
	assert_eq(field.faction_of(0), &"earth_alliance")
	assert_lt(field.middle().distance_to(AT + Vector3(3000.0, 0.0, 2000.0)), 250.0, "ahead of the way the fleet faces, turned with it")
	await _fly(2.0)
	assert_eq(field.alive_count(), 12, "its own ships and mines leave each other alone")
	var near: Vector3 = field.middle() + Vector3(0.0, 0.0, 9000.0)
	assert_eq(MineMarks.gather(near, &"earth_alliance").size(), 1, "its side knows where it lies")
	assert_eq(MineMarks.gather(near, &"raiders").size(), 0, "the enemy does not")
	assert_eq(MineMarks.gather(near + Vector3(0.0, 0.0, 20000.0), &"earth_alliance").size(), 0, "too far to matter")


func test_who_lays_none() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	assert_eq(_add(PICKET, FleetData.PLACED, AT, &"raiders", &"hold").minefields.size(), 0, "raiders have no mines")
	assert_eq(_add(PICKET, FleetData.JUMP, AT + Vector3(0, 6000, 0), &"", &"hold").minefields.size(), 0, "it has only just come in")
	var fleet: Dictionary = FleetData.load_fleet(&"ea_picket")
	var line: Dictionary = {"fleet": fleet, "at": main.world.to_universe(AT + Vector3(0, 12000, 0)), "forward": Vector3.FORWARD, "helm": &"hold"}
	assert_eq(spawner.add(line.merged({"mines": false})).minefields.size(), 0, "told not to")
	assert_eq(spawner.add(line.merged({"at": main.world.to_universe(AT + Vector3(0, 18000, 0))}, true)).minefields.size(), 1)
