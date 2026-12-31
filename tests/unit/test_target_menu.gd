extends GutTest
## TargetMenu, pure (M5-T25): the categories ring with counts, a category's ring of the nearest with "none" straight
## down (one slice per entry, M8-T24; at most eight, six and MORE when there are more, Q176), what a pick returns, and B walking back out. Also HudWaypoint: the later of the pilot's pick and a script's wins.

const C := TargetCategories.Category
const OWN: StringName = Factions.EARTH_ALLIANCE
const UP := Vector2(0.0, 1.0)
const DOWN := Vector2(0.0, -1.0)

var menu: TargetMenu


func before_each() -> void:
	menu = TargetMenu.new()


func after_all() -> void:
	Factions.reset()


func _info(id: int, range_m: float, faction: StringName = Factions.RAIDERS, role: int = Targetable.Role.SHIP, broadcast_m: float = 0.0,
		display_name: String = "") -> TargetInfo:
	var info := TargetInfo.new(id, display_name if not display_name.is_empty() else "Raider %d" % id, faction, Vector3(0.0, 0.0, -range_m))
	info.role = role
	info.broadcast_range_m = broadcast_m
	return info


# Seven raiders inside 5 km, three beyond, two allies, a civilian and two buoys.
func _battle() -> Array[TargetInfo]:
	var out: Array[TargetInfo] = []
	for i: int in 7:
		out.append(_info(10 + i, 4200.0 - 500.0 * float(i)))
	for i: int in 3:
		out.append(_info(30 + i, 8000.0 + 1000.0 * float(i)))
	out.append(_info(40, 600.0, OWN, Targetable.Role.SHIP, 1.0e5, "Alpha 2"))
	out.append(_info(41, 12000.0, OWN, Targetable.Role.SHIP, 1.0e5, "Alpha 3"))
	out.append(_info(50, 3000.0, &"narn", Targetable.Role.CIVILIAN, 15000.0, "Narn transport"))
	out.append(_info(60, 40000.0, Factions.NEUTRAL, Targetable.Role.BEACON, 1.0e6, "Nav Alpha"))
	out.append(_info(61, 900.0, Factions.NEUTRAL, Targetable.Role.BEACON, 1.0e6, "Nav Beta"))
	return out


func _objectives() -> Array[Dictionary]:
	return [
		{"text": "Escort the Narn transport to NAV BETA", "label": "Narn transport", "target_id": 50, "point": null,
				"position": Vector3(0.0, 0.0, -3000.0)},
		{"text": "Reach the gate", "label": "gate", "target_id": 0, "point": UniversePos.new(0.0, 0.0, -2500.0),
				"position": Vector3(0.0, 0.0, -2500.0)},
	]


func _open_category(category: C) -> void:
	menu.open(_battle(), Vector3.ZERO, OWN, _objectives())
	menu.radial.set_highlight(TargetCategories.ORDER.find(category))
	assert_true(menu.select().is_empty(), "opening a category picks nothing")


func _labels() -> Array[String]:
	var out: Array[String] = []
	for slot: Dictionary in menu.radial.slots():
		out.append(str(slot.get("label", "")))
	return out


func test_the_first_ring_is_the_six_categories_with_counts() -> void:
	menu.open(_battle(), Vector3.ZERO, OWN, _objectives())
	assert_true(menu.is_open())
	assert_eq(menu.page_name(), "categories")
	assert_eq(_labels(), ["ENEMIES", "ALLIES", "CIVILIAN", "UNKNOWN", "NAVIGATION", "OBJECTIVES"] as Array[String])
	var subs: Array[String] = []
	for slot: Dictionary in menu.radial.slots():
		subs.append(str(slot["sub"]))
	assert_eq(subs, ["7 in range", "2", "1", "3", "2", "2"] as Array[String])
	assert_eq(menu.radial.highlight(), 0, "it opens on ENEMIES, at the top")
	assert_eq(menu.radial.title(), "TACTICAL PAUSE")
	assert_eq(menu.radial.slots()[0]["color"], Factions.HOSTILE_COLOR)
	assert_eq(menu.radial.slots()[3]["color"], Factions.UNIDENTIFIED_COLOR)


