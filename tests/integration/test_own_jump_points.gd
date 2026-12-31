extends GutTest
## Every hull that opens its own jump point goes in and comes out of it clear of the rim and the funnel's wall: the mouth is four times
## as wide as the larger of its width and height, stands clear of its bow, and the passage takes the whole ship in before it ends.

## The hull is measured in slices this long, m.
const SLICE_M: float = 5.0
## Coming out, the stern follows down the narrow throat behind the ship, which is scaled for where its center is: a long hull's may
## reach this far into the glowing wall there, a share of the mouth's radius.
const THROAT: float = 0.05

var world: WorldFrame
var pool: JumpPointPool
var transits: VortexTransits


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	pool = JumpPointPool.new()
	pool.world = world
	world.add_child(pool)
	pool.prepare(2)
	transits = VortexTransits.attach(world)


func after_each() -> void:
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 1.0
	Engine.max_physics_steps_per_frame = 8


# Every type whose generated hull says where it opens its point.
func _openers() -> Array[StringName]:
	var out: Array[StringName] = []
	for type: String in DirAccess.get_directories_at("res://assets/generated"):
		var file: String = "res://assets/generated/%s/hardpoints.json" % type
		if FileAccess.file_exists(file) and ShipCatalog.data().has(StringName(type)) \
				and ShipCatalog.data().role(StringName(type)) == &"capital" and (JSON.parse_string(FileAccess.get_file_as_string(file)) as Dictionary).has("jump_point"):
			out.append(StringName(type))
	return out


# The hull as drawn, in `cap`'s frame: of each slice (its farthest point off the axis, its distance ahead of the center).
func _outline(cap: CapitalShip) -> PackedVector2Array:
	var widest: Dictionary = {}
	for node: Node in cap.find_children("*", "MeshInstance3D", true, false):
		var drawn := node as MeshInstance3D
		if drawn.mesh == null or not drawn.is_visible_in_tree():
			continue
		var into: Transform3D = cap.global_transform.affine_inverse() * drawn.global_transform
		for s: int in drawn.mesh.get_surface_count():
			var points: PackedVector3Array = drawn.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for point: Vector3 in points:
				var at: Vector3 = into * point
				var slice: int = roundi(-at.z / SLICE_M)
				widest[slice] = maxf(widest.get(slice, 0.0), Vector2(at.x, at.y).length())
	var out := PackedVector2Array()
	for slice: int in widest:
		out.append(Vector2(widest[slice], slice * SLICE_M))
	return out


# The least room left between the hull and the funnel's wall, as a share of the mouth's radius, `ahead` 1 going in, -1 coming out.
func _room(outline: PackedVector2Array, fit: VortexFit, z: float, scale_now: float, ahead: float) -> float:
	var least: float = 1.0
	for p: Vector2 in outline:
		var depth: float = z + ahead * p.y * scale_now
		if depth >= 0.0 and depth < fit.depth_m:
			least = minf(least, maxf(VortexTransit.radius_share_at(depth / fit.depth_m), VortexTransit.RING_SHARE)
					- p.x * scale_now / fit.mouth_radius_m)
	return least


