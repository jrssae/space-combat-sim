extends GutTest
## FighterSupport, pure: which wings may be called, the page they are on, and their places by the player's ship.


func test_never_alpha_and_never_the_wing_the_player_leads() -> void:
	assert_eq(FighterSupport.wings_for(""), ["beta", "delta", "zeta"] as Array[String])
	assert_eq(FighterSupport.wings_for("alpha"), ["beta", "delta", "zeta"] as Array[String])
	assert_eq(FighterSupport.wings_for("beta"), ["delta", "zeta"] as Array[String])


func test_the_page_has_a_ring_of_the_wings() -> void:
	var support: FighterSupport = autofree(FighterSupport.new())
	support._with["delta"] = {"met": false, "arrived": true}
	var ring: Array[Dictionary] = support.entries("alpha", [] as Array[Dictionary])
	var page: Array[Dictionary] = StationCommands.page(true, false, false, "alpha", 11, [] as Array[Dictionary], ring)
	assert_lte(page.size(), CommsMenu.MAX_SLOTS - 1, "with room for a launch of the player's own wing")
	assert_eq(page[4]["label"], "FIGHTER SUPPORT")
	assert_eq(ring.map(func(e: Dictionary) -> String: return "%s %s" % [e["label"], e["sub"]]), ["BETA call", "DELTA send home", "ZETA call"])
	assert_eq(ring[0]["payload"], "station:fighters:beta")


func test_a_wing_in_support_has_its_strength_and_what_it_does_on_its_row() -> void:
	var support: FighterSupport = autofree(FighterSupport.new())
	support._with["beta"] = {"met": false, "arrived": false}
	var state: Dictionary = {"callsign": "beta", "order": &"", "target": "", "left": 12, "full": 12, "out": 9, "launching": 0, "recalled": Vector2i.ZERO}
	var row: Dictionary = CapitalStatus.wing_rows(support.marked([state] as Array[Dictionary]))[0]
	assert_eq([row["label"], row["state"], row["share"]], ["BETA WING", "ON THE WAY", 0.75])
	support._with["beta"]["arrived"] = true
	assert_eq(CapitalStatus.wing_rows(support.marked([state] as Array[Dictionary]))[0]["state"], "COVERING YOU")


func test_places_keep_clear_of_the_hull_and_of_each_other() -> void:
	for half: Vector3 in [Vector3.ONE * 10.0, Vector3(170.0, 230.0, 850.0), Vector3(900.0, 900.0, 3000.0)]:
		var all := PackedVector3Array()
		for group: int in 3:
			all.append_array(FighterSupport.places(half, 60.0, group))
		assert_eq(all.size(), 36)
		for i: int in all.size():
			assert_false(AABB(-half, half * 2.0).grow(30.0).has_point(all[i]), "%s by %s" % [all[i], half])
			for k: int in i:
				assert_gt(all[i].distance_to(all[k]), 50.0, "%s and %s" % [all[i], all[k]])
