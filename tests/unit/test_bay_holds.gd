extends GutTest
## Where craft wait and run out beside a capital's bays (`BayHolds`): every place its own, off every lane and near the bay; two
## launches in a row on one axis turn different ways; rows on a lift share an axis, lanes side by side do not.

const HULLS: Array[StringName] = [&"ea_nova", &"ea_omega", &"ea_hyperion", &"ea_asimov", &"raider_strike_carrier", &"narn_gquan",
		&"drazi_stormfalcon", &"isa_victory"]


func _berths(type: StringName) -> CarrierCradles:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "BAYS", Vector3.ZERO)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	var out: CarrierCradles = BayBerths.of(cap.hardpoints(), HangarRules.options(type))
	cap.free()
	return out


func test_every_craft_waits_at_a_place_of_its_own_off_every_lane() -> void:
	for type: StringName in HULLS:
		var berths: CarrierCradles = _berths(type)
		var taken := PackedVector3Array()
		for k: int in 32:
			var index: int = k % berths.count()
			var from := Vector3(sin(float(k)) * 2000.0, cos(float(k * 3)) * 900.0, cos(float(k)) * 2000.0)
			var at: Vector3 = BayHolds.place(berths, index, from, taken)
			for other: Vector3 in taken:
				assert_gt(other.distance_to(at), BayHolds.SPACING_M - 0.1, "%s place %d keeps its distance" % [type, k])
			for i: int in berths.count():
				var rel: Vector3 = at - berths.positions[i]
				var along: float = rel.dot(berths.out_axis(i))
				assert_true(along < 0.0 or (rel - berths.out_axis(i) * along).length() >= BayHolds.LANE_KEEP_M - 0.1,
						"%s place %d is off lane %s" % [type, k, berths.names[i]])
			taken.append(at)


func test_each_lane_waits_on_its_own_side() -> void:
	var berths: CarrierCradles = _berths(&"ea_nova")
	var none := PackedVector3Array()
	for from: Vector3 in [Vector3(900, 0, -500), Vector3(-900, 0, -500)]:
		assert_lt(BayHolds.place(berths, 0, from, none).x, -60.0, "port")
		assert_gt(BayHolds.place(berths, 2, from, none).x, 60.0, "starboard")
		assert_gt(BayHolds.place(berths, 1, from, none).y, 60.0, "the middle lane above")
	var lone: CarrierCradles = _berths(&"raider_strike_carrier")
	assert_gt(BayHolds.place(lone, 0, Vector3(900, 0, -500), none).x, 60.0, "a lone lane: the craft's side")
	assert_lt(BayHolds.place(lone, 0, Vector3(-900, 0, -500), none).x, -60.0)


func test_a_bay_that_breaks_off_sends_and_holds_its_craft_on_that_side_alone() -> void:
	var berths: CarrierCradles = _berths(&"narn_gquan")
	assert_eq(berths.bays, PackedStringArray(["bay_low", "bay_top"]))
	for index: int in 2:
		var side: float = -1.0 if index == 0 else 1.0
		assert_eq(berths.break_of(index), side, berths.bays[index])
		var last := Vector3.ZERO
		for nth: int in 8:
			var way: Vector3 = BayHolds.way_out(berths, index, nth)
			assert_gt(side * way.y, 0.6, "%s, launch %d: steeply to its side" % [berths.bays[index], nth])
			assert_lt(way.z, -0.3, "and still ahead")
			assert_almost_eq(way.x, 0.0, 1e-6, "between the lasers")
			if nth > 0:
				assert_gt(rad_to_deg(way.angle_to(last)), 6.0, "two in a row part")
			last = way
		var taken := PackedVector3Array()
		for k: int in 12:
			var at: Vector3 = BayHolds.place(berths, index, Vector3(900.0 * sin(float(k)), side * 300.0, -900.0), taken)
			assert_gt(side * (at.y - berths.positions[index].y), 60.0, "place %d waits on that side of the lasers: %s" % [k, at])
			taken.append(at)
	assert_eq(_berths(&"ea_nova").break_of(0), 0.0, "other bays fly on ahead")


func test_launches_run_out_apart() -> void:
	var berths: CarrierCradles = _berths(&"ea_nova")
	assert_eq(berths.count(), 6)
	assert_true(BayHolds.same_axis(berths, 0, 3), "two rows on the lift, one behind the other")
	assert_false(BayHolds.same_axis(berths, 0, 1), "side by side")
	assert_eq(BayHolds.axis_of(berths, 5), 2)
	var first: Vector3 = BayHolds.way_out(berths, 0, 0)
	var second: Vector3 = BayHolds.way_out(berths, 3, 1)
	assert_gt(rad_to_deg(first.angle_to(second)), 6.0, "two in a row on one axis part")
	assert_almost_eq(BayHolds.way_out(berths, 0, BayHolds.FAN_UP_DEG.size()), first, Vector3.ONE * 1e-6, "and take turns")
	assert_lt(first.x, 0.0, "the port lane outward")
	assert_almost_eq(BayHolds.way_out(berths, 1, 0).x, 0.0, 1e-6, "the middle one straight on")
	assert_gt(BayHolds.way_out(berths, 2, 0).x, 0.0, "the starboard lane outward")


func test_a_craft_is_before_its_lane_only_on_that_side_of_the_hull() -> void:
	var berths: CarrierCradles = _berths(&"ea_hyperion")
	for index: int in berths.count():
		var out: Vector3 = berths.out_axis(index)
		var at: Vector3 = berths.approach_point(index)
		assert_true(BayHolds.before(berths, index, at), "at its approach point")
		assert_true(BayHolds.before(berths, index, at + out * 150.0 + Vector3.UP * 60.0), "farther out")
		assert_false(BayHolds.before(berths, index, at - out * 2.0 * absf(at.x)), "the other side")
		assert_false(BayHolds.before(berths, index, at - out * 30.0), "between it and the mouth")
