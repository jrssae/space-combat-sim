extends TestSteps
## The raiders of a Drakh carrier come home fast: its racks pull them in beside the hull, all forty in under half a minute, and every one of them
## flies there on one smooth way, apart from the others and off the hull. So do a single wing, a wing of a carrier its own captain flies, and one
## whose carrier flies on meanwhile. Their hulls are built one after the other, so no moment of the carrier's coming is felt.

const SPEED_UP: float = 6.0
const Order = CarrierWing.Order
## The most one may take, s.
const HOME_S: float = 30.0
## What its engines and the rack give a raider at the most, m/s2, with its main drive in it; over it, something moved it that is no push.
const MOST_MPS2: float = 65.0
const RAIDER_SIZE := Vector3(102.0, 97.0, 200.0)

var main: Main = null


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = true
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	DebugConsole.flags.invulnerable = false


func _start(flown: StringName) -> void:
	main.player_ship = flown
	add_child_autofree(main)
	await wait_physics_frames(3)


func _fly(seconds: float, done: Callable) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not bool(done.call()):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


func _out_and_formed(racks: WarshipRacks, count: int) -> bool:
	return racks.waiting_count() == 0 and racks.busy_count() == 0 and racks.formed(racks.craft_out()) == count


# Whether any shape of `craft` stands in one of `cap`.
func _in_hull(craft: CapitalShip, cap: CapitalShip) -> bool:
	var space: PhysicsDirectSpaceState3D = craft.get_world_3d().direct_space_state
	for owner_id: int in craft.get_shape_owners():
		for i: int in craft.shape_owner_get_shape_count(owner_id):
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = craft.shape_owner_get_shape(owner_id, i)
			q.transform = craft.global_transform * craft.shape_owner_get_transform(owner_id)
			q.collision_mask = cap.collision_layer
			q.exclude = [craft.get_rid()]
			if space.intersect_shape(q, 8).any(func(found: Dictionary) -> bool: return found["collider"] == cap):
				return true
	return false


# Watches those on their way home until none is: `{home_s, step, apart, struck}`, the longest one took, s, the hardest a velocity changed, m/s2, the
# least room between two of them as boxes, m, and how often one stood in the hull outside its recess.
func _watch(cap: CapitalShip) -> Dictionary:
	var racks: WarshipRacks = WarshipRacks.of(cap)
	var seen: Dictionary = {"home_s": 0.0, "step": 0.0, "apart": INF, "struck": 0}
	var last: Dictionary[CapitalShip, Array] = {}
	var looks: Array[int] = [0]
	var t0: float = SimClock.now()
	await _fly(90.0, func() -> bool:
		var now: float = SimClock.now()
		var home: Array[CapitalShip] = racks.craft_out().filter(func(h: CapitalShip) -> bool: return wing_is_home_bound(racks, h))
		var into: Basis = cap.global_basis.inverse()
		looks[0] += 1
		if looks[0] % 6 == 0:
			seen["struck"] += home.filter(func(h: CapitalShip) -> bool: return not racks.in_recess(h) and _in_hull(h, cap)).size()
		for i: int in home.size():
			var at: Vector3 = home[i].global_position
			if last.has(home[i]) and now > float(last[home[i]][1]):
				seen["step"] = maxf(seen["step"], (home[i].linear_velocity - (last[home[i]][0] as Vector3)).length() / (now - float(last[home[i]][1])))
			last[home[i]] = [home[i].linear_velocity, now]
			for k: int in i:
				var gap: Vector3 = (into * (home[k].global_position - at)).abs() - RAIDER_SIZE
				seen["apart"] = minf(seen["apart"], maxf(gap.x, maxf(gap.y, gap.z)))
		return home.is_empty())
	seen["home_s"] = SimClock.now() - t0
	gut.p("home after %.1f s, hardest push %.0f m/s2, %.0f m apart, %d in the hull" % [seen["home_s"], seen["step"], seen["apart"], seen["struck"]])
	return seen


static func wing_is_home_bound(racks: WarshipRacks, hull: CapitalShip) -> bool:
	return racks.wings.of(hull).order == Order.RECALL


func _assert_smooth(seen: Dictionary) -> void:
	assert_lt(float(seen["home_s"]), HOME_S, "the last one hangs on its rack")
	assert_lt(float(seen["step"]), MOST_MPS2, "nothing but a push moved one")
	assert_gt(float(seen["apart"]), 20.0, "apart from each other")
	assert_eq(seen["struck"], 0, "and clear of the hull")


