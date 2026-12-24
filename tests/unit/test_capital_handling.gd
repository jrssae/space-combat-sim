extends GutTest
## The capitals' handling table (`CapitalHandling`, `handling` in `capitals.json`): a listed hull turns and slides its share of the
## baseline hull's rates, whatever it weighs, and pushes ahead at its own number.

const CARRIER: StringName = &"raider_strike_carrier"
## The battlecrabs as decided: turning against the raider carrier, and m/s2 ahead.
const CRABS: Dictionary[StringName, Vector2] = {&"shadow_battlecrab": Vector2(1.2, 12.0), &"shadow_battlecrab_1500": Vector2(1.1, 11.0),
		&"shadow_battlecrab_2000": Vector2(1.0, 10.0)}


func test_a_listed_hull_flies_its_share_of_the_baselines_turning() -> void:
	assert_eq(CapitalHandling.baseline(), CARRIER)
	var like: ShipSpec = CapitalHandling.spec_of(CARRIER)
	assert_eq(like.rate_max, Vector3(36.0, 36.0, 36.0), "the baseline flies its own spec")
	for type: StringName in CRABS:
		var k: float = CRABS[type].x
		var spec: ShipSpec = CapitalHandling.spec_of(type)
		var flown: ShipSpec = CapitalPropulsion.flight_spec(spec, 2)
		for axis: int in 3:
			assert_almost_eq(spec.rate_max[axis], k * 36.0, 0.01, "%s: turn rate on axis %d" % [type, axis])
			var alpha: float = like.rcs_torque_max[axis] / like.inertia[axis]
			assert_almost_eq(spec.rcs_torque_max[axis] / spec.inertia[axis], k * alpha, 0.001 * alpha, "%s: turn acceleration" % type)
		assert_almost_eq(2.0 * flown.pod_main_thrust / flown.mass, CRABS[type].y, 0.01, "%s: ahead" % type)
		for push: float in [flown.rcs_force_max.x, flown.rcs_force_max.y, 2.0 * flown.pod_retro_thrust]:
			assert_almost_eq(push / flown.mass, k * 2.0, 0.01, "%s: sideways, up, and back" % type)


func test_asking_again_changes_nothing_and_every_reader_gets_the_same() -> void:
	for type: StringName in CRABS:
		var spec: ShipSpec = CapitalHandling.spec_of(type)
		var was: Array = [spec.rate_max, spec.rcs_torque_max, spec.rcs_force_max, spec.pod_main_thrust, spec.gravitic_fraction]
		assert_same(CapitalHandling.spec_of(type), spec)
		assert_same(ShipCatalog.hull_spec(type), spec, "the catalog's")
		assert_eq([spec.rate_max, spec.rcs_torque_max, spec.rcs_force_max, spec.pod_main_thrust, spec.gravitic_fraction], was)
		assert_eq(ShipCatalog.data().id_for_spec(spec.resource_path), type, "it is still known by its spec's path")


func test_every_row_names_a_capital_and_makes_sense() -> void:
	var hulls: Dictionary = CapitalData.table("handling")["hulls"]
	for type: String in hulls:
		assert_true(ShipCatalog.is_capital(StringName(type)), "%s is a capital" % type)
		var row: Dictionary = CapitalHandling.row_of(StringName(type))
		assert_between(float(row["turning"]), 0.1, 5.0, "%s: turning" % type)
		assert_between(float(row["ahead_mps2"]), 0.1, 40.0, "%s: ahead" % type)


func test_a_hull_outside_the_table_flies_its_own_numbers() -> void:
	assert_true(CapitalHandling.row_of(&"no_such_hull").is_empty())
	assert_null(CapitalHandling.spec_of(&"no_such_hull"))
	assert_true(CapitalHandling.row_of(CARRIER).is_empty(), "the baseline needs no row")


func test_fitting_a_reaction_hull_leaves_its_retros() -> void:
	var like: ShipSpec = CapitalHandling.spec_of(CARRIER)
	var spec := ShipSpec.new()
	spec.mass = 5.0e7
	spec.inertia = Vector3(1.0e12, 2.0e12, 3.0e12)
	spec.pod_retro_thrust = 1234.0
	CapitalHandling.fit(spec, like, 0.5, 3.0, 4)
	assert_eq(spec.pod_retro_thrust, 1234.0)
	assert_almost_eq(4.0 * spec.pod_main_thrust / spec.mass, 3.0, 1e-4, "its thrust shared among four mains")
	assert_almost_eq(spec.rcs_force_max.x / spec.mass, 1.0, 1e-4)
