extends GutTest
## The station's alert and the defense grid standing down (Q172): with no hostile near, the grid stays stowed and silent; a
## raider within 40 km raises the alert and the grid comes out of its bays; once the raider is gone the all clear comes, after the
## cargo pods' quiet, and the grid stows again. A raider beyond 40 km raises nothing. The tour's demonstration (Q175) brings the grid
## up with no threat and without the alert. Civilians wait for the same all clear (Q178): one near the station that fled keeps
## off its route while the alert holds and resumes only when it ends.

const RAIDER: StringName = &"raider_fighter"
const FREIGHTER: StringName = &"saturn_4_transport"
const CIVILIAN_AI: Dictionary = {"type": "ai", "profile": "civilian"}

var scene: TurretScene
var station: Station


func after_each() -> void:
	if scene != null:
		await scene.free_scene(get_tree())
	scene = null
	station = null


# The reference station at the origin with its grid bound to the core; false (pending) without the asset.
func _start() -> bool:
	await get_tree().process_frame
	await get_tree().physics_frame
	scene = TurretScene.build(self, &"threaded", 1)
	station = Station.new()
	station.name = "Station"
	if not station.build():
		station.free()
		station = null
		pending("the babylon5_station_ref asset is not generated")
		return false
	scene.world.spawn(station, scene.world.to_universe(Vector3.ZERO))
	station.set_spinning(false)
	scene.attach()
	TurretMount.rebind_all()
	await _seconds(0.1)
	return true


func _seconds(s: float) -> void:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < s:
		await get_tree().physics_frame


# Waits up to `s` seconds of sim time for `done`; whether it came.
func _until(done: Callable, s: float) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < s:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func _stowed(grid: StationGrid) -> bool:
	for m: TurretMount in grid.mounts:
		if float(m.rig_state().get("deploy", 1.0)) > 0.0:
			return false
	return true


func test_the_alert_rule_raises_at_once_and_clears_after_the_quiet() -> void:
	var alert := StationAlert.new()
	alert.all_clear_s = 10.0
	alert.step(false, 0.0)
	assert_false(alert.alerted, "no threat, no alert")
	alert.step(true, 1.0)
	assert_true(alert.alerted, "a threat raises it at once")
	alert.step(false, 2.0)
	alert.step(false, 10.9)
	assert_true(alert.alerted, "still raised before the quiet has held")
	alert.step(true, 11.0)
	alert.step(false, 20.9)
	assert_true(alert.alerted, "a threat again starts the quiet over")
	alert.step(false, 21.0)
	assert_false(alert.alerted, "the all clear")
	assert_eq([alert.raised_count, alert.clear_count], [1, 1])
	alert.free()


func test_the_grid_stands_down_until_a_raider_comes_within_40_km_and_stows_at_the_all_clear() -> void:
	if not await _start():
		return
	var grid: StationGrid = station.grid
	var alert: StationAlert = grid.alert
	assert_not_null(alert)
	assert_almost_eq(alert.threat_radius_m, 40000.0, 1e-3, "Q172's 40 km, from data/station/alert.json")
	assert_eq(alert.all_clear_s, CargoRaidWatch.RESUME_S, "the all clear comes with the cargo pods'")
	assert_eq(grid.mounts.size(), 17)
	# No threat: the grid is on but stands down, stowed and silent.
	await _seconds(3.0)
	assert_true(grid.is_on(), "Control has the grid on")
	assert_false(alert.alerted, "nothing near: no alert")
	assert_false(grid.is_up(), "and the grid stands down (the core's flag)")
	assert_true(_stowed(grid), "every mount stowed behind its doors")
	# A raider beyond the radius raises nothing.
	var raider: Combatant = scene.ship(RAIDER, Factions.RAIDERS, "RAIDER", Vector3(0.0, 2000.0, -45000.0))
	await _seconds(3.0)
	assert_false(alert.alerted, "a raider 45 km off raises no alert")
	assert_true(_stowed(grid))
	# Within 40 km: the alert and the grid come up.
	raider.ship.global_position = Vector3(0.0, 2000.0, -30000.0)
	assert_true(await _until(func() -> bool: return alert.alerted, 2.5), "a raider 30 km off raises the alert")
	assert_eq(alert.hostiles, 1)
	assert_true(grid.is_up(), "the grid is up")
	assert_true(await _until(func() -> bool: return grid.deployed_count() == 17, 8.0),
			"every mount comes out of its bay: %d out" % grid.deployed_count())
	# The raider goes: the grid holds until the all clear, then stows.
	raider.ship.global_position = Vector3(0.0, 2000.0, -60000.0)
	var gone_s: float = SimClock.now()
	assert_true(await _until(func() -> bool: return alert.hostiles == 0, 2.5), "the raider is out of range")
	await _seconds(CargoRaidWatch.RESUME_S * 0.5)
	assert_true(alert.alerted and grid.is_up(), "still up before the quiet has held")
	assert_true(await _until(func() -> bool: return not alert.alerted, CargoRaidWatch.RESUME_S + 2.5), "the all clear")
	var quiet_s: float = SimClock.now() - gone_s
	assert_between(quiet_s, CargoRaidWatch.RESUME_S, CargoRaidWatch.RESUME_S + 2.5, "the all clear after the quiet")
	assert_false(grid.is_up(), "the grid stands down again")
	assert_true(await _until(func() -> bool: return _stowed(grid), 8.0), "every mount stows again")
	assert_eq([alert.raised_count, alert.clear_count], [1, 1])
	# And it stays down with no threat.
	await _seconds(3.0)
	assert_false(alert.alerted)
	assert_true(_stowed(grid))


