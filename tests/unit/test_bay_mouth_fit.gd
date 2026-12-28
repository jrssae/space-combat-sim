extends GutTest
## Which craft the Asimov's shuttle bay takes as visitors (`BayMouthFit`): every fighter and shuttle with metres to spare to the mouth's
## frame, each at its own best height, the long haulers refused; boxes of known size are the controls.

## The Asimov's mouth: 45 m wide at its middle, 23 m at its top and foot, 27 m high; its foot 3.8 m under the hall's deck.
const MOUTH: Array = [[22.5, 9.7], [11.5, 23.2], [-11.5, 23.2], [-22.5, 9.7], [-11.5, -3.8], [11.5, -3.8]]
## The room each craft has to the frame, m, as measured when the bay was planned (a folded Kestrel a meter less: it keeps off the deck).
const ROOM_M: Dictionary = {
	"starfury_aurora": 8.9, "ea_thunderbolt": 10.3, "narn_frazi": 11.6, "minbari_nial": 9.5, "drazi_sky_serpent": 11.1, "centauri_sentri": 7.4,
	"raider_fighter": 3.8, "ea_shuttle": 8.0, "ea_atmo_shuttle": 2.6, "minbari_flyer": 7.9, "centauri_shuttle": 2.9,
	"ea_construction_tender": 11.5,
}
const TOO_BIG: Array[String] = ["skylark_transport", "narn_transport", "centauri_brezebel", "saturn_3_freighter", "ea_survey_shuttle"]


func _fit() -> BayMouthFit:
	return BayMouthFit.of_bay({"aperture_outline": MOUTH})


func _box(size: Vector3, at: Vector3 = Vector3.ZERO) -> Array[Dictionary]:
	var shape := BoxShape3D.new()
	shape.size = size
	return [{"name": "box", "type": "box", "shape": shape, "transform": Transform3D(Basis.IDENTITY, at)}] as Array[Dictionary]


func test_a_bay_without_an_outline_has_no_mouth_to_measure() -> void:
	assert_null(BayMouthFit.of_bay({}))


func test_a_box_flies_at_the_height_with_the_most_room() -> void:
	var said: Dictionary = _fit().measure(_box(Vector3(20.0, 4.0, 10.0), Vector3(0.0, 1.0, 2.0)))
	assert_true(bool(said["fits"]))
	assert_almost_eq(float(said["height_m"]) + 1.0, 9.7, 0.001, "its middle on the mouth's widest line")
	assert_almost_eq(float(said["aft_m"]), 7.0, 0.001, "its stern behind its origin")


func test_a_tall_box_keeps_off_the_deck() -> void:
	var said: Dictionary = _fit().measure(_box(Vector3(4.0, 19.6, 10.0)))
	assert_true(bool(said["fits"]))
	assert_gte(float(said["height_m"]) - 9.8, BayMouthFit.DECK_GAP_M - 0.001)
	assert_false(bool(_fit().measure(_box(Vector3(4.0, 21.0, 10.0)))["fits"]), "one too tall for the hall is refused")


func test_too_wide_or_too_long_is_refused() -> void:
	assert_false(bool(_fit().measure(_box(Vector3(43.0, 1.0, 10.0)))["fits"]), "no room to the frame")
	assert_true(bool(_fit().measure(_box(Vector3(36.0, 1.0, 10.0)))["fits"]))
	assert_false(bool(_fit().measure(_box(Vector3(38.0, 0.5, 10.0)))["fits"]), "too wide to pass the ship's own craft")
	assert_false(bool(_fit().measure(_box(Vector3(10.0, 4.0, 42.0)))["fits"]), "too long for the berth")
	assert_false(bool(_fit().measure([] as Array[Dictionary])["fits"]), "a craft of no known size")


func test_every_fighter_and_shuttle_fits_with_its_planned_room() -> void:
	var fit: BayMouthFit = _fit()
	for craft: String in ROOM_M:
		if not FileAccess.file_exists("res://assets/generated/%s/hardpoints.json" % craft):
			pending("%s is not generated" % craft)
			continue
		var said: Dictionary = fit.of_craft(craft)
		gut.p("%s: %.1f m clear, %.1f m up, stern %.1f m aft" % [craft, said["clear_m"], said["height_m"], said["aft_m"]])
		assert_true(fit.fits(craft), "%s fits" % craft)
		assert_almost_eq(float(said["clear_m"]), float(ROOM_M[craft]), 0.7, "%s's room to the frame" % craft)
	for craft: String in TOO_BIG:
		if FileAccess.file_exists("res://assets/generated/%s/hardpoints.json" % craft):
			assert_false(fit.fits(craft), "%s is refused" % craft)
