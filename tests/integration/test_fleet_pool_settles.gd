extends FleetCase
## Fleets with a full carrier come and go for hours: the fighters built for one serve the next, so the pool stops growing.

const AT: Vector3 = Vector3(30000.0, 9000.0, 0.0)
const FLEET: Dictionary = {"faction": "raiders", "capitals": [{"type": "raider_strike_carrier", "offset": [0, 0, 0]}],
		"wings": [{"type": "raider_fighter", "count": 4, "offset": [0, 0, -1100]}]}


# Ends `group` in play.
func _end(group: FleetGroup) -> void:
	FleetRelease.take_back(spawner, group)
	await _fly(0.5)


func test_carrier_fleets_one_after_another_take_no_more_fighters() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var type: StringName = &"raider_fighter"
	var sizes: Array[int] = []
	for k: int in 3:
		var group: FleetGroup = _add(FLEET, FleetData.PLACED, AT, &"", &"hold")
		await _fly(1.0)
		var pads: CarrierDock = group.capitals[0].pads
		assert_eq(pads.docked_count(), pads.cradles.count(), "every cradle has its fighter")
		sizes.append(main.ships.pool_size(type))
		await _end(group)
		assert_eq(main.ships.alive(type).size(), 0, "all back")
	assert_eq(sizes[1], sizes[0], "the second needs none built: %s" % [sizes])
	assert_eq(sizes[2], sizes[0], "nor the third")


func test_a_fleet_taken_back_before_it_came_leaves_its_fighters_to_the_next() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var sizes: Array[int] = []
	for k: int in 3:
		var group: FleetGroup = _add(FLEET, FleetData.JUMP, AT)
		sizes.append(main.ships.pool_size(&"raider_fighter"))
		FleetRelease.take_back(spawner, group)
	assert_eq(sizes, [sizes[0], sizes[0], sizes[0]] as Array[int], "the same fighters for each")
	var two: Array[FleetGroup] = [_add(FLEET, FleetData.JUMP, AT), _add(FLEET, FleetData.JUMP, AT)]
	assert_eq(main.ships.pool_size(&"raider_fighter"), 2 * sizes[0], "two that wait at once have their own")
	for group: FleetGroup in two:
		FleetRelease.take_back(spawner, group)


func test_a_fleet_taken_back_while_its_wing_waits_at_the_gate_sends_nobody() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var group: FleetGroup = _add(FLEET, FleetData.JUMP, AT)
	spawner._ask_for_wing(group, main.services.gates.gate(), 0)
	FleetRelease.take_back(spawner, group)
	await _fly(25.0, func() -> bool: return not group.gate_asked)
	assert_false(group.gate_asked, "its turn came")
	assert_eq(main.ships.alive(&"raider_fighter").size(), 0)


func test_a_fleet_taken_back_on_its_way_in_leaves_its_fighters_to_the_next() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var sizes: Array[int] = []
	for k: int in 3:
		var group: FleetGroup = _add(FLEET, FleetData.GATE, AT)
		sizes.append(main.ships.pool_size(&"raider_fighter"))
		spawner.arrive_now(group)
		assert_eq(group.state, FleetGroup.State.ARRIVING)
		FleetRelease.take_back(spawner, group)
	assert_eq(sizes, [sizes[0], sizes[0], sizes[0]] as Array[int], "the same fighters for each")
