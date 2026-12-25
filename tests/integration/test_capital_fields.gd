extends GutTest
## Big capital ships and asteroid fields (§22.22): an Omega, a Nova, a Hyperion and a G'Quan on orders fly through a seeded field
## as dense as the game's between its rocks, an Omega goes in after an enemy inside, and round a field too dense for it whole; none
## rams a rock (`capital_brain::bends`, `gaps` and `fields` in the native core).

const SPEED_UP: float = 8.0
## The field: as thick as the escort mission's and as dense as the densest the game has, wide enough for four lanes far apart; and one
## too dense for an Omega or a G'Quan.
const FIELD := {"size": Vector3(24000.0, 3000.0, 6000.0), "count": 300, "radius_m": Vector2(10.0, 150.0), "min_gap_m": 200.0,
		"lane_m": 0.0}
const DENSE_ROCKS: int = 1400
const FIELD_AT := Vector3(0.0, 0.0, -13000.0)
const LANES: Dictionary[StringName, Vector3] = {&"ea_omega": Vector3(-7500.0, 200.0, 0.0), &"ea_nova": Vector3(-2500.0, -300.0, 0.0),
		&"ea_hyperion": Vector3(2500.0, 0.0, 0.0), &"narn_gquan": Vector3(7500.0, 100.0, 0.0)}
const DENSE_LANES: Dictionary[StringName, Vector3] = {&"ea_omega": Vector3(-6000.0, 200.0, 0.0), &"narn_gquan": Vector3(6000.0, 100.0, 0.0)}
## Places in the middle of the field, for ships that find themselves there.
const INSIDE: Dictionary[StringName, Vector3] = {&"ea_omega": Vector3(-7500.0, 200.0, -12000.0), &"ea_nova": Vector3(-2500.0, -300.0, -12000.0),
		&"ea_hyperion": Vector3(2500.0, 0.0, -12000.0), &"narn_gquan": Vector3(7500.0, 100.0, -12000.0)}
## An enemy that lies still in the far half of the field, and how long an Omega gets to come within reach of it, s.
const FOE_AT := Vector3(0.0, 0.0, -15000.0)
const CHASE_S: float = 300.0
## The hulls' half sizes, m, and the room a ship has round it where it starts.
const HALF: Dictionary[StringName, Vector3] = {&"ea_omega": Vector3(136.0, 300.0, 857.0), &"ea_nova": Vector3(138.0, 216.0, 727.0),
		&"ea_hyperion": Vector3(154.0, 170.0, 594.0), &"narn_gquan": Vector3(418.0, 84.0, 633.0)}
const START_ROOM_M: float = 150.0
const RUN_MPS: float = 60.0
const FAR_Z: float = -17500.0
## How much longer than flying straight on a way through the field may take.
const LONGER: float = 1.1
const MOST_S: float = 600.0
## Two ships short of the field and two inside it, for the runs with one thread, six and the delayed step.
const THREAD_STARTS: Dictionary[StringName, Vector3] = {&"ea_omega": Vector3(-7500.0, 200.0, -8200.0),
		&"ea_nova": Vector3(-2500.0, -300.0, -8200.0), &"ea_hyperion": Vector3(2500.0, 0.0, -12000.0), &"narn_gquan": Vector3(7500.0, 100.0, -12000.0)}
const THREAD_TICKS: int = 1200
## Dense enough that every one has rocks to steer round.
const THREAD_ROCKS: int = 600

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
func _start(seed_value: int, rams: Dictionary, count: int = int(FIELD["count"])) -> void:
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
	entry["count"] = count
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
func _ship(type: StringName, at: Vector3, mps: float = RUN_MPS, faction: StringName = Factions.EARTH_ALLIANCE) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, String(type), rest + Vector3.FORWARD * mps)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + at), Basis.IDENTITY)
	cap.damageable.invulnerable = true
	cap.set_course(Vector3.FORWARD, rest + Vector3.FORWARD * RUN_MPS)
	return cap


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)


# How far into the field's box `cap`'s middle is, m (negative outside).
func _depth(cap: CapitalShip, origin: Vector3) -> float:
	var off: Vector3 = (cap.global_position - origin - FIELD_AT).abs() - 0.5 * (FIELD["size"] as Vector3)
	return -off[off.max_axis_index()]


