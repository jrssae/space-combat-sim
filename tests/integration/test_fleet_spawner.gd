extends FleetCase
## A fleet from data in the real scene: placed, out of one shared jump point, through the gate one ship at a time, and away again.

const AT: Vector3 = Vector3(30000.0, 9000.0, 0.0)
const LINE: Dictionary = {"capitals": [{"type": "ea_hyperion", "offset": [0, 0, 0], "fighters": 4},
		{"type": "ea_nova", "offset": [1500, 0, 300], "fighters": 0}],
		"wings": [{"type": "starfury_ally", "count": 6, "offset": [0, 0, -1100]}]}
## How far from its place a warship may come to rest, m.
const STOPS_M: float = 110.0
## The same for one that brakes without turning about, m.
const EASES_M: float = 50.0


# How far warship `i` of `group` is from its place, m; a far one is parked, so not by its body.
func _off_place(group: FleetGroup, i: int) -> float:
	return TierDirector.flying_position(group.capitals[i]).distance_to(group.local_of(main.world, group.places[i]))


func test_a_placed_fleet_stands_where_its_file_says() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var group: FleetGroup = _add(LINE, FleetData.PLACED, AT, &"", &"hold")
	assert_true(_is_here(group))
	assert_eq(group.capitals.size(), 2)
	for i: int in 2:
		var ship: CapitalShip = group.capitals[i]
		assert_almost_eq(ship.global_position, AT + group.places[i], Vector3.ONE, "its place")
		assert_eq(ship.faction, Factions.EARTH_ALLIANCE)
		assert_false(ship.targetable.display_name.is_empty())
	assert_ne(group.capitals[0].targetable.display_name, group.capitals[1].targetable.display_name)
	assert_eq(int(group.capitals[0].hangar.stock.get(&"starfury_ally", 0)), 4, "the file's fighters, not the loadout's six")
	assert_eq(int(group.capitals[1].hangar.stock.get(&"starfury_ally", 0)), 0, "none aboard")
	assert_eq(group.live_craft().size(), 6)
	var wings: Dictionary = {}
	for c: Combatant in group.live_craft():
		assert_eq(c.faction, Factions.EARTH_ALLIANCE)
		var wing: Wing = main.wings.wing_named(str(c.get_meta(FleetWings.WING_META, "")))
		assert_not_null(wing, "each flies in a wing")
		if wing != null:
			wings[wing.name] = true
	assert_eq(wings.size(), 2, "six fly as two wings")
	assert_false(wings.has(Wing.DEFAULT_NAME), "never the player's")
	await _fly(5.0)
	assert_almost_eq(group.capitals[0].linear_velocity, main.world.rest_velocity(), Vector3.ONE * 2.0, "held where it stands")


## The same fleet comes again and again: its ships carry other names each time, not the first of their class's list.
func test_the_ships_that_come_in_carry_names_from_all_over_their_list() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var data: Dictionary = {"capitals": [{"type": "ea_omega", "offset": [0, 0, 0], "fighters": 0}]}
	var seen: Dictionary = {}
	for i: int in 6:
		var group: FleetGroup = _add(data, FleetData.PLACED, Vector3(0.0, 9000.0 + 6000.0 * i, -20000.0), &"", &"hold")
		for ship: CapitalShip in group.hulls():
			if ship.type_id == &"ea_omega":
				var bare: String = ShipNames.bare_name(ship.targetable.display_name)
				assert_true(ShipNames.names_for(&"ea_omega").has(bare), "%s is an Omega's name" % bare)
				assert_false(seen.has(bare), "%s is not here twice" % bare)
				seen[bare] = true
	assert_eq(seen.size(), 6)
	assert_ne(seen.keys(), Array(ShipNames.names_for(&"ea_omega").slice(0, 6)), "not down the list")


func test_a_fleet_for_another_side_flies_its_flag() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var group: FleetGroup = _add(LINE, FleetData.PLACED, AT, &"renegades", &"hold")
	for ship: CapitalShip in group.capitals:
		assert_eq(ship.faction, &"renegades")
		assert_eq(ship.damageable.faction, &"renegades")
	for c: Combatant in group.live_craft():
		assert_eq(c.faction, &"renegades")
		assert_eq(c.targetable.faction, &"renegades")
		assert_true(Factions.is_hostile(c.faction, main.combatant.faction))