func test_empty_categories_are_dimmed_and_the_ring_opens_on_a_full_one() -> void:
	menu.open([_info(1, 900.0, &"", Targetable.Role.BEACON)] as Array[TargetInfo], Vector3.ZERO, OWN, [] as Array[Dictionary])
	var empty: Array[bool] = []
	for slot: Dictionary in menu.radial.slots():
		empty.append(bool(slot["empty"]))
	assert_eq(empty, [true, true, true, true, false, true] as Array[bool])
	assert_eq(menu.radial.highlighted()["label"], "NAVIGATION")


func test_a_category_ring_holds_the_nearest_seven_and_none_in_the_down_slice() -> void:
	_open_category(C.ENEMIES)
	assert_eq(menu.page_name(), "enemies")
	assert_eq(menu.radial.depth(), 2)
	assert_eq(menu.radial.title(), "TACTICAL PAUSE · ENEMIES")
	assert_eq(_labels(), ["RAIDER 16", "RAIDER 15", "RAIDER 14", "RAIDER 13", "NONE", "RAIDER 12", "RAIDER 11", "RAIDER 10"]
			as Array[String], "all seven, nearest first, clockwise from the top, none straight down")
	assert_eq(str(menu.radial.slots()[0]["sub"]), "1.2 km")
	assert_true(menu.point(DOWN))
	assert_eq(str(menu.radial.highlighted()["label"]), "NONE")


func test_every_category_ring_has_one_slice_per_entry_and_none_down() -> void:
	# M8-T24 (D90): no blank slices; "none" straight down on an even ring, the first slice past down on an odd one.
	for category: C in TargetCategories.ORDER:
		var name: String = TargetCategories.NAMES[category]
		_open_category(category)
		var count: int = mini(menu.count(category), TargetCategories.RING_SIZE) + 1
		assert_eq(menu.radial.slice_count(), count, "%s: its entries and none" % name)
		assert_does_not_have(_labels(), "", "%s: no blank slice" % name)
		assert_eq(_labels()[RadialMenu.none_slice(count)], "NONE", name)
		menu.point(DOWN)
		assert_eq(menu.radial.highlighted()["label"], "NONE", "%s: the stick pulled down finds none" % name)
		menu.close()
	_open_category(C.ALLIES)
	assert_eq(_labels(), ["ALPHA 2", "ALPHA 3", "NONE"] as Array[String], "two allies and none: three slices of 120 degrees")


func test_picking_a_ship_returns_it_as_the_target_and_closes() -> void:
	_open_category(C.ENEMIES)
	menu.radial.set_highlight(1)
	var picked: Dictionary = menu.select()
	assert_eq(picked["action"], TargetMenu.ACTION_TARGET)
	assert_eq(int(picked["id"]), 15)
	assert_false(menu.is_open(), "a pick closes the menu")
	assert_eq(menu.radial.closed_by, &"pick")
	assert_eq(menu.page_name(), "")
	_open_category(C.ALLIES)
	assert_eq(_labels().slice(0, 2), ["ALPHA 2", "ALPHA 3"] as Array[String])
	assert_eq(menu.select()["action"], TargetMenu.ACTION_TARGET)
	_open_category(C.CIVILIAN)
	assert_eq(int(menu.select()["id"]), 50)


func test_a_navigation_target_that_offers_an_interaction_is_the_target() -> void:
	# M7-T27: a station bay (or the gate) is picked from NAVIGATION as the target, so a hold of X can act on it.
	var candidates: Array[TargetInfo] = _battle()
	var bay: TargetInfo = _info(62, 1500.0, Factions.NEUTRAL, Targetable.Role.BEACON, 1.0e6, "Babylon 5 cargo bay")
	bay.interaction_kind = &"cargo"
	candidates.append(bay)
	menu.open(candidates, Vector3.ZERO, OWN, _objectives())
	menu.radial.set_highlight(TargetCategories.ORDER.find(C.NAVIGATION))
	menu.select()
	assert_eq(_labels().slice(0, 2), ["BABYLON 5 CARGO BAY", "NAV BETA"] as Array[String], "places to act on come first")
	menu.radial.set_highlight(0)
	var picked: Dictionary = menu.select()
	assert_eq(picked["action"], TargetMenu.ACTION_TARGET)
	assert_eq(int(picked["id"]), 62)


