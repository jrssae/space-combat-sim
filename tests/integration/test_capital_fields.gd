extends GutTest
## Big capital ships and asteroid fields (§22.22): an Omega, a Nova and a Hyperion on orders whose straight line crosses a
## seeded field go round it whole and reach its far side with no rock rammed (`capital_brain::fields` in the native core).

const SPEED_UP: float = 8.0
## The field: as thick as the escort mission's and denser than the densest of them, wide enough for three lanes far apart.
const FIELD := {"size": Vector3(24000.0, 3000.0, 6000.0), "count": 850, "radius_m": Vector2(10.0, 150.0), "min_gap_m": 200.0,
		"lane_m": 0.0}
const FIELD_AT := Vector3(0.0, 0.0, -13000.0)
const LANES: Dictionary[StringName, Vector3] = {&"ea_omega": Vector3(-7500.0, 200.0, 0.0), &"ea_nova": Vector3(0.0, -300.0, 0.0),
		&"ea_hyperion": Vector3(7500.0, 0.0, 0.0)}
## Places in the middle of the field, for ships that find themselves there.
const INSIDE: Dictionary[StringName, Vector3] = {&"ea_omega": Vector3(-7500.0, 200.0, -12000.0), &"ea_nova": Vector3(0.0, -300.0, -12000.0),
		&"ea_hyperion": Vector3(7500.0, 0.0, -12000.0)}
## The hulls' half sizes, m, and the room a ship has round it where it starts.
const HALF: Dictionary[StringName, Vector3] = {&"ea_omega": Vector3(136.0, 300.0, 857.0), &"ea_nova": Vector3(138.0, 216.0, 727.0),
		&"ea_hyperion": Vector3(154.0, 170.0, 594.0)}
const START_ROOM_M: float = 150.0
const RUN_MPS: float = 60.0
## Ships that find themselves among the rocks start at half of it: at the whole of it a rock can lie nearer than any of them stops in.
const INSIDE_MPS: float = 30.0
const FAR_Z: float = -17500.0
const MOST_S: float = 600.0
## Two ships short of the field and one inside it, for the runs with one thread, six and the delayed step.
const THREAD_STARTS: Dictionary[StringName, Vector3] = {&"ea_omega": Vector3(-7500.0, 200.0, -8200.0),
		&"ea_nova": Vector3(0.0, -300.0, -8200.0), &"ea_hyperion": Vector3(7500.0, 0.0, -12000.0)}
const THREAD_TICKS: int = 1200

var main: Main
var _backup: Dictionary = {}
var _engine: Array = []


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	for key: StringName in [&"perf_threads", &"sim_step", &"tier_radius_m"]:
		_backup[key] = Settings.get_value(key)
	# The whole run stays near the player: in Jolt, among the live rocks.
	Settings.set_value(&"tier_radius_m", 50000.0)


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])
	_normal_speed()


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]


# The free-flight main scene, headless, with a field of `seed_value` ahead of the player; `rams` counts by hull.
func _start(seed_value: int, rams: Dictionary) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child(main)
	await wait_physics_frames(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	main.combatant.damageable.invulnerable = true
	var belt := AsteroidBelt.new()
	main.world.spawn(belt, main.world.to_universe(main.ship.global_position + FIELD_AT))
	belt.add_to_group(WorldFrame.ANCHORED_GROUP)
	var entry: Dictionary = FIELD.duplicate()
	entry["seed"] = seed_value
	belt.build(BeltLayout.place(entry, maxi(AsteroidBelt.shapes().size(), 1)), main.world.get_world_3d().space, main.world)
	main.world.rebased.connect(belt.on_rebased)
	main.world.drifted.connect(belt.on_rebased)
	main.rams.ram_resolved.connect(func(info: HitInfo) -> void:
		for id: int in [info.target_id, info.shooter_id]:
			rams[id] = int(rams.get(id, 0)) + 1)


func _stop() -> void:
	main.queue_free()
	await wait_physics_frames(2)


# `at`, or the next place beside it where no rock lies against a ship of `type`.
func _free(type: StringName, at: Vector3) -> Vector3:
	for k: int in 20:
		var place: Vector3 = main.ship.global_position + at + Vector3.RIGHT * 100.0 * k
		var clear: bool = true
		for i: int in StaticRows.ids.size():
			var off: Vector3 = ((StaticRows.positions[i] - place).abs() - HALF[type]).max(Vector3.ZERO)
			clear = clear and off.length() > StaticRows.radii[i] + START_ROOM_M
		if clear:
			return at + Vector3.RIGHT * 100.0 * k
	return at


# A ship of `type` at `at` from the player, on orders along -z.
func _ship(type: StringName, at: Vector3, mps: float = RUN_MPS) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), rest + Vector3.FORWARD * mps)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + at), Basis.IDENTITY)
	cap.damageable.invulnerable = true
	cap.set_course(Vector3.FORWARD, rest + Vector3.FORWARD * RUN_MPS)
	return cap