func test_an_enemys_ship_without_a_gun_neither_raises_nor_holds_the_alert() -> void:
	if not await _start():
		return
	var alert: StationAlert = station.grid.alert
	scene.ship(&"ea_shuttle", Factions.RAIDERS, "SHUTTLE", Vector3(0.0, 2000.0, -20000.0), {}, 1, true)
	await _seconds(3.0)
	assert_eq([alert.alerted, alert.hostiles, alert.hostiles_within(30000.0)], [false, 0, 0], "an unarmed ship is no threat")
	var raider: Combatant = scene.ship(RAIDER, Factions.RAIDERS, "RAIDER", Vector3(0.0, 2000.0, -30000.0))
	assert_true(await _until(func() -> bool: return alert.alerted, 2.5), "one with a gun is")
	assert_eq(alert.hostiles, 1)
	raider.ship.global_position = Vector3(0.0, 2000.0, -60000.0)
	assert_true(await _until(func() -> bool: return not alert.alerted, CargoRaidWatch.RESUME_S + 5.0),
			"the all clear does not wait for the shuttle")


func test_a_grid_switched_off_stays_down_through_an_alert() -> void:
	if not await _start():
		return
	var grid: StationGrid = station.grid
	grid.set_on(false)
	scene.ship(RAIDER, Factions.RAIDERS, "RAIDER", Vector3(0.0, 2000.0, -20000.0))
	assert_true(await _until(func() -> bool: return grid.alert.alerted, 2.5), "the alert is raised")
	await _seconds(2.0)
	assert_false(grid.is_up(), "Control's off holds the grid down")
	assert_true(_stowed(grid))
	grid.set_on(true)
	assert_true(grid.is_up(), "on again under the alert, it comes up")
	assert_true(await _until(func() -> bool: return grid.deployed_count() == 17, 8.0))


func test_the_tours_demonstration_brings_the_grid_up_without_the_alert() -> void:
	if not await _start():
		return
	var grid: StationGrid = station.grid
	await _seconds(2.0)
	assert_false(grid.is_up(), "no threat: the grid stands down")
	grid.set_demo(true)
	assert_true(grid.is_up(), "the tour's demonstration brings it up")
	assert_true(await _until(func() -> bool: return grid.deployed_count() == 17, 8.0), "every mount comes out of its bay")
	await _seconds(2.0)
	assert_false(grid.alert.alerted, "the alert is not raised for it")
	assert_true(grid.is_up(), "the alert's polls leave the demonstration up")
	grid.set_demo(false)
	assert_false(grid.is_up(), "handed back, the grid stands down")
	assert_true(await _until(func() -> bool: return _stowed(grid), 8.0), "every mount stows again")
	grid.set_on(false)
	grid.set_demo(true)
	assert_false(grid.is_up(), "Control's off holds the grid down through a demonstration")
	await _seconds(2.0)
	assert_true(_stowed(grid))
	grid.set_demo(false)
	grid.set_on(true)


func _behaviour(c: Combatant) -> String:
	var pilot := c.driver.brain as AiPilot if c.driver != null else null
	return String(pilot.describe().get("behaviour", "")) if pilot != null else ""


func test_a_civilian_near_the_station_that_fled_waits_for_the_stations_all_clear() -> void:
	if not Hardpoints.load_file(ShipCatalog.spec_for(FREIGHTER).hardpoints_path()).valid:
		pending("the Saturn 4 is not generated (scripts/gen_assets.sh)")
		return
	if not await _start():
		return
	var alert: StationAlert = station.grid.alert
	# A freighter 20 km off the station, and an idle raider 2 km off it: inside its flee range and the station's alert.
	var at := Vector3(0.0, 2000.0, -20000.0)
	var civ: Combatant = scene.ship(FREIGHTER, Factions.EARTH_ALLIANCE, "SATURN", at, CIVILIAN_AI, 3, true)
	var raider: Combatant = scene.ship(RAIDER, Factions.RAIDERS, "RAIDER", at + Vector3(2000.0, 0.0, 0.0))
	assert_true(await _until(func() -> bool: return _behaviour(civ) == "retreat" and alert.alerted, 10.0),
			"the freighter flees and the station's alert is up: %s, %s" % [_behaviour(civ), alert.alerted])
	# The raider gone from everyone's sight: on its own the freighter would be calm at once; the alert holds it.
	raider.ship.global_position = Vector3(0.0, 2000.0, -300000.0)
	assert_true(await _until(func() -> bool: return alert.hostiles == 0, 2.5), "the raider is out of range")
	var gone_s: float = SimClock.now()
	var left_s: float = -1.0
	var cleared_s: float = -1.0
	while SimClock.now() - gone_s < CargoRaidWatch.RESUME_S + 5.0:
		await get_tree().physics_frame
		if cleared_s < 0.0 and not alert.alerted:
			cleared_s = SimClock.now()
		if left_s < 0.0 and _behaviour(civ) != "retreat":
			left_s = SimClock.now()
	gut.p("raider gone at %.2f s, all clear at %.2f s, the freighter back on its way at %.2f s" % [gone_s, cleared_s, left_s])
	assert_gt(cleared_s, 0.0, "the all clear came")
	assert_gt(left_s, 0.0, "the freighter resumed")
	assert_gte(left_s, cleared_s, "it kept off its route while the alert held")
	assert_lt(left_s - cleared_s, 1.0, "and resumed with the all clear")
