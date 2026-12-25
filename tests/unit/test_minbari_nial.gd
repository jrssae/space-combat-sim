extends GutTest
## The Minbari Nial as a pooled AI fighter (M10-T39, Q106): its catalogue entry, its `ShipSpec` against the Starfury's (superior:
## faster and nimbler on its gravitic drive, its retros as strong as its mains), its gun against T03's loadout row, and the pushes
## its handling rests on. The hardpoint checks skip, saying why, without the generated asset.

const TYPE: StringName = &"minbari_nial"
const LOADOUTS: String = "res://data/capitals/loadouts.json"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh first"


func _spec() -> ShipSpec:
	return ShipCatalog.spec_for(TYPE)


func _row(id: String) -> Dictionary:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LOADOUTS))
	return parsed["weapons"][id]


func _hardpoints() -> Dictionary:
	var path: String = ShipSpec.ASSET_ROOT.path_join("minbari_nial/hardpoints.json")
	if not FileAccess.file_exists(path):
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))


# Linear acceleration of the mains, m/s^2.
func _main_accel(spec: ShipSpec, pods: int) -> float:
	return spec.pod_main_thrust * pods / spec.mass


func test_the_catalogue_lists_it_as_a_finalized_minbari_fighter_on_the_look_sheet() -> void:
	var data: ShipCatalogData = ShipCatalog.data()
	assert_true(data.has(TYPE))
	assert_eq(data.faction(TYPE), &"minbari")
	assert_eq(data.role(TYPE), &"fighter")
	assert_true(data.is_pooled(TYPE))
	assert_has(data.finalized_ids(), TYPE)
	assert_eq(data.text(TYPE, "ai_profile"), "minbari_fighter")
	assert_eq(data.text(TYPE, "look_sheet"), "pool")
	assert_eq(LookScene.pool_types().get("minbari_nial"), TYPE, "its look sheet parks one")
	assert_eq(_spec().asset_id, "minbari_nial")
	assert_eq(_spec().resource_path, "res://assets/ships/minbari_nial.tres")


func test_its_combat_numbers_are_its_loadout_rows() -> void:
	var spec: ShipSpec = _spec()
	var row: Dictionary = _row("nial_fusion")
	var loadout: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(LOADOUTS)) as Dictionary)["hulls"][String(TYPE)]
	assert_eq(spec.hull_max, float(loadout["hull"]))
	assert_gt(spec.hull_max, ShipCatalog.spec_for(&"starfury_ally").hull_max, "superior: more hull than the Starfury")
	assert_eq(spec.damage_layout, &"delta", "a centre and two lower fins")
	assert_eq(spec.weapon, WeaponSpec.of_weapon(&"nial_fusion"))
	assert_eq(spec.weapon.weapon_id, &"nial_fusion")
	assert_eq(spec.weapon.damage, float(row["damage"]))
	# A cannon in each of the three rails round the bulb: the row's cycle is each cannon's, the three take turns.
	assert_almost_eq(spec.weapon.shot_interval_s, float(row["cycle_s"]) / float(row["barrels"]), 1e-6)
	var sustained: float = spec.weapon.capacitor_recharge_per_s / spec.weapon.capacitor_cost_per_shot * spec.weapon.damage
	assert_almost_eq(sustained, float(row["damage"]) / float(row["cycle_s"]), 0.01)
	assert_true(spec.has_cockpit_interior, "a cabin of its own")


# Mostly green with a hint of yellow, greener than the Sky Serpent's (maintainer, 2026-11-30).
func test_its_bolts_are_green_with_a_hint_of_yellow() -> void:
	var weapon: WeaponSpec = _spec().weapon
	assert_eq(weapon.bolt_material.resource_path, "res://assets/materials/fighter_bolt_nial.tres")
	assert_gt(weapon.bolt_color.g, 3.0 * weapon.bolt_color.r)
	assert_gt(weapon.bolt_color.r, weapon.bolt_color.b)
	var serpent := load("res://assets/weapons/sky_serpent_gun.tres") as WeaponSpec
	assert_lt(weapon.bolt_color.r, serpent.bolt_color.r)


