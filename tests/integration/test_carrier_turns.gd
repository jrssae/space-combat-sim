extends GutTest
## A carrier that comes half round at its full rate, either way and in pitch, loses none of the fighters in formation round it: they
## fly clear of the hull as it swings, and come back once it is steady.

const ALL: int = 9
const WAYS: Array[StringName] = [&"yaw_right", &"yaw_left", &"pitch_up", &"pitch_down"]


# Each way round with every wing out.
func _all_ways(type: StringName, fighters: int) -> void:
	var end: Dictionary = await CarrierTurnCase.fly(self, type, WAYS.map(func(way: StringName) -> Array: return [way, ALL]), 11.0)
	assert_eq(end["out"], [fighters, fighters, fighters, fighters], "every wing is out")
	for k: int in WAYS.size():
		assert_almost_eq(float(end["turned"][k]), PI, 0.05, "%s %s: half round" % [type, WAYS[k]])
	assert_eq(end["lost"], [0, 0, 0, 0], "%s, lost turning %s" % [type, WAYS])
	assert_eq(end["rams"], PackedStringArray(), "nobody touches the hull or another")


func test_an_omega_swings_round_among_its_four_wings() -> void:
	await _all_ways(&"ea_omega", 32)


func test_a_nova_swings_round_between_its_two_wings() -> void:
	await _all_ways(&"ea_nova", 24)


func test_a_sharlin_swings_round_among_its_three_wings() -> void:
	await _all_ways(&"minbari_sharlin", 15)


func test_fewer_wings_round_the_hull_get_clear_and_come_back() -> void:
	var end: Dictionary = await CarrierTurnCase.fly(self, &"ea_omega", [[&"yaw_right", 1], [&"yaw_left", 2], [&"pitch_up", 3]], 60.0)
	assert_eq(end["out"], [8, 16, 24])
	assert_eq(end["lost"], [0, 0, 0])
	assert_eq(end["rams"], PackedStringArray())
	assert_eq(end["formed"], end["out"], "every one is back in its place")


func test_after_a_half_turn_the_wings_at_the_sides_trade_places_and_none_crosses_over() -> void:
	var end: Dictionary = await CarrierTurnCase.fly(self, &"ea_omega", [[&"yaw_right", 2], [&"yaw_left", ALL], [&"roll_right", ALL]], 60.0)
	for k: int in 3:
		var before: PackedVector3Array = end["before"][k]
		var after: PackedVector3Array = end["after"][k]
		for w: int in before.size():
			if before[w] != Vector3.ZERO:
				assert_gt(before[w].dot(after[w]), 0.0, "carrier %d, wing %d stays where it was: %s, %s" % [k, w, before[w], after[w]])
	assert_eq(end["lost"], [0, 0, 0])
	assert_eq(end["rams"], PackedStringArray())
	assert_eq(end["formed"], end["out"], "every one is in a place")
