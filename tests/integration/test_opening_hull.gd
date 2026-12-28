extends TestSteps
## A capital that flies closed and opens by order (`CapitalPoses.order_open`: a mining ship over its rock): its part slides along an axis,
## near and in the low-attention tier; while it is open it neither flies nor jumps, and what runs in its hold runs only then.
## The hull is the plain test cruiser, its ring made a sliding part (`posed_hull.gd`).

const PosedHull = preload("res://tests/fixtures/posed_hull.gd")
const TYPE: StringName = &"capital_test_cruiser"
const OPEN_M: float = -20.0
const MOVE_TICKS: int = int(PosedHull.MOVE_S * 60.0)
## A state of its brain is looked at twice a second.
const LOOK_TICKS: int = 35

var tw: TierWorld
var _saved: Dictionary = {}


func before_all() -> void:
	PosedHull.forget_meshes()


func after_all() -> void:
	PosedHull.forget_meshes()


func before_each() -> void:
	_saved = TierWorld.save_settings()
	Factions.reset()
	TierWorld.set_tier(10000.0)
	tw = TierWorld.new()
	tw.build(self, 0, 0)


func after_each() -> void:
	tw.free_world()
	TierWorld.restore_settings(_saved)
	Factions.reset()


func _spawn(distance_m: float = 1000.0) -> CapitalShip:
	var spec: ShipSpec = PosedHull.make()
	spec.set("swing", {"open_m": OPEN_M, "move_s": PosedHull.MOVE_S})
	var ship: CapitalShip = CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, "MINER", Vector3.ZERO, spec)
	assert_not_null(ship, "run scripts/gen_assets.sh, then import")
	if ship != null:
		tw.world.spawn(ship, tw.world.to_universe(Vector3(0.0, 0.0, -distance_m)))
	return ship


func _part(ship: CapitalShip) -> CapitalPosedPart:
	return ship.rotors[0] as CapitalPosedPart


func test_it_flies_closed_and_slides_open_by_order_and_back() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(LOOK_TICKS)
	var part: CapitalPosedPart = _part(ship)
	assert_true(ship.poses.is_shut(), "nobody ordered it open")
	assert_eq(part.angle, 0.0, "closed, as it was built")
	assert_false(ship.stands_open())
	assert_true(ship.poses.order_open(true))
	await _ticks(MOVE_TICKS / 2)
	assert_almost_eq(part.closed_share(), 0.5, 0.06, "half way in half its time")
	assert_true(ship.stands_open(), "on its way counts as open")
	await _ticks(MOVE_TICKS)
	assert_almost_eq(part.angle, OPEN_M, 1e-4)
	var wanted := Transform3D(Basis.IDENTITY, part.pivot + part.axis * OPEN_M)
	part.draw_turn(1.0)
	assert_true(part.visual_pivot.transform.is_equal_approx(wanted), "its picture")
	assert_lt(part.global_position.distance_to((ship.global_transform * wanted).origin), 0.5, "its body")
	var places: PackedVector3Array = part.places_of(Vector3(10.0, 0.0, 3.0))
	assert_almost_eq(places[0], wanted * Vector3(10.0, 0.0, 3.0), Vector3.ONE * 1e-4, "a gate needs room for it open")
	assert_true(ship.poses.order_open(false))
	await _ticks(MOVE_TICKS / 2)
	assert_true(ship.stands_open(), "until it is shut it is open")
	await _ticks(MOVE_TICKS)
	assert_false(ship.stands_open())
	assert_eq(part.angle, 0.0, "closed again, exactly")


func test_it_stops_before_it_opens_and_does_not_fly_while_open() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	ship.linear_velocity = Vector3(0.0, 0.0, -30.0)
	ship.poses.order_open(true)
	await _ticks(2)
	assert_true(ship.poses.is_shut(), "still under way")
	assert_string_contains(ship.poses.describe(), "waits")
	ship.linear_velocity = Vector3.ZERO
	await _ticks(LOOK_TICKS + MOVE_TICKS)
	assert_false(ship.poses.is_shut())
	ship.set_course(Vector3(0.0, 0.0, -100.0), Vector3.ZERO)
	assert_true(ship.needs_hulk_command())
	var command: FlightCommand = ship.hulk_command(ship.flight_command())
	assert_eq([command.main_left, command.main_right, command.retro_left, command.rot], [0.0, 0.0, 0.0, Vector3.ZERO], "whoever steers it")
	await _ticks(120)
	assert_lt(ship.linear_velocity.length(), 0.5, "it keeps still")


func test_it_does_not_jump_while_open() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	assert_ne(CapitalRetreat.refusal(ship, [ship] as Array[CapitalShip], Vector3.ZERO), CapitalRetreat.STANDS_OPEN)
	ship.poses.order_open(true)
	await _ticks(MOVE_TICKS / 2)
	assert_eq(CapitalRetreat.refusal(ship, [ship] as Array[CapitalShip], Vector3.ZERO), CapitalRetreat.STANDS_OPEN)
	var pool := JumpPointPool.new()
	pool.world = tw.world
	tw.world.add_child(pool)
	pool.prepare(1)
	assert_null(ship.open_own_point(pool), "nor its captain, nor the console")
	ship.poses.order_open(false)
	await _ticks(MOVE_TICKS + 5)
	assert_not_null(ship.open_own_point(pool), "closed it may")


