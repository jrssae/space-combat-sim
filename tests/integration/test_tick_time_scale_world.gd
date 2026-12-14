extends GutTest
## One tick's sim time at any time scale, in a world: the free-falling frame's orbit and its velocity rebase back onto the
## anchor take a tick's sim time from `SimClock`, and a shuttle's wings fold, hit volumes and all, on the physics tick. Each
## gives the same at 1x as in a fast sim (the tick rate and the time scale raised together, so a tick stays 1/60 s).

const FreeFall: GDScript = preload("res://tests/integration/test_free_fall.gd")
const KESTREL: String = "res://assets/ships/ea_atmo_shuttle.tres"

var world: WorldFrame
var system: StarSystem
var _rate: int = 60
var _scale: float = 1.0
var _steps: int = 8


func before_each() -> void:
	_rate = Engine.physics_ticks_per_second
	_scale = Engine.time_scale
	_steps = Engine.max_physics_steps_per_frame
	SimClock.reset()
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	system = FreeFall.fixture_system()
	assert_true(system.is_valid(), "the fixture system loads: %s" % [system.errors])


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate
	Engine.time_scale = _scale
	Engine.max_physics_steps_per_frame = _steps


func _at(speed: float) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * speed)
	Engine.time_scale = speed
	Engine.max_physics_steps_per_frame = maxi(_steps, roundi(speed))


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


# The anchor's state after `ticks` ticks on a 400 km orbit at `speed`, the frame let go again after.
func _orbit_at(speed: float, ticks: int) -> PackedFloat64Array:
	_at(speed)
	var radius: float = FreeFall.RADIUS_TERRA_M + FreeFall.ALTITUDE_M
	assert_true(world.anchor_in_orbit(system, &"terra", FreeFall.circular_state(radius, FreeFall.GM_TERRA)))
	var start_ticks: int = SimClock.ticks
	while SimClock.ticks - start_ticks < ticks:
		await get_tree().physics_frame
	var state: PackedFloat64Array = world.anchor_state()
	world.clear_anchor()
	return state


func test_the_orbit_anchor_falls_the_same_at_1x_and_at_8x() -> void:
	var at_1x: PackedFloat64Array = await _orbit_at(1.0, 120)
	var at_8x: PackedFloat64Array = await _orbit_at(8.0, 120)
	assert_eq(at_1x.size(), 6)
	assert_eq(at_8x.size(), 6)
	var off: float = Vector3(at_8x[0] - at_1x[0], at_8x[1] - at_1x[1], at_8x[2] - at_1x[2]).length()
	var dv: float = Vector3(at_8x[3] - at_1x[3], at_8x[4] - at_1x[4], at_8x[5] - at_1x[5]).length()
	assert_lt(off, 1e-3, "the same place after 120 ticks (off by %s m)" % off)
	assert_lt(dv, 1e-6, "and the same velocity (off by %s m/s)" % dv)


# Off the anchor near its rail, the frame falls; taken back onto it, the origin is exactly at rest again.
func _boost_back_at(speed: float) -> PackedFloat64Array:
	_at(speed)
	world.free()  # a frame of its own each time: the last one's rebase stays in it
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	assert_true(world.anchor_on_rail(system, &"post"))
	world.rebase(Vector3(20000.0, 3000.0, -1000.0))  # 20 km from the anchor: the tide is felt at the local origin
	await _ticks(1)
	world.apply_boost(Vector3(0.0, 0.0, -500.0))
	await _ticks(3)
	var off: PackedFloat64Array = world.origin_velocity.duplicate()
	world.apply_boost_to_anchor()
	await _ticks(2)
	var back: PackedFloat64Array = world.origin_velocity.duplicate()
	world.clear_anchor()
	return off + back


func test_a_velocity_rebase_back_onto_the_anchor_rests_the_frame_at_1x_and_at_8x() -> void:
	var at_1x: PackedFloat64Array = await _boost_back_at(1.0)
	var at_8x: PackedFloat64Array = await _boost_back_at(8.0)
	assert_gt(Vector3(at_1x[0], at_1x[1], at_1x[2] + 500.0).length(), 0.0, "off the anchor the frame fell")
	for at: PackedFloat64Array in [at_1x, at_8x]:
		assert_eq(at.slice(3), PackedFloat64Array([0.0, 0.0, 0.0]), "back on the anchor, exactly at rest")
	for i: int in 3:
		assert_almost_eq(at_8x[i], at_1x[i], 1e-5, "the fall off the anchor the same at 8x (axis %d; the rail moved on a little)" % i)


# The left wing's hit volume as it stands, in the hull's frame.
func _wing_volume(ship: Ship) -> Transform3D:
	for i: int in ship._hardpoints.collision.size():
		if str(ship._hardpoints.collision[i]["name"]).begins_with("wing_l"):
			if ship.lean:
				return ship.shape_owner_get_transform(ship._hit_volumes.shape_owners[i])
			return ship._hit_volumes.nodes[i].transform
	return Transform3D()


# The fold and the left wing's volume after every tick of a fold, with a frame every `ticks_a_frame` ticks.
func _fold(fold: WingFoldNode, ship: Ship, ticks_a_frame: int) -> Array:
	fold.snap(false)
	fold.set_folded(true)
	var seen: Array = []
	var ticks: int = 0
	while fold.is_moving() and ticks < 2000:
		fold._physics_process(1.0 / 60.0)
		ticks += 1
		seen.append([fold.amount, _wing_volume(ship)])
		if ticks % ticks_a_frame == 0 and fold.is_processing():
			fold._process(float(ticks_a_frame) / 60.0)
	return seen


func test_a_kestrels_wings_fold_on_the_tick_whatever_the_frames() -> void:
	var ship: Ship = Ship.create(load(KESTREL) as ShipSpec, world)
	world.spawn(ship, world.to_universe(Vector3(0.0, 0.0, -500.0)))
	var fold: WingFoldNode = WingFoldNode.attach(ship)
	if fold == null:
		pending("the Kestrel's wing chunks are not generated")
		return
	fold.set_physics_process(false)
	fold.set_process(false)
	var spread: Transform3D = _wing_volume(ship)
	var each_frame: Array = _fold(fold, ship, 1)
	var slow_frames: Array = _fold(fold, ship, 16)
	assert_between(each_frame.size(), roundi(fold.fold_s * 60.0), roundi(fold.fold_s * 60.0) + 1, "the fold takes its time in ticks, not frames")
	assert_eq(slow_frames.size(), each_frame.size(), "16 ticks a frame: as many ticks")
	for t: int in each_frame.size():
		assert_eq(slow_frames[t][0], each_frame[t][0], "tick %d: the same fold" % t)
		assert_eq(slow_frames[t][1], each_frame[t][1], "tick %d: the wing's volume where the fold has it, drawn or not" % t)
	assert_eq(fold.amount, 1.0)
	assert_true(fold.is_folded())
	assert_ne(_wing_volume(ship), spread, "folded, the wing's volume has turned up")
	assert_ne(each_frame[0][1], spread, "and it turned on the first tick, before any frame")
