extends GutTest
## The door of the Sharlin's bay in play, on the generated ship in the real main scene, whatever leaves its asset has. Shut, the leaves are
## hull to shots, craft and pilots; open they are not there. It opens for a craft that leaves and before one that comes home, stands open
## while anyone uses the lane and shuts 10 s later, never on a craft in the doorway. A hit does not stop it, and it goes with its bay.

const BAY: String = "bay_fore"
const NIAL: StringName = &"minbari_nial"
const IDLE_S: float = 10.0
const FAR_M: float = 15000.0
const SPAWN_TICK: int = 3
const START_TICK: int = 60
const SHOTS_TICKS: int = 40

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _threads_backup: Variant = null
var _cap: CapitalShip = null
var _door: PlateDoorNode = null


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_threads_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	_run_at(1)
	_close()
	Settings.set_value(&"perf_threads", _threads_backup)
	DebugConsole.flags.invulnerable = false


func _run_at(faster: int) -> void:
	Engine.physics_ticks_per_second = _rate_backup * faster
	Engine.time_scale = _scale_backup * float(faster)
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, faster)


# The main scene with a Sharlin that holds still `ahead_m` before the player, silent, its hangar sending nobody by itself.
func _open_scene(ahead_m: float = 4500.0) -> void:
	SimClock.reset()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 2
	add_child(main)
	DebugConsole.flags.invulnerable = true
	await _until(SPAWN_TICK)
	var rest: Vector3 = main.world.rest_velocity()
	_cap = CapitalShip.create(&"minbari_sharlin", &"minbari", "Sharlin", rest)
	assert_not_null(_cap, "the Sharlin is generated (scripts/gen_assets.sh)")
	main.world.spawn(_cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * ahead_m), main.ship.global_basis)
	_cap.set_course(-main.ship.global_basis.z, rest)
	_cap.hangar.auto = false
	CapitalGuns.of(main.world).hold(_cap, true)
	CapitalGuns.of(main.world).hold_interceptors(_cap, true)
	CapitalBeams.of(main.world).hold(_cap, true)
	_door = _cap.bay_doors.get(BAY) as PlateDoorNode
	assert_not_null(_door, "its bay has a door of leaves")
	await wait_physics_frames(3)


func _close() -> void:
	if main != null:
		remove_child(main)
		main.free()
		main = null


func _until(tick: int) -> void:
	while SimClock.ticks < tick:
		await get_tree().physics_frame


# Lets `seconds` pass, or until `done`, `watch` called every tick.
func _fly(seconds: float, done: Callable = Callable(), watch: Callable = Callable(), faster: int = 6) -> void:
	_run_at(faster)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if watch.is_valid():
			watch.call()
		if done.is_valid() and bool(done.call()):
			break
	_run_at(1)


func _core() -> Object:
	return SimCore.for_tree(get_tree()).core


func _hull_volumes() -> int:
	return _cap.sections.volumes_of(CapitalSections.HULL).size()


# Where the hull's frame stands, in play or in the tier.
func _pose() -> Transform3D:
	return _core().far_pose(_cap.get_instance_id()) if _cap.is_tier_parked() else _cap.global_transform


# The middle of leaf `i` where it stands now, in the hull's frame.
func _leaf_at(i: int) -> Vector3:
	return _door.solid.volumes()[i].transform.origin


# A Starfury's bolt from 150 m ahead of `at` (a point of the hull's frame) straight at it.
func _shoot(at: Vector3) -> int:
	var pose: Transform3D = _pose()
	var core: Object = _core()
	var bolt: int = core.add_bolt(pose * (at + Vector3.FORWARD * 150.0), TierDirector.flying_velocity(_cap) + pose.basis.z * 1500.0,
			Factions.EARTH_ALLIANCE, 0, SimCore.KIND_BOLT, 0.5, 50.0, Color.WHITE, 255, 3.0, SimClock.now())
	core.set_bolt_hits(bolt, 200)
	return bolt


# How far aft of the leaves' plane each bolt landed (m), and on which section: one at the mouth's middle and one at the middle of each leaf
# where it stands now.
func _hits_of_a_salvo() -> Array:
	var hits: Array = []
	var into_door: Transform3D = BayDoors.frame(_entry()).affine_inverse()
	var taken: Callable = func(info: HitInfo) -> void:
		hits.append([snappedf(-(into_door * (_pose().affine_inverse() * info.point)).z, 0.01), str(info.get_meta(CapitalShip.SECTION_META))])
	_cap.damageable.hit_taken.connect(taken)
	_shoot(BayDoors.frame(_entry()).origin)
	for i: int in _door.solid.volumes().size():
		_shoot(_leaf_at(i))
	for _k: int in SHOTS_TICKS:
		await get_tree().physics_frame
	_cap.damageable.hit_taken.disconnect(taken)
	return hits


