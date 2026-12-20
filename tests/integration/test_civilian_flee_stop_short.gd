extends GutTest
## Fleeing civilians stop short of Babylon 5: a Skylark leaving on the station's run with a raider coming at it runs back to
## the station, an Earth Alliance Saturn coming in panics with it, and on their ways back to their routes (the Skylark's way
## out, the Saturn's docking lane) neither touches the station. Started 150 m nearer and farther as well, where both once
## rammed the hull: their runs in came faster than their brakes could stop, and the way back led through it. Free flight on
## seed 5, the physics rate and the time scale raised together.

const SPEED_UP: float = 8.0
const SHIPPED_POOLS: String = "res://data/encounters/free_flight.json"
const RAIDER: StringName = &"raider_fighter"
## The AI's sensors (Q25), a civilian's flee range and how long it keeps running after a hostile was last that near.
const SENSOR_M: float = 5000.0
const FLEE_M: float = 3000.0
const PANIC_HOLD_S: float = 20.0
## How long the watch goes on once both have taken up their routes again, s: past where the Saturn met the hull.
const AFTER_S: float = 150.0
## The longest watch, s.
const LONGEST_S: float = 330.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _rams: Array[HitInfo] = []


# A slow file: runs with GUT_SLOW=1 (the full run and CI), skipped in focused runs.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_rams.clear()


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false


func test_from_its_usual_place() -> void:
	await _run(0.0)


func test_from_150_m_nearer() -> void:
	await _run(-150.0)


func test_from_150_m_farther() -> void:
	await _run(150.0)