func test_unknown_contacts_have_no_name() -> void:
	_open_category(C.UNKNOWN)
	assert_eq(_labels(), ["UNKNOWN", "UNKNOWN", "NONE", "UNKNOWN"] as Array[String], "four slices, none straight down")
	assert_eq(str(menu.radial.slots()[0]["sub"]), "8.0 km")
	var picked: Dictionary = menu.select()
	assert_eq(picked["action"], TargetMenu.ACTION_TARGET)
	assert_eq(int(picked["id"]), 30, "the nearest unknown")
	assert_eq(str(picked["label"]), "UNKNOWN")


func test_a_beacon_or_an_objective_becomes_the_waypoint() -> void:
	_open_category(C.NAVIGATION)
	assert_eq(_labels().slice(0, 2), ["NAV BETA", "NAV ALPHA"] as Array[String])
	var beacon: Dictionary = menu.select()
	assert_eq(beacon["action"], TargetMenu.ACTION_WAYPOINT)
	assert_eq(int(beacon["id"]), 61)
	assert_eq(str(beacon["label"]), "NAV BETA")
	_open_category(C.OBJECTIVES)
	assert_eq(_labels()[0], "ESCORT THE NARN…", "a long objective is cut on its slice")
	assert_eq(str(menu.radial.slots()[0]["detail"]), "ESCORT THE NARN TRANSPORT TO NAV BETA", "and whole under the ring")
	assert_eq(str(menu.radial.slots()[0]["sub"]), "NARN TRANSPORT  3.0 km")
	assert_eq(_labels()[1], "REACH THE GATE")
	var ship: Dictionary = menu.select()
	assert_eq(ship["action"], TargetMenu.ACTION_WAYPOINT)
	assert_true(bool(ship["targets"]), "an objective's ship is the target as well")
	_open_category(C.OBJECTIVES)
	menu.radial.set_highlight(1)
	var place: Dictionary = menu.select()
	assert_false(bool(place["targets"]), "a bare place is no target")
	assert_eq(place["action"], TargetMenu.ACTION_WAYPOINT)
	assert_eq(int(place["id"]), 0, "a bare place has no contact")
	assert_not_null(place["point"])


func test_an_objectives_plain_beacon_or_ship_out_of_reach_is_the_waypoint_only() -> void:
	for id: int in [60, 999]:
		menu.open(_battle(), Vector3.ZERO, OWN, [{"text": "Go", "label": "it", "target_id": id, "point": null, "position": Vector3.ZERO}])
		menu.radial.set_highlight(TargetCategories.ORDER.find(C.OBJECTIVES))
		assert_true(menu.select().is_empty())
		var picked: Dictionary = menu.select()
		assert_eq(int(picked["id"]), id)
		assert_false(bool(picked["targets"]))


func test_none_clears_that_kind_of_selection() -> void:
	for category: C in [C.ENEMIES, C.ALLIES, C.CIVILIAN, C.UNKNOWN]:
		_open_category(category)
		menu.point(DOWN)
		assert_eq(menu.select()["action"], TargetMenu.ACTION_CLEAR_TARGET, TargetCategories.NAMES[category])
		assert_false(menu.is_open())
	for category: C in [C.NAVIGATION, C.OBJECTIVES]:
		_open_category(category)
		menu.point(DOWN)
		assert_eq(menu.select()["action"], TargetMenu.ACTION_CLEAR_WAYPOINT, TargetCategories.NAMES[category])


func test_back_goes_to_the_categories_then_closes() -> void:
	_open_category(C.CIVILIAN)
	assert_true(menu.back(), "back from a category: the categories")
	assert_eq(menu.page_name(), "categories")
	assert_eq(menu.radial.highlight(), 2, "still on the category it came from")
	assert_false(menu.back(), "back from the categories closes")
	assert_false(menu.is_open())
	assert_eq(menu.radial.closed_by, &"back")


