extends GutTest
## How each hull calls at Babylon 5 (M10-T101, Q122, Q124): the cargo vessels (the catalogue's cargo-bay Saturns and the Bokmai)
## load at the cargo bay, the hulls that fit dock in the main docking bay, every other oversize hull holds station off the
## docking sphere; a ship's cargo state; and a load or unload lasting as long as the traffic's own cargo-bay visit.

## The hull rule over the catalogue's civilians and a few others (the table the maintainer named).
const KINDS: Dictionary = {
	"saturn_3_freighter": StationCall.Kind.CARGO_BAY, "saturn_4_transport": StationCall.Kind.CARGO_BAY,
	"saturn_4_tanker": StationCall.Kind.CARGO_BAY, "saturn_8_transport": StationCall.Kind.CARGO_BAY,
	"saturn_8_tanker": StationCall.Kind.CARGO_BAY, "brakiri_bokmai": StationCall.Kind.CARGO_BAY,
	"ea_asimov": StationCall.Kind.STANDOFF, "ea_mining_transport": StationCall.Kind.STANDOFF, "ea_earthforce_one": StationCall.Kind.STANDOFF, "ea_omega": StationCall.Kind.STANDOFF,
	"ea_shuttle": StationCall.Kind.DOCKING_BAY, "ea_panama": StationCall.Kind.DOCKING_BAY,
	"skylark_transport": StationCall.Kind.DOCKING_BAY, "narn_transport": StationCall.Kind.DOCKING_BAY,
	"centauri_shuttle": StationCall.Kind.DOCKING_BAY, "minbari_flyer": StationCall.Kind.DOCKING_BAY,
	"starfury_aurora": StationCall.Kind.DOCKING_BAY,
}


func _ready_assets() -> bool:
	if not DockingBayFit.bay().valid or CargoLoadTime.job_seconds(&"saturn_4_tanker", false) <= 0.0:
		pending("the babylon5_station_ref or Saturn assets are not generated")
		return false
	return true


func test_cargo_vessels_are_the_cargo_bay_saturns_and_the_bokmai() -> void:
	var expected: Array[StringName] = DockingPlan.freighter_types().duplicate()
	expected.append(&"brakiri_bokmai")
	for type: StringName in ShipCatalog.types():
		assert_eq(StationCall.is_cargo_vessel(type), expected.has(type), String(type))
	assert_eq(DockingPlan.freighter_types().size(), 5, "the five Saturns")


func test_each_hull_calls_by_its_kind() -> void:
	if not _ready_assets():
		return
	for type: String in KINDS:
		assert_eq(StationCall.kind_of(StringName(type)), KINDS[type], "%s calls at the %s" % [type,
				StationCall.KIND_NAMES[KINDS[type]]])


func test_no_cargo_vessel_fits_the_docking_bay() -> void:
	if not _ready_assets():
		return
	for type: StringName in ShipCatalog.types():
		if StationCall.is_cargo_vessel(type):
			assert_false(DockingBayFit.fits(type), "%s never docks" % type)


func test_a_cargo_vessel_sets_out_loaded_and_the_state_flips() -> void:
	var ship := Node.new()
	assert_false(StationCall.is_loaded(ship), "nothing set: empty")
	StationCall.set_out(ship, &"saturn_4_transport")
	assert_true(StationCall.is_loaded(ship), "a Saturn sets out loaded, as its hull shows")
	StationCall.set_loaded(ship, false)
	assert_false(StationCall.is_loaded(ship))
	StationCall.set_out(ship, &"brakiri_bokmai")
	assert_true(StationCall.is_loaded(ship), "the Bokmai too")
	StationCall.set_out(ship, &"ea_shuttle")
	assert_false(StationCall.is_loaded(ship), "any other hull carries none")
	StationCall.record_loaded(ship, true)
	assert_true(StationCall.is_loaded(ship))
	assert_false(StationCall.is_loaded(null))
	ship.free()


func test_a_load_lasts_as_long_as_the_traffics_cargo_visit() -> void:
	if not _ready_assets():
		return
	CargoLoadTime.reset()
	for type: StringName in DockingPlan.freighter_types():
		for loading: bool in [false, true]:
			var seconds: float = CargoLoadTime.of(type, loading)
			assert_eq(seconds, CargoLoadTime.job_seconds(type, loading), "%s: the pods' own job (%s)" % [type, loading])
			assert_between(seconds, 60.0, CargoLoadTime.LIMIT_S - 1.0, "%s: minutes of cargo work, ended by the pods' convoy" % type)
	assert_gt(CargoLoadTime.of(&"saturn_8_transport", false), CargoLoadTime.of(&"saturn_4_transport", false),
			"eight boxes take longer than four")
	for loading: bool in [false, true]:
		assert_eq(CargoLoadTime.of(&"brakiri_bokmai", loading), CargoLoadTime.job_seconds(&"brakiri_bokmai", loading),
				"the Bokmai's three pods are its own blocks (M10-T97): its own job's time")
	# The coarse tick keeps to the game's own 60 Hz run of the same job.
	var fine: float = CargoLoadTime.job_seconds(&"saturn_4_tanker", false, 1.0 / 60.0)
	assert_almost_eq(CargoLoadTime.of(&"saturn_4_tanker", false), fine, fine * 0.01, "within 1% of the 60 Hz run")


func test_the_prompt_says_what_the_hold_does_and_how_long() -> void:
	assert_eq(CargoBayHost.label_text(false, 441.2), "LOAD CARGO (7:22)")
	assert_eq(CargoBayHost.label_text(true, 59.0), "UNLOAD CARGO (0:59)")
	assert_eq(CargoBayHost.label_text(true, -1.0), "UNLOAD CARGO (0:00)")
