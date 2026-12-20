extends GutTest
## The Centauri Sentri as a pooled AI fighter (M10-T38, Q102): its catalogue entry, its `ShipSpec` against the Starfury's (on
## par, nimbler in the turn, a conventional fighter's weaker retros), its gun against T03's loadout row, and its mass and
## inertia against the hull the generator derived them from. The hardpoint checks skip, saying why, without the generated asset.

const TYPE: StringName = &"centauri_sentri"
const LOADOUTS: String = "res://data/capitals/loadouts.json"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh first"


func _spec() -> ShipSpec:
	return ShipCatalog.spec_for(TYPE)


func _row(id: String) -> Dictionary:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LOADOUTS))
	return parsed["weapons"][id]


func _hardpoints() -> Dictionary:
	var path: String = ShipSpec.ASSET_ROOT.path_join("centauri_sentri/hardpoints.json")
	if not FileAccess.file_exists(path):
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))


# Linear acceleration of the mains (four pods for both the Sentri and the Starfury), m/s^2.
func _main_accel(spec: ShipSpec, pods: int) -> float:
	return spec.pod_main_thrust * pods / spec.mass


func test_the_catalogue_lists_it_as_a_finalized_centauri_fighter_on_the_look_sheet() -> void:
	var data: ShipCatalogData = ShipCatalog.data()
	assert_true(data.has(TYPE))
	assert_eq(data.faction(TYPE), &"centauri")
	assert_eq(data.role(TYPE), &"fighter")
	assert_true(data.is_pooled(TYPE))
	assert_has(data.finalized_ids(), TYPE)
	assert_eq(data.text(TYPE, "ai_profile"), "centauri_fighter")
	assert_eq(data.text(TYPE, "look_sheet"), "pool")
	assert_eq(LookScene.pool_types().get("centauri_sentri"), TYPE, "its look sheet parks one")
	assert_eq(_spec().asset_id, "centauri_sentri")
	assert_eq(_spec().resource_path, "res://assets/ships/centauri_sentri.tres")


func test_its_combat_numbers_are_t03s() -> void:
	var spec: ShipSpec = _spec()
	var row: Dictionary = _row("sentri_gun")
	# Q102 (2026-11-29): T03's 240 raised for parity, its crescent taking about a third more hits than a Frazi.
	assert_eq(spec.hull_max, 430.0)
	assert_eq(spec.damage_layout, &"delta", "a centre and two wings")
	assert_eq(spec.weapon, WeaponSpec.of_weapon(&"sentri_gun"))
	assert_eq(spec.weapon.weapon_id, &"sentri_gun")
	assert_eq(spec.weapon.damage, float(row["damage"]))
	# Twin guns: the row's cycle is each barrel's, the barrels take turns, so one bolt leaves every cycle / barrels.
	assert_almost_eq(spec.weapon.shot_interval_s, float(row["cycle_s"]) / float(row["barrels"]), 1e-6)
	# Sustained, the capacitor holds it to T03's 8 per 0.25 s (32 per second), the Starfury's about 36.
	var sustained: float = spec.weapon.capacitor_recharge_per_s / spec.weapon.capacitor_cost_per_shot * spec.weapon.damage
	assert_almost_eq(sustained, float(row["damage"]) / float(row["cycle_s"]), 0.01)
	assert_false(spec.has_cockpit_interior)


# One look for every Centauri vessel, the fighter's bolts smaller: orange-red, a pale core in a wide red light.
func test_every_centauri_bolt_is_orange_red_with_a_pale_core_in_a_red_light() -> void:
	var capital := "res://assets/materials/capital_bolt_centauri.tres"
	var materials: Dictionary[StringName, String] = {
		&"sentri_gun": "res://assets/materials/fighter_bolt_sentri.tres", &"centauri_plasma_accelerator": capital,
		&"centauri_light_particle": capital, &"centauri_ion_cannon": capital}
	var like := load(capital) as StandardMaterial3D
	var glow := like.next_pass as ShaderMaterial
	for id: StringName in materials:
		var weapon: WeaponSpec = WeaponSpec.of_weapon(id)
		assert_eq(weapon.bolt_color, Color(3.0, 1.0, 0.25), "%s: one hue for the faction" % id)
		assert_eq(weapon.bolt_material.resource_path, materials[id])
		var paint := weapon.bolt_material as StandardMaterial3D
		assert_eq([paint.albedo_color, paint.emission], [like.albedo_color, like.emission], "%s: the same core" % id)
		assert_gt(paint.albedo_color.r, 2.0 * paint.albedo_color.g, "%s is drawn orange-red" % id)
		assert_gt(paint.albedo_color.g, paint.albedo_color.b)
		var halo := paint.next_pass as ShaderMaterial
		assert_not_null(halo, "%s: a wide light round its core" % id)
		if halo == null:
			continue
		assert_eq(halo.shader, glow.shader)
		for uniform: Dictionary in halo.shader.get_shader_uniform_list():
			var key := StringName(uniform["name"])
			assert_eq(halo.get_shader_parameter(key), glow.get_shader_parameter(key), "%s: the same light, sized by the bolt (%s)" % [id, key])
		var tint: Color = halo.get_shader_parameter(&"halo")
		assert_gt(tint.r, 5.0 * maxf(tint.g, tint.b), "%s: red" % id)


