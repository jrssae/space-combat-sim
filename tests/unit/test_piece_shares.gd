extends GutTest
## Whose hull points went while several ships flew as one (`PieceShares`): what the total lost falls on each by what its own sections
## took, never more than it has, and nothing is lost or won in the sharing.


func _settled(points: Array, most: Array, weights: Array, change: float) -> Array:
	return Array(PieceShares.settled(PackedFloat64Array(points), PackedFloat64Array(most), PackedFloat64Array(weights), change))


func test_nothing_lost_leaves_each_what_it_had() -> void:
	assert_eq(_settled([500.0, 120.0, 300.0], [500.0, 200.0, 300.0], [0.0, 0.0, 0.0], 0.0), [500.0, 120.0, 300.0])


func test_the_loss_falls_on_whoever_was_hit() -> void:
	assert_eq(_settled([500.0, 200.0, 300.0], [500.0, 200.0, 300.0], [0.0, 80.0, 0.0], -80.0), [500.0, 120.0, 300.0])
	assert_eq(_settled([500.0, 200.0, 300.0], [500.0, 200.0, 300.0], [30.0, 10.0, 0.0], -80.0), [440.0, 180.0, 300.0])


func test_a_loss_no_section_took_falls_on_all_by_what_they_have() -> void:
	assert_eq(_settled([500.0, 200.0, 300.0], [500.0, 200.0, 300.0], [0.0, 0.0, 0.0], -100.0), [450.0, 180.0, 270.0])


func test_what_is_too_much_for_one_falls_on_the_others() -> void:
	var out: Array = _settled([500.0, 20.0, 300.0], [500.0, 200.0, 300.0], [10.0, 90.0, 0.0], -200.0)
	assert_eq(out[1], 0.0, "it has no more to lose")
	assert_almost_eq(float(out[0] + out[1] + out[2]), 620.0, 1e-6, "and the total is the ship's")
	assert_almost_eq(float(out[2]), 300.0, 1e-6, "while the one that was hit too has points left, the third keeps its own")


func test_a_mended_ship_shares_the_gain_and_none_goes_past_its_most() -> void:
	assert_eq(_settled([400.0, 190.0, 100.0], [500.0, 200.0, 300.0], [0.0, 50.0, 50.0], 40.0), [400.0, 200.0, 130.0])


func test_one_that_is_not_there_gets_nothing() -> void:
	assert_eq(_settled([500.0, 0.0, 300.0], [500.0, 0.0, 300.0], [0.0, 0.0, 0.0], -80.0), [450.0, 0.0, 270.0])
