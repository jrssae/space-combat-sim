extends GutTest
## Capital ships steer round stations (`capital_brain/stations.rs`, §22.24): a Nova in a fight with Starfuries beside Babylon 5
## never rams it, capitals of three sizes on a course through the station pass it with room, and their ways are tick for tick
## the same with 1 and 6 threads and between the threaded step and the delayed one.

const SPEED_UP: float = 8.0
const FIGHT_S: float = 200.0
const FURIES: int = 12
## A course straight through the station, from this far off its middle, m, and the share of a ship's own radius it keeps free.
const COURSE_FROM_M: float = 7000.0
const COURSE_MPS: float = 60.0
const ROOM_SHARE: float = 0.7
const TICKS: int = 1500

var _backup: Dictionary = {}
var _engine: Array = []


func before_each() -> void:
	CapitalHangar.stocked_on_spawn = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	for key: StringName in [&"perf_threads", &"sim_step", &"tier_radius_m"]:
		_backup[key] = Settings.get_value(key)
	Settings.set_value(&"tier_radius_m", 0.0)
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]


# The free-flight game with Babylon 5 at the World's origin and nobody else in it, or null without the station's asset.
func _start(seed_value: int, rams: Dictionary) -> Main:
	get_tree().paused = false
	var main: Main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = seed_value
	main.waves_auto_start = false
	add_child(main)
	await wait_physics_frames(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	main.combatant.damageable.invulnerable = true
	main.rams.ram_resolved.connect(func(info: HitInfo) -> void:
		for id: int in [info.target_id, info.shooter_id]:
			rams[id] = int(rams.get(id, 0)) + 1)
	return main


func _stop(main: Main) -> void:
	main.queue_free()
	await wait_physics_frames(2)


func _station() -> Station:
	var found: Array[Node] = get_tree().root.find_children("*", "Station", true, false)
	return found[0] as Station if not found.is_empty() else null


func _capital(main: Main, type: StringName, faction: StringName, at: Vector3, bow: Vector3, speed: float) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s 1" % type, rest + bow * speed)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	main.world.spawn(cap, main.world.to_universe(at), Basis.looking_at(bow))
	cap.damageable.invulnerable = true
	return cap


# A hostile Nova and a dozen Starfuries that fight it, between it and the station: how often it rammed, and how near it came.
func _nova_against_furies(seed_value: int) -> void:
	var rams: Dictionary = {}
	var main: Main = await _start(seed_value, rams)
	var station: Station = _station()
	if station == null:
		await _stop(main)
		pending("the babylon5_station_ref asset is not generated")
		return
	var from: Vector3 = Vector3(1.0, 0.1 * seed_value, 0.2 * seed_value).normalized()
	var at: Vector3 = station.global_position + from * 6400.0
	var nova: CapitalShip = _capital(main, &"ea_nova", Factions.RAIDERS, at, -from, 40.0)
	main.ensure_free(ShipPool.ALLY_TYPE, FURIES)
	for k: int in FURIES:
		var here: UniversePos = main.world.to_universe(at - from * 3500.0 + Vector3(0.0, 120.0 * (k % 4), 150.0 * (k / 4)))
		var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, here, hash([k, seed_value]))
		assert_true(bool(made["ok"]), str(made.get("error", "")))
		var fury: Combatant = main.ships.acquire("ALPHA %d" % (k + 1), here, Basis.looking_at(from), main.world.rest_velocity(),
				made["brain"] as PilotBrain, ShipPool.ALLY_TYPE)
		fury.damageable.invulnerable = true
	var least: float = INF
	var next: float = 0.0
	while SimClock.now() < FIGHT_S:
		await get_tree().physics_frame
		if SimClock.now() >= next:
			next += 10.0
			least = minf(least, nova.global_position.distance_to(station.global_position))
	gut.p("seed %d: %d rams, nearest %.0f m from the middle" % [seed_value, rams.get(nova.get_instance_id(), 0), least])
	assert_eq(int(rams.get(nova.get_instance_id(), 0)), 0, "no ram in seed %d" % seed_value)
	await _stop(main)


func test_a_nova_fights_starfuries_beside_babylon_5_without_a_ram_seed_1() -> void:
	await _nova_against_furies(1)


func test_a_nova_fights_starfuries_beside_babylon_5_without_a_ram_seed_2() -> void:
	await _nova_against_furies(2)


func test_a_nova_fights_starfuries_beside_babylon_5_without_a_ram_seed_3() -> void:
	await _nova_against_furies(3)


