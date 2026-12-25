extends GutTest
## The Brakiri Falkosi, a light and frail fighter for the player and AI pilots: its catalogue entry, its `ShipSpec` against the
## Starfury's (quicker and nimbler on three quarters of the hull or less), its gun against the loadout row, its cabin's own lamp, and
## its mass and inertia against the hull the generator derived them from. The hardpoint checks skip, saying why, without the
## generated asset.

const TYPE: StringName = &"brakiri_falkosi"
const LOADOUTS: String = "res://data/capitals/loadouts.json"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh first"


func _spec() -> ShipSpec:
	return ShipCatalog.spec_for(TYPE)


func _loadouts() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(LOADOUTS))


func _hardpoints() -> Dictionary:
	var path: String = ShipSpec.ASSET_ROOT.path_join("brakiri_falkosi/hardpoints.json")
	if not FileAccess.file_exists(path):
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func test_the_catalogue_lists_it_as_a_finalized_brakiri_fighter_on_the_look_sheet() -> void:
	var data: ShipCatalogData = ShipCatalog.data()
	assert_true(data.has(TYPE))
	assert_eq(data.faction(TYPE), &"brakiri")
	assert_eq(data.role(TYPE), &"fighter")
	assert_true(data.is_pooled(TYPE))
	assert_has(data.finalized_ids(), TYPE)
	assert_eq(data.text(TYPE, "ai_profile"), "brakiri_fighter")
	assert_eq(LookScene.pool_types().get("brakiri_falkosi"), TYPE, "its look sheet parks one")
	assert_eq(Factions.table().fighters(&"brakiri"), [TYPE] as Array[StringName])
	assert_eq(_spec().asset_id, "brakiri_falkosi")


func test_its_combat_numbers_are_its_loadout_rows() -> void:
	var spec: ShipSpec = _spec()
	var row: Dictionary = _loadouts()["weapons"]["falkosi_bolt"]
	assert_eq(spec.hull_max, float(_loadouts()["hulls"][String(TYPE)]["hull"]))
	assert_eq(spec.weapon, WeaponSpec.of_weapon(&"falkosi_bolt"))
	assert_eq(spec.weapon.damage, float(row["damage"]))
	# The row's cycle is each gun's; the two take turns.
	assert_almost_eq(spec.weapon.shot_interval_s, float(row["cycle_s"]) / float(row["barrels"]), 1e-6)
	var sustained: float = spec.weapon.capacitor_recharge_per_s / spec.weapon.capacitor_cost_per_shot * spec.weapon.damage
	assert_almost_eq(sustained, float(row["damage"]) / float(row["cycle_s"]), 0.01)
	assert_eq(spec.weapon.bolt_material.resource_path, "res://assets/materials/capital_bolt_brakiri.tres", "the Avioki's violet")


func test_it_is_quicker_and_nimbler_than_the_starfury_on_a_thinner_hull() -> void:
	var falkosi: ShipSpec = _spec()
	var fury: ShipSpec = ShipCatalog.spec_for(&"starfury_ally")
	assert_gt(falkosi.pod_main_thrust * 2 / falkosi.mass, fury.pod_main_thrust * 4 / fury.mass)
	for axis: int in 3:
		assert_gt(falkosi.rcs_torque_max[axis] / falkosi.inertia[axis], fury.rcs_torque_max[axis] / fury.inertia[axis], "axis %d turns in faster" % axis)
		assert_gt(falkosi.rate_max[axis], fury.rate_max[axis], "axis %d tops out higher" % axis)
	assert_lt(falkosi.hull_max, 0.75 * fury.hull_max)
	assert_almost_eq(falkosi.fuel_capacity_kg, 2.0 * falkosi.pod_main_thrust / falkosi.exhaust_velocity * 600.0, 100.0, "ten minutes of mains")


func test_its_drive_draws_no_plume() -> void:
	assert_eq(_spec().propulsion, &"gravitic")
	assert_false(_spec().main_plumes)


func test_its_cabin_has_its_own_lamp_and_the_others_keep_the_red_one() -> void:
	assert_true(_spec().has_cockpit_interior)
	var lamp: Color = _spec().cabin_lamp_color
	assert_gt(lamp.g, maxf(lamp.r, lamp.b), "pale green")
	for type: StringName in [&"starfury_aurora", &"ea_thunderbolt", &"raider_fighter"]:
		assert_eq(ShipCatalog.spec_for(type).cabin_lamp_color, NavLights.CABIN_LAMP_COLOR, String(type))


func test_its_mass_and_inertia_are_the_hulls() -> void:
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		pending("brakiri_falkosi is not generated (%s)" % GEN_ASSETS_HINT)
		return
	var spec: ShipSpec = _spec()
	assert_eq(spec.mass, float(hp["mass_kg"]))
	var estimate: Array = hp["inertia_estimate_kg_m2"]
	for axis: int in 3:
		assert_almost_eq(spec.inertia[axis], float(estimate[axis]), 0.002 * float(estimate[axis]), "inertia axis %d" % axis)


func test_its_hardpoints_carry_the_drive_two_guns_and_its_chunks() -> void:
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		pending("brakiri_falkosi is not generated (%s)" % GEN_ASSETS_HINT)
		return
	assert_eq((hp["pods"] as Array).size(), 2)
	assert_eq((hp["muzzles"] as Array).size(), 2)
	assert_eq(str(((hp["weapons"] as Array)[0] as Dictionary)["weapon"]), "falkosi_bolt")
	assert_eq(ThrusterLayout.from_dict(hp, Vector3.ZERO).error, "", "the thruster layout reads")
	var chunks: Array[String] = []
	for chunk: Variant in hp["chunks"]:
		chunks.append(str((chunk as Dictionary)["name"]))
	assert_eq(chunks, ["hull", "nose", "wing_l", "wing_r", "fin"])