func test_an_empty_category_still_offers_none_and_ten_objectives_show_six_and_more() -> void:
	var objectives: Array[Dictionary] = []
	for i: int in 10:
		objectives.append({"text": "Objective %d" % i, "label": "p", "target_id": 0, "point": null, "position": Vector3.ZERO})
	menu.open([] as Array[TargetInfo], Vector3.ZERO, OWN, objectives)
	assert_eq(str(menu.radial.slots()[0]["sub"]), "0 in range")
	assert_eq(menu.count(C.OBJECTIVES), 10, "every objective counts")
	menu.radial.set_highlight(TargetCategories.ORDER.find(C.ENEMIES))
	assert_true(menu.select().is_empty())
	assert_eq(_labels(), ["NONE"] as Array[String], "a ring of one")
	assert_eq(menu.radial.highlight(), 0, "the highlight starts on the only entry")
	assert_eq(menu.select()["action"], TargetMenu.ACTION_CLEAR_TARGET)
	menu.open([] as Array[TargetInfo], Vector3.ZERO, OWN, objectives)
	menu.radial.set_highlight(TargetCategories.ORDER.find(C.OBJECTIVES))
	menu.select()
	assert_eq(_labels(), ["OBJECTIVE 0", "OBJECTIVE 1", "OBJECTIVE 2", "OBJECTIVE 3", "NONE", "OBJECTIVE 4", "OBJECTIVE 5", "MORE"]
			as Array[String], "six objectives in the mission's order, NONE down, MORE last")
	assert_eq(str(menu.radial.slots()[7]["sub"]), "4 more")


func test_a_ring_of_ten_candidates_holds_the_nearest_six_more_and_none() -> void:
	# Q176: a ring has at most eight slices; with more contacts than seven it holds the nearest six, MORE and NONE.
	var candidates: Array[TargetInfo] = []
	for i: int in 10:
		candidates.append(_info(100 + i, 500.0 + 100.0 * float(i)))
	menu.open(candidates, Vector3.ZERO, OWN)
	assert_eq(menu.count(C.ENEMIES), 10)
	menu.radial.set_highlight(TargetCategories.ORDER.find(C.ENEMIES))
	menu.select()
	assert_eq(_labels(), ["RAIDER 100", "RAIDER 101", "RAIDER 102", "RAIDER 103", "NONE", "RAIDER 104", "RAIDER 105", "MORE"]
			as Array[String], "the nearest six, NONE straight down, MORE last")
	assert_eq(str(menu.radial.slots()[7]["sub"]), "4 more")
	assert_eq(menu.radial.slots()[7]["payload"]["action"], TargetMenu.ACTION_MORE)
	assert_eq(menu.radial.slots()[7]["color"], Factions.HUD_LINE_COLOR)
	menu.close()
	candidates.resize(7)
	menu.open(candidates, Vector3.ZERO, OWN)
	menu.radial.set_highlight(TargetCategories.ORDER.find(C.ENEMIES))
	menu.select()
	assert_eq(menu.radial.slice_count(), 8, "seven fit with NONE: no MORE")
	assert_false(_labels().has("MORE"))


func test_the_launch_base_heads_allies_whatever_is_nearer() -> void:
	# Maintainer, 2026-11-20: the base the player launched from is always listed in ALLIES while it is a candidate, first.
	var candidates: Array[TargetInfo] = []
	for i: int in 10:
		candidates.append(_info(200 + i, 300.0 + 50.0 * float(i), OWN, Targetable.Role.SHIP, 1.0e5, "Alpha %d" % (i + 2)))
	var base: TargetInfo = _info(77, 9000.0, OWN, Targetable.Role.SHIP, 1.0e6, "Babylon 5")
	candidates.append(base)
	menu.open(candidates, Vector3.ZERO, OWN, [] as Array[Dictionary], 77)
	menu.radial.set_highlight(TargetCategories.ORDER.find(C.ALLIES))
	menu.select()
	assert_eq(_labels()[0], "BABYLON 5", "pinned at the top, the farthest of eleven")
	assert_eq(_labels().size(), 8, "it counts toward the six shown beside MORE and NONE")
	assert_eq(_labels()[7], "MORE")
	menu.close()
	menu.open(candidates, Vector3.ZERO, OWN)
	menu.radial.set_highlight(TargetCategories.ORDER.find(C.ALLIES))
	menu.select()
	assert_false(_labels().has("BABYLON 5"), "no launch base (an escort with none): nothing pinned, range alone")
	menu.close()
	candidates.erase(base)
	menu.open(candidates, Vector3.ZERO, OWN, [] as Array[Dictionary], 77)
	menu.radial.set_highlight(TargetCategories.ORDER.find(C.ALLIES))
	menu.select()
	assert_false(_labels().has("BABYLON 5"), "destroyed or out of range, it is no candidate and drops out")
	assert_eq(_labels()[0], "ALPHA 2")