# `type` on a course straight through the station's middle: it passes with room and flies on along its course.
func _passes(type: StringName) -> void:
	var rams: Dictionary = {}
	var main: Main = await _start(1, rams)
	var station: Station = _station()
	if station == null:
		await _stop(main)
		pending("the babylon5_station_ref asset is not generated")
		return
	var side: Vector3 = station.global_basis.x.normalized()
	var cap: CapitalShip = _capital(main, type, Factions.EARTH_ALLIANCE, station.global_position + side * COURSE_FROM_M, -side, COURSE_MPS)
	cap.set_course(-side, main.world.rest_velocity() - side * COURSE_MPS)
	var ball := SphereShape3D.new()
	ball.radius = ROOM_SHARE * cap.half_extents().length()
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = ball
	query.collision_mask = 0xFFFFFFFF
	query.exclude = [cap.get_rid()] + cap.rotors.map(func(r: CapitalRotor) -> RID: return r.get_rid())
	var detoured: bool = false
	var too_near: int = 0
	var tick: int = 0
	while SimClock.now() < 400.0 and (cap.global_position - station.global_position).dot(side) > -3500.0:
		await get_tree().physics_frame
		detoured = detoured or bool(cap.helm_state().get("detour", false))
		tick += 1
		if tick % 30 == 0:
			query.transform.origin = cap.global_position
			for hit: Dictionary in cap.get_world_3d().direct_space_state.intersect_shape(query, 8):
				too_near += 1 if hit["collider"] == station or station.is_ancestor_of(hit["collider"]) else 0
	gut.p("%s past it after %.0f s, %s from its middle, near it %d times" % [type, SimClock.now(), (cap.global_position - station.global_position).snappedf(1.0), too_near])
	assert_eq(too_near, 0, "%s keeps %.0f m from it" % [type, ball.radius])
	assert_true(detoured, "%s steers round it" % type)
	assert_eq(int(rams.get(cap.get_instance_id(), 0)), 0, "%s rams nothing" % type)
	assert_lt((cap.global_position - station.global_position).dot(side), -3400.0, "%s is past it" % type)
	await _stop(main)


func test_a_small_capital_passes_babylon_5_with_room() -> void:
	await _passes(&"raider_strike_carrier")


func test_a_middling_capital_passes_babylon_5_with_room() -> void:
	await _passes(&"ea_nova")


func test_a_big_capital_passes_babylon_5_with_room() -> void:
	await _passes(&"ea_omega")


# A Nova and a strike carrier on courses through Babylon 5, with `threads` threads on the `step` sim step: every tick's capital
# digest, and how many ticks either flew a detour.
func _threads_run(threads: int, step: StringName) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	Factions.reset()
	ContactScan.invalidate()
	await get_tree().process_frame
	await get_tree().physics_frame
	SimClock.reset()
	var made: SubViewport = SeededBattle.space(self)
	var world := made.get_node("World") as WorldFrame
	var station := Station.new()
	station.name = "Station"
	if not station.build():
		station.free()
		made.queue_free()
		return {}
	world.spawn(station, world.to_universe(Vector3.ZERO))
	var side: Vector3 = station.global_basis.x.normalized()
	var caps: Array[CapitalShip] = []
	for k: int in 2:
		var type: StringName = [&"ea_nova", &"raider_strike_carrier"][k]
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), -side * COURSE_MPS)
		world.spawn(cap, world.to_universe(side * 3500.0 + station.global_basis.z * 900.0 * k), Basis.looking_at(-side))
		caps.append(cap)
	var sim: SimCore = SimCore.attach(world)
	for cap: CapitalShip in caps:
		cap.set_course(-side, -side * COURSE_MPS)
	var digests := PackedInt64Array()
	var detours: int = 0
	for t: int in TICKS:
		await get_tree().physics_frame
		digests.append(int(sim.core.capital_digest()))
		for cap: CapitalShip in caps:
			detours += 1 if bool(cap.helm_state().get("detour", false)) else 0
	made.queue_free()
	await get_tree().physics_frame
	return {"digests": digests, "detours": detours}


func test_their_ways_are_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _threads_run(1, &"threaded")
	if one.is_empty():
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_gt(int(one["detours"]), 0, "they flew detours")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _threads_run(other[0], other[1])
		assert_eq(SeededBattle.first_difference(one["digests"], again["digests"]), -1, "every helm alike each tick (%s)" % str(other))
