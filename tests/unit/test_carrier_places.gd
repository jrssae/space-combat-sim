extends GutTest
## Where a carrier's wings fly beside it (`CarrierPlaces`): every fighter's place clear of the hull, of every other fighter's
## and of every bay's way out, for each carrier's own hull, bays and wings.

const HULLS: Array[StringName] = [&"ea_nova", &"ea_omega", &"ea_hyperion"]


func _places(type: StringName) -> Dictionary:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "PLACES", Vector3.ZERO)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	var options: Dictionary = HangarRules.options(type)
	var berths: CarrierCradles = BayBerths.of(cap.hardpoints(), options)
	var sizes := PackedInt32Array(options["wings"] as Array)
	var half: Vector3 = cap.half_extents()
	cap.free()
	var leaders: PackedVector3Array = CarrierPlaces.leaders(half, berths, sizes, Formation.DEFAULT_SPACING_M)
	var all := PackedVector3Array()
	var shape := Formation.new()
	for k: int in sizes.size():
		for slot: int in sizes[k]:
			all.append(leaders[k] + shape.offset(slot, sizes[k] - 1))
	return {"half": half, "berths": berths, "leaders": leaders, "all": all, "sizes": sizes}


func test_every_place_is_clear_of_the_hull_and_of_every_other() -> void:
	for type: StringName in HULLS:
		var p: Dictionary = _places(type)
		var half: Vector3 = p["half"]
		var all: PackedVector3Array = p["all"]
		for i: int in all.size():
			var beside: float = maxf(absf(all[i].x) - half.x, absf(all[i].y) - half.y)
			assert_gt(beside, CarrierPlaces.HULL_GAP_M - 1.0, "%s place %d stands off the skin" % [type, i])
			for j: int in i:
				assert_gt(all[i].distance_to(all[j]), Formation.DEFAULT_SPACING_M - 0.1, "%s places %d and %d" % [type, i, j])


func test_every_place_is_off_every_bays_way_out() -> void:
	for type: StringName in HULLS:
		var p: Dictionary = _places(type)
		var berths: CarrierCradles = p["berths"]
		for at: Vector3 in p["all"]:
			for i: int in berths.count():
				var rel: Vector3 = at - berths.positions[i]
				var along: float = rel.dot(berths.out_axis(i))
				var off: float = (rel - berths.out_axis(i) * along).length()
				assert_true(along < 0.0 or along > CarrierPlaces.LANE_OUT_M or off > 150.0,
						"%s: %s is %.0f m along and %.0f m off lane %s" % [type, at, along, off, berths.names[i]])


func test_the_wings_stand_to_starboard_and_port_behind_the_bow() -> void:
	for type: StringName in HULLS:
		var p: Dictionary = _places(type)
		var leaders: PackedVector3Array = p["leaders"]
		for k: int in leaders.size():
			assert_eq(signf(leaders[k].x), 1.0 if k % 2 == 0 else -1.0, "%s wing %d" % [type, k])
			assert_gt(leaders[k].z, -(p["half"] as Vector3).z, "%s wing %d is behind the bow's guns" % [type, k])
			assert_eq(leaders[k].y, 0.0, "%s wing %d is level with the hull" % [type, k])
