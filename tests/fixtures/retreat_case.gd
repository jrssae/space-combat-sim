class_name RetreatCase
extends GutTest
## Capitals in the real main scene, away from everything, eight ticks a frame: for the tests of a retreat and of the jump run.

const SPEED_UP: float = 8.0

var main: Main
var _before: Array = []


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_before = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame, Settings.get_value(&"tier_radius_m")]
	Settings.set_value(&"tier_radius_m", 60000.0)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		gate.remove_from_group(Jumpgate.GROUP)


func after_each() -> void:
	Engine.physics_ticks_per_second = _before[0]
	Engine.time_scale = _before[1]
	Engine.max_physics_steps_per_frame = _before[2]
	Settings.set_value(&"tier_radius_m", _before[3])
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


# A `type` of `faction` at `at` (m, from a place 15 km ahead of the player), its bow along `bow`, at rest; `quiet`: its guns silent.
func ship(type: StringName, faction: StringName, at: Vector3, bow: Vector3 = Vector3.FORWARD, quiet: bool = true) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, at], main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3(0.0, 0.0, -15000.0) + at), Basis.looking_at(bow, Vector3.UP))
		if quiet:
			CapitalGuns.of(main.world).hold(cap, true)
			CapitalBeams.of(main.world).hold(cap, true)
	return cap


func fly(seconds: float, done: Callable = Callable()) -> bool:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(int(_before[2]), roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = _before[0]
	Engine.time_scale = _before[1]
	Engine.max_physics_steps_per_frame = _before[2]
	return done.is_valid() and bool(done.call())


func brains() -> CapitalBrains:
	return CapitalBrains.of(main.world)


func order_out(cap: CapitalShip) -> void:
	SimCore.for_tree(get_tree()).core.capital_set_orders(cap.get_instance_id(), 0, 0, false, true)


## The point `cap` holds open now, or null.
func point_of(cap: CapitalShip) -> JumpVortex:
	var pool: JumpPointPool = brains()._pool
	for point: JumpVortex in (pool.points() if pool != null else [] as Array[JumpVortex]):
		if point.is_active() and point.opener == cap:
			return point
	return null


func speed_of(cap: CapitalShip) -> float:
	return (cap.linear_velocity - main.world.rest_velocity()).length()
