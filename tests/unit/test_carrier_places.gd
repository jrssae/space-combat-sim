extends GutTest
## Where a carrier's fighters fly round it (`CarrierPlaces`): on every carrier, with one wing out to more than it has, each on the
## side it belongs to, clear of the hull, of the others, of every bay's way out and of the guns locked ahead.

const HULLS: Array[StringName] = [&"ea_nova", &"ea_omega", &"ea_hyperion", &"minbari_sharlin", &"isa_whitestar"]
const SPACING_M: float = Formation.DEFAULT_SPACING_M
const RAIDER_SPACING_M: float = 86.0
const Side = CarrierPlaces.Side

var _hulls: Dictionary[StringName, Dictionary] = {}


func before_all() -> void:
	for type: StringName in HULLS:
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "PLACES", Vector3.ZERO)
		assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
		var options: Dictionary = HangarRules.options(type)
		_hulls[type] = {"half": cap.half_extents(), "berths": BayBerths.of(cap.hardpoints(), options), "strong": int(options["wings"][0])}
		cap.free()


func _deal(type: StringName, sizes: Array) -> Array[PackedVector3Array]:
	return CarrierPlaces.deal(_hulls[type]["half"], _hulls[type]["berths"], PackedInt32Array(sizes), SPACING_M)


# How many of `places` lie on each side of the hull, by `Side`: the one it is farthest out on.
func _count(type: StringName, places: PackedVector3Array) -> Array[int]:
	var half: Vector3 = _hulls[type]["half"]
	var out: Array[int] = [0, 0, 0, 0]
	for at: Vector3 in places:
		var beside: float = absf(at.x) - half.x
		var over: float = absf(at.y) - half.y
		if maxf(beside, over) <= 0.0:
			continue
		if beside > over:
			out[Side.STARBOARD if at.x > 0.0 else Side.PORT] += 1
		else:
			out[Side.ABOVE if at.y > 0.0 else Side.BELOW] += 1
	return out


func test_one_wing_alone_makes_the_whole_formation_sides_first() -> void:
	for type: StringName in HULLS:
		for wanted: Array in [[1, [1, 0, 0, 0]], [2, [1, 1, 0, 0]], [5, [3, 2, 0, 0]], [6, [3, 3, 0, 0]], [8, [4, 4, 0, 0]], [9, [4, 4, 1, 0]],
				[12, [4, 4, 2, 2]]]:
			assert_eq(_count(type, _deal(type, [wanted[0]])[0]), Array(wanted[1], TYPE_INT, "", null), "%s, %d fighters" % [type, wanted[0]])


func test_two_three_and_four_wings_each_have_their_side() -> void:
	for type: StringName in HULLS:
		var n: int = _hulls[type]["strong"]
		var third := Vector2i(ceili(n * 0.5), floori(n * 0.5))
		for wings: int in range(2, 5):
			var sizes: Array = []
			sizes.resize(wings)
			sizes.fill(n)
			var dealt: Array[PackedVector3Array] = _deal(type, sizes)
			var wanted: Array = [[n, 0, 0, 0], [0, n, 0, 0], [0, 0, third.x, third.y] if wings == 3 else [0, 0, n, 0], [0, 0, 0, n]]
			for k: int in wings:
				assert_eq(_count(type, dealt[k]), Array(wanted[k], TYPE_INT, "", null), "%s, wing %d of %d" % [type, k + 1, wings])


func test_more_than_four_double_up_on_starboard_then_port() -> void:
	var dealt: Array[PackedVector3Array] = _deal(&"ea_omega", [8, 8, 8, 8, 8, 8])
	assert_eq(_count(&"ea_omega", dealt[4]), [8, 0, 0, 0] as Array[int])
	assert_eq(_count(&"ea_omega", dealt[5]), [0, 8, 0, 0] as Array[int])


func test_every_place_is_clear_of_the_hull_the_others_the_lanes_and_the_guns() -> void:
	for type: StringName in HULLS:
		var half: Vector3 = _hulls[type]["half"]
		var berths: CarrierCradles = _hulls[type]["berths"]
		for wings: int in range(1, 7):
			var sizes: Array = []
			sizes.resize(wings)
			sizes.fill(_hulls[type]["strong"])
			var all := PackedVector3Array()
			for places: PackedVector3Array in _deal(type, sizes):
				all.append_array(places)
			var nearest: float = INF
			var closest: float = INF
			var barred: int = 0
			for i: int in all.size():
				nearest = minf(nearest, maxf(absf(all[i].x) - half.x, absf(all[i].y) - half.y))
				for j: int in i:
					closest = minf(closest, all[i].distance_to(all[j]))
				for b: int in berths.count():
					var rel: Vector3 = all[i] - berths.positions[b]
					var along: float = rel.dot(berths.out_axis(b))
					var off: float = (rel - berths.out_axis(b) * along).length()
					barred += 1 if along > 0.0 and along < CarrierPlaces.LANE_OUT_M and off < 100.0 else 0
			assert_gt(nearest, 100.0, "%s, %d wings: off the hull, and so off the line ahead of its bow" % [type, wings])
			assert_gt(closest, SPACING_M - 0.1, "%s, %d wings: apart" % [type, wings])
			assert_eq(barred, 0, "%s, %d wings: in a bay's way out" % [type, wings])


func test_a_wing_that_loses_its_last_fighters_stays_even() -> void:
	for n: int in range(2, 9):
		var counts: Array[int] = _count(&"ea_nova", _deal(&"ea_nova", [n])[0])
		assert_between(counts[Side.STARBOARD] - counts[Side.PORT], 0, 1, "%d fighters" % n)


# Nearer in, a fighter has too little thrust to get out of the way of a bow that comes up at it in full.
func test_the_groups_above_and_below_stand_outside_the_circle_the_hulls_ends_make() -> void:
	for type: StringName in HULLS:
		var half: Vector3 = _hulls[type]["half"]
		var n: int = _hulls[type]["strong"]
		for places: PackedVector3Array in _deal(type, [n, n, n, n]).slice(2):
			var middle := Vector3.ZERO
			for at: Vector3 in places:
				middle += at / places.size()
			assert_gt(Vector2(middle.y, middle.z).length(), half.z, type)


func test_the_raiders_carrier_that_launches_to_all_sides_has_its_two_wings_near() -> void:
	var cap: CapitalShip = CapitalShip.create(&"raider_strike_carrier", Factions.RAIDERS, "PLACES", Vector3.ZERO)
	var half: Vector3 = cap.half_extents()
	var cradles: CarrierCradles = cap.pads.cradles
	var dealt: Array[PackedVector3Array] = CarrierPlaces.deal(half, cradles, PackedInt32Array([6, 6]), RAIDER_SPACING_M)
	for k: int in 2:
		for at: Vector3 in dealt[k]:
			assert_gt(at.x * (1.0 if k == 0 else -1.0), half.x + 100.0, "wing %d on its side" % (k + 1))
			assert_lt(at.length(), 1000.0, "and near the ship")
			for b: int in cradles.count():
				var rel: Vector3 = at - cradles.positions[b]
				var along: float = rel.dot(cradles.out_axis(b))
				var off: float = (rel - cradles.out_axis(b) * along).length()
				assert_true(along < 0.0 or off > 30.0, "out of bay %d's way" % b)
	cap.free()