func test_its_tier_term_is_the_fitted_one() -> void:
	# Fitted against full fidelity in an even fight with the Starfury (docs/assets-fighters.md, Sentri); at the 430 hull the
	# fit lands on the Starfury's own 2.3, so the value is set in the spec, not left to the default.
	assert_almost_eq(_spec().tier_hit_scale, 2.3, 1e-6)


func test_it_flies_near_the_starfury_and_turns_quicker() -> void:
	var sentri: ShipSpec = _spec()
	var fury: ShipSpec = ShipCatalog.spec_for(&"starfury_ally")
	var ratio: float = _main_accel(sentri, 4) / _main_accel(fury, 4)
	assert_between(ratio, 0.97, 1.03, "its mains push it as hard as the Starfury's")
	assert_between(sentri.pod_retro_thrust / sentri.pod_main_thrust, 0.5, 0.6, "a conventional fighter: retros at 50 to 60 % of main")
	assert_almost_eq(sentri.rcs_force_max.x / sentri.mass, fury.rcs_force_max.x / fury.mass, 0.05, "the Starfury's sideslip")
	for axis: int in 3:
		var sentri_alpha: float = sentri.rcs_torque_max[axis] / sentri.inertia[axis]
		var fury_alpha: float = fury.rcs_torque_max[axis] / fury.inertia[axis]
		assert_between(sentri_alpha / fury_alpha, 1.1, 1.2, "axis %d turns in quicker" % axis)
		assert_gt(sentri.rate_max[axis], fury.rate_max[axis], "axis %d tops out higher" % axis)
		assert_lt(sentri.rate_max[axis], 1.15 * fury.rate_max[axis], "but not much")
	assert_almost_eq(sentri.fuel_capacity_kg, 4.0 * sentri.pod_main_thrust / sentri.exhaust_velocity * 600.0, 100.0, "ten minutes of mains")


func test_its_mass_and_inertia_are_the_hulls() -> void:
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		pending("centauri_sentri is not generated (%s)" % GEN_ASSETS_HINT)
		return
	var spec: ShipSpec = _spec()
	assert_eq(spec.mass, float(hp["mass_kg"]))
	var estimate: Array = hp["inertia_estimate_kg_m2"]
	for axis: int in 3:
		assert_almost_eq(spec.inertia[axis], float(estimate[axis]), 0.002 * float(estimate[axis]), "inertia axis %d" % axis)


func test_its_hardpoints_carry_four_engines_two_guns_and_its_loadout() -> void:
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		pending("centauri_sentri is not generated (%s)" % GEN_ASSETS_HINT)
		return
	var pods: Array = hp["pods"]
	assert_eq(pods.size(), 4)
	assert_eq((hp["muzzles"] as Array).size(), 2, "one muzzle a barrel")
	var weapons: Array = hp["weapons"]
	assert_eq(weapons.size(), 1)
	assert_eq(str((weapons[0] as Dictionary)["weapon"]), "sentri_gun")
	var layout: ThrusterLayout = ThrusterLayout.from_dict(hp, Vector3.ZERO)
	assert_eq(layout.error, "", "the thruster layout reads")
	assert_eq(layout.pod_count(), 4)
	var chunks: Array[String] = []
	for chunk: Variant in hp["chunks"]:
		chunks.append(str((chunk as Dictionary)["name"]))
	assert_eq(chunks, ["hull", "wing_l", "wing_r", "horn_l", "horn_r"])
