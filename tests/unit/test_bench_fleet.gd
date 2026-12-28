extends GutTest
## The mixed fleet of a `hull=mix` bench run: every finished ship of the catalog, the same for the same seed, and no hull on another's
## course.

const COUNTS: Array[int] = [100, 300, 500, 700, 1000, 1500, 2000]
const SEEDS: Array[int] = [1, 2]


func before_each() -> void:
	BenchLayout.fleet_mix = true
	BenchLayout.capital_share = 0.2


func after_each() -> void:
	BenchLayout.fleet_mix = false
	BenchLayout.capital_share = -1.0
	BenchFleet.keep_out = []


func test_the_mix_is_every_finished_ship_and_nothing_else() -> void:
	var all: Array[StringName] = BenchFleet.capitals() + BenchFleet.fighters() + BenchFleet.civilians()
	assert_eq(all.size(), ShipCatalog.data().finalized_ids().size())
	for type: StringName in ShipCatalog.data().finalized_ids():
		assert_has(all, type)
	assert_does_not_have(all, &"capital_test_cruiser")
	assert_does_not_have(all, ShipCatalog.PLAYER_TYPE)
	assert_eq(BenchFleet.missing(), [] as Array[StringName], "all of them generated")


func test_one_small_craft_in_four_is_a_civilian_on_every_side() -> void:
	var plan: Array[Dictionary] = _plan(1000, 1)
	var sides: Dictionary = {}
	var small: int = 0
	for e: Dictionary in plan:
		if StringName(e["kind"]) != BenchLayout.KIND_FIGHTER:
			continue
		small += 1
		assert_eq(String(e["behaviour"]["profile"]), ShipCatalog.entry_text(StringName(e["type"]), "ai_profile"))
		if BenchFleet.is_civilian(e):
			sides[e["side"]] = int(sides.get(e["side"], 0)) + 1
	assert_eq(small, 800)
	assert_eq(sides.values().reduce(func(a: int, b: int) -> int: return a + b, 0), 200)
	assert_eq(sides.size(), 4)
	for n: int in sides.values():
		assert_between(n, 30, 70)


func test_a_seed_gives_one_fleet_and_a_larger_run_extends_it() -> void:
	assert_eq(_plan(100, 1), _plan(100, 1))
	assert_ne(_types(_plan(300, 1), BenchLayout.KIND_CAPITAL), _types(_plan(300, 2), BenchLayout.KIND_CAPITAL))
	for kind: StringName in [BenchLayout.KIND_CAPITAL, BenchLayout.KIND_FIGHTER]:
		var small: Array = _types(_plan(300, 1), kind)
		assert_eq(small, _types(_plan(1000, 1), kind).slice(0, small.size()), "%s: 300 ships are the start of 1 000" % kind)


func test_every_type_flies_as_soon_as_there_is_room_for_all() -> void:
	var capitals: Array[StringName] = BenchFleet.capitals()
	assert_gt(capitals.size(), 9)
	for seed_value: int in SEEDS:
		var types: Array = _types(_plan(5 * capitals.size(), seed_value), BenchLayout.KIND_CAPITAL)  # one ship in five
		for type: StringName in capitals:
			assert_has(types.slice(0, capitals.size()), type)
		var counts: Dictionary = BenchFleet.counts(_plan(300, seed_value))
		assert_eq(counts.size(), ShipCatalog.data().finalized_ids().size(), "300 ships hold every type")


func test_no_hull_comes_near_another_for_the_length_of_a_run() -> void:
	for n: int in COUNTS:
		for seed_value: int in SEEDS:
			var bodies: Array = [BenchFleet.Body.new(Vector3.ZERO, Vector3(0.0, 0.0, -BenchRunner.CRUISE_MPS), BenchFleet.PLAYER_RADIUS_M)]
			for e: Dictionary in _plan(n, seed_value):
				if StringName(e["kind"]) == BenchLayout.KIND_CAPITAL or BenchFleet.is_civilian(e):
					bodies.append(BenchFleet.Body.new(e["offset"], e["velocity"], BenchFleet.radius_of(e["type"])))
			var least: float = INF
			for i: int in bodies.size():
				for j: int in i:
					least = minf(least, BenchFleet.gap_m(bodies[i], bodies[j]))
			assert_gte(least, BenchFleet.CLEARANCE_M - 0.1, "%d ships, seed %d" % [n, seed_value])


func test_two_hulls_flying_at_each_other_are_too_close_before_they_meet() -> void:
	var near := BenchFleet.Body.new(Vector3.ZERO, Vector3(0.0, 0.0, -30.0), 500.0)
	var coming := BenchFleet.Body.new(Vector3(0.0, 0.0, -4000.0), Vector3(0.0, 0.0, 30.0), 500.0)
	assert_almost_eq(BenchFleet.gap_m(near, coming), -1000.0, 0.1)
	coming.velocity = Vector3(0.0, 0.0, -30.0)
	assert_almost_eq(BenchFleet.gap_m(near, coming), 3000.0, 0.1)


func test_the_fleet_keeps_clear_of_a_station_and_the_rocks_of_the_fleet() -> void:
	var station := AABB(Vector3(-6500.0, 200.0, 2000.0), Vector3(2000.0, 2000.0, 8000.0))
	BenchFleet.keep_out = [station]
	var plan: Array[Dictionary] = _plan(500, 1)
	for e: Dictionary in plan:
		if e.has("course"):
			var room: AABB = station.grow(float(e["radius"]))
			assert_null(room.intersects_segment(e["offset"], (e["offset"] as Vector3) + e["course"]), "%s stays out of the station" % e["type"])
	var rocks: Array[Dictionary] = BenchLayout.rocks(BenchLayout.BATTLE, 500, 1)
	assert_gt(rocks.size(), 900)
	var least: float = INF
	for e: Dictionary in plan:
		var start: Vector3 = e["offset"]
		var end: Vector3 = start + (e["course"] as Vector3 if e.has("course") else Vector3.ZERO)
		for rock: Dictionary in rocks:
			var near: Vector3 = Geometry3D.get_closest_point_to_segment(rock["offset"], start, end)
			least = minf(least, near.distance_to(rock["offset"]) - float(rock["radius"]) - float(e["radius"]))
	assert_gte(least, BenchLayout.ROCK_CLEARANCE_M - 0.1)


func test_without_the_flag_a_battle_flies_the_sides_own_fleets() -> void:
	BenchLayout.fleet_mix = false
	for e: Dictionary in _plan(300, 1):
		assert_false(e.has("course"))
		if StringName(e["kind"]) == BenchLayout.KIND_CAPITAL:
			assert_eq(e["type"], (BattleMix.FLEETS[int(e["side"])] as Dictionary)[String(e["class"])])
		else:
			assert_eq(StringName(e["type"]), BenchLayout.SIDE_TYPES[int(e["side"])])


func _plan(n: int, seed_value: int) -> Array[Dictionary]:
	return BenchLayout.plan(BenchLayout.BATTLE, n, seed_value)


func _types(plan: Array[Dictionary], kind: StringName) -> Array:
	return plan.filter(func(e: Dictionary) -> bool: return StringName(e["kind"]) == kind).map(func(e: Dictionary) -> StringName: return e["type"])