# Whether a craft at World point `at` is in the mouth.
func _in_the_mouth(at: Vector3) -> bool:
	var local: Vector3 = BayDoors.frame(_entry()).affine_inverse() * (_cap.global_transform.affine_inverse() * at)
	return absf(local.z) < 14.0 and Vector2(local.x, local.y).length() < 25.0


func _entry() -> Dictionary:
	return BayDoors.doors_of(_cap.hardpoints())[0]


# What of the ship's body a ball of 1 m meets in the mouth's middle and in every leaf's.
func _met_in_the_mouth() -> int:
	var ball := SphereShape3D.new()
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = ball
	var met: int = 0
	for leaf: HitShape in _door.solid._boxes:
		query.transform = _cap.global_transform * Transform3D(Basis.IDENTITY, BayDoors.frame(_entry()).origin.lerp(leaf.transform.origin, 0.5))
		for hit: Dictionary in _cap.get_world_3d().direct_space_state.intersect_shape(query):
			met += 1 if hit["collider"] == _cap else 0
	return met


# --- closed leaves are hull ---------------------------------------------------------------------------------------


func test_shut_its_leaves_stop_shots_and_craft_and_pilots_read_them_as_hull_and_open_they_are_not_there() -> void:
	await _open_scene()
	var leaves: int = _door.plates.size()
	var id: int = _cap.get_instance_id()
	var before: Vector3 = _cap.global_transform * (BayDoors.frame(_entry()).origin + Vector3.FORWARD * 4.0)
	assert_eq(_door.amount, 0.0, "shut on arrival")
	assert_true(_door.opened.visible, "and drawn")
	assert_eq(_core().surface_volume_count(id), _hull_volumes() + leaves, "every leaf a volume of the hull")
	assert_eq(_met_in_the_mouth(), leaves, "a solid mouth for Jolt")
	assert_between(float(_core().surface_distance(id, before)), 2.0, 4.0, "a pilot before the mouth has hull ahead")
	var hits: Array = await _hits_of_a_salvo()
	assert_eq(hits.size(), leaves + 1, "every shot lands")
	for hit: Array in hits:
		assert_between(float(hit[0]), -1.7, 0.5, "on the leaves' faces")
		assert_eq(hit[1], "bay", "and counts for the bay")
	# Half open: what is left of the mouth is shut where the leaves stand, and free between them.
	_door.hold(0.5)
	assert_eq(_core().surface_volume_count(id), _hull_volumes() + leaves)
	hits = await _hits_of_a_salvo()
	assert_eq(hits.filter(func(hit: Array) -> bool: return absf(hit[0]) > 40.0).size(), 1, "one shot goes in between them: %s" % [hits])
	_door.snap(true)
	assert_eq(_core().surface_volume_count(id), _hull_volumes(), "open they are gone")
	assert_eq(_met_in_the_mouth(), 0)
	await wait_physics_frames(2)
	assert_gt(float(_core().surface_distance(id, before)), 8.0, "only the mouth's edge is near")
	assert_false(_door.opened.visible)
	hits = await _hits_of_a_salvo()
	assert_true(hits.size() == 1 and absf(float(hits[0][0])) > 40.0, "a shot flies into the hall: %s" % [hits])
	_door.snap(false)
	assert_eq([_core().surface_volume_count(id), _met_in_the_mouth()], [_hull_volumes() + leaves, leaves], "shut again")


func test_a_craft_that_flies_at_the_shut_door_strikes_it() -> void:
	await _open_scene()
	for speed: float in [60.0, 900.0]:  # the second one nearly a door's depth and its own length a tick
		var craft: Combatant = ShipAssembly.build(load("res://assets/ships/starfury_aurora.tres") as ShipSpec, main.world, main.projectiles,
				{ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE, ShipAssembly.OPT_DISPLAY_NAME: "Stray %.0f" % speed})
		var at: Transform3D = _cap.global_transform * Transform3D(Basis(Vector3.UP, PI), BayDoors.frame(_entry()).origin + Vector3.FORWARD * 100.0)
		main.world.spawn(craft.ship, main.world.to_universe(at.origin), at.basis)
		craft.ship.linear_velocity = _cap.linear_velocity + _cap.global_basis.z * speed
		craft.ship.set_flight_command(FlightCommand.new())
		var struck: Array[String] = []
		craft.damageable.damaged.connect(func(info: HitInfo, _applied: float) -> void: struck.append(String(info.cause)))
		var deepest: Array[float] = [-INF]
		await _fly(300.0 / speed, func() -> bool: return not struck.is_empty(), func() -> void:
			deepest[0] = maxf(deepest[0], (_cap.global_transform.affine_inverse() * craft.ship.global_position).z), 1)
		assert_eq(struck.slice(0, 1), ["ram"] as Array[String], "at %.0f m/s it rams the door" % speed)
		assert_lt(deepest[0], BayDoors.frame(_entry()).origin.z + 0.02 * speed, "and does not get into the hall")
		if is_instance_valid(craft.ship):
			craft.ship.queue_free()
		await wait_physics_frames(2)