# The three hulls from `lanes`, at `mps` as they start, across the field of `seed_value`: none rams a rock and all are past it in time.
func _crossing(seed_value: int, lanes: Dictionary[StringName, Vector3] = LANES, mps: float = RUN_MPS) -> void:
	var rams: Dictionary = {}
	await _start(seed_value, rams)
	var origin: Vector3 = main.ship.global_position
	var caps: Array[CapitalShip] = []
	for type: StringName in lanes:
		caps.append(_ship(type, _free(type, lanes[type]), mps))
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	var past: Dictionary = {}
	var depth: Dictionary = {}  # how far into the field's box each one's middle came, m (negative: it stayed out)
	while SimClock.now() - t0 < MOST_S and past.size() < caps.size():
		await get_tree().physics_frame
		for cap: CapitalShip in caps:
			var off: Vector3 = (cap.global_position - origin - FIELD_AT).abs() - 0.5 * (FIELD["size"] as Vector3)
			depth[cap] = maxf(float(depth.get(cap, -INF)), -off[off.max_axis_index()])
			if not past.has(cap) and (cap.global_position - origin).z < FAR_Z:
				past[cap] = SimClock.now() - t0
	_normal_speed()
	for cap: CapitalShip in caps:
		var hits: int = int(rams.get(cap.get_instance_id(), 0))
		gut.p("seed %d %s: %d rams, past it after %.0f s, %.0f m into it, at %s" % [seed_value, cap.type_id, hits, past.get(cap, -1.0), depth[cap],
				(cap.global_position - origin).snappedf(1.0)])
		assert_eq(hits, 0, "%s rams no rock in field %d" % [cap.type_id, seed_value])
		if lanes == LANES:
			assert_lt(float(depth[cap]), 0.0, "%s goes round field %d, not through it" % [cap.type_id, seed_value])
		assert_true(past.has(cap), "%s reaches the far side of field %d" % [cap.type_id, seed_value])
	await _stop()


func test_big_hulls_reach_the_far_side_of_a_field_seed_1() -> void:
	await _crossing(1)


func test_big_hulls_reach_the_far_side_of_a_field_seed_2() -> void:
	await _crossing(2)


func test_big_hulls_reach_the_far_side_of_a_field_seed_3() -> void:
	await _crossing(3)


func test_big_hulls_inside_a_field_find_their_way_out_seed_1() -> void:
	await _crossing(1, INSIDE, INSIDE_MPS)


func test_big_hulls_inside_a_field_find_their_way_out_seed_2() -> void:
	await _crossing(2, INSIDE, INSIDE_MPS)


func test_big_hulls_inside_a_field_find_their_way_out_seed_3() -> void:
	await _crossing(3, INSIDE, INSIDE_MPS)


# THREAD_TICKS ticks of ships at a field with `threads` and `step`: the brains' digest and the ships' places each tick, and the ticks
# each spent on a detour.
func _threads_run(threads: int, step: StringName) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	await _start(1, {})
	var caps: Array[CapitalShip] = []
	for type: StringName in THREAD_STARTS:
		caps.append(_ship(type, THREAD_STARTS[type]))
	var sim: SimCore = SimCore.for_tree(get_tree())
	var brains := PackedInt64Array()
	var places := PackedInt64Array()
	var detours: Dictionary = {}
	for t: int in THREAD_TICKS:
		await get_tree().physics_frame
		brains.append(int(sim.core.capital_digest()))
		var text: String = ""
		for cap: CapitalShip in caps:
			text += str(cap.global_position) + str(cap.global_basis)
			if bool(cap.helm_state().get("detour", false)):
				detours[cap.type_id] = int(detours.get(cap.type_id, 0)) + 1
		places.append(text.hash())
	var fields: int = int(sim.core.rock_field_count())
	await _stop()
	return {"brains": brains, "places": places, "detours": detours, "fields": fields}


func test_ships_at_a_field_fly_alike_with_one_thread_and_six_and_on_the_delayed_step() -> void:
	var one: Dictionary = await _threads_run(1, &"threaded")
	gut.p("ticks on a detour: %s" % one["detours"])
	assert_eq(int(one["fields"]), 1, "the core knows the field")
	assert_eq((one["detours"] as Dictionary).size(), THREAD_STARTS.size(), "every one flew a detour")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _threads_run(other[0], other[1])
		assert_eq(SeededBattle.first_difference(one["brains"], again["brains"]), -1, "every helm alike each tick (%s)" % str(other))
		assert_eq(SeededBattle.first_difference(one["places"], again["places"]), -1, "every ship's place alike each tick (%s)" % str(other))
