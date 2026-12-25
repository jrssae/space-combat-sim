extends GutTest
## The Vorlon light fighter for the player and AI pilots: its catalogue entry, its `ShipSpec` against the Starfury's (quicker and a match
## for about two), its lance against the loadout row, its shield, its petals that close, and its mass, tendril tips and chunks against the
## hull the generator built. The hardpoint checks skip, saying why, without the generated asset.

const TYPE: StringName = &"vorlon_fighter"
const LANCE: StringName = &"vorlon_fighter_lance"
const LOADOUTS: String = "res://data/capitals/loadouts.json"
const PETALS: Array[String] = ["petal_tl", "petal_tr", "petal_bl", "petal_br"]


func _spec() -> ShipSpec:
	return ShipCatalog.spec_for(TYPE)


func _hardpoints() -> Hardpoints:
	var path: String = ShipSpec.ASSET_ROOT.path_join("vorlon_fighter/hardpoints.json")
	if not FileAccess.file_exists(path):
		pending("vorlon_fighter is not generated (run scripts/gen_assets.sh first)")
		return null
	return Hardpoints.load_file(path)


func test_the_catalogue_lists_it_as_the_vorlons_fighter() -> void:
	var data: ShipCatalogData = ShipCatalog.data()
	assert_true(data.has(TYPE))
	assert_eq(data.faction(TYPE), &"vorlons")
	assert_eq(data.role(TYPE), &"fighter")
	assert_true(data.is_pooled(TYPE))
	assert_eq(data.text(TYPE, "ai_profile"), "vorlon_fighter")
	assert_eq(LookScene.pool_types().get("vorlon_fighter"), TYPE, "its look sheet parks one")
	assert_eq(Factions.table().fighters(&"vorlons"), [TYPE] as Array[StringName])


func test_its_combat_numbers_are_its_loadout_rows() -> void:
	var spec: ShipSpec = _spec()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LOADOUTS))
	var row: Dictionary = data["weapons"][String(LANCE)]
	assert_eq(spec.hull_max, float(data["hulls"][String(TYPE)]["hull"]))
	assert_eq(spec.weapon, WeaponSpec.of_weapon(LANCE))
	assert_eq(spec.weapon.damage, float(row["damage"]))
	assert_almost_eq(spec.weapon.shot_interval_s, float(row["cycle_s"]), 1e-6)
	assert_true(spec.weapon.gathers(), "four beams feed it")
	assert_lt(spec.weapon.beam_on_s, 5.0, "no beam burns for longer than five seconds")
	var sustained: float = spec.weapon.capacitor_recharge_per_s / spec.weapon.capacitor_cost_per_shot
	assert_almost_eq(sustained, 1.0 / spec.weapon.shot_interval_s, 1e-3, "it never runs dry")


func test_it_is_quicker_than_the_starfury_on_a_stronger_hull() -> void:
	var vorlon: ShipSpec = _spec()
	var fury: ShipSpec = ShipCatalog.spec_for(&"starfury_ally")
	assert_gt(vorlon.pod_main_thrust * 2 / vorlon.mass, fury.pod_main_thrust * 4 / fury.mass)
	for axis: int in 3:
		assert_gt(vorlon.rcs_torque_max[axis] / vorlon.inertia[axis], fury.rcs_torque_max[axis] / fury.inertia[axis], "axis %d" % axis)
		assert_gt(vorlon.rate_max[axis], fury.rate_max[axis], "axis %d" % axis)
	assert_gt(vorlon.hull_max, fury.hull_max)
	assert_almost_eq(vorlon.fuel_capacity_kg, 2.0 * vorlon.pod_main_thrust / vorlon.exhaust_velocity * 600.0, 1000.0, "ten minutes")


func test_its_drive_draws_no_plume_and_it_heals_behind_a_weak_shield() -> void:
	assert_eq(_spec().propulsion, &"gravitic")
	assert_false(_spec().main_plumes)
	assert_almost_eq(_spec().engine_idle_glow, 0.2, 1e-6, "faint at rest")
	assert_false(CapitalData.healing_rule("vorlon_fighter").is_empty())
	assert_between(float(BowShield.of_asset("vorlon_fighter")["share"]), 0.2, 0.8)


func test_its_mass_and_inertia_are_the_hulls() -> void:
	var hp: Hardpoints = _hardpoints()
	if hp == null:
		return
	assert_eq(_spec().mass, float(hp.raw["mass_kg"]))
	var estimate: Array = hp.raw["inertia_estimate_kg_m2"]
	for axis: int in 3:
		assert_almost_eq(_spec().inertia[axis], float(estimate[axis]), 0.002 * float(estimate[axis]), "inertia axis %d" % axis)


func test_its_hardpoints_carry_the_tendrils_the_drive_and_no_running_lights() -> void:
	var hp: Hardpoints = _hardpoints()
	if hp == null:
		return
	assert_true(hp.valid, hp.error)
	assert_eq(hp.raw["muzzles"].size(), 1, "one beam, from where the four meet")
	assert_eq(hp.raw["emitters"].size(), 4)
	assert_eq(ThrusterLayout.from_dict(hp.raw, Vector3.ZERO).error, "", "the thruster layout reads")
	assert_true(hp.nav_lights.has("cabin"))
	assert_true(NavLights.markers(hp.nav_lights).is_empty())


func test_its_petals_close_to_within_the_tendrils() -> void:
	var hp: Hardpoints = _hardpoints()
	if hp == null:
		return
	var fold: Dictionary = WingFold.of_asset("vorlon_fighter")
	assert_true(WingFold.has_parts(hp.raw["chunks"], fold))
	for petal: String in PETALS:
		assert_true(WingFold.moves(petal, fold), petal)
	var open: AABB = _bounds(hp.collision)
	var shut: AABB = _bounds(WingFold.turned_volumes(hp.collision, hp.raw["chunks"], fold, 1.0))
	assert_gt(open.size.x, 24.0)
	assert_lt(shut.size.x, 16.0, "through the heavy cruiser's 20 m openings")
	assert_lt(shut.size.y, 16.0)


func _bounds(volumes: Array[Dictionary]) -> AABB:
	var out := AABB()
	for entry: Dictionary in volumes:
		var size: Vector3 = (entry["shape"] as BoxShape3D).size
		var box: AABB = (entry["transform"] as Transform3D) * AABB(size * -0.5, size)
		out = box if out.size == Vector3.ZERO else out.merge(box)
	return out