func test_shots_at_the_door_as_it_opens_land_alike_with_one_thread_and_six_near_and_far() -> void:
	for ahead_m: float in [4500.0, FAR_M]:
		var runs: Array = []
		for threads: int in [1, 6]:
			Settings.set_value(&"perf_threads", threads)
			await _open_scene(ahead_m)
			await _until(START_TICK)
			assert_eq(_cap.is_tier_parked(), ahead_m == FAR_M)
			var hits: Array = [await _hits_of_a_salvo()]
			for leaf_hit: Array in hits[0]:
				assert_eq(leaf_hit[1], "bay", "%.0f m out, %d threads" % [ahead_m, threads])
			_door.set_open(true)
			for _k: int in 60:
				await get_tree().physics_frame
			hits.append(await _hits_of_a_salvo())
			runs.append(str([hits, _door.amount, _cap.damageable.hull.hp]))
			_close()
			await get_tree().physics_frame
		assert_eq(runs[0], runs[1], "%.0f m out" % ahead_m)


# --- when it opens and shuts --------------------------------------------------------------------------------------


# The door's times while craft fly: when it began to open, stood open, began to shut; and whether a craft was ever at the mouth with it not open.
func _watch(log: Dictionary) -> Callable:
	return func() -> void:
		var h: CapitalHangar = _cap.hangar
		if h.lane_in_use(BAY):
			log["used"] = SimClock.now()
		if _door.is_open() and not bool(log.get("opening", false)):
			log["opened"] = SimClock.now()
		if not _door.is_open() and bool(log.get("opening", false)):
			log["shut"] = SimClock.now()
		log["opening"] = _door.is_open()
		for entry: Dictionary in h.craft_out():
			if _in_the_mouth((entry["ship"] as Ship).global_position) and _door.amount < 1.0:
				log["met"] = int(log.get("met", 0)) + 1


func test_it_opens_for_a_wing_and_before_it_comes_home_and_shuts_ten_seconds_after_the_last_one() -> void:
	await _open_scene()
	var h: CapitalHangar = _cap.hangar
	h.stock_from_loadout()
	h.prepare_pool()
	var first: Array[float] = []
	h.launched.connect(func(_craft: Ship) -> void: first.append(SimClock.now()))
	var log: Dictionary = {}
	var watch: Callable = _watch(log)
	var t0: float = SimClock.now()
	assert_eq(h.launch_wing(), 5)
	await _fly(60.0, func() -> bool: return h.out_count() == 5 and not h.is_launching(), watch)
	assert_eq(h.out_count(), 5)
	assert_lt(float(log["opened"]) - t0, 0.5, "it opens at once")
	assert_false(log.has("shut"), "and stays open for all five")
	var alone: float = first[0] - t0
	await _fly(40.0, func() -> bool: return _door.amount <= 0.0, watch)
	assert_almost_eq(float(log["shut"]) - float(log["used"]), IDLE_S, 0.5, "it shuts ten seconds after the last one is out")
	assert_false(log.has("met"), "nobody met it on the way out")
	# The same with the door standing open already: what the door costs.
	_cap.set_bay_door(BAY, true, true, &"test")
	t0 = SimClock.now()
	first.clear()
	h.launch_wing()
	await _fly(60.0, func() -> bool: return h.out_count() == 10 and not h.is_launching(), watch)
	assert_lt(alone - (first[0] - t0), BayDoors.roll_seconds(_entry()) + 0.6, "nobody waits longer than the door takes")
	_cap.set_bay_door(BAY, false, false, &"test")
	await _fly(40.0, func() -> bool: return _door.amount <= 0.0, watch)
	log.clear()
	assert_eq(h.recall_all(), 10)
	await _fly(600.0, func() -> bool: return h.out_count() == 0, watch, 8)
	assert_eq([h.out_count(), h.recoveries], [0, 10], "all home")
	assert_false(log.has("met"), "it stood open before each of them came")
	await _fly(40.0, func() -> bool: return _door.amount <= 0.0, watch)
	assert_almost_eq(float(log["shut"]) - float(log["used"]), IDLE_S, 0.5, "ten seconds after the last one is home")
	assert_eq(_door.amount, 0.0)