func test_a_fleet_comes_out_of_one_point_and_goes_to_its_places() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var group: FleetGroup = _add(LINE, FleetData.JUMP, AT, &"", &"hold")
	assert_eq(group.arrive, FleetData.JUMP)
	assert_eq(group.live_capitals().size(), 0, "not here before its time")
	await _fly(1.0)
	assert_eq(group.points_opened, 1)
	assert_eq(group.point.opener, group.capitals[0], "the Hyperion opens it: the Nova cannot")
	assert_true(VortexTransits.of(main.world).is_passing(group.capitals[1]), "the Nova comes through the same point")
	assert_false(group.capitals[0].hangar.auto, "nobody launches in the funnel")
	await _fly(TIME_LIMIT_S, func() -> bool: return _is_here(group))
	assert_true(_is_here(group), group.describe())
	assert_eq(group.points_opened, 1, "one point for them all")
	assert_eq(group.live_capitals().size(), 2, "both whole")
	assert_eq(group.live_craft().size(), 6)
	for i: int in 2:
		assert_lt(_off_place(group, i), STOPS_M, "at its place")
		assert_lt(_way_of(group, group.capitals[i]).length(), 5.0, "and stopped there")
		assert_almost_eq(group.capitals[i].damageable.hull.fraction(), 1.0, 1e-3)
	assert_true(group.capitals[0].hangar.auto, "it launches again")


# Left to their brains out of the funnel its ships used to slide apart for kilometers.
func test_a_fleet_out_of_a_point_stops_in_line() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var group: FleetGroup = _add({"capitals": [{"type": "ea_hyperion", "offset": [0, 0, 0], "fighters": 0},
			{"type": "ea_hyperion", "offset": [1500, 200, 300], "fighters": 0}], "wings": []}, FleetData.JUMP, AT)
	await _fly(400.0, func() -> bool: return _is_here(group))
	assert_true(_is_here(group), group.describe())
	assert_lt(_off_places(group), EASES_M, "in line")
	for ship: CapitalShip in group.live_capitals():
		assert_lt(_way_of(group, ship).length(), 6.0, "%s stands" % ship.name)


func test_ships_that_turn_round_to_brake_come_out_bow_first() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var group: FleetGroup = _add({"faction": "brakiri", "capitals": [{"type": "brakiri_avioki", "offset": [-1100, 0, 0]},
			{"type": "brakiri_avioki", "offset": [1100, 0, 300]}]}, FleetData.JUMP, AT, &"", &"hold")
	await _fly(TIME_LIMIT_S, func() -> bool: return group.state == FleetGroup.State.SPREADING)
	for ship: CapitalShip in group.live_capitals():
		assert_gt((-ship.global_basis.z).dot(group.basis * Vector3.FORWARD), 0.95, "%s: its bow leads" % ship.name)
	await _fly(TIME_LIMIT_S, func() -> bool: return _is_here(group))
	assert_eq(group.live_capitals().size(), 2, "neither hit the other: %s" % group.describe())
	for ship: CapitalShip in group.live_capitals():
		assert_eq(ship.damage.hull_fraction() if ship.damage != null else ship.damageable.hull.fraction(), 1.0)
	for i: int in 2:
		assert_lt(_off_place(group, i), STOPS_M, "it stops at its place")


