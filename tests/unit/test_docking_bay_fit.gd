extends GutTest
## The size rule for Babylon 5's main docking bay and how each hull launches (M10-T100, Q122): Starfuries and Thunderbolts from a
## Cobra bay, any other hull that fits the bay's mouth and void out of the docking bay, a bigger one off the docking sphere; the
## station's own traffic agrees with it (its tunnel hulls fit, its cargo-bay Saturns do not); boxes of known size against the bay
## that keeps the list are the controls.

const COBRA := DockingBayFit.Launch.COBRA_BAY
const BAY := DockingBayFit.Launch.DOCKING_BAY
const OUTSIDE := DockingBayFit.Launch.OUTSIDE
## Every free-flight ship and how it launches.
const EXPECTED: Dictionary = {
	&"starfury_aurora": COBRA, &"ea_thunderbolt": COBRA,
	&"raider_fighter": BAY, &"centauri_sentri": BAY, &"minbari_nial": BAY, &"narn_frazi": BAY, &"drazi_sky_serpent": BAY, &"brakiri_falkosi": BAY,
	&"vorlon_fighter": BAY, &"shadow_fighter": BAY,
	&"ea_shuttle": BAY, &"ea_atmo_shuttle": BAY, &"ea_survey_shuttle": BAY, &"ea_panama": BAY, &"ea_construction_tender": BAY, &"skylark_transport": BAY,
	&"centauri_shuttle": BAY, &"centauri_brezebel": BAY, &"minbari_flyer": BAY, &"narn_transport": BAY,
	&"saturn_3_freighter": OUTSIDE, &"saturn_4_transport": OUTSIDE, &"saturn_4_bait": OUTSIDE, &"saturn_4_tanker": OUTSIDE, &"saturn_8_transport": OUTSIDE,
	&"saturn_8_tanker": OUTSIDE, &"brakiri_bokmai": OUTSIDE,
	&"ea_omega": OUTSIDE, &"ea_nova": OUTSIDE, &"ea_hyperion": OUTSIDE, &"ea_warlock": OUTSIDE, &"ea_asimov": OUTSIDE, &"ea_mining_transport": OUTSIDE, &"ea_earthforce_one": OUTSIDE,
	&"raider_strike_carrier": OUTSIDE, &"centauri_vorchan": OUTSIDE, &"centauri_vorchan_ii": OUTSIDE,
	&"centauri_primus": OUTSIDE, &"centauri_primus_driver": OUTSIDE, &"minbari_sharlin": OUTSIDE, &"isa_whitestar": OUTSIDE, &"isa_victory": OUTSIDE,
	&"brakiri_avioki": OUTSIDE, &"narn_gquan": OUTSIDE, &"ea_explorer": OUTSIDE,
	&"drakh_raider": OUTSIDE, &"drazi_sunhawk": OUTSIDE, &"drazi_stormfalcon": OUTSIDE, &"drazi_warbird": OUTSIDE, &"vree_xill": OUTSIDE,
	&"shadow_battlecrab": OUTSIDE, &"shadow_battlecrab_1500": OUTSIDE, &"shadow_battlecrab_2000": OUTSIDE, &"shadow_scout": OUTSIDE,
	&"drakh_carrier": OUTSIDE, &"vorlon_destroyer": OUTSIDE, &"vorlon_heavy_cruiser": OUTSIDE,
	&"varn_exile": OUTSIDE,
}


func before_all() -> void:
	DockingBayFit.reset()


func _ready_bay() -> bool:
	if not DockingBayFit.bay().valid:
		pending("the station asset is not generated: %s" % DockingBayFit.bay().error)
		return false
	return true


func _box(size: Vector3, at: Vector3 = Vector3.ZERO) -> Array[Dictionary]:
	var shape := BoxShape3D.new()
	shape.size = size
	return [{"name": "box", "type": "box", "shape": shape, "transform": Transform3D(Basis.IDENTITY, at)}] as Array[Dictionary]