func test_all_forty_of_the_pilots_are_home_in_half_a_minute_and_a_wing_by_itself_too() -> void:
	await _start(&"drakh_carrier")
	var cap: CapitalShip = (main.ship as FlownCapital).capital if main.ship is FlownCapital else null
	assert_not_null(cap, "generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	assert_true(main.own_ship.order_wings(cap, Order.DEFEND, WingPage.ALL))
	await _fly(200.0, func() -> bool: return racks.sent == 40 and _out_and_formed(racks, 40))
	assert_eq(racks.formed(racks.craft_out()), 40)
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, 3))
	_assert_smooth(await _watch(cap))
	assert_eq([racks.recoveries, racks.out_count(), racks.wings.aboard(racks.wings.list[3]), racks.lost], [5, 35, 5, 0], "that wing alone")
	assert_true(main.own_ship.order_wings(cap, Order.DEFEND, 3))
	await _fly(120.0, func() -> bool: return racks.sent == 45 and _out_and_formed(racks, 40))
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, WingPage.ALL))
	_assert_smooth(await _watch(cap))
	assert_eq([racks.recoveries, racks.out_count(), racks.aboard(), racks.lost], [45, 0, 40, 0])


func test_a_wing_of_a_carrier_its_captain_flies_is_as_fast_and_finds_one_that_flies_on(turn_deg: float = use_parameters([0.0, 40.0])) -> void:
	await _start(&"ea_omega")
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(&"drakh_carrier", Factions.EARTH_ALLIANCE, "Host", rest)
	assert_not_null(cap, "generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	racks.auto = false
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 12000.0), main.ship.global_basis)
	cap.set_course(Vector3.ZERO, rest)
	await wait_physics_frames(3)
	assert_eq(racks.launch(), 5)
	racks.order = Order.FORM_UP
	racks._command_all()
	await _fly(120.0, func() -> bool: return racks.sent == 5 and _out_and_formed(racks, 5))
	assert_eq(racks.formed(racks.craft_out()), 5)
	if turn_deg != 0.0:
		var way: Vector3 = -cap.global_basis.z.rotated(cap.global_basis.y, deg_to_rad(turn_deg))
		cap.set_course(way, rest + way * 150.0)
	assert_eq(racks.recall(), 5)
	var seen: Dictionary = await _watch(cap)
	if turn_deg == 0.0:
		_assert_smooth(seen)
	else:
		assert_lt(float(seen["home_s"]), 75.0, "a hull that swings round has them wait")
		assert_gt(float(seen["apart"]), 20.0)
		assert_eq(seen["struck"], 0)
	assert_eq([racks.recoveries, racks.out_count(), racks.lost], [5, 0, 0])


func test_the_hulls_are_built_one_after_the_other_and_a_wing_sent_at_once_drops_together() -> void:
	await _start(&"drakh_carrier")
	var cap: CapitalShip = (main.ship as FlownCapital).capital if main.ship is FlownCapital else null
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	assert_lt(racks._hulls.built, 3, "the carrier comes before its raiders are built")
	assert_true(main.own_ship.order_wings(cap, Order.DEFEND, 2))
	var counts: Array[int] = [racks._hulls.built]
	var dropped: Array[int] = []
	for tick: int in 600:
		await get_tree().physics_frame
		counts.append(racks._hulls.built)
		if racks.sent > dropped.size():
			dropped.resize(racks.sent)
			dropped.fill(tick)
			assert_eq(racks.sent, 5, "the whole wing in one moment")
		if racks._hulls.built == 40:
			break
	for k: int in range(1, counts.size()):
		assert_lte(counts[k] - counts[k - 1], 1, "one a tick")
	assert_eq([racks._hulls.built, racks.sent, racks.out_count()], [40, 5, 5])
	assert_lt(dropped[0], 90, "soon after the order")
	gut.p("the wing dropped %d ticks after the order, all forty were built after %d" % [dropped[0], counts.size()])
	for wing: int in [0, 1, 3, 4, 5, 6, 7]:
		assert_true(main.own_ship.order_wings(cap, Order.DEFEND, wing))
	await _fly(60.0, func() -> bool: return racks.sent == 40 and racks.waiting_count() == 0)
	assert_eq([racks.sent, racks._hulls.built, racks.lost], [40, 40, 0], "and there is one for each")