func test_range_text() -> void:
	assert_eq(TargetMenu.range_text(850.4), "850 m")
	assert_eq(TargetMenu.range_text(1900.0), "1.9 km")
	assert_eq(TargetMenu.range_text(40000.0), "40.0 km")


func test_the_later_of_the_pilots_pick_and_a_scripts_waypoint_wins() -> void:
	var w := HudWaypoint.new()
	assert_true(w.shows_script(), "nothing picked: the script's, if it has one")
	assert_eq(w.describe(), "none")
	w.offer_script("mission:1")
	assert_eq(w.describe(), "script")
	w.set_pick("NAV BETA", 61)
	w.offer_script("mission:1")
	assert_true(w.shows_pick(), "the pilot spoke last")
	assert_eq(w.describe(), "NAV BETA")
	w.offer_script("mission:2")
	assert_false(w.shows_pick(), "the script set a waypoint anew: it wins")
	assert_true(w.shows_script())
	w.clear_pick()
	w.offer_script("mission:2")
	assert_false(w.shows_script(), "none, picked by the pilot, hides the script's too")
	assert_false(w.shows_pick())
	assert_eq(w.describe(), "none")
	w.offer_script("")
	assert_true(w.shows_script(), "until the script speaks again, even to clear its own")
	w.set_pick("NAV ALPHA", 60)
	w.drop_pick()
	assert_true(w.shows_script(), "a pick whose target is gone hands back to the script")
	assert_true(w.pick.is_empty())


# 500 candidates around the origin, half of them raiders, the rest allies, civilians and buoys that broadcast.
func _five_hundred() -> Array[TargetInfo]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261111
	var out: Array[TargetInfo] = []
	for i: int in 500:
		var info: TargetInfo = _info(i + 1, rng.randf_range(100.0, 24000.0))
		info.position = Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized() \
				* info.position.length()
		match i % 4:
			1:
				info.faction = OWN
				info.broadcast_range_m = 1.0e5
			2:
				info.faction = &"narn"
				info.role = Targetable.Role.CIVILIAN
				info.broadcast_range_m = 15000.0
			3:
				if i % 8 == 3:
					info.role = Targetable.Role.BEACON
					info.broadcast_range_m = 1.0e6
		out.append(info)
	return out


func test_opening_on_five_hundred_candidates_is_one_cheap_pass() -> void:
	var candidates: Array[TargetInfo] = _five_hundred()
	var best_usec: int = 1 << 60
	for _i: int in 20:
		var started: int = Time.get_ticks_usec()
		menu.open(candidates, Vector3.ZERO, OWN, _objectives())
		best_usec = mini(best_usec, Time.get_ticks_usec() - started)
		menu.close()
	gut.p("TargetMenu.open on 500 candidates: %d us (best of 20)" % best_usec)
	menu.open(candidates, Vector3.ZERO, OWN, _objectives())
	var total: int = 0
	for category: C in [C.ENEMIES, C.ALLIES, C.CIVILIAN, C.UNKNOWN, C.NAVIGATION]:
		total += menu.count(category)
	assert_eq(total, 500, "every candidate is counted in one category")
	var built: int = TargetInfo.built_count
	for category: C in TargetCategories.ORDER:
		menu.radial.set_highlight(TargetCategories.ORDER.find(category))
		menu.select()
		assert_lte(menu.radial.slice_count(), TargetMenu.RING_SLICES, "never more than eight slices")
		menu.back()
	assert_eq(TargetInfo.built_count, built, "the rings are cut from the one sorted read: nothing is built again")
	# Opening is per event, during a pause: half a frame at 60 fps is plenty, and far above what it takes.
	WallClockBudget.assert_under(self, float(best_usec), 8000.0, "opening the menu on 500 candidates stays under 8 ms")