func test_its_tier_term_is_the_fitted_one() -> void:
	# Fitted against full fidelity in six-a-side fights with the Starfury at time scale 1 (docs/assets-fighters.md, Nial): the
	# smallest term at which the Nials' share of the hits and the Starfuries' losses stop rising.
	assert_almost_eq(_spec().tier_hit_scale, 2.8, 1e-6)


func test_it_flies_faster_and_nimbler_than_the_starfury_on_a_gravitic_drive() -> void:
	var nial: ShipSpec = _spec()
	var fury: ShipSpec = ShipCatalog.spec_for(&"starfury_ally")
	assert_eq(nial.propulsion, &"gravitic", "thrust along any axis")
	assert_false(nial.main_plumes, "no main plume")
	assert_gt(_main_accel(nial, 2) / _main_accel(fury, 4), 1.0, "its mains push it harder than the Starfury's")
	assert_almost_eq(nial.pod_retro_thrust, nial.pod_main_thrust, 1.0, "gravitic: it brakes as hard as it pushes")
	assert_gt(nial.rcs_force_max.x / nial.mass, fury.rcs_force_max.x / fury.mass, "and slides quicker")
	for axis: int in 3:
		var nial_alpha: float = nial.rcs_torque_max[axis] / nial.inertia[axis]
		var fury_alpha: float = fury.rcs_torque_max[axis] / fury.inertia[axis]
		assert_gt(nial_alpha, fury_alpha, "axis %d turns in quicker" % axis)
		assert_gt(nial.rate_max[axis], fury.rate_max[axis], "axis %d tops out higher" % axis)
	assert_almost_eq(nial.fuel_capacity_kg, 2.0 * nial.pod_main_thrust / nial.exhaust_velocity * 600.0, 100.0, "ten minutes of mains")


# The mass it flies and rams with is a design value, kept when its hull was rebuilt smaller; the built data tells the hull's own.
func test_its_handling_stayed_when_its_hull_grew_smaller() -> void:
	var spec: ShipSpec = _spec()
	assert_eq([spec.mass, spec.inertia], [39400.0, Vector3(934800, 912200, 172600)])
	assert_eq(spec.engine_idle_glow, 0.2, "coasting, its tail keeps a fifth of its light")
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		pending("minbari_nial is not generated (%s)" % GEN_ASSETS_HINT)
		return
	assert_between(float(hp["mass_kg"]), 20000.0, 27000.0, "the 16 m hull's own mass at the Starfury's areal density")
	for pod: Dictionary in hp["pods"]:
		for nozzle: String in ["main", "retro"]:
			var from_centre: Array = pod[nozzle]["position"]
			assert_almost_eq(absf(float(from_centre[0])), 0.1 if nozzle == "main" else 0.25, 1e-4, "%s: how hard one side alone turns it" % nozzle)
			assert_almost_eq(float(from_centre[1]), float(hp["center_of_mass"][1]), 1e-4, "%s: and it does not pitch it" % nozzle)


func test_its_braking_is_drawn_by_its_paddles_and_not_before_its_window() -> void:
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		pending("minbari_nial is not generated (%s)" % GEN_ASSETS_HINT)
		return
	var layout: ThrusterLayout = ThrusterLayout.from_dict(hp, Vector3.ZERO)
	for pod: int in layout.pod_count():
		assert_true(layout.retro_drawn_by_ports(pod), "pod %d" % pod)


func test_its_hardpoints_carry_two_drive_pods_three_cannons_and_its_loadout() -> void:
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		pending("minbari_nial is not generated (%s)" % GEN_ASSETS_HINT)
		return
	assert_eq((hp["pods"] as Array).size(), 2)
	assert_eq((hp["muzzles"] as Array).size(), 3, "a cannon in each of the three rails round the bulb")
	var weapons: Array = hp["weapons"]
	assert_eq(weapons.size(), 1)
	assert_eq(str((weapons[0] as Dictionary)["weapon"]), "nial_fusion")
	var layout: ThrusterLayout = ThrusterLayout.from_dict(hp, Vector3.ZERO)
	assert_eq(layout.error, "", "the thruster layout reads")
	assert_eq(layout.pod_count(), 2)
	var chunks: Array[String] = []
	for chunk: Variant in hp["chunks"]:
		chunks.append(str((chunk as Dictionary)["name"]))
	assert_eq(chunks, ["hull", "fin_top", "fin_l", "fin_r"])
