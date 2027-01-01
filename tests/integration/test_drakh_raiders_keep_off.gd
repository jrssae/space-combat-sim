extends TestSteps
## The raiders of a Drakh carrier never go through its hull, in the real main scene with the player at the carrier's helm: forty of them out
## while it turns and drives as hard as it can, in formation, on their own and on their way home. One flown into it on purpose is hurt like
## any ship. And they go through its jump point with it, in formation, and come out with it in formation.

const RATE: float = 6.0
const SEED: int = 11
const LEG_S: float = 30.0
const Order = CarrierWing.Order

var main: Main = null
var cap: CapitalShip = null
var racks: WarshipRacks = null
var _touched: Array[String] = []
var _looked: int = 0
var _tick: int = 0


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = &"drakh_carrier"
	add_child_autofree(main)
	await wait_physics_frames(3)
	# Clear of the station and its traffic.
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 60000.0))
	await wait_physics_frames(3)
	cap = (main.ship as FlownCapital).capital
	racks = WarshipRacks.of(cap)
	_touched.clear()
	_looked = 0


func after_each() -> void:
	main.debug_rot = Vector3.ZERO
	main.debug_throttle = 0.0


# Whether any shape of `craft` stands in the carrier's.
func _in_hull(craft: CapitalShip) -> bool:
	var space: PhysicsDirectSpaceState3D = craft.get_world_3d().direct_space_state
	for owner_id: int in craft.get_shape_owners():
		for i: int in craft.shape_owner_get_shape_count(owner_id):
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = craft.shape_owner_get_shape(owner_id, i)
			q.transform = craft.global_transform * craft.shape_owner_get_transform(owner_id)
			q.collision_mask = cap.collision_layer
			q.exclude = [craft.get_rid()]
			for found: Dictionary in space.intersect_shape(q, 8):
				if found["collider"] == cap:
					return true
	return false


func _look() -> void:
	_tick += 1
	if _tick % 6 != 0:
		return
	for hull: CapitalShip in racks.craft_out():
		if not racks.in_recess(hull):
			_looked += 1
			if _in_hull(hull):
				_touched.append("rack %d at %s, stage %d, %.1f s, turning %s" % [racks.rack_of(hull), (cap.global_transform.affine_inverse() * hull.global_position).round(),
						racks._flights.stage_of(hull), SimClock.now(), (cap.global_basis.inverse() * cap.angular_velocity).snappedf(0.001)])


func _fly(seconds: float, done: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * RATE)
	Engine.time_scale = RATE
	Engine.max_physics_steps_per_frame = roundi(RATE)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
		_look()
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


func _launch_all() -> void:
	main.own_ship.order_wings(cap, Order.DEFEND, WingPage.ALL)
	await _fly(60.0, func() -> bool: return racks.sent == 40 and racks.busy_count() == 0)


func test_forty_fly_round_it_while_it_turns_and_drives() -> void:
	await _launch_all()
	assert_eq(racks.out_count(), 40)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var most: float = 0.0
	for leg: int in 6:
		main.debug_rot = Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-0.5, 0.5))
		main.debug_throttle = rng.randf()
		main.own_ship.order_wings(cap, [Order.FORM_UP, Order.DEFEND, Order.AT_WILL][leg % 3], WingPage.ALL)
		await _fly(LEG_S)
		most = maxf(most, rad_to_deg(cap.angular_velocity.length()))
	assert_gt(most, 4.0, "it did turn (deg/s)")
	main.own_ship.order_wings(cap, Order.RECALL, WingPage.ALL)
	await _fly(20.0)  # called home while it still turns
	main.debug_rot = Vector3.ZERO
	main.debug_throttle = 0.0
	await _fly(300.0, func() -> bool: return racks.out_count() == 0)
	gut.p("%d looks at a raider; up to %.1f deg/s" % [_looked, most])
	assert_eq(_touched, [] as Array[String], "none in its hull")
	assert_eq([racks.out_count(), racks.aboard(), racks.lost], [0, 40, 0], "all home, none lost")


func test_one_flown_into_it_is_hurt(drives: bool = use_parameters([false, true])) -> void:
	if drives:
		main.debug_throttle = 1.0
		main.debug_rot = Vector3(0.3, 0.6, 0.0)
	main.own_ship.order_wings(cap, Order.DEFEND, 0)
	await _fly(60.0, func() -> bool: return racks.sent == 5 and racks.busy_count() == 0)
	var craft: CapitalShip = racks.craft_out()[0]
	racks._flights.turn_back(craft)
	var up: Vector3 = cap.global_basis.y
	craft.global_position = cap.global_transform * Vector3(0.0, -1400.0, 200.0)
	craft.linear_velocity = cap.linear_velocity + up * 200.0
	CapitalBrains.of(main.world).leave(craft)  # nobody at the helm
	var before: float = craft.damageable.hull.hp
	var own: float = cap.damageable.hull.hp
	var struck: Array[StringName] = []
	craft.damageable.hit_taken.connect(func(info: HitInfo) -> void: struck.append(info.cause))
	await _fly(12.0, func() -> bool: return not struck.is_empty())
	assert_has(struck, HitInfo.CAUSE_RAM)
	assert_lt(craft.damageable.hull.hp, before, "the carrier's skin is as hard for its own")
	await _fly(4.0)
	assert_gt(cap.damageable.hull.hp, 0.9 * own, "four hundred times as heavy, it is hardly hurt")


func test_they_go_through_its_point_in_formation_and_come_out_so() -> void:
	await _launch_all()
	await _fly(120.0, func() -> bool: return racks.formed(racks.craft_out()) == 40)
	var jump: OwnJumpPoint = main.own_ship.jump
	var out: Array[CapitalShip] = racks.craft_out()
	assert_true(DebugConsole.registry.execute("shipcmd jump open")[0].ok)
	await _fly(300.0, func() -> bool: return jump.stage in [OwnJumpPoint.Stage.AWAY, OwnJumpPoint.Stage.ARRIVING])
	assert_eq([racks.homeward_count(), racks.recoveries], [0, 0], "nobody was called home")
	assert_eq(racks.out_count(), 40, "nor left behind")
	await _fly(120.0, func() -> bool: return jump.stage == OwnJumpPoint.Stage.SHUT)
	await _fly(1.0)
	assert_eq([racks.out_count(), racks.lost], [40, 0])
	var far: float = 0.0
	for hull: CapitalShip in out:
		assert_true(hull.visible, "%s is out with it" % hull.targetable.display_name)
		far = maxf(far, hull.global_position.distance_to(cap.global_position))
	assert_lt(far, 6000.0, "all of them beside it")
	await _fly(120.0, func() -> bool: return racks.formed(racks.craft_out()) == 40)
	assert_eq(racks.formed(racks.craft_out()), 40, "in their places again")
	assert_eq(_touched, [] as Array[String], "and none went through the hull on the way")
