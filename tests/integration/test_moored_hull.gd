extends GutTest
## A hull of the capital framework as a station (`Mooring`), in the real main scene: an Omega's hull whose loadout is made to say `moored`,
## in Narn service. It is tied to the World's anchor, a station to the core and to the sensors, with no helm and no brain; its guns and
## beams never fire first, answer the side that hits it, and never fire into its berths.

const HULL: StringName = &"ea_omega"
const FAR_M: float = 60000.0  # off the player and Babylon 5
const AWAY_M: float = 2500.0
const SPEED_UP: float = 4.0

var main: Main
var _rate: int = 60
var _scale: float = 1.0
var _steps: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate = Engine.physics_ticks_per_second
	_scale = Engine.time_scale
	_steps = Engine.max_physics_steps_per_frame
	CapitalData.reload()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	add_child_autofree(main)
	await wait_physics_frames(2)


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate
	Engine.time_scale = _scale
	Engine.max_physics_steps_per_frame = _steps
	CapitalData.reload()


func _place(ahead_m: float, side_m: float) -> UniversePos:
	return main.world.to_universe(Vector3(side_m, FAR_M, -ahead_m))


# The station, with `berths` at its docks.
func _station(berths: Array = []) -> CapitalShip:
	var entry: Dictionary = CapitalData.hull_entry(String(HULL))
	entry["moored"] = true
	entry["berths"] = berths
	var cap: CapitalShip = CapitalShip.create(HULL, &"narn", "HARBOR", Vector3(30.0, 0.0, 0.0))
	entry.erase("moored")
	entry.erase("berths")
	assert_not_null(cap, "%s is generated" % HULL)
	if cap != null:
		main.world.spawn(cap, _place(0.0, 0.0))
	return cap


# A raider hull abeam of it that holds still and fires at nothing.
func _enemy(side_m: float) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(HULL, &"raiders", "VISITOR", main.world.rest_velocity())
	main.world.spawn(cap, _place(0.0, side_m))
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	CapitalBeams.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold_interceptors(cap, true)
	return cap


func _fly(seconds: float) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = _rate
	Engine.time_scale = _scale
	Engine.max_physics_steps_per_frame = _steps


func _hit_by(victim: CapitalShip, shooter: CapitalShip) -> void:
	SimCore.current().core.note_attackers(PackedInt64Array([victim.get_instance_id()]), PackedInt64Array([shooter.get_instance_id()]), SimClock.now())


func test_it_is_a_station_tied_to_the_anchor_with_nobody_at_the_helm() -> void:
	var post: CapitalShip = _station()
	if post == null:
		return
	await wait_physics_frames(4)
	assert_not_null(post.mooring)
	assert_false(CapitalFlight.of(main.world).ships().has(post))
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	assert_true(brains == null or not brains.ships().has(post))
	var info: TargetInfo = post.targetable.to_target_info()
	assert_true(info.station)
	assert_eq(info.velocity, main.world.anchored_velocity(), "its own velocity is the anchor's")
	var at: UniversePos = main.world.to_universe(post.global_position)
	post.set_course(Vector3.RIGHT, Vector3(500.0, 0.0, 0.0))
	post.apply_central_impulse(Vector3(1.0e12, 0.0, 0.0))
	main.world.auto_boost_speed_mps = 0.0
	main.world.boost(Vector3(0.0, 0.0, 400.0))
	await wait_physics_frames(30)
	assert_almost_eq(at.offset_to(main.world.to_universe(post.global_position)).length(), 0.0, 1.0, "it stays at its place whatever pushes it and however the frame flies")
	assert_gt(main.world.anchored_velocity().length(), 300.0, "the frame left the anchor")
	assert_almost_eq(post.targetable.get_target_velocity(), main.world.anchored_velocity(), Vector3.ONE * 0.01)
	assert_true(_console("capital list").contains("HARBOR"), "the console finds it")


func _console(line: String) -> String:
	return str(DebugConsole.registry.execute(line).map(func(r: ConsoleResult) -> Variant: return r.lines))


func test_it_never_fires_first_and_answers_the_side_that_hit_it() -> void:
	var post: CapitalShip = _station()
	var visitor: CapitalShip = _enemy(AWAY_M)
	if post == null:
		return
	await _fly(6.0)
	assert_eq(visitor.damageable.hull.fraction(), 1.0, "nobody fired")
	assert_true(post.mooring.free_sides().is_empty())
	_hit_by(post, visitor)
	await _fly(15.0)
	assert_eq(post.mooring.free_sides(), PackedStringArray(["raiders"]))
	assert_lt(visitor.damageable.hull.fraction(), 1.0, "its guns and beams answer")


func test_no_shot_goes_into_a_berth_though_an_enemy_lies_there() -> void:
	var berth: Dictionary = {"at": [AWAY_M, 0.0, 0.0], "out": [1.0, 0.0, 0.0], "up": [0.0, 1.0, 0.0], "half_m": [900.0, 1500.0, 500.0]}
	var post: CapitalShip = _station([berth])
	var visitor: CapitalShip = _enemy(AWAY_M)
	if post == null:
		return
	await wait_physics_frames(4)
	assert_eq(post.mooring.berths.size(), 12)
	_hit_by(post, visitor)
	await _fly(12.0)
	assert_eq(post.mooring.free_sides(), PackedStringArray(["raiders"]), "it would fire")
	assert_eq(visitor.damageable.hull.fraction(), 1.0, "but not into the berth")