func test_a_fight_or_an_order_to_leave_closes_it_and_the_order_stands() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	ship.poses.order_open(true)
	ship.poses.look(&"idle")
	assert_false(ship.poses.is_shut())
	ship.poses.look(&"transit")
	assert_true(ship.poses.is_shut(), "its brain sends it somewhere")
	ship.poses.look(&"hold")
	assert_false(ship.poses.is_shut(), "there it opens again")
	ship.poses.look(&"engage")
	assert_true(ship.poses.is_shut())
	SimClock.advance(CapitalFight.DEFAULT_CALM_S + 0.01)  # past it: the difference of two times is rounded
	ship.poses.look(&"idle")
	assert_false(ship.poses.is_shut())


func test_far_away_it_opens_too() -> void:
	var ship: CapitalShip = _spawn(16000.0)
	await _ticks(10)
	assert_true(ship.is_tier_parked())
	ship.poses.order_open(true)
	await _ticks(MOVE_TICKS + 10)
	var turn: float = tw.sim.core.capital_rotor_turns(ship.get_instance_id())[0]
	assert_almost_eq(turn, OPEN_M, 1e-3)
	var state: Dictionary = tw.sim.core.tier_state(ship.get_instance_id())
	var wanted: Vector3 = Transform3D(state["basis"], state["position"]) * (_part(ship).pivot + _part(ship).axis * OPEN_M)
	assert_lt(tw.sim.core.far_pose(_part(ship).get_instance_id()).origin.distance_to(wanted), 0.1, "and shots meet it there")


func test_far_away_too_it_stops_before_it_opens() -> void:
	var ship: CapitalShip = _spawn(16000.0)
	await _ticks(10)
	assert_true(ship.is_tier_parked())
	ship.set_course(Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -60.0))
	for k: int in 40:
		await _ticks(30)
		if TierDirector.flying_velocity(ship).length() > 10.0:
			break
	assert_true(ship.is_tier_parked())
	assert_gt(TierDirector.flying_velocity(ship).length(), 10.0, "under way out there")
	ship.poses.order_open(true)
	await _ticks(2)
	assert_true(ship.poses.is_shut(), "it stops first")
	for k: int in 80:
		await _ticks(30)
		if not ship.poses.is_shut():
			break
	assert_false(ship.poses.is_shut(), "then it opens")
	assert_lt(TierDirector.flying_velocity(ship).length(), 2.5)


func test_back_in_its_pool_it_is_closed() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	ship.poses.order_open(true)
	await _ticks(MOVE_TICKS + 5)
	ship.stow()
	assert_eq(_part(ship).angle, 0.0)
	assert_false(ship.stands_open())
	assert_false(ship.poses.is_ordered_open())


func test_a_hull_that_stands_open_takes_no_such_order() -> void:
	var ship: CapitalShip = CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, "PLAIN", Vector3.ZERO, PosedHull.make())
	assert_false(ship.poses.order_open(true))
	assert_false(ship.stands_open())
	ship.free()
	var both: ShipSpec = PosedHull.make()
	both.set("swing", {"open_m": 4.0, "closed_deg": 40.0, "move_s": 2.0})
	assert_null(CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, "BROKEN", Vector3.ZERO, both))


func test_the_work_lights_of_a_hold_burn_only_while_it_stands_open() -> void:
	var light: Dictionary = {"name": "hold_lamp_1", "role": "hold", "colour": [1.0, 0.9, 0.7], "range_m": 200.0, "energy": 9.0, "position": [0.0, 5.0, 0.0]}
	var ship: Node3D = autofree(Node3D.new())
	var lamps: CapitalBayLamps = autofree(CapitalBayLamps.make(ship, {"lights": [light]}))
	assert_eq(lamps.emitters[0].energy, 0.0, "closed")
	assert_false(lamps.emitters[0].interior_only, "it lights the rock too")
	lamps.set_hold_lit(true)
	assert_eq(lamps.emitters[0].energy, 9.0)
	lamps.set_level(0.5)
	assert_eq(lamps.emitters[0].energy, 4.5, "dimmed with its ship")
	lamps.set_level(1.0, false)
	assert_eq(lamps.emitters[0].energy, 0.0, "out with the ship's lights")


func test_the_console_opens_it() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	assert_true(_console("capital focus %s" % ship.name).ok)
	assert_true(_console("capital parts open").ok)
	await _ticks(MOVE_TICKS + LOOK_TICKS)
	assert_string_contains(_console("capital parts").text(), "open")
	assert_true(_console("capital parts free").ok)
	assert_true(ship.poses.is_shut(), "with no order it closes")
