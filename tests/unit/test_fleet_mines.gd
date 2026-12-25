extends GutTest
## A fleet file's minefields: laid by its own side, clear of its own warships' way, and only for a fleet that stands there already.

const BOX: Dictionary = {"id": "a", "pattern": "box", "centre": [0, 0, -3000], "size": [800, 800, 400], "count": 20}


func _fleet(field: Dictionary, faction: String = "earth_alliance") -> Variant:
	return FleetData.from_data({"id": "x", "name": "X", "text": "A line.", "faction": faction, "minefields": [field],
			"capitals": [{"type": "ea_hyperion", "offset": [-1200, 0, 0]}, {"type": "ea_hyperion", "offset": [1200, 0, 0]}]})


func _refused(field: Dictionary, word: String, faction: String = "earth_alliance") -> void:
	var got: Variant = _fleet(field, faction)
	assert_true(got is String, "refused for %s" % word)
	assert_string_contains(str(got), word)


func test_the_mines_are_the_fleets_own() -> void:
	var fleet: Dictionary = _fleet(BOX)
	assert_eq(fleet["minefields"][0]["faction"], "earth_alliance")
	assert_eq(MineFieldPlan.place(fleet["minefields"][0]).rows.size(), 20)
	assert_true(FleetMines.has_any(fleet, &"earth_alliance", FleetData.PLACED))
	assert_true(FleetMines.has_any(fleet, &"renegades", FleetData.PLACED), "another flag with mines lays its own")
	assert_false(FleetMines.has_any(fleet, &"raiders", FleetData.PLACED), "a side without mines lays none")
	assert_false(FleetMines.has_any(fleet, &"earth_alliance", FleetData.JUMP), "it has only just come in")


func test_wrong_minefields_are_refused() -> void:
	_refused(BOX.merged({"faction": "raiders"}), "the fleet's own")
	_refused(BOX.merged({"pattern": "star"}, true), "pattern")
	_refused(BOX.merged({"count": 201}, true), "at most 200")
	_refused(BOX.merged({"color": 1}), "color")
	_refused(BOX, "no mines", "raiders")


func test_a_field_in_a_warships_way_is_refused() -> void:
	_refused(BOX.merged({"centre": [1200, 0, -9000]}, true), "in the way of warship 2")
	_refused(BOX.merged({"size": [2400, 800, 400]}, true), "in the way of warship")
	assert_true(_fleet(BOX.merged({"centre": [1200, 1500, -9000]}, true)) is Dictionary, "over it is clear")