func test_it_shuts_behind_the_player_in_the_hall_and_opens_before_the_launch() -> void:
	await _open_scene()
	assert_eq(main.ship_docks.start_player(_cap.dock, ShipDockPorts.BAY), "")
	var log: Dictionary = {}
	var watch: Callable = func() -> void:
		if _in_the_mouth(main.ship.global_position) and _door.amount < 1.0:
			log["met"] = _door.amount
	await _fly(400.0, func() -> bool: return main.ship_docks.undock_offered(), watch)
	var visit: DockVisit = main.ship_docks.player_visit()
	assert_true(visit != null and visit.state == DockVisit.State.INSIDE, "in the hall")
	assert_eq(_door.amount, 1.0, "it is still open behind the player")
	await _fly(IDLE_S + 5.0, func() -> bool: return _door.amount <= 0.0)
	assert_eq(_door.amount, 0.0, "and shuts")
	for lamp: LightEmitter in _cap.bay_lamps.emitters:
		assert_gt(lamp.energy, 0.0, "the hall stays lit")
	(main.input_source as FakeInputSource).hold(InputAdapter.AUTOTRACK)
	await _fly(20.0, func() -> bool: return visit.state == DockVisit.State.LAUNCHING, watch)
	(main.input_source as FakeInputSource).release_all()
	await _fly(200.0, func() -> bool: return not main.controls_locked(), watch)
	assert_false(main.controls_locked(), "out ahead the controls come back")
	assert_false(log.has("met"), "the player never met the door: %s" % [log])
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0)


func test_it_does_not_shut_on_a_craft_in_the_doorway() -> void:
	await _open_scene()
	_cap.set_bay_door(BAY, true, true)
	_cap.hangar.set_physics_process(true)
	assert_false(_door.is_blocked())
	var stand: Transform3D = _cap.global_transform * Transform3D(Basis.IDENTITY, BayDoors.frame(_entry()).origin)
	var loiter: Callable = func() -> void:
		main.ship.global_transform = stand
		main.ship.linear_velocity = _cap.linear_velocity
	await _fly(IDLE_S + 6.0, Callable(), loiter, 2)
	assert_true(_door.is_blocked())
	assert_eq(_door.amount, 1.0, "it waits")
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0)
	main.ship.global_transform = stand.translated(-_cap.global_basis.z * 400.0)
	await _fly(6.0, func() -> bool: return _door.amount <= 0.0)
	assert_eq(_door.amount, 0.0, "and shuts once the way is free")


# --- damage -------------------------------------------------------------------------------------------------------


func test_a_hit_does_not_stop_it_and_it_goes_with_its_bay_until_the_ship_is_whole_again() -> void:
	await _open_scene()
	var id: int = _cap.get_instance_id()
	var hull: float = _cap.damageable.hull.hp
	_door.set_open(true)
	await wait_physics_frames(20)
	await _hits_of_a_salvo()
	assert_lt(_cap.damageable.hull.hp, hull, "hit as it opens")
	await _fly(4.0, func() -> bool: return _door.amount >= 1.0)
	assert_eq(_door.amount, 1.0, "it opens all the same")
	_door.set_open(false)
	await _fly(4.0, func() -> bool: return _door.amount <= 0.0)
	assert_eq(_door.amount, 0.0, "and shuts")
	var out: ConsoleResult = DebugConsole.registry.execute_tokens(["capital", "damage", "bay", "%d" % ceili((_cap.damage.sections["bay"] as CapitalSection).hp)])
	assert_true(out.ok, out.error)
	assert_true(_cap.damage.bay_lost(BAY), "the bay is shot off")
	assert_true(_door.gone, "its door with it")
	assert_false(_door.opened.visible)
	assert_eq([_core().surface_volume_count(id), _met_in_the_mouth()], [_hull_volumes(), 0], "nothing is left in the mouth")
	_cap.set_bay_door(BAY, false)
	await wait_physics_frames(30)
	assert_eq(_door.amount, 1.0, "and nothing comes back")
	assert_true(_door.is_at_rest(), "nor keeps the hangar at work")
	_cap.damageable.restore()
	assert_false(_door.gone, "whole again")
	assert_eq([_door.amount, _core().surface_volume_count(id)], [0.0, _hull_volumes() + _door.plates.size()], "with its door shut")


func test_a_jump_vortex_shrinks_the_leaves_with_the_ship_and_gives_them_back_as_they_stand() -> void:
	await _open_scene()
	_door.hold(0.5)
	var owner_id: int = _door.solid._owners[0]
	var scale := TransitScale.new(_cap)
	scale.apply(0.5)
	assert_almost_eq(_cap.shape_owner_get_transform(owner_id).basis.x.length(), 0.5, 1e-3)
	_door.snap(false)
	scale.restore()
	assert_true(_cap.shape_owner_get_transform(owner_id).is_equal_approx(Transform3D.IDENTITY), "shut, where it stands now")
	assert_eq(_met_in_the_mouth(), _door.plates.size())