# Ships from `lanes`, at `mps` as they start, ordered across the field of `seed_value` with `count` rocks: none rams one and all are past
# it in time. By hull how deep into the field each came, m, and when it was past it, s.
func _crossing(seed_value: int, lanes: Dictionary[StringName, Vector3] = LANES, mps: float = RUN_MPS, count: int = int(FIELD["count"])) -> Dictionary:
	var rams: Dictionary = {}
	await _start(seed_value, rams, count)
	var origin: Vector3 = main.ship.global_position
	var caps: Array[CapitalShip] = []
	for type: StringName in lanes:
		caps.append(_ship(type, _free(type, lanes[type]), mps))
	_fast()
	var t0: float = SimClock.now()
	var past: Dictionary = {}
	var depth: Dictionary = {}
	while SimClock.now() - t0 < MOST_S and past.size() < caps.size():
		await get_tree().physics_frame
		for cap: CapitalShip in caps:
			depth[cap.type_id] = maxf(float(depth.get(cap.type_id, -INF)), _depth(cap, origin))
			if not past.has(cap.type_id) and (cap.global_position - origin).z < FAR_Z:
				past[cap.type_id] = SimClock.now() - t0
	_normal_speed()
	for cap: CapitalShip in caps:
		var hits: int = int(rams.get(cap.get_instance_id(), 0))
		gut.p("seed %d %s: %d rams, past it after %.0f s, %.0f m into it, at %s" % [seed_value, cap.type_id, hits, past.get(cap.type_id, -1.0),
				depth[cap.type_id], (cap.global_position - origin).snappedf(1.0)])
		assert_eq(hits, 0, "%s rams no rock in field %d" % [cap.type_id, seed_value])
		assert_true(past.has(cap.type_id), "%s reaches the far side of field %d" % [cap.type_id, seed_value])
	await _stop()
	return {"depth": depth, "past": past}


# Across a field as dense as the game's: through it, well inside, in little more than the time straight on takes.
func _through(seed_value: int) -> void:
	var flown: Dictionary = await _crossing(seed_value)
	for type: StringName in LANES:
		assert_gt(float(flown["depth"][type]), 500.0, "%s flies through field %d, not over it" % [type, seed_value])
		assert_lt(float(flown["past"].get(type, INF)), LONGER * -FAR_Z / RUN_MPS, "%s loses little time in field %d" % [type, seed_value])


func test_big_hulls_fly_through_a_field_between_its_rocks_seed_1() -> void:
	await _through(1)


func test_big_hulls_fly_through_a_field_between_its_rocks_seed_2() -> void:
	await _through(2)


func test_big_hulls_fly_through_a_field_between_its_rocks_seed_3() -> void:
	await _through(3)


func test_big_hulls_go_round_a_field_too_dense_for_them() -> void:
	var flown: Dictionary = await _crossing(1, DENSE_LANES, RUN_MPS, DENSE_ROCKS)
	for type: StringName in DENSE_LANES:
		assert_lt(float(flown["depth"][type]), 0.0, "%s stays out of it" % type)


func test_big_hulls_inside_a_field_find_their_way_out_seed_1() -> void:
	await _crossing(1, INSIDE)


func test_big_hulls_inside_a_field_find_their_way_out_seed_2() -> void:
	await _crossing(2, INSIDE)


func test_big_hulls_inside_a_field_find_their_way_out_seed_3() -> void:
	await _crossing(3, INSIDE, 0.5 * RUN_MPS)


func test_an_omega_goes_into_a_field_after_an_enemy_inside() -> void:
	var rams: Dictionary = {}
	await _start(1, rams)
	var origin: Vector3 = main.ship.global_position
	var rest: Vector3 = main.world.rest_velocity()
	var foe: CapitalShip = _ship(&"ea_nova", _free(&"ea_nova", FOE_AT), 0.0, Factions.RAIDERS)
	foe.set_course(Vector3.FORWARD, rest, true)
	var cap: CapitalShip = _ship(&"ea_omega", Vector3(0.0, 0.0, -2000.0), RUN_MPS)
	cap.release_helm()
	_fast()
	var t0: float = SimClock.now()
	var depth: float = -INF
	while SimClock.now() - t0 < CHASE_S:
		await get_tree().physics_frame
		depth = maxf(depth, _depth(cap, origin))
	_normal_speed()
	var hits: int = int(rams.get(cap.get_instance_id(), 0))
	gut.p("%d rams, %.0f m into the field, %.0f m from its enemy" % [hits, depth, cap.global_position.distance_to(foe.global_position)])
	assert_eq(hits, 0, "it rams no rock")
	assert_gt(depth, 0.0, "it goes in")
	await _stop()


# THREAD_TICKS ticks of ships at a field with `threads` and `step`: the brains' digest and the ships' places each tick, and the ticks
# each spent on a detour.
func _threads_run(threads: int, step: StringName) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	await _start(1, {}, THREAD_ROCKS)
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
