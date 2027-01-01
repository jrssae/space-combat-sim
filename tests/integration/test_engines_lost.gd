extends TestSteps
## A big ship whose engines are shot off, a computer's or the player's, near or in the low-attention tier: its mains are gone and
## its thrusters alone turn and nudge it, slowly; with some engines left it has their share less.

const CARRIER: StringName = &"raider_strike_carrier"
const NEAR_M: float = 4000.0
const FAR_M: float = 15000.0
## What thrusters alone may push, of what the mains gave.
const NUDGE: float = 0.25

var main: Main = null


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	if main != null:
		main.debug_throttle = 0.0


func _start(ship: StringName = ShipCatalog.PLAYER_TYPE) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(3)


func _core() -> Object:
	return SimCore.for_tree(get_tree()).core


func _spawn(type: StringName, ahead_m: float) -> CapitalShip:
	var nose: Basis = main.ship.global_basis
	var cap: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), nose)
	return cap


static func _shoot_engines(cap: CapitalShip, keep: int = 0) -> void:
	var names: Array = cap.damage.engines.keys()
	for k: int in names.size() - keep:
		cap.damage.hit_part("engine:%s" % names[k], 1e9)


# Its motion now, `[basis, velocity]`, from its body or its tier row.
func _motion(cap: CapitalShip) -> Array:
	if not cap.is_tier_parked():
		return [cap.global_basis, cap.linear_velocity]
	var row: Dictionary = _core().tier_state(cap.get_instance_id())
	return [row["basis"], row["velocity"]]


## Its captain wants to go elsewhere: the bow comes about slowly and the course hardly changes.
func test_a_computers_carrier_without_its_engine_turns_and_nudges_on_its_thrusters(
		p: Array = use_parameters([["near", NEAR_M], ["far", FAR_M]])) -> void:
	await _start()
	var cap: CapitalShip = _spawn(CARRIER, p[1])
	for _i: int in 200:
		await _ticks(1)
		if cap.is_tier_parked() == (p[0] == "far"):
			break
	assert_eq(cap.is_tier_parked(), p[0] == "far")
	var mains: float = CapitalPropulsion.main_count(cap.layout) * cap.spec.pod_main_thrust / cap.mass
	_shoot_engines(cap)
	assert_eq(cap.damage.engine_share(), 0.0)
	assert_false(cap.damage.is_disabled, "its captain still commands")
	await _ticks(5)
	var before: Array = _motion(cap)
	var way: Vector3 = (before[0] as Basis).x
	cap.set_course(way, main.world.rest_velocity() + (way - (before[0] as Basis).z) * 60.0)
	await _ticks(120)
	var early: Array = _motion(cap)
	var turned: float = rad_to_deg((early[0] as Basis).z.angle_to((before[0] as Basis).z))
	assert_between(turned, 0.5, 25.0, "%s: it comes about slowly" % p[0])
	await _ticks(240)
	var after: Array = _motion(cap)
	var push: float = ((after[1] as Vector3) - (early[1] as Vector3)).length() / 4.0
	assert_between(push, 0.02, NUDGE * mains, "%s: a nudge of its thrusters, no thrust (its mains gave %.1f m/s2)" % [p[0], mains])


## The same rule on every hull, whatever its drive and wherever its engines sit; with half of them left it lies between. A civilian
## that nobody flies has not even the thrusters.
func test_every_hull_without_engines_has_its_thrusters_alone() -> void:
	for type: StringName in FreeFlightShips.types():
		if not ShipCatalog.is_capital(type):
			continue
		var cap: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)
		var whole: ShipSpec = cap.flight_spec
		var ahead: float = CapitalPropulsion.main_count(cap.layout) * whole.pod_main_thrust
		if cap.damage.own_drive:
			cap.free()
			continue
		if cap.damage.engines.size() > 1:
			_shoot_engines(cap, 1)
			var some: ShipSpec = cap.flight_spec
			assert_between(CapitalPropulsion.main_count(cap.layout) * some.pod_main_thrust, 0.01 * ahead, 0.7 * ahead, "%s: one engine's thrust" % type)
			assert_between(some.rcs_force_max.x, 0.0, 0.99 * whole.rcs_force_max.x, "%s: less to the side" % type)
			assert_between(some.rate_max.y, 0.0, 0.99 * whole.rate_max.y, "%s: and slower to turn" % type)
		_shoot_engines(cap)
		var none: ShipSpec = cap.flight_spec
		assert_eq(none.pod_main_thrust, 0.0, "%s: no thrust" % type)
		if RetroEngines.of(cap.hardpoints()).is_empty():
			assert_eq(none.pod_retro_thrust, 0.0, "%s: nor to brake" % type)
		else:
			assert_gt(none.pod_retro_thrust, 0.0, "%s: it still brakes on its own retros" % type)
		if cap.civilian:  # her crew has nothing left to steer her with
			assert_eq([none.rcs_force_max, none.rcs_torque_max], [Vector3.ZERO, Vector3.ZERO], "%s: she drifts" % type)
			cap.free()
			continue
		var least: float = whole.rcs_force_max.x * CapitalPropulsion.THRUSTERS_ALONE
		assert_almost_eq(none.rcs_force_max.x, least, 1e-3 * least, "%s: a nudge" % type)
		assert_gt(least, 0.0)
		for axis: int in 3:
			assert_between(none.rcs_torque_max[axis] / whole.rcs_torque_max[axis], 0.05, 0.3, "%s: turning on thrusters" % type)
			assert_between(none.rate_max[axis] / whole.rate_max[axis], 0.05, 0.3, "%s: slowly" % type)
		cap.free()


## The player's own: full throttle moves it nowhere.
func test_a_flown_ship_without_engines_does_not_answer_the_throttle(p: StringName = use_parameters([&"ea_omega", &"isa_whitestar"])) -> void:
	await _start(p)
	var cap: CapitalShip = (main.ship as FlownCapital).capital
	_shoot_engines(cap)
	await _ticks(2)
	var before: Vector3 = cap.linear_velocity
	main.debug_throttle = 1.0
	await _ticks(60)
	assert_lt((cap.linear_velocity - before).length(), 0.05, "%s: no thrust ahead" % p)
	main.debug_throttle = 0.0
	main.debug_rot = Vector3(0.0, 1.0, 0.0)
	await _ticks(60)
	main.debug_rot = Vector3.ZERO
	assert_between(rad_to_deg(cap.angular_velocity.length()), 0.5, 13.0, "%s: it turns, slowly" % p)