func test_a_fleet_that_opens_no_point_takes_the_gate() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var gate: Jumpgate = main.services.gates.gate()
	var out: Vector3 = gate.arrival_transform().origin - gate.arrival_transform().basis.z * 5000.0
	var group: FleetGroup = _add({"capitals": [{"type": "ea_nova", "offset": [0, 0, 0], "fighters": 0},
			{"type": "ea_nova", "offset": [900, 0, 0], "fighters": 0}], "wings": []}, FleetData.JUMP, out, &"", &"hold")
	assert_eq(group.arrive, FleetData.GATE)
	var together: Array[int] = [0]
	await _fly(200.0, func() -> bool:
		var passing: int = 0
		for ship: CapitalShip in group.live_capitals():
			passing += 1 if VortexTransits.attach(main.world).is_passing(ship) else 0
		together[0] = maxi(together[0], passing)
		return group.live_capitals().size() == 2 and passing == 0)
	assert_eq(group.live_capitals().size(), 2, group.describe())
	assert_eq(together[0], 1, "one at a time")
	assert_eq(group.points_opened, 0)
	await _fly(300.0, func() -> bool: return _is_here(group))
	assert_true(_is_here(group), group.describe())
	for i: int in 2:
		assert_lt(_off_place(group, i), STOPS_M, "it stops at its place")


func test_a_fleet_leaves_by_its_ships_own_points() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var group: FleetGroup = _add({"capitals": [{"type": "ea_hyperion", "offset": [0, 0, 0], "fighters": 0}],
			"wings": [{"type": "starfury_ally", "count": 2, "offset": [0, 0, -900]}]}, FleetData.PLACED, AT)
	await _fly(2.0)
	assert_eq(spawner.leave(group), "")
	await _fly(5.0, func() -> bool: return not CapitalBrains.of(main.world).withdrawing_via(group.capitals[0]).is_empty())
	assert_eq(CapitalBrains.of(main.world).withdrawing_via(group.capitals[0]), CapitalWithdraw.VIA_OWN_POINT)
	await _fly(180.0, func() -> bool: return group.live_capitals().is_empty() and group.live_craft().is_empty())
	assert_eq(group.live_capitals().size(), 0, "gone: %s" % group.describe())
	assert_eq(group.live_craft().size(), 0, "and its wing after it")
	assert_false(JumpCapability.is_destroyed(group.capitals[0]) if is_instance_valid(group.capitals[0]) else false, "whole")


func test_the_console_brings_a_fleet_in_and_sends_it_away() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	assert_true(_run("fleet list").ok)
	assert_false(_run("fleet spawn armada").ok)
	assert_false(_run("fleet spawn raider_band:nobody").ok)
	assert_true(_run("fleet spawn raider_band placed 20000").ok)
	assert_eq(spawner.groups.size(), 1)
	assert_eq(spawner.groups[0].faction, Factions.RAIDERS)
	assert_true(_run("fleet leave raider_band").ok)
	assert_false(_run("fleet leave ea_line").ok)


func test_a_held_fleet_under_way_stops_before_its_fighting_range() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var fleet: Dictionary = {"capitals": [{"type": "ea_hyperion", "offset": [0, 0, 0], "fighters": 0}]}
	_add(fleet, FleetData.PLACED, AT + Vector3(0.0, 0.0, -7000.0), &"raiders", &"hold")
	var group: FleetGroup = _add(fleet, FleetData.PLACED, AT, &"", &"hold", true)
	await _fly(0.5)
	assert_gt(-_way_of(group, group.capitals[0]).z, FleetClosing.end_mps() + 5.0)
	await _fly(TIME_LIMIT_S * 2.0, func() -> bool: return group.closing == null)
	assert_null(group.closing)
	await _fly(50.0)
	assert_almost_eq(_way_of(group, group.capitals[0]), Vector3.ZERO, Vector3.ONE * 2.0, "it stands still")
	assert_almost_eq(float(CapitalBrains.of(main.world).brain_state(group.capitals[0])["stand_m"]), 2800.0, 1.0, "0.7 of its main guns' 4 km")
	assert_gt(group.capitals[0].global_position.distance_to(spawner.groups[0].capitals[0].global_position), 1500.0)


func test_a_fleet_under_way_with_nobody_to_meet_flies_on() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var group: FleetGroup = _add({"capitals": [{"type": "ea_hyperion", "offset": [0, 0, 0], "fighters": 0}]}, FleetData.PLACED, AT, &"",
			&"free", true)
	await _fly(20.0)
	assert_null(group.closing, "its brain has the helm")
	assert_almost_eq(-_way_of(group, group.capitals[0]).z, FleetClosing.COAST_MPS, 5.0)
