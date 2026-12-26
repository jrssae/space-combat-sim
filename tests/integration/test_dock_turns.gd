extends GutTest
## A carrier that turns hard while its recalled fighters come in loses none, whenever the turn begins: its hull swings the craft it is drawing
## in through those beside it, and afterwards each has its bay on the other side. The big hulls are in `test_dock_turns_big`.


# Every one of `turns` ends with every fighter home within `seconds`, nobody hit.
func _all_home(type: StringName, turns: Array, seconds: float) -> void:
	var end: Dictionary = await DockTurnCase.fly(self, type, turns, seconds)
	assert_gt((end["in_hand"] as Array).max(), 0, "some turns begin as a fighter is being drawn in")
	for k: int in turns.size():
		var what: String = "%s, %s from %.1f s on" % [type, turns[k][0], turns[k][1]]
		assert_gt(int(end["out"][k]), 0, what)
		assert_eq(end["rams"][k], [], what)
		assert_eq([end["home"][k], end["lost"][k]], [end["out"][k], 0], "%s: all home" % what)
	assert_eq(end["apart"], 0, "and they touch each other again")


func test_a_hyperion_takes_its_fighters_in_whenever_it_turns() -> void:
	await _all_home(&"ea_hyperion", DockTurnCase.half_turns(8.5, 0.5, 10), 70.0)


# In a fight it turns again before the last one is home: each half turn takes the lanes to the other side once more.
# Now and then a fighter misses its way in by a turn or two and is home after the next, so at 86 or 120 s rather than 52. The hull is
# steady for 28 s or more between two turns of 10 s.
func test_a_hyperion_that_turns_again_and_again_has_them_all_home() -> void:
	var turns: Array = []
	for first_s: float in [10.5, 12.0]:
		for every_s: float in [38.0, 41.0, 44.0, 47.0]:
			turns.append([&"yaw_right", first_s, PI, every_s])
			turns.append([&"yaw_left", first_s, PI, every_s])
	await _all_home(&"ea_hyperion", turns, 130.0)


func test_a_strike_carrier_takes_its_fighters_in_whenever_it_turns() -> void:
	await _all_home(&"raider_strike_carrier", DockTurnCase.half_turns(5.0, 2.0, 5), 75.0)