# The Skylark 9 km out on the run (plus `offset_m`) leaving, the Saturn 3.5 km farther out coming in, the raider 2 km off the
# Skylark's beam: both run for the station and come back to their routes, and neither touches it.
func _run(offset_m: float) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.encounters = false
	main.encounter_pools_path = SHIPPED_POOLS
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if main.far_props.station == null or main.gates.gate() == null or not main.traffic.lanes_ready():
		pending("the babylon5_station_ref asset is not generated")
		return
	main.combatant.damageable.invulnerable = true
	main.rams.ram_resolved.connect(func(info: HitInfo) -> void: _rams.append(info))
	var traffic: StationTraffic = main.traffic
	var length: float = traffic._run_length(traffic.plan.dock_in)
	var station: Station = main.far_props.station
	var skylark: Combatant = traffic._join_outbound(&"skylark_transport", _along(9000.0 + offset_m, length), {})
	var saturn: Combatant = traffic._join_inbound(&"saturn_3_freighter", _along(12500.0 + offset_m, length), {})
	assert_not_null(skylark)
	assert_not_null(saturn)
	if skylark == null or saturn == null:
		return
	var run_dir: Vector3 = (main.gates.gate().global_position - station.global_position).normalized()
	var beam: Vector3 = run_dir.cross(Vector3.UP).normalized()
	if beam.dot(saturn.ship.global_position - skylark.ship.global_position) > 0.0:
		beam = -beam
	var raider: Combatant = _raider_at(skylark.ship.global_position + beam * 2000.0)
	var ships: Array[Combatant] = [skylark, saturn]
	var names: Array[String] = ["the Skylark", "the Saturn"]
	var core: Object = SimCore.for_tree(get_tree()).core
	var start: Array[float] = [_skin(core, station, skylark), _skin(core, station, saturn)]
	var nearest: Array[float] = [INF, INF]
	var nearest_running: Array[float] = [INF, INF]
	var ran: Array[bool] = [false, false]
	var back: Array[bool] = [false, false]
	_fast()
	var t0: float = SimClock.now()
	var both_back_s: float = INF
	var far_since_s: float = SimClock.now()
	while SimClock.now() - t0 < LONGEST_S and SimClock.now() - both_back_s < AFTER_S:
		await get_tree().physics_frame
		for i: int in ships.size():
			var c: Combatant = ships[i]
			if not is_instance_valid(c.ship) or not c.ship.is_inside_tree():
				continue
			var seen: Dictionary = _describe(c)
			var running: bool = String(seen.get("behaviour", "")) == "retreat"
			ran[i] = ran[i] or (running and String(seen.get("state", "")) == "shelter")
			back[i] = back[i] or (ran[i] and String(seen.get("behaviour", "")) == "follow_path")
			var skin: float = _skin(core, station, c)
			nearest[i] = minf(nearest[i], skin)
			if running:
				nearest_running[i] = minf(nearest_running[i], skin)
		# The raider leaves once both have run out of its sight, or kept beyond their flee range for their panic's time, where
		# each would once have taken up its route, so the station's alert ends (Q178: civilians near it wait for its all
		# clear before they take up their routes again).
		if raider != null and not _off(raider, ships, FLEE_M):
			far_since_s = SimClock.now()
		if raider != null and ran[0] and ran[1] and (_off(raider, ships, SENSOR_M) or SimClock.now() - far_since_s >= PANIC_HOLD_S):
			main.ships.release(raider)
			raider = null
		if back[0] and back[1] and both_back_s == INF:
			both_back_s = SimClock.now()
	for i: int in ships.size():
		var c: Combatant = ships[i]
		var label: String = "%s %+.0f m" % [names[i], offset_m]
		gut.p("%s: %.0f m off the skin at the start, %.0f m at the nearest while it ran, %.0f m at the nearest; ran %s, back %s"
				% [label, start[i], nearest_running[i], nearest[i], ran[i], back[i]])
		assert_true(ran[i], "%s runs to the station" % label)
		assert_lt(nearest_running[i], start[i] - 1000.0, "%s: its run closes on the station" % label)
		assert_true(back[i], "%s takes up its route again" % label)
		assert_gt(nearest[i], c.damageable.bounding_radius, "%s never comes within its own size of the station's skin" % label)
		assert_true(is_instance_valid(c.ship) and c.ship.is_inside_tree(), "%s is still flying" % label)
	var struck: Array[String] = []
	for info: HitInfo in _rams:
		for i: int in ships.size():
			var c: Combatant = ships[i]
			if is_instance_valid(c.ship) and info.target_id in [c.ship.get_instance_id(), c.damageable.get_instance_id()]:
				struck.append("%s at %.0f m/s" % [names[i], info.relative_speed_mps])
	assert_eq(struck, [] as Array[String], "no ram of either freighter")
	assert_eq(traffic.state_of(skylark), &"leave", "the Skylark is still the run's ship leaving")


# How far a ship is from the station's frame and drum, as the core's volumes have them.
static func _skin(core: Object, station: Station, c: Combatant) -> float:
	var at: Vector3 = c.ship.global_position
	return minf(core.surface_distance(station.get_instance_id(), at), core.surface_distance(station.drum_body.get_instance_id(), at))


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func _describe(c: Combatant) -> Dictionary:
	var pilot := c.driver.brain as AiPilot if c.driver != null else null
	return pilot.describe() if pilot != null else {}


# A raider with no pilot of its own (a threat that never moves) at `at` (World).
# Whether every ship of `ships` still flying is beyond `range_m` of `raider`.
func _off(raider: Combatant, ships: Array[Combatant], range_m: float) -> bool:
	for c: Combatant in ships:
		if is_instance_valid(c.ship) and c.ship.is_inside_tree() \
				and c.ship.global_position.distance_to(raider.ship.global_position) < range_m:
			return false
	return true


func _raider_at(at: Vector3) -> Combatant:
	main.ensure_free(RAIDER, 1)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "idle"}, main.world.to_universe(at), 1)
	return main.ships.acquire("RAIDER", main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(),
			made["brain"] as PilotBrain, RAIDER)


# The run's place (0..1) `from_station_m` from its first lane point, as `StationTraffic._run_point` spreads it.
static func _along(from_station_m: float, length: float) -> float:
	var ends: float = minf(StationTraffic.RUN_END_M, length * 0.5)
	return (from_station_m - ends) / maxf(length - 2.0 * ends, 1.0)