func test_every_opener_goes_in_and_comes_out_clear_of_the_rim() -> void:
	var types: Array[StringName] = _openers()
	assert_gte(types.size(), 6, "the hulls are generated (scripts/gen_assets.sh)")
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	Engine.max_physics_steps_per_frame = 32
	add_child_autofree(JoltPace.new())  # many Jolt steps a frame: let the worker pool keep up
	for type: StringName in types:
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), Vector3.ZERO)
		if not cap.can_open_jump_point():
			cap.free()
			continue
		world.spawn(cap, world.to_universe(Vector3.ZERO), Basis.IDENTITY)
		await get_tree().physics_frame
		var outline: PackedVector2Array = _outline(cap)
		var point: JumpVortex = cap.open_own_point(pool)
		var half: Vector3 = cap.half_extents()
		assert_almost_eq(point.fit.mouth_radius_m, maxf(4.0 * maxf(half.x, half.y), VortexFit.MIN_POINT_RADIUS_M), 0.01, "%s" % type)
		var mouth_z: float = (point.true_frame().affine_inverse() * cap.global_position).z
		assert_lt(mouth_z + half.z, 0.0, "%s: its bow is clear of the mouth as it opens" % type)
		while not point.is_open_for(JumpVortex.Direction.DEPARTURE):
			await get_tree().physics_frame
		cap.global_position = point.true_frame().origin
		var gone: Array[bool] = [false]
		var began: float = SimClock.now()
		var room: float = _room(outline, point.fit, 0.0, 1.0, 1.0)
		assert_true(transits.begin_departure(cap, point, func(_body: Node3D) -> void: gone[0] = true, CapitalWithdraw.PASSAGE_S))
		var deepest: float = 0.0
		while not gone[0] and SimClock.now() - began < 10.0:
			await get_tree().physics_frame
			if not gone[0]:
				deepest = (point.true_frame().affine_inverse() * cap.global_position).z
				room = minf(room, _room(outline, point.fit, deepest, transits.scale_of(cap), 1.0))
		assert_gt(room, 0.0, "%s: no part of it touches the funnel going in" % type)
		assert_gt(deepest, 0.5 * point.fit.depth_m, "%s: it is well inside before it is gone" % type)
		var through_s: float = SimClock.now() - began
		pool.stop_all()
		cap.jump_drive.fire(SimClock.now() - cap.jump_drive.recharge_s - 1.0)
		point = pool.open_for(world.to_universe(Vector3.ZERO), Vector3.FORWARD, cap.widest_m(), JumpVortex.Direction.ARRIVAL, false, cap)
		assert_true(transits.begin_arrival(cap, point, Vector3.ZERO, Vector3(0.0, 0.0, -30.0)))
		var room_out: float = 1.0
		began = SimClock.now()
		while transits.is_passing(cap) and SimClock.now() - began < 20.0:
			await get_tree().physics_frame
			if transits.has_emerged(cap):
				var z: float = (point.true_frame().affine_inverse() * cap.global_position).z
				room_out = minf(room_out, _room(outline, point.fit, z, transits.scale_of(cap), -1.0))
		assert_gt(room_out, -THROAT, "%s: nor coming out" % type)
		var reach: float = Array(outline).map(func(p: Vector2) -> float: return p.x).max() / point.fit.mouth_radius_m
		assert_lt(reach, 0.75, "%s: a quarter of the way to the rim to spare" % type)
		gut.p("%s: mouth %.0f m across, funnel %.0f m; hull reaches %.2f of the rim; least room to the wall %.2f in, %.2f out; %.1f s through" % [
				type, 2.0 * point.fit.mouth_radius_m, point.fit.depth_m, reach,
				room, room_out, through_s])
		pool.stop_all()
		cap.get_parent().remove_child(cap)
		cap.free()


# The wide funnel lies wholly ahead of the ship that opens it: a fighter or a ship of its own kind anywhere beside it, stern to bow, is safe.
func test_nobody_beside_the_opener_is_in_the_funnel() -> void:
	for type: StringName in _openers():
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), Vector3.ZERO)
		if not cap.can_open_jump_point():
			cap.free()
			continue
		world.spawn(cap, world.to_universe(Vector3.ZERO), Basis.IDENTITY)
		await get_tree().physics_frame
		var point: JumpVortex = cap.open_own_point(pool)
		var into: Transform3D = point.true_frame().affine_inverse() * cap.global_transform
		var half: Vector3 = cap.half_extents()
		for along: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			for aside: float in [1.2, 2.0, 3.0, 4.0]:
				for way: Vector2 in [Vector2.RIGHT, Vector2.UP, Vector2.ONE]:
					var at := Vector3(way.x * half.x * aside, way.y * half.y * aside, along * half.z)
					assert_false(VortexHazard.inside(point.fit, into * at, 15.0), "%s: a fighter at %s" % [type, at])
		for way: Vector3 in [Vector3.RIGHT, Vector3.UP]:
			assert_false(VortexHazard.inside(point.fit, into * (way * cap.widest_m() * 1.2), cap.damageable.bounding_radius), "%s: its like abreast" % type)
		pool.stop_all()
		world.remove_child(cap)
		cap.free()