func test_every_free_flight_ship_has_its_launch() -> void:
	if not _ready_bay():
		return
	assert_eq(EXPECTED.size(), FreeFlightShips.SHIPS.size(), "the table covers the free-flight list")
	for type: StringName in FreeFlightShips.types():
		assert_true(EXPECTED.has(type), "%s is in the table" % type)
		if EXPECTED.has(type):
			assert_eq(DockingBayFit.launch_of(type), EXPECTED[type], "%s launches %s" % [type, DockingBayFit.LAUNCH_NAMES[EXPECTED[type]]])


func test_the_wing_hulls_fit_but_launch_from_a_cobra_bay() -> void:
	if not _ready_bay():
		return
	for type: StringName in [&"starfury_aurora", &"ea_thunderbolt"]:
		assert_true(DockingBayFit.fits(type), "%s fits the bay" % type)
		assert_eq(DockingBayFit.launch_of(type), COBRA, "%s still launches from a Cobra bay" % type)


func test_the_station_traffic_agrees_with_the_rule() -> void:
	if not _ready_bay():
		return
	for type: StringName in ShipCatalog.types_where("docking", "tunnel"):
		assert_true(DockingBayFit.fits(type), "%s flies the docking lane, so it fits" % type)
	for type: StringName in ShipCatalog.types_where("docking", "cargo_bay"):
		assert_false(DockingBayFit.fits(type), "%s goes to the cargo bay, so it does not fit" % type)


func test_too_big_is_refused_with_its_name() -> void:
	if not _ready_bay():
		return
	assert_eq(DockingBayFit.refusal(&"saturn_8_transport"), "the Saturn 8 transport is too big for the docking bay")
	assert_eq(DockingBayFit.refusal(&"brakiri_bokmai"), "the Bokmai hauler is too big for the docking bay")
	assert_eq(DockingBayFit.refusal(&"ea_shuttle"), "", "a hull that fits may dock")


func test_the_centauri_shuttle_fits_only_with_its_wings_folded() -> void:
	if not _ready_bay():
		return
	var spread: Array[Dictionary] = Hardpoints.load_file(ShipCatalog.spec_for(&"centauri_shuttle").hardpoints_path()).collision
	var bay: DockingBayFit = DockingBayFit.list_bay()
	assert_false(bay.fits_shapes(spread), "spread, its wings come within the margin of the mouth that keeps the list")
	assert_true(bay.fits_shapes(DockingBayFit.docking_shapes(&"centauri_shuttle")), "folded it fits")


func test_wide_hulls_fit_only_lying_level() -> void:
	if not _ready_bay():
		return
	assert_true(DockingBayFit.level_only(&"ea_panama"), "the Panama is taller than the band on its side")
	assert_false(DockingBayFit.level_only(&"starfury_aurora"), "a Starfury fits at any square roll")
	assert_false(DockingBayFit.level_only(&"centauri_sentri"), "and so does the Sentri, 25 m across")


func test_controls_of_known_size() -> void:
	if not _ready_bay():
		return
	var bay: DockingBayFit = DockingBayFit.list_bay()
	assert_true(bay.fits_shapes(_box(Vector3(10, 5, 20))), "a small box fits")
	assert_false(bay.fits_shapes(_box(Vector3(200, 50, 20))), "a box wider than the mouth does not")
	assert_false(bay.fits_shapes(_box(Vector3(10, 5, bay.void_depth_m))), "a box as long as the void does not fit behind the doors")
	assert_false(bay.fits_shapes(_box(Vector3(10, 5, 20), Vector3(0, 14.0, 0))), "off centre into the core's edge it does not")
	assert_false(bay.fits_shapes([] as Array[Dictionary]), "no shapes, no fit")
	var core := Vector2(bay.opening[4].y, 0.0)  # the core's half height
	assert_gt(core.x, 10.0, "the outline is the list's")
	assert_true(bay.fits_shapes(_box(Vector3(10, 2.0 * (core.x - DockingBayFit.MARGIN_M) - 0.2, 20))), "just inside the margin fits")
	assert_false(bay.fits_shapes(_box(Vector3(10, 2.0 * (core.x - DockingBayFit.MARGIN_M) + 0.4, 20))), "just past it does not")


func test_a_broken_station_bay_fits_nothing() -> void:
	var broken: DockingBayFit = DockingBayFit.from_hardpoints(StationHardpoints.new())
	assert_false(broken.valid)
	assert_false(broken.fits_shapes(_box(Vector3.ONE)))
