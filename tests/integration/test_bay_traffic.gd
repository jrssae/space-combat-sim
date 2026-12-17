extends GutTest
## Babylon 5's docking bay on its traffic control (`BayTraffic`): the player's wing docks as one group, the player
## first, then its wingmen, and no civilian takes the lane in between, even while the wingmen are still far out (before, the
## fighters' claim lapsed once the player was through and a waiting civilian slipped in). In `station_dock`, flown with the
## physics rate and the time scale raised together.

const SCENARIO: String = "res://data/scenarios/station_dock.json"
const SPEED_UP: float = 8.0
## The wingmen start this far from the mouth, beyond the fighters' claim (`claim_within_m`, 3 km).
const WINGMEN_OUT_M: float = 9000.0

var main: Main
var station: Station
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false
	ContactScan.invalidate()


func _start() -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SCENARIO
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	station = main.far_props.station
	if station == null:
		return false
	main.combatant.damageable.invulnerable = true
	return true


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _ship(ship_name: String) -> Combatant:
	for c: Combatant in main.ships.alive():
		if c.display_name == ship_name:
			return c
	return null


func test_the_players_wing_docks_as_one_group_with_no_civilian_in_between() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var mouth: Vector3 = station.global_transform * main.docking.plan.mouth
	var out: Vector3 = (mouth - station.global_position).normalized()
	var wingmen: Array[String] = ["ALPHA 2", "ALPHA 3"]
	for i: int in wingmen.size():
		var c: Combatant = _ship(wingmen[i])
		assert_not_null(c, "%s is in the scenario" % wingmen[i])
		c.damageable.invulnerable = true
		var side: Vector3 = out.cross(Vector3.UP).normalized() * (400.0 * float(i))
		c.ship.reset_to(Transform3D(c.ship.global_basis, mouth + out * WINGMEN_OUT_M + side))
		c.ship.linear_velocity = main.world.rest_velocity()
	assert_true(_run("dock player").ok)
	for name: String in wingmen:
		assert_true(_run("dock wing %s" % name).ok, "%s is sent to dock" % name)
	await _ticks(2)
	var group: TrafficTicket = main.docking.bay_traffic.ticket_of(main.ship)
	assert_not_null(group, "the player's visit holds a ticket")
	assert_eq(group.entries.size(), 3, "the player and both wingmen in one group")
	assert_eq(group.entries[0]["body"], main.ship, "the player first")
	assert_true(_run("traffic dock near").ok)
	await _ticks(2)
	var civilian: Combatant = main.traffic.last_ship()
	assert_not_null(civilian)
	civilian.damageable.invulnerable = true
	_fast()
	var order: Array[String] = []  # who took the lane, in order
	var between: String = ""
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < 900.0:
		await get_tree().physics_frame
		for name: String in ["PLAYER"] + wingmen:
			var visit: DockVisit = main.docking.player_visit() if name == "PLAYER" else main.docking.visit_of(name)
			if visit != null and visit.state == DockVisit.State.LANE and not order.has(name):
				order.append(name)
		var on_lane: bool = main.traffic.state_of(civilian) == &"lane" and main.traffic.kind_of(civilian) == &"dock"
		if on_lane and not order.has("CIVILIAN"):
			order.append("CIVILIAN")
			if order.size() < 4 and between.is_empty():
				between = "the civilian took the lane after %s" % [order.slice(0, order.size() - 1)]
		if order.size() == 4:
			break
	assert_eq(between, "", "no civilian between the player's wing (%s)" % [order])
	assert_eq(order.size(), 4, "everyone took the lane: %s" % [order])
	if order.size() == 4:
		assert_eq(order[0], "PLAYER", "the player first")
		assert_true(order.slice(1, 3).has("ALPHA 2") and order.slice(1, 3).has("ALPHA 3"), "then its wingmen: %s" % [order])
		assert_eq(order[3], "CIVILIAN", "the civilian after the group")
