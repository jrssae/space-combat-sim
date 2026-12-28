extends GutTest
## The station's civilians when their plan changes under way, on the real main scene in free flight: one told to shelter at the
## gate's mouth turns back, and a liner lost while its shuttle is being taken in leaves that shuttle free to fly off.

const SPEED_UP: float = 8.0

var main: Main
var _engine: Array = []


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]


func after_each() -> void:
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]
	ContactScan.invalidate()


func _start() -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.encounters = false
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if main.far_props.station == null or main.gates.gate() == null or not main.traffic.lanes_ready():
		return false
	main.traffic.auto = false
	main.combatant.damageable.invulnerable = true
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	return true


func _until(done: Callable, limit_s: float) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func test_a_freighter_told_to_shelter_on_its_run_in_does_not_leave_by_the_gate() -> void:
	if not await _start():
		pending("the station or the jumpgate is not generated")
		return
	var gate: Jumpgate = main.gates.gate()
	assert_true(_run("traffic freighter saturn_3_freighter near").ok)
	var c: Combatant = main.traffic.last_ship()
	assert_eq(main.traffic.set_shelter(true), 1)
	main.traffic.set_shelter(false)
	assert_eq(main.traffic.state_of(c), &"leave", "bound for the gate")
	c.ship.reset_to(Transform3D(gate.global_basis * Basis(Vector3.UP, PI), gate.global_transform * Vector3(0.0, 0.0, -3200.0)))
	c.ship.linear_velocity = main.world.rest_velocity()
	assert_true(await _until(func() -> bool: return gate.traffic.entry_of(c.ship).has("driver"), 30.0), "the gate lines it up")
	assert_eq(main.traffic.set_shelter(true), 1)
	assert_eq(gate.departing(), 0, "the gate expects it no more")
	var gone: Array[int] = [gate.departed]
	await _until(func() -> bool: return gate.departed > gone[0], 180.0)
	assert_eq(gate.departed, gone[0], "it did not go through")
	assert_eq(main.traffic.state_of(c), &"shelter")
	assert_gt(gate.local_of(c.ship.global_position).length(), 6000.0, "it flies for the station")


func test_a_shuttle_whose_liner_is_lost_as_it_is_taken_in_flies_off(way: String = use_parameters(["disabled", "destroyed"])) -> void:
	if not await _start():
		pending("the station or the jumpgate is not generated")
		return
	var liners: LinerTraffic = main.traffic.liners
	assert_true(_run("traffic liner near 6000").ok)
	var visit: LinerVisit = liners.visits[0]
	var s: Dictionary = visit.shuttles[0]
	assert_true(await _until(func() -> bool: return s["leg"] == LinerVisit.TO_STATION, 120.0), "a shuttle is out: %s" % liners.text())
	var c: Combatant = s["combatant"]
	assert_true(liners.take_home(s["entry"]))
	assert_true(await _until(func() -> bool: return s["leg"] == LinerVisit.BERTHING, 120.0), "called in: %s" % liners.text())
	if way == "disabled":
		assert_true(visit.ship.scuttle())
	else:
		assert_true(visit.ship.damageable.kill())
	assert_true(await _until(func() -> bool: return liners.in_play() == 0, 5.0), "the visit is over")
	await _until(func() -> bool: return false, 20.0)
	gut.p("%s: state %s, hull %s" % [way, main.traffic.state_of(c), c.damageable.hull.fraction()])
	assert_ne(main.traffic.state_of(c), &"home", "it has no home to fly to")
	assert_eq(main.traffic.state_of(c), &"leave", "it leaves as any civilian does")
	assert_eq(visit.ship.hangar.craft_out().size(), 0, "the lost liner takes none out of play with it")


func test_a_shuttle_let_go_by_a_liner_just_disabled_is_flown_to_the_station() -> void:
	if not await _start():
		pending("the station or the jumpgate is not generated")
		return
	var liners: LinerTraffic = main.traffic.liners
	assert_true(_run("traffic liner near 6000").ok)
	var visit: LinerVisit = liners.visits[0]
	var hangar: CapitalHangar = visit.ship.hangar
	assert_true(await _until(func() -> bool: return hangar.out_count() > 0, 120.0), "a shuttle is on its way out: %s" % liners.text())
	assert_eq(visit.shuttles[0]["leg"], LinerVisit.LAUNCHING, "still in the bay's hands")
	var c: Combatant = hangar.craft_out()[0]["combatant"]
	assert_true(visit.ship.scuttle())
	assert_true(await _until(func() -> bool: return not hangar.is_handling(c.ship), 30.0), "it is let go")
	await _until(func() -> bool: return false, 2.0)
	assert_eq(liners.in_play(), 0, "the visit is over")
	assert_eq(main.traffic.kind_of(c), &"dock", "the station's traffic has it")


func _go_dark() -> void:
	var station: Station = main.far_props.station
	station.damage_section(station.sections.index_of("command"), station.sections.max_health[station.sections.index_of("command")])
	assert_false(station.has_power())


# On its way to the bay, and backing in to it: either gives up and leaves, nothing taken off it any more.
func test_a_freighter_turns_away_when_the_station_loses_power(start: String = use_parameters(["near", "hold"])) -> void:
	if not await _start():
		pending("the station or the jumpgate is not generated")
		return
	assert_true(_run("traffic freighter saturn_3_freighter %s" % start).ok)
	var c: Combatant = main.traffic.last_ship()
	await _until(func() -> bool: return false, 10.0)
	_go_dark()
	assert_true(await _until(func() -> bool: return main.traffic.state_of(c) == &"leave", 240.0), "it leaves: %s" % main.traffic.state_of(c))
	assert_eq(c.damageable.hull.fraction(), 1.0, "without a scratch")
	var gate: Jumpgate = main.gates.gate()
	assert_true(await _until(func() -> bool: return gate.departed == 1, 600.0), "and goes home by the gate")


func test_a_shuttle_inside_a_station_that_goes_dark_is_let_out_off_the_bow() -> void:
	if not await _start():
		pending("the station or the jumpgate is not generated")
		return
	var liners: LinerTraffic = main.traffic.liners
	assert_true(_run("traffic liner near 6000").ok)
	var s: Dictionary = liners.visits[0].shuttles[0]
	assert_true(await _until(func() -> bool: return s["leg"] == LinerVisit.INSIDE, 600.0), "a shuttle is inside: %s" % liners.text())
	var c: Combatant = s["combatant"]
	_go_dark()
	await _until(func() -> bool: return false, 2.0)
	assert_false(c.ship.inside_station)
	assert_true(c.ship.visible)
	assert_ne(c.ship.collision_layer, 0, "it meets the world again")
	var plan: DockingPlan = main.docking.plan
	var at: Vector3 = main.far_props.station.global_transform.affine_inverse() * c.ship.global_position
	assert_gt(plan.mouth.distance_to(at), 100.0, "outside, off the bow")
	await _until(func() -> bool: return false, 60.0)
	at = main.far_props.station.global_transform.affine_inverse() * c.ship.global_position
	assert_gt(plan.mouth.distance_to(at), 1000.0, "and flies off")
	assert_eq(c.damageable.hull.fraction(), 1.0, "without a scratch")
