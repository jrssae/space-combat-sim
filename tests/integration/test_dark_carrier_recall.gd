extends GutTest
## A carrier that goes dark while a fighter is drawn in: one already between the walls of the hall finishes docking, one still outside is let
## go there. None is left lying in the hall.

const SPEED_UP: float = 4.0

var main: Main
var _engine: Array = []


func before_each() -> void:
	get_tree().paused = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)


func after_each() -> void:
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]
	DebugConsole.flags.invulnerable = false


func _until(done: Callable, limit_s: float) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


# How far the craft's middle is outside the mouth of the bay that takes it, m; less than 0 inside.
func _outside_m(h: CapitalHangar, craft: Ship, index: int) -> float:
	var off: Vector3 = h.carrier().global_transform.affine_inverse() * craft.global_position - h.cradles.positions[index]
	return off.dot(h.cradles.out_axes[index]) - h.cradles.launch_m[index] + float(h.options.get("clear_m", HangarRules.DEFAULTS["clear_m"]))


func test_a_fighter_already_in_the_hall_docks_and_one_outside_is_let_go(left_m: float = use_parameters([0.0, 40.0])) -> void:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "HYPERION", rest)
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 2500.0), Basis.IDENTITY)
	cap.set_course(Vector3.ZERO, rest)
	var h: CapitalHangar = cap.hangar
	h.auto = false
	h.prepare_pool()
	assert_eq(h.launch(&"starfury_ally", 1), 1)
	var out: bool = await _until(func() -> bool: return h.out_count() == 1 and not h.is_launching(), 40.0)
	assert_true(out, "it is out")
	if not out:
		return
	var craft: Ship = h.craft_out()[0]["ship"]
	h.recall_all()
	var lane: Array[int] = [-1]
	var drawn: Callable = func() -> bool:
		if not h.held_ships().has(craft):
			return false
		var entry: Dictionary = h._held[craft.get_instance_id()]
		lane[0] = entry["cradle"]
		return bool(entry["returning"]) and not bool(entry["flying"]) and _outside_m(h, craft, entry["cradle"]) < left_m
	assert_true(await _until(drawn, 200.0), "it is drawn in")
	assert_true(cap.scuttle())
	await _until(func() -> bool: return false, 1.0)
	if left_m > 0.0:
		assert_false(h.held_ships().has(craft), "let go before the mouth")
		await _until(func() -> bool: return false, 15.0)
		assert_gt(_outside_m(h, craft, lane[0]), 20.0, "it stays out of the hall")
		assert_false(craft.clamped, "in its pilot's hands")
		return
	assert_true(await _until(func() -> bool: return h.recoveries == 1, 60.0), "it finishes docking")
	assert_eq(h.out_count(), 0)
