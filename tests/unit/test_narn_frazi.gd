extends GutTest
## The Narn Frazi as a pooled AI fighter (M10-T38, Q102): its catalogue entry, its `ShipSpec` against the Starfury's (on par,
## a little heavier to fly and slower to turn, a conventional fighter's weaker retros), its gun against T03's loadout row, and
## its mass and inertia against the hull the generator derived them from. The hardpoint checks skip, saying why, without the
## generated asset.

const TYPE: StringName = &"narn_frazi"
const LOADOUTS: String = "res://data/capitals/loadouts.json"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh first"


func _spec() -> ShipSpec:
	return ShipCatalog.spec_for(TYPE)


func _row(id: String) -> Dictionary:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LOADOUTS))
	return parsed["weapons"][id]


func _hardpoints() -> Dictionary:
	var path: String = ShipSpec.ASSET_ROOT.path_join("narn_frazi/hardpoints.json")
	if not FileAccess.file_exists(path):
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))


# Linear acceleration of the mains (two pods for the Frazi, four for the Starfury), m/s^2.
func _main_accel(spec: ShipSpec, pods: int) -> float:
	return spec.pod_main_thrust * pods / spec.mass


func test_the_catalogue_lists_it_as_a_finalized_narn_fighter_on_the_look_sheet() -> void:
	var data: ShipCatalogData = ShipCatalog.data()
	assert_true(data.has(TYPE))
	assert_eq(data.faction(TYPE), &"narn")
	assert_eq(data.role(TYPE), &"fighter")
	assert_true(data.is_pooled(TYPE))
	assert_has(data.finalized_ids(), TYPE)
	assert_eq(data.text(TYPE, "ai_profile"), "narn_fighter")
	assert_eq(data.text(TYPE, "look_sheet"), "pool")
	assert_eq(LookScene.pool_types().get("narn_frazi"), TYPE, "its look sheet parks one")
	assert_eq(_spec().asset_id, "narn_frazi")
	assert_eq(_spec().resource_path, "res://assets/ships/narn_frazi.tres")


func test_its_combat_numbers_are_t03s() -> void:
	var spec: ShipSpec = _spec()
	var row: Dictionary = _row("frazi_gun")
	assert_eq(spec.hull_max, 320.0)
	assert_eq(spec.damage_layout, &"delta", "a centre and two wings")
	assert_eq(spec.weapon, WeaponSpec.of_weapon(&"frazi_gun"))
	assert_eq(spec.weapon.weapon_id, &"frazi_gun")
	assert_eq(spec.weapon.damage, float(row["damage"]))
	# Twin guns: the row's cycle is each barrel's, the barrels take turns, so one bolt leaves every cycle / barrels.
	assert_almost_eq(spec.weapon.shot_interval_s, float(row["cycle_s"]) / float(row["barrels"]), 1e-6)
	# Sustained, the capacitor holds it to 10 per 0.3 s (33 per second, trimmed from T03's 12 on 2026-11-29), the Starfury's about 36.
	var sustained: float = spec.weapon.capacitor_recharge_per_s / spec.weapon.capacitor_cost_per_shot * spec.weapon.damage
	assert_almost_eq(sustained, float(row["damage"]) / float(row["cycle_s"]), 0.01)
	assert_false(spec.has_cockpit_interior)


# White with a pale green tint (maintainer, 2026-11-30).
func test_its_bolts_are_white_tinted_green() -> void:
	var weapon: WeaponSpec = _spec().weapon
	assert_eq(weapon.bolt_material.resource_path, "res://assets/materials/fighter_bolt_frazi.tres")
	assert_gt(weapon.bolt_color.g, weapon.bolt_color.r)
	assert_gt(weapon.bolt_color.r, 0.7 * weapon.bolt_color.g, "nearly white")
	assert_almost_eq(weapon.bolt_color.r, weapon.bolt_color.b, 0.01)


func test_its_tier_term_is_the_fitted_one_not_the_starfurys_default() -> void:
	# Fitted against full fidelity in an even fight with the Starfury (docs/assets-fighters.md, Frazi).
	assert_almost_eq(_spec().tier_hit_scale, 3.3, 1e-6)
	assert_ne(_spec().tier_hit_scale, (load("res://assets/ships/starfury_ally.tres") as ShipSpec).tier_hit_scale)


func test_it_flies_near_the_starfury_a_little_heavier_and_slower_to_turn() -> void:
	var frazi: ShipSpec = _spec()
	var fury: ShipSpec = ShipCatalog.spec_for(&"starfury_ally")
	var ratio: float = _main_accel(frazi, 2) / _main_accel(fury, 4)
	assert_between(ratio, 0.85, 0.95, "its mains push it about 90 % as hard as the Starfury's")
	assert_between(frazi.pod_retro_thrust / frazi.pod_main_thrust, 0.5, 0.6, "a conventional fighter: retros at 50 to 60 % of main")
	assert_eq(fury.pod_retro_thrust, fury.pod_main_thrust, "the Starfury reverses as hard as it goes")
	for axis: int in 3:
		var frazi_alpha: float = frazi.rcs_torque_max[axis] / frazi.inertia[axis]
		var fury_alpha: float = fury.rcs_torque_max[axis] / fury.inertia[axis]
		assert_between(frazi_alpha / fury_alpha, 0.8, 0.9, "axis %d turns in a little slower" % axis)
		assert_lt(frazi.rate_max[axis], fury.rate_max[axis], "axis %d tops out lower" % axis)
		assert_gt(frazi.rate_max[axis], 0.85 * fury.rate_max[axis], "but not much")
	assert_almost_eq(frazi.fuel_capacity_kg, 2.0 * frazi.pod_main_thrust / frazi.exhaust_velocity * 600.0, 100.0, "ten minutes of mains")


func test_its_mass_and_inertia_are_the_hulls() -> void:
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		pending("narn_frazi is not generated (%s)" % GEN_ASSETS_HINT)
		return
	var spec: ShipSpec = _spec()
	assert_eq(spec.mass, float(hp["mass_kg"]))
	var estimate: Array = hp["inertia_estimate_kg_m2"]
	for axis: int in 3:
		assert_almost_eq(spec.inertia[axis], float(estimate[axis]), 0.002 * float(estimate[axis]), "inertia axis %d" % axis)


func test_its_hardpoints_carry_two_engines_two_guns_and_its_loadout() -> void:
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		pending("narn_frazi is not generated (%s)" % GEN_ASSETS_HINT)
		return
	var pods: Array = hp["pods"]
	assert_eq(pods.size(), 2)
	assert_eq((hp["muzzles"] as Array).size(), 2, "one muzzle a barrel")
	var weapons: Array = hp["weapons"]
	assert_eq(weapons.size(), 1)
	assert_eq(str((weapons[0] as Dictionary)["weapon"]), "frazi_gun")
	var layout: ThrusterLayout = ThrusterLayout.from_dict(hp, Vector3.ZERO)
	assert_eq(layout.error, "", "the thruster layout reads")
	var chunks: Array[String] = []
	for chunk: Variant in hp["chunks"]:
		chunks.append(str((chunk as Dictionary)["name"]))
	assert_eq(chunks, ["hull", "wing_l", "wing_r", "engine_l", "engine_r"])
