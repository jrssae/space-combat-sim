extends GutTest
## The Shadow fighter for the player and AI pilots: its catalogue entry, its `ShipSpec` against the Starfury's (quicker, on a stronger
## hull), its ball of light against the loadout row, its drive that gives no light, and its mass, muzzle and chunks against the hull the
## generator built. The hardpoint checks skip, saying why, without the generated asset.

const TYPE: StringName = &"shadow_fighter"
const BALL: StringName = &"shadow_fighter_ball"
const LOADOUTS: String = "res://data/capitals/loadouts.json"


func _spec() -> ShipSpec:
	return ShipCatalog.spec_for(TYPE)


func _hardpoints() -> Hardpoints:
	var path: String = ShipSpec.ASSET_ROOT.path_join("shadow_fighter/hardpoints.json")
	if not FileAccess.file_exists(path):
		pending("shadow_fighter is not generated (run scripts/gen_assets.sh first)")
		return null
	return Hardpoints.load_file(path)


func test_the_catalogue_lists_it_as_the_shadows_fighter() -> void:
	var data: ShipCatalogData = ShipCatalog.data()
	assert_true(data.has(TYPE))
	assert_eq(data.faction(TYPE), &"shadows")
	assert_eq(data.role(TYPE), &"fighter")
	assert_true(data.is_pooled(TYPE))
	assert_eq(data.text(TYPE, "ai_profile"), "shadow_fighter")
	assert_eq(LookScene.pool_types().get("shadow_fighter"), TYPE, "its look sheet parks one")
	assert_eq(Factions.table().fighters(&"shadows"), [TYPE] as Array[StringName])


func test_its_combat_numbers_are_its_loadout_rows() -> void:
	var spec: ShipSpec = _spec()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LOADOUTS))
	var row: Dictionary = data["weapons"][String(BALL)]
	assert_eq(spec.hull_max, float(data["hulls"][String(TYPE)]["hull"]))
	assert_eq(spec.weapon, WeaponSpec.of_weapon(BALL))
	assert_eq(spec.weapon.damage, float(row["damage"]))
	assert_almost_eq(spec.weapon.shot_interval_s, float(row["cycle_s"]), 1e-6)
	var sustained: float = spec.weapon.capacitor_recharge_per_s / spec.weapon.capacitor_cost_per_shot
	assert_gte(sustained, 1.0 / spec.weapon.shot_interval_s, "it never runs dry")


func test_its_shot_is_a_round_slow_ball() -> void:
	var weapon: WeaponSpec = _spec().weapon
	var head: float = BoltShape.head_radius(weapon.bolt_radius_m)
	assert_true(BoltShape.is_ball(head, BoltShape.tail_length(weapon.bolt_length_m, weapon.bolt_radius_m)))
	assert_almost_eq(head, 1.3, 1e-6)
	assert_almost_eq(weapon.hit_radius_m, head, 1e-6, "it hits where it is drawn")
	assert_lt(weapon.muzzle_speed_mps, ShipCatalog.spec_for(&"starfury_ally").weapon.muzzle_speed_mps)
	assert_gt(weapon.bolt_color.b, weapon.bolt_color.r, "blue-white")


func test_it_is_quicker_than_the_starfury_on_a_stronger_hull() -> void:
	var shadow: ShipSpec = _spec()
	var fury: ShipSpec = ShipCatalog.spec_for(&"starfury_ally")
	assert_gt(shadow.pod_main_thrust * 2 / shadow.mass, fury.pod_main_thrust * 4 / fury.mass)
	for axis: int in 3:
		assert_gt(shadow.rcs_torque_max[axis] / shadow.inertia[axis], fury.rcs_torque_max[axis] / fury.inertia[axis], "axis %d" % axis)
		assert_gt(shadow.rate_max[axis], fury.rate_max[axis], "axis %d" % axis)
	assert_gt(shadow.hull_max, fury.hull_max)
	assert_almost_eq(shadow.fuel_capacity_kg, 2.0 * shadow.pod_main_thrust / shadow.exhaust_velocity * 600.0, 500.0, "ten minutes")


func test_its_drive_gives_no_light_and_its_hull_heals() -> void:
	assert_eq(_spec().propulsion, &"gravitic")
	assert_true(_spec().dark_drive)
	assert_false(_spec().main_plumes)
	assert_eq(_spec().engine_idle_glow, 0.0)
	assert_false(CapitalData.healing_rule("shadow_fighter").is_empty())


func test_its_mass_and_inertia_are_the_hulls() -> void:
	var hp: Hardpoints = _hardpoints()
	if hp == null:
		return
	assert_eq(_spec().mass, float(hp.raw["mass_kg"]))
	var estimate: Array = hp.raw["inertia_estimate_kg_m2"]
	for axis: int in 3:
		assert_almost_eq(_spec().inertia[axis], float(estimate[axis]), 0.002 * float(estimate[axis]), "inertia axis %d" % axis)


func test_its_hardpoints_carry_the_snout_the_drive_and_no_light() -> void:
	var hp: Hardpoints = _hardpoints()
	if hp == null:
		return
	assert_true(hp.valid, hp.error)
	assert_eq(hp.raw["muzzles"].size(), 1, "one ball at a time")
	assert_eq(ThrusterLayout.from_dict(hp.raw, Vector3.ZERO).error, "", "the thruster layout reads")
	assert_true(NavLights.markers(hp.nav_lights).is_empty())
	assert_eq(hp.raw["chunks"].size(), 5)
