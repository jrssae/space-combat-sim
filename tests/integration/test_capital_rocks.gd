extends GutTest
## Capital ships steer round rocks (Q148, §22.21): five raider strike carriers, on orders to run straight across a seeded belt
## at their fleeing speed, reach its far side with no rock rammed. Their helms fly the detour their brains bend round each
## rock ahead (`capital_brain::rocks` in the native core), the same byte for byte with one thread and six and on the delayed
## step (§17.13).

const TYPE: StringName = &"raider_strike_carrier"
const SPEED_UP: float = 4.0
## The belt: a box as thick as the escort mission's fields and denser than the densest of them, from a fixed seed.
const BELT := {"size": Vector3(9000.0, 3000.0, 6000.0), "count": 320, "seed": 13, "radius_m": Vector2(10.0, 150.0),
		"min_gap_m": 200.0, "lane_m": 0.0}
## Where the belt's centre lies from the player, and where the carriers start (each its own lane across it), m.
const BELT_AT := Vector3(0.0, 0.0, -9000.0)
const STARTS: Array[Vector3] = [Vector3(-3600.0, 0.0, -4000.0), Vector3(-1800.0, 600.0, -4000.0), Vector3(0.0, -300.0, -4000.0),
		Vector3(1800.0, 300.0, -4000.0), Vector3(3600.0, -600.0, -4000.0)]
## Their run: the raid's fleeing speed along -z until past the belt's far side.
const RUN_MPS: float = 60.0
const FAR_Z: float = -12500.0
## The threads run: two carriers from the belt's near edge, this many ticks.
const THREAD_STARTS: Array[Vector3] = [Vector3(-1800.0, 600.0, -5600.0), Vector3(1800.0, 300.0, -5600.0)]
const THREAD_TICKS: int = 1200

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _radius_backup: float = 10000.0
var _threads_backup: Variant = null
var _step_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_radius_backup = float(Settings.get_value(&"tier_radius_m"))
	_threads_backup = Settings.get_value(&"perf_threads")
	_step_backup = Settings.get_value(&"sim_step")
	# The whole run stays near the player: in Jolt, among the live rocks.
	Settings.set_value(&"tier_radius_m", 50000.0)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	Settings.set_value(&"tier_radius_m", _radius_backup)
	Settings.set_value(&"perf_threads", _threads_backup)
	Settings.set_value(&"sim_step", _step_backup)
	DebugConsole.flags.invulnerable = false


# The free-flight main scene, headless.
func _start() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	add_child(main)
	await wait_physics_frames(2)


func _stop() -> void:
	main.queue_free()
	await wait_physics_frames(2)


# Strike carriers at `starts` from the player, on orders along -z at the run's speed.
func _carriers(starts: Array[Vector3]) -> Array[CapitalShip]:
	var origin: Vector3 = main.ship.global_position
	var rest: Vector3 = main.world.rest_velocity()
	var caps: Array[CapitalShip] = []
	for i: int in starts.size():
		var cap: CapitalShip = CapitalShip.create(TYPE, Factions.RAIDERS, "CROSSER %d" % (i + 1), rest + Vector3(0.0, 0.0, -RUN_MPS))
		assert_not_null(cap, "the strike carrier is generated (scripts/gen_assets.sh)")
		main.world.spawn(cap, main.world.to_universe(origin + starts[i]), Basis.IDENTITY)
		caps.append(cap)
	await wait_physics_frames(2)
	for cap: CapitalShip in caps:
		cap.set_course(Vector3.FORWARD, rest + Vector3(0.0, 0.0, -RUN_MPS))
	return caps


# The belt, laid out and built as the scenario loader builds one.
func _belt(at: Vector3) -> AsteroidBelt:
	var belt := AsteroidBelt.new()
	main.world.spawn(belt, main.world.to_universe(at))
	belt.add_to_group(WorldFrame.ANCHORED_GROUP)
	var layout: BeltLayout = BeltLayout.place(BELT, maxi(AsteroidBelt.shapes().size(), 1))
	belt.build(layout, main.world.get_world_3d().space, main.world)
	main.world.rebased.connect(belt.on_rebased)
	main.world.drifted.connect(belt.on_rebased)
	return belt


