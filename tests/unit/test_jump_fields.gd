extends GutTest
## No jump point in an asteroid field (`JumpFields`): the shortest move that takes a point clear of every field, on seeded fields round it,
## across it and beside it, and what a ship and the player's own are told.

const ROCK: int = 900001
const FIELDS: int = 60


func after_each() -> void:
	for k: int in 4:
		StaticRows.unregister(ROCK + k)


# A field with its middle at `at`, turned `turn` about up, of `half` sizes, known by rock `ROCK + k`.
func _field(k: int, at: Vector3, half: Vector3, turn: float = 0.0) -> void:
	StaticRows.register(ROCK + k, at, 0.0)
	StaticRows.register_field(ROCK + k, AABB(-half, 2.0 * half), Transform3D(Basis(Vector3.UP, turn), at), 100, 40.0)


# How near the line of `way` moved `by` comes to field `k`'s box, m, by steps along it.
func _gap(k: int, way: JumpFields.Way, by: Vector3) -> float:
	var field: Dictionary = StaticRows.field_boxes()[k]
	var into: Transform3D = (field["place"] as Transform3D).affine_inverse()
	var half: Vector3 = field["half"]
	var least: float = INF
	for i: int in 201:
		var at: Vector3 = into * (way.from.lerp(way.to, i / 200.0) + by)
		least = minf(least, (at.abs() - half).max(Vector3.ZERO).length())
	return least


func test_a_field_is_known_where_it_lies() -> void:
	_field(0, Vector3(100.0, 200.0, 300.0), Vector3(1000.0, 200.0, 500.0), 0.5 * PI)
	var field: Dictionary = StaticRows.field_boxes()[0]
	assert_almost_eq((field["place"] as Transform3D).origin, Vector3(100.0, 200.0, 300.0), Vector3.ONE * 0.1)
	assert_almost_eq(field["half"], Vector3(1000.0, 200.0, 500.0), Vector3.ONE * 0.1)
	assert_true(JumpFields.holds(Vector3(500.0, 200.0, 1200.0)), "turned with its place")
	assert_false(JumpFields.holds(Vector3(1000.0, 200.0, 300.0)))


func test_every_point_is_moved_clear_of_the_fields_and_no_further_than_past_the_nearest_face() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20
	for n: int in FIELDS:
		var count: int = 1 + n % 3
		for k: int in count:
			_field(k, Vector3(rng.randf_range(-3000.0, 3000.0), rng.randf_range(-1500.0, 1500.0), rng.randf_range(-3000.0, 3000.0)),
					Vector3(rng.randf_range(500.0, 4000.0), rng.randf_range(300.0, 1500.0), rng.randf_range(500.0, 4000.0)), rng.randf_range(0.0, TAU))
		var way := JumpFields.Way.new(Vector3(0.0, 0.0, -1500.0), Vector3(0.0, 0.0, 1500.0), 700.0)
		var ways: Array[JumpFields.Way] = [way]
		var by: Vector3 = JumpFields.room(ways)
		assert_true(JumpFields.are_clear(ways, by), "case %d is clear, moved %s" % [n, by])
		for k: int in count:
			assert_gt(_gap(k, way, by), 0.99 * way.radius_m, "case %d, field %d" % [n, k])
		assert_eq(JumpFields.room(ways), by, "the same again")
		assert_eq(JumpFields.are_clear(ways), by == Vector3.ZERO, "one clear already stays")
		if count == 1:
			var half: Vector3 = StaticRows.field_boxes()[0]["half"]
			assert_lt(by.length(), half.y + 1500.0 + way.radius_m + 2.0, "over or under it is always a way")
		for k: int in count:
			StaticRows.unregister(ROCK + k)
	assert_eq(JumpFields.room([JumpFields.Way.new(Vector3.ZERO, Vector3.ONE, 5.0)] as Array[JumpFields.Way]), Vector3.ZERO, "no field, no move")
