extends GutTest
## The openings in a ship's hardpoints (`NozzleMouth`): what is read, what is left out, and the outline each gives its plume.

const NOZZLES: PackedStringArray = ["l_main", "r_main", "l_retro", "r_retro"]


func _entry(more: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"name": "slot", "position": [1.0, 2.0, 3.0], "exhaust": [0.0, 0.0, 1.0], "half_m": [2.0, 0.5], "of": ["r_main"]}
	out.merge(more, true)
	return out


func _one(more: Dictionary = {}) -> NozzleMouth:
	var read: Array[NozzleMouth] = NozzleMouth.read_all([_entry(more)], NOZZLES)
	return read[0] if not read.is_empty() else null


func test_a_mouth_is_read_with_the_nozzles_that_feed_it() -> void:
	var mouth: NozzleMouth = _one({"of": ["l_main", "r_main"]})
	assert_eq([mouth.name, mouth.position, mouth.half_m], ["slot", Vector3(1.0, 2.0, 3.0), Vector2(2.0, 0.5)])
	assert_eq(mouth.nozzles, PackedInt32Array([0, 1]))
	assert_true(mouth.is_oval(), "no corners given")
	assert_almost_eq(mouth.radius_m(), 1.0, 1e-6)


func test_a_broken_one_is_left_out() -> void:
	assert_eq(NozzleMouth.read_all(null, NOZZLES).size(), 0)
	for more: Dictionary in [{"position": null}, {"exhaust": [0.0, 0.0, 0.0]}, {"half_m": [1.0]}, {"half_m": [1.0, 0.0]}, {"of": ["nobody_main"]}, {"of": []}, {"taper": 0.0}]:
		assert_null(_one(more), str(more))


func test_the_outlines() -> void:
	for point: Vector2 in _one().outline():
		assert_almost_eq(point.length(), 1.0, 1e-5, "an oval is the unit circle")
	var slot: PackedVector2Array = _one({"corner_m": 0.1}).outline()
	assert_eq(slot.size(), 4 * NozzleMouth.CORNER_POINTS)
	assert_almost_eq(slot[0], Vector2(1.0, 0.8), Vector2.ONE * 1e-5, "the first corner starts a corner's radius under the top")
	assert_almost_eq(slot[NozzleMouth.CORNER_POINTS - 1], Vector2(0.95, 1.0), Vector2.ONE * 1e-5, "and ends as far in from the end")
	var round_ended: PackedVector2Array = _one({"corner_m": 9.0}).outline()
	assert_almost_eq(round_ended[0], Vector2(1.0, 0.0), Vector2.ONE * 1e-5, "corners no bigger than half the height: round ends")


func test_a_tapered_slot_keeps_its_mean_height() -> void:
	var slot: PackedVector2Array = _one({"corner_m": 0.0, "taper": 0.5}).outline()
	assert_almost_eq(slot[0].y, 2.0 / 3.0, 1e-5, "the right end is half as tall")
	assert_almost_eq(slot[NozzleMouth.CORNER_POINTS].y, 4.0 / 3.0, 1e-5, "as the left")


func test_its_axes_follow_its_up() -> void:
	assert_almost_eq(_one().basis().x, Vector3.RIGHT, Vector3.ONE * 1e-5)
	assert_almost_eq(_one({"up": [0.0, -1.0, 0.0]}).basis().x, Vector3.LEFT, Vector3.ONE * 1e-5, "turned half round")
	var leaning: Basis = _one({"up": [0.1, 1.0, 0.0]}).basis()
	assert_almost_eq(leaning.y, Vector3.BACK, Vector3.ONE * 1e-5, "the exhaust stays")
	assert_lt(leaning.x.y, -0.05, "its right end hangs lower")


func test_mouths_of_one_shape_share_a_mesh() -> void:
	assert_eq(PlumeMeshes.mouth_mesh(_one()), PlumeMeshes.plume_mesh(), "an oval is the round plume, stretched")
	var big: NozzleMouth = _one({"corner_m": 0.1, "half_m": [4.0, 1.0]})
	assert_ne(PlumeMeshes.mouth_mesh(big), PlumeMeshes.plume_mesh())
	assert_eq(PlumeMeshes.mouth_mesh(_one({"corner_m": 0.1, "half_m": [4.0, 1.0], "position": [9.0, 0.0, 0.0]})), PlumeMeshes.mouth_mesh(big))
	assert_ne(PlumeMeshes.mouth_mesh(_one({"corner_m": 0.1})), PlumeMeshes.mouth_mesh(big))