func test_strike_carriers_cross_a_seeded_belt_without_a_rock_ram() -> void:
	await _start()
	var origin: Vector3 = main.ship.global_position
	_belt(origin + BELT_AT)
	var caps: Array[CapitalShip] = await _carriers(STARTS)
	var rams: Dictionary[int, int] = {}
	for cap: CapitalShip in caps:
		rams[cap.get_instance_id()] = 0
	main.rams.ram_resolved.connect(func(info: HitInfo) -> void:
		for id: int in [info.target_id, info.shooter_id]:
			if rams.has(id):
				rams[id] += 1)
	var detoured: Dictionary[int, bool] = {}
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < 260.0:
		await get_tree().physics_frame
		var all_past: bool = true
		for cap: CapitalShip in caps:
			if bool(cap.helm_state().get("detour", false)):
				detoured[cap.get_instance_id()] = true
			all_past = all_past and (cap.global_position - origin).z < FAR_Z
		if all_past:
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	var rammed: int = 0
	for cap: CapitalShip in caps:
		var id: int = cap.get_instance_id()
		var at: Vector3 = cap.global_position - origin
		gut.p("%s: at %s, %d rams, detoured %s" % [cap.targetable.display_name, at, rams[id], detoured.get(id, false)])
		assert_lt(at.z, FAR_Z, "%s reached the belt's far side" % cap.targetable.display_name)
		rammed += rams[id]
	assert_eq(rammed, 0, "no carrier rammed a rock")
	assert_gt(detoured.size(), 0, "and the belt was dense enough to make them steer")
	await _stop()


func test_their_detours_are_the_same_with_one_thread_six_and_the_delayed_step() -> void:
	var one: Dictionary = await _threads_run(1, &"threaded")
	var six: Dictionary = await _threads_run(6, &"threaded")
	var delayed: Dictionary = await _threads_run(6, &"delayed")
	assert_gt(int(one["detour_ticks"]), 0, "they flew detours")
	for other: Dictionary in [six, delayed]:
		assert_eq(_first_difference(one["brains"], other["brains"]), -1, "every helm and detour alike each tick (%s)" % other["label"])
		assert_eq(_first_difference(one["places"], other["places"]), -1, "every carrier's place alike each tick (%s)" % other["label"])


func _first_difference(a: Array, b: Array) -> int:
	if a.size() != b.size():
		return mini(a.size(), b.size())
	for i: int in a.size():
		if a[i] != b[i]:
			return i
	return -1


# Two carriers into the belt with `threads` threads on the `step` sim step: each tick the capitals' digest (helms and detours
# included) and a hash of their places, and how many ticks any flew a detour. Reports the brain's cost a think.
func _threads_run(threads: int, step: StringName) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	await _start()
	_belt(main.ship.global_position + BELT_AT)
	var caps: Array[CapitalShip] = await _carriers(THREAD_STARTS)
	var sim: SimCore = SimCore.for_tree(get_tree())
	var start: PackedInt64Array = sim.core.capital_readouts()
	var brains: Array[int] = []
	var places: Array[int] = []
	var detour_ticks: int = 0
	for t: int in THREAD_TICKS:
		await get_tree().physics_frame
		brains.append(int(sim.core.capital_digest()))
		var text: String = ""
		var any: bool = false
		for cap: CapitalShip in caps:
			text += str(cap.global_position) + str(cap.global_basis)
			any = any or bool(cap.helm_state().get("detour", false))
		places.append(text.hash())
		detour_ticks += 1 if any else 0
	var end: PackedInt64Array = sim.core.capital_readouts()
	var thinks: int = int(end[3] - start[3])
	gut.p("%d threads, %s: %d ticks on a detour; brain %.2f us a think" % [threads, step, detour_ticks,
			float(end[4] - start[4]) / 1000.0 / maxf(thinks, 1)])
	await _stop()
	return {"brains": brains, "places": places, "detour_ticks": detour_ticks, "label": "%d threads, %s" % [threads, step]}
